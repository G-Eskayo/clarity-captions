"""Fine-tune VietASR (zzasdf, Apache-2.0) on FLEURS vi train, our own loop on PyTorch (Apple GPU via MPS) (#319).

    python -m vi_finetune.train --model <onnx dir> --data <vi_finetune.data out> --work <run dir> [--minutes 10]
    python -m vi_finetune.train --model <onnx dir> --work <run dir> --export <out dir>

The model is the published ONNX export, run by our interpreter (`onnx_torch`), trained with our transducer loss
(`rnnt`), AdamW, linear warm-up then linear decay, SpecAugment-style masks on the fbank. Every epoch ends with a
greedy decode of FLEURS dev (word error rate with the scorer's normaliser); the best epoch's weights are kept and
`--export` writes them back into copies of the three ONNX files, so `zipformer_coreml.convert` and the scorers take
the fine-tune unchanged.

Built to share the owner's laptop: a checkpoint (`state.pt`, atomic rename) at least every `--ckpt-min` minutes, at
every epoch end and before every pause, and the run resumes from it. Between steps it pauses (after
checkpointing) while the machine is in use (HID idle under 5 min), memory pressure is warn or critical, or the
battery is at or below 25% on battery power; it resumes when idle, pressure is normal and the battery is above 40%
or on AC. `--minutes N` is the timed run: train for N minutes of wall time, then report steps/s, audio/s, memory,
battery drain and the projected full run. One line of JSON per event in `<work>/log.jsonl`.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import resource
import shutil
import subprocess
import time
from pathlib import Path

import numpy as np
import torch

from .onnx_torch import OnnxModule
from .rnnt import rnnt_loss

BLANK = 0
PARTS = ("encoder", "decoder", "joiner")


# -- machine conditions ----------------------------------------------------------------------------------------------
def _run(cmd: list[str]) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def idle_seconds() -> float | None:
    m = re.search(r'"HIDIdleTime" = (\d+)', _run(["/usr/sbin/ioreg", "-c", "IOHIDSystem", "-d", "4"]))
    return int(m.group(1)) / 1e9 if m else None


def pressure_level() -> int | None:
    """kern.memorystatus_vm_pressure_level: 1 normal, 2 warn, 4 critical."""
    out = _run(["/usr/sbin/sysctl", "-n", "kern.memorystatus_vm_pressure_level"]).strip()
    return int(out) if out.isdigit() else None


def battery() -> tuple[int | None, bool]:
    """(percent, on AC)."""
    out = _run(["/usr/bin/pmset", "-g", "batt"])
    m = re.search(r"(\d+)%", out)
    return (int(m.group(1)) if m else None), "AC Power" in out


def pause_reason(idle_min: float, batt_low: int, batt_resume: int, paused: bool,
                 conditions=None) -> str | None:
    """Why the run must (stay) paused, or None. `conditions` = (idle s, pressure, battery %, on AC) for tests."""
    idle, press, pct, ac = conditions if conditions is not None else (idle_seconds(), pressure_level(), *battery())
    if idle is not None and idle < idle_min * 60:
        return f"in use (idle {idle:.0f} s)"
    if press is not None and press >= 2:
        return f"memory pressure {'warn' if press == 2 else 'critical'}"
    if pct is not None and not ac:
        if pct <= batt_low or (paused and pct <= batt_resume):
            return f"battery {pct}% on battery power"
    return None


class Awake:
    """Hold off idle sleep only while training (`caffeinate -i -w <pid>`), never while paused, so a paused run on
    battery lets the machine sleep."""
    def __init__(self, enabled: bool):
        self.enabled, self.proc = enabled and Path("/usr/bin/caffeinate").exists(), None

    def on(self):
        if self.enabled and self.proc is None:
            self.proc = subprocess.Popen(["/usr/bin/caffeinate", "-i", "-w", str(os.getpid())])

    def off(self):
        if self.proc is not None:
            self.proc.terminate()
            self.proc = None


# -- data ------------------------------------------------------------------------------------------------------------
class Split:
    def __init__(self, data: Path, name: str):
        self.feats = np.load(data / f"{name}.feats.npy", mmap_mode="r")
        self.rows = [json.loads(line) for line in open(data / f"{name}.jsonl", encoding="utf-8")]

    def frames(self) -> int:
        return sum(r["frames"] for r in self.rows)

    def batches(self, max_frames: int, max_size: int) -> list[list[int]]:
        """Clips sorted by length, cut into batches whose padded size (count x longest) fits max_frames."""
        order = sorted(range(len(self.rows)), key=lambda i: self.rows[i]["frames"])
        out, cur = [], []
        for i in order:
            longest = self.rows[i]["frames"]
            if cur and ((len(cur) + 1) * longest > max_frames or len(cur) >= max_size):
                out.append(cur)
                cur = []
            cur.append(i)
        if cur:
            out.append(cur)
        return out

    def get(self, i: int) -> np.ndarray:
        r = self.rows[i]
        return np.asarray(self.feats[r["offset"]:r["offset"] + r["frames"]], dtype=np.float32)


def spec_augment(x: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """Two frequency masks of up to 27 bins; time masks of up to 100 frames, at most 15% of the clip in all."""
    x = x.copy()
    T, Fb = x.shape
    for _ in range(2):
        w = int(rng.integers(0, 28))
        f0 = int(rng.integers(0, max(1, Fb - w)))
        x[:, f0:f0 + w] = 0.0
    budget = int(0.15 * T)
    for _ in range(10):
        w = int(rng.integers(0, min(100, budget) + 1)) if budget > 0 else 0
        if w == 0:
            break
        t0 = int(rng.integers(0, max(1, T - w)))
        x[t0:t0 + w] = 0.0
        budget -= w
    return x


def pad_batch(arrays: list[np.ndarray]) -> tuple[torch.Tensor, torch.Tensor]:
    lens = [len(a) for a in arrays]
    x = np.zeros((len(arrays), max(lens), arrays[0].shape[1]), np.float32)
    for i, a in enumerate(arrays):
        x[i, :len(a)] = a
    return torch.from_numpy(x), torch.tensor(lens, dtype=torch.int64)


def contexts(tokens: list[int]) -> list[list[int]]:
    """Decoder inputs for the lattice rows u = 0..U: context (y[u-1], y[u]) over [-1, blank, y1..yU]."""
    seq = [-1, BLANK] + list(tokens)
    return [seq[u:u + 2] for u in range(len(tokens) + 1)]


# -- model -----------------------------------------------------------------------------------------------------------
class Transducer(torch.nn.Module):
    def __init__(self, model_dir: Path):
        super().__init__()
        self.encoder = OnnxModule(model_dir / "encoder.onnx")
        self.decoder = OnnxModule(model_dir / "decoder.onnx")
        self.joiner = OnnxModule(model_dir / "joiner.onnx")

    def encode(self, x, x_lens):
        o = self.encoder(x=x, x_lens=x_lens)
        return o["encoder_out"], o["encoder_out_lens"]

    def decode(self, ctx: torch.Tensor) -> torch.Tensor:
        return self.decoder(y=ctx)["decoder_out"]

    def join(self, e3: torch.Tensor, d3: torch.Tensor) -> torch.Tensor:
        """e3 (T, 1, D), d3 (1, U+1, D) -> logits (T, U+1, V)."""
        T, U1, D = e3.shape[0], d3.shape[1], e3.shape[2]
        out = self.joiner(encoder_out=e3.expand(T, U1, D).reshape(-1, D),
                          decoder_out=d3.expand(T, U1, D).reshape(-1, D))["logit"]
        return out.reshape(T, U1, -1)

    def loss(self, x, x_lens, token_lists: list[list[int]], device) -> torch.Tensor:
        enc, enc_lens = self.encode(x.to(device), x_lens)
        ctx = [c for toks in token_lists for c in contexts(toks)]
        dec_all = self.decode(torch.tensor(ctx, dtype=torch.int64, device=device))
        umax = max(len(t) for t in token_lists) + 1
        rows, k = [], 0
        for toks in token_lists:
            rows.append(dec_all[k:k + len(toks) + 1])
            k += len(toks) + 1
        dec = torch.stack([torch.nn.functional.pad(r, (0, 0, 0, umax - len(r))) for r in rows])
        labels = [torch.tensor(t, dtype=torch.int64) for t in token_lists]
        return rnnt_loss(enc, enc_lens.cpu(), dec, labels, self.join, BLANK)

    @torch.no_grad()
    def greedy(self, x, x_lens, device) -> list[list[int]]:
        """Batched greedy search, at most one token per frame (sherpa-onnx's offline greedy)."""
        enc, lens = self.encode(x.to(device), x_lens)
        lens = lens.cpu().tolist()
        B = enc.shape[0]
        ctx = torch.tensor([[-1, BLANK]] * B, dtype=torch.int64, device=device)
        dec = self.decode(ctx)
        hyps = [[] for _ in range(B)]
        for t in range(max(lens)):
            logits = self.joiner(encoder_out=enc[:, t], decoder_out=dec)["logit"]
            k = logits.argmax(-1).cpu().tolist()
            emit = [b for b in range(B) if k[b] != BLANK and t < lens[b]]
            if emit:
                for b in emit:
                    hyps[b].append(k[b])
                ctx = ctx.clone()
                for b in emit:
                    ctx[b, 0], ctx[b, 1] = ctx[b, 1].item(), k[b]
                dec = self.decode(ctx)
        return hyps

    def state(self) -> dict:
        return {f"{p}/{n}": w.detach().cpu() for p in PARTS
                for n, w in zip(getattr(self, p).names, getattr(self, p).weights)}

    def load(self, st: dict) -> None:
        with torch.no_grad():
            for p in PARTS:
                m = getattr(self, p)
                for n, w in zip(m.names, m.weights):
                    w.copy_(st[f"{p}/{n}"].to(w.device))


# -- scoring ---------------------------------------------------------------------------------------------------------
def edit_distance(a: list[str], b: list[str]) -> int:
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i] + [0] * len(b)
        for j, y in enumerate(b, 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x != y))
        prev = cur
    return prev[-1]


def dev_wer(model: Transducer, dev: Split, table: dict, device, limit: int | None = None,
            max_frames: int = 12000) -> dict:
    from edacc_eval.normalize import normalize
    from zipformer_coreml.decode import to_text
    model.eval()
    errs = words = clips = 0
    for batch in dev.batches(max_frames, 32):
        if limit is not None and clips >= limit:
            break
        x, x_lens = pad_batch([dev.get(i) for i in batch])
        for i, toks in zip(batch, model.greedy(x, x_lens, device)):
            ref = normalize(dev.rows[i]["text"], "vi").split()
            hyp = normalize(to_text(toks, table), "vi").split()
            errs += edit_distance(ref, hyp)
            words += len(ref)
            clips += 1
    model.train()
    return {"clips": clips, "wer": errs / max(1, words)}


# -- run -------------------------------------------------------------------------------------------------------------
def rss_gb() -> float:
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 2 ** 30  # bytes on macOS


def gpu_gb() -> float:
    try:
        return torch.mps.driver_allocated_memory() / 2 ** 30
    except Exception:
        return 0.0


class Log:
    def __init__(self, path: Path):
        self.path = path

    def __call__(self, event: str, **kw) -> None:
        row = {"time": time.strftime("%Y-%m-%d %H:%M:%S"), "event": event, **kw}
        with open(self.path, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(row) + "\n")
        print(json.dumps(row), flush=True)


def save_state(work: Path, model, opt, pos: dict) -> None:
    tmp = work / "state.pt.part"
    torch.save({"weights": model.state(), "opt": opt.state_dict(), **pos}, tmp)
    os.replace(tmp, work / "state.pt")


def lr_at(step: int, total: int, peak: float, warmup: int) -> float:
    if step < warmup:
        return peak * (step + 1) / warmup
    return peak * max(0.1, 1 - (step - warmup) / max(1, total - warmup))


def train(a) -> dict:
    work = a.work
    work.mkdir(parents=True, exist_ok=True)
    log = Log(work / "log.jsonl")
    device = torch.device("mps" if torch.backends.mps.is_available() else "cpu")
    if device.type == "mps":
        torch.mps.set_per_process_memory_fraction(a.mps_fraction)  # a hard cap: the laptop is someone's machine
    torch.manual_seed(a.seed)
    train_set, dev = Split(a.data, "train"), Split(a.data, "dev")
    from zipformer_coreml.decode import read_tokens
    table = read_tokens(a.model / "tokens.txt")
    model = Transducer(a.model).to(device)
    model.train()
    params = [p for p in model.parameters()]
    opt = torch.optim.AdamW(params, lr=a.lr, betas=(0.9, 0.98), weight_decay=0.0)
    batches = train_set.batches(a.max_frames, a.max_batch)
    total = a.epochs * len(batches)
    pos = {"epoch": 0, "batch": 0, "step": 0, "best_wer": None, "history": []}
    if (work / "state.pt").exists():
        st = torch.load(work / "state.pt", map_location="cpu")
        model.load(st["weights"])
        opt.load_state_dict(st["opt"])
        pos = {k: st[k] for k in pos}
        log("resumed", **{k: pos[k] for k in ("epoch", "batch", "step")})
    else:
        log("start", device=str(device), clips=len(train_set.rows), hours=round(train_set.frames() / 360000, 3),
            batches_per_epoch=len(batches), epochs=a.epochs, lr=a.lr, max_frames=a.max_frames)
    if pos["best_wer"] is None and not a.minutes and a.baseline:
        t0 = time.time()
        base = dev_wer(model, dev, table, device)
        pos["best_wer"] = base["wer"]
        pos["history"].append({"epoch": 0, **base})
        torch.save(model.state(), work / "best.pt")
        log("dev", epoch=0, seconds=round(time.time() - t0), **base)

    t_start = time.time()
    last_ckpt = time.time()
    last_check = 0.0
    paused_at = None
    timed = {"steps": 0, "frames": 0, "seconds": 0.0, "batt_start": battery()[0], "t0": time.time()}
    batt_start_ac = battery()[1]
    awake = Awake(not a.no_guard)
    awake.on()
    while pos["epoch"] < a.epochs:
        rng = np.random.default_rng(a.seed + pos["epoch"])
        order = rng.permutation(len(batches))
        aug_rng = np.random.default_rng(a.seed * 1000 + pos["epoch"] * 100003 + pos["batch"])
        while pos["batch"] < len(batches):
            # conditions, at most every 30 s
            if time.time() - last_check > 30:
                last_check = time.time()
                reason = pause_reason(a.idle_min, a.batt_low, a.batt_resume, False) if not a.no_guard else None
                if reason:
                    save_state(work, model, opt, pos)
                    last_ckpt = time.time()
                    log("pause", reason=reason, step=pos["step"])
                    if device.type == "mps":
                        torch.mps.empty_cache()
                    paused_at = time.time()
                    awake.off()
                    while True:
                        time.sleep(60)
                        reason = pause_reason(a.idle_min, a.batt_low, a.batt_resume, True)
                        if not reason:
                            break
                    awake.on()
                    log("resume", paused_min=round((time.time() - paused_at) / 60, 1))
                    timed["t0"] += time.time() - paused_at  # pauses don't count toward a timed run
            batch = batches[order[pos["batch"]]]
            feats = [spec_augment(train_set.get(i), aug_rng) for i in batch]
            x, x_lens = pad_batch(feats)
            toks = [train_set.rows[i]["tokens"] for i in batch]
            for g in opt.param_groups:
                g["lr"] = lr_at(pos["step"], total, a.lr, a.warmup)
            t = time.time()
            try:
                loss = model.loss(x, x_lens, toks, device)
                opt.zero_grad(set_to_none=True)
                loss.backward()
                gn = torch.nn.utils.clip_grad_norm_(params, a.clip)
                if torch.isfinite(gn):
                    opt.step()
                else:
                    log("skip", step=pos["step"], reason="non-finite gradient")
                    opt.zero_grad(set_to_none=True)
            except RuntimeError as e:
                if "out of memory" not in str(e).lower():
                    raise
                log("skip", step=pos["step"], reason="out of memory", padded=int(x.shape[0] * x.shape[1]))
                loss = gn = torch.tensor(float("nan"))
                opt.zero_grad(set_to_none=True)
            if device.type == "mps":
                torch.mps.synchronize()
                torch.mps.empty_cache()
            dt = time.time() - t
            pos["batch"] += 1
            pos["step"] += 1
            timed["steps"] += 1
            timed["frames"] += int(x_lens.sum())
            timed["seconds"] += dt
            if pos["step"] % a.log_every == 0 or a.minutes:
                log("step", step=pos["step"], epoch=pos["epoch"], loss=round(float(loss.detach()), 4), grad=round(float(gn), 3),
                    clips=len(batch), frames=int(x_lens.sum()), padded=int(x.shape[0] * x.shape[1]),
                    seconds=round(dt, 2), rss_gb=round(rss_gb(), 2), gpu_gb=round(gpu_gb(), 2))
            if time.time() - last_ckpt > a.ckpt_min * 60:
                save_state(work, model, opt, pos)
                last_ckpt = time.time()
                log("checkpoint", step=pos["step"])
            if a.minutes and time.time() - timed["t0"] > a.minutes * 60:
                awake.off()
                return timed_report(a, work, log, model, dev, table, device, train_set, batches, timed,
                                    batt_start_ac, opt, pos)
        pos["epoch"] += 1
        pos["batch"] = 0
        t0 = time.time()
        res = dev_wer(model, dev, table, device)
        pos["history"].append({"epoch": pos["epoch"], **res})
        log("dev", epoch=pos["epoch"], seconds=round(time.time() - t0), **res)
        if pos["best_wer"] is None or res["wer"] < pos["best_wer"]:
            pos["best_wer"] = res["wer"]
            torch.save(model.state(), work / "best.pt.part")
            os.replace(work / "best.pt.part", work / "best.pt")
            log("best", epoch=pos["epoch"], wer=res["wer"])
        save_state(work, model, opt, pos)
        last_ckpt = time.time()
    awake.off()
    log("done", best_wer=pos["best_wer"], history=pos["history"])
    return pos


def timed_report(a, work, log, model, dev, table, device, train_set, batches, timed, batt_start_ac, opt, pos):
    wall = time.time() - timed["t0"]
    save_state(work, model, opt, pos)
    t0 = time.time()
    probe = dev_wer(model, dev, table, device, limit=a.dev_probe)
    dev_s = (time.time() - t0) / max(1, probe["clips"]) * len(dev.rows)
    pct, ac = battery()
    hours = wall / 3600
    frames_per_s = timed["frames"] / wall
    epoch_s = train_set.frames() / frames_per_s
    report = {
        "steps": timed["steps"], "wall_s": round(wall), "steps_per_s": round(timed["steps"] / wall, 4),
        "audio_s_per_s": round(frames_per_s / 100, 3), "peak_rss_gb": round(rss_gb(), 2),
        "gpu_gb": round(gpu_gb(), 2), "batches_per_epoch": len(batches),
        "epoch_hours": round(epoch_s / 3600, 2), "dev_eval_hours": round(dev_s / 3600, 2),
        "projected_hours": round(a.epochs * (epoch_s + dev_s) / 3600 + dev_s / 3600, 1), "epochs": a.epochs,
        "battery_start": timed["batt_start"], "battery_end": pct, "on_ac": ac or batt_start_ac,
        "battery_pct_per_hour": None if pct is None or timed["batt_start"] is None or ac
        else round((timed["batt_start"] - pct) / hours, 1),
        "dev_probe": probe,
    }
    log("timed", **report)
    (work / "timed.json").write_text(json.dumps(report, indent=2))
    return report


def export(a) -> None:
    """Best (or latest) weights back into the three ONNX files, plus the files the converter and scorers read."""
    out = a.export
    out.mkdir(parents=True, exist_ok=True)
    src = a.work / "best.pt" if (a.work / "best.pt").exists() else a.work / "state.pt"
    st = torch.load(src, map_location="cpu")
    st = st.get("weights", st)
    for p in PARTS:
        m = OnnxModule(a.model / f"{p}.onnx")
        with torch.no_grad():
            for n, w in zip(m.names, m.weights):
                w.copy_(st[f"{p}/{n}"])
        m.write_onnx(a.model / f"{p}.onnx", out / f"{p}.onnx")
    for f in ("tokens.txt", "bpe.model", "config.json"):
        if (a.model / f).exists():
            shutil.copy(a.model / f, out / f)
    print(json.dumps({"exported": str(out), "from": str(src)}))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--model", type=Path, required=True, help="ONNX dir: encoder/decoder/joiner.onnx, tokens.txt")
    ap.add_argument("--data", type=Path, help="vi_finetune.data output")
    ap.add_argument("--work", type=Path, required=True)
    ap.add_argument("--export", type=Path)
    ap.add_argument("--epochs", type=int, default=6)
    ap.add_argument("--lr", type=float, default=3e-5)
    ap.add_argument("--warmup", type=int, default=200)
    ap.add_argument("--clip", type=float, default=5.0)
    ap.add_argument("--max-frames", type=int, default=4000, help="padded fbank frames per batch (100 per second)")
    ap.add_argument("--max-batch", type=int, default=16)
    ap.add_argument("--mps-fraction", type=float, default=0.5, help="cap on Apple GPU memory (of the recommended max)")
    ap.add_argument("--seed", type=int, default=319)
    ap.add_argument("--minutes", type=float, default=0, help="timed run: stop after this many minutes")
    ap.add_argument("--dev-probe", type=int, default=40, help="dev clips decoded at the end of a timed run")
    ap.add_argument("--baseline", action=argparse.BooleanOptionalAction, default=True)
    ap.add_argument("--ckpt-min", type=float, default=20)
    ap.add_argument("--idle-min", type=float, default=5)
    ap.add_argument("--batt-low", type=int, default=25)
    ap.add_argument("--batt-resume", type=int, default=40)
    ap.add_argument("--no-guard", action="store_true", help="skip the pause rules (tests only)")
    ap.add_argument("--log-every", type=int, default=10)
    a = ap.parse_args(argv)
    if a.export:
        export(a)
    else:
        train(a)


if __name__ == "__main__":
    main()
