# Luganda fine-tune of Omnilingual ASR CTC 300M v2 on Kaggle's GPU (#453, for #421). Omnilingual v2 writes
# Luganda with 48.8% word errors and 9.8% character errors on WAXAL's everyday speech (docs/perf/africa421-screen.md);
# "readable" for Luganda, which joins words, is CER <= 6%. Base: the sherpa-onnx fp32 export of Meta's
# omniASR-CTC-300M-v2 (Apache-2.0), trained whole with CTC through our ONNX-as-PyTorch interpreter (vi_finetune.ctc
# WaveCtcModel: the waveform in, each clip alone because the export has no padding mask).
#
# Data: FLEURS lg_ug train only (CC BY 4.0). FLEURS dev chooses the epoch. Never test: any clip whose sentence matches
# a FLEURS lg test or WAXAL lg test sentence is dropped (vi_finetune/heldout-lg.json, hashes only). WAXAL is CC BY-SA
# and only scored, on the Mini; nothing CC BY-SA is trained on (that waits on the owner's answer). Pinned, SHA-256
# checked. Output: ckpt/, log.jsonl, export/ (model.fp32.onnx with the best epoch, tokens.txt). The int8 Android
# build is made on the Mini (vi_finetune.dequant --requantize --uint8, as sherpa-onnx quantized it).
#
# Settings from job.json `env`: LG_FT_SMOKE=1 runs a short end-to-end check; LG_FT_EPOCHS, LG_FT_LR.
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

SMOKE = os.environ.get("LG_FT_SMOKE") == "1"
WORK = Path(SEAL_WORK)  # noqa: F821  (from the inlined checkpoint helper)
SCRATCH = Path(os.environ.get("LG_FT_SCRATCH", "/tmp/lg-ft"))
EPOCHS = int(os.environ.get("LG_FT_EPOCHS", "4"))
LR = float(os.environ.get("LG_FT_LR", "1e-5"))
MAX_SAMPLES = int(os.environ.get("LG_FT_MAX_SAMPLES", str(16000 * 120)))  # audio per step
MAX_CLIP_S = float(os.environ.get("LG_FT_MAX_CLIP_S", "25"))
MAX_BATCH = int(os.environ.get("LG_FT_MAX_BATCH", "8"))
CKPT_MIN = float(os.environ.get("LG_FT_CKPT_MIN", "20"))
SEED = 4531

HF = "https://huggingface.co"
MODEL_REPO = "csukuangfj2/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-2026-02-05"
MODEL_REV = "18ae67358a39b25a7305322332750650b6407d3f"
MODEL = {
    "model.onnx": (f"{MODEL_REPO}/resolve/{MODEL_REV}/model.onnx",
                   "32432a0afa53180d08553de33baec1a36a43141bded193a26bcf2bed0bcd9c13"),
    "tokens.txt": (f"{MODEL_REPO}/resolve/{MODEL_REV}/tokens.txt",
                   "7d99997ef207ff14c2cfe825f2aa037528ea250113cc3c6392bfe49326884ba6"),
}
FLEURS = {
    "train.tsv": ("datasets/google/fleurs/resolve/70bb2e8/data/lg_ug/train.tsv",
                  "4c9d82cef870eb0b550e28269ba03146a6a8ca2d782061aae94b98ecc1b0f1d0"),
    "dev.tsv": ("datasets/google/fleurs/resolve/70bb2e8/data/lg_ug/dev.tsv",
                "7913b1d526c4f46a794c480efb92ada0ebb8417a739ef51c50e19ef842ed0b72"),
    "audio/train.tar.gz": ("datasets/google/fleurs/resolve/70bb2e8/data/lg_ug/audio/train.tar.gz",
                           "268defc637423abe3d6917fb36309a96bc9f07fc07d2af2a500512cf68c8197d"),
    "audio/dev.tar.gz": ("datasets/google/fleurs/resolve/70bb2e8/data/lg_ug/audio/dev.tar.gz",
                         "6ec9f623baa4732e0895d5d34edf3c5b1cdb769fef5506a18aef29b93d532b0b"),
}
SOURCE = ("google/fleurs@70bb2e8 data/lg_ug train + dev (CC BY 4.0); FLEURS lg test and WAXAL lg test held out by "
          "sentence hash")
PIP = ["onnx==1.24.0"]


def log(event, **kw):
    row = {"time": time.strftime("%Y-%m-%d %H:%M:%S"), "event": event, **kw}
    with open(WORK / "log.jsonl", "a", encoding="utf-8") as fh:
        fh.write(json.dumps(row) + "\n")
    print(json.dumps(row), flush=True)


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def fetch(files, dest):
    """Download each file once, check its SHA-256, retry a broken transfer; a wrong hash stops the run."""
    dest.mkdir(parents=True, exist_ok=True)
    for name, (path, want) in files.items():
        out = dest / name
        out.parent.mkdir(parents=True, exist_ok=True)
        if out.exists() and sha256(out) == want:
            continue
        part = out.with_name(out.name + ".part")
        for attempt in range(5):
            try:
                urllib.request.urlretrieve(f"{HF}/{path}", part)
                break
            except OSError as e:
                log("retry", file=name, error=str(e)[:200])
                time.sleep(10 * (attempt + 1))
        got = sha256(part)
        os.replace(part, out)  # replaces a link, never writes through it
        if got != want:
            raise SystemExit(f"{name}: sha256 {got} is not the pinned {want}")
    return dest


def setup():
    if os.environ.get("LG_FT_NO_PIP") == "1":  # a local dry run in a venv that already has them
        p = subprocess.CompletedProcess([], 0)
    else:
        p = subprocess.run([sys.executable, "-m", "pip", "install", "-q", *PIP], capture_output=True, text=True)
    if p.returncode != 0:
        log("pip-unpinned", error=p.stderr[-300:])
        subprocess.run([sys.executable, "-m", "pip", "install", "-q", *[x.split("==")[0] for x in PIP]], check=True)
    import numpy, torch, torchaudio  # noqa: E401
    log("env", python=sys.version.split()[0], torch=torch.__version__, torchaudio=torchaudio.__version__,
        numpy=numpy.__version__, cuda=torch.cuda.is_available(),
        gpu=torch.cuda.get_device_name(0) if torch.cuda.is_available() else None, smoke=SMOKE)


def prepare():
    from vi_finetune import ctc
    model = fetch(MODEL, SCRATCH / "model")
    fl = fetch(FLEURS, SCRATCH / "fleurs")
    data = SCRATCH / "data"
    if not (data / "SOURCES").exists():
        t0 = time.time()
        vocab = ctc.Vocab(model / "tokens.txt")
        held = ctc.load_heldout(Path(ctc.__file__).with_name("heldout-lg.json"))
        s = ctc.prepare_fleurs(fl, vocab, data, heldout=held, source=SOURCE, limit=60 if SMOKE else None, wave=True)
        log("data", seconds=round(time.time() - t0), **s)
    return model, model / "model.onnx", data


def main():
    setup()
    model_dir, fp32, data_dir = prepare()
    import numpy as np
    import torch

    from vi_finetune import ctc
    from vi_finetune.train import Split, edit_distance, lr_at, pad_batch

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    torch.manual_seed(SEED)
    train_set, dev = Split(data_dir, "train"), Split(data_dir, "dev")
    vocab = ctc.Vocab(model_dir / "tokens.txt")
    model = ctc.WaveCtcModel(fp32).to(device)
    model.train()
    params = list(model.parameters())
    opt = torch.optim.AdamW(params, lr=LR, betas=(0.9, 0.98), weight_decay=0.0)
    keep = {i for i, r in enumerate(train_set.rows) if r["frames"] <= MAX_CLIP_S * 16000}  # memory: long clips out
    batches = [[i for i in b if i in keep] for b in train_set.batches(MAX_SAMPLES, MAX_BATCH)]
    batches = [b for b in batches if b]
    if SMOKE:
        batches = batches[:12]
    epochs = 1 if SMOKE else EPOCHS
    total = epochs * len(batches)
    warmup = min(300, max(10, total // 20))
    log("start", clips=len(train_set.rows), hours=round(train_set.frames() / 16000 / 3600, 2), dev_clips=len(dev.rows),
        batches_per_epoch=len(batches), epochs=epochs, lr=LR, warmup=warmup, max_samples=MAX_SAMPLES,
        max_clip_s=MAX_CLIP_S, kept=len(keep),
        params=sum(p.numel() for p in params))

    def dev_eval():
        model.eval()
        e = w = ce = cn = 0
        for batch in dev.batches(MAX_SAMPLES, MAX_BATCH):
            x, x_lens = pad_batch([dev.get(i) for i in batch])
            for i, h in zip(batch, model.greedy(x, x_lens, device)):
                ref, hyp = ctc.plain(dev.rows[i]["text"]), ctc.plain(vocab.decode(h))
                e += edit_distance(ref.split(), hyp.split())
                w += len(ref.split())
                ce += edit_distance(list(ref.replace(" ", "")), list(hyp.replace(" ", "")))
                cn += len(ref.replace(" ", ""))
        model.train()
        # Luganda joins words, so its bar is the character error rate: the epoch is chosen on it
        return {"clips": len(dev.rows), "wer": e / max(1, w), "cer": ce / max(1, cn)}

    ck = Path(ckpt_dir())  # noqa: F821
    pos = {"epoch": 0, "batch": 0, "step": 0, "best": None, "history": []}
    r = resume_dir()  # noqa: F821
    if r and (Path(r) / "state.pt").exists():
        st = torch.load(Path(r) / "state.pt", map_location="cpu")
        model.load(st["weights"])
        opt.load_state_dict(st["opt"])
        pos = {k: st[k] for k in pos}
        if (Path(r) / "best.pt").exists() and not (ck / "best.pt").exists():
            (ck / "best.pt").write_bytes((Path(r) / "best.pt").read_bytes())
        log("resumed", **{k: pos[k] for k in ("epoch", "batch", "step")})

    def save_all(done=False):
        tmp = ck / "state.pt.part"
        torch.save({"weights": model.state(), "opt": opt.state_dict(), **pos}, tmp)
        os.replace(tmp, ck / "state.pt")
        save(pos["step"], done=done, epoch=pos["epoch"], batch=pos["batch"], best=pos["best"])  # noqa: F821

    if pos["best"] is None:
        t0 = time.time()
        base = dev_eval()
        pos["best"] = base["cer"]
        pos["history"].append({"epoch": 0, **base})
        torch.save(model.state(), ck / "best.pt")
        log("dev", epoch=0, seconds=round(time.time() - t0), **base)
        save_all()

    last = time.time()
    while pos["epoch"] < epochs:
        rng = np.random.default_rng(SEED + pos["epoch"])
        order = rng.permutation(len(batches))
        while pos["batch"] < len(batches):
            if out_of_time(20 * 60):  # noqa: F821
                save_all()
                log("paused", reason="session deadline", step=pos["step"])
                return
            batch = batches[order[pos["batch"]]]
            t = time.time()
            frames = 0
            try:
                opt.zero_grad(set_to_none=True)
                total_loss = 0.0
                for i in batch:  # one clip at a time (no padding mask): gradients add up, one step per batch
                    w = torch.from_numpy(train_set.get(i))[None, :, :]
                    frames += w.shape[1]
                    l = model.loss(w, torch.tensor([w.shape[1]]), [train_set.rows[i]["tokens"]], device) / len(batch)
                    l.backward()
                    total_loss += float(l.detach())
                loss = torch.tensor(total_loss)
                for g in opt.param_groups:
                    g["lr"] = lr_at(pos["step"], total, LR, warmup)
                gn = torch.nn.utils.clip_grad_norm_(params, 5.0)
                if torch.isfinite(gn):
                    opt.step()
                else:
                    log("skip", step=pos["step"], reason="non-finite gradient")
            except torch.cuda.OutOfMemoryError:
                log("skip", step=pos["step"], reason="out of memory", samples=frames)
                loss = gn = torch.tensor(float("nan"))
                opt.zero_grad(set_to_none=True)
                torch.cuda.empty_cache()
            pos["batch"] += 1
            pos["step"] += 1
            if pos["step"] % (1 if SMOKE else 25) == 0:
                log("step", step=pos["step"], epoch=pos["epoch"], loss=round(float(loss.detach()), 4),
                    grad=round(float(gn), 3), clips=len(batch), seconds_audio=round(frames / 16000, 1),
                    seconds=round(time.time() - t, 2),
                    gpu_gb=round(torch.cuda.max_memory_allocated() / 2 ** 30, 2) if device.type == "cuda" else 0)
            if time.time() - last > CKPT_MIN * 60:
                save_all()
                last = time.time()
        if out_of_time(30 * 60):  # noqa: F821
            save_all()
            log("paused", reason="session deadline before dev", step=pos["step"])
            return
        t0 = time.time()
        res = dev_eval()
        pos["epoch"] += 1
        pos["batch"] = 0
        pos["history"].append({"epoch": pos["epoch"], **res})
        log("dev", epoch=pos["epoch"], seconds=round(time.time() - t0), **res)
        if res["cer"] < pos["best"]:
            pos["best"] = res["cer"]
            torch.save(model.state(), ck / "best.pt.part")
            os.replace(ck / "best.pt.part", ck / "best.pt")
            log("best", epoch=pos["epoch"], cer=res["cer"])
        save_all()
        last = time.time()

    # the best epoch's weights back into the fp32 graph; the scorers take it as they take the base
    out = WORK / "export"
    out.mkdir(exist_ok=True)
    model.load(torch.load(ck / "best.pt", map_location="cpu"))
    model.module.write_onnx(fp32, out / "model.fp32.onnx")
    (out / "tokens.txt").write_bytes((model_dir / "tokens.txt").read_bytes())
    (out / "SOURCES").write_text((data_dir / "SOURCES").read_text(encoding="utf-8") + json.dumps(
        {"base": f"{MODEL_REPO}@{MODEL_REV} model.onnx (Meta omniASR-CTC-300M-v2, Apache-2.0)",
         "history": pos["history"]}) + "\n", encoding="utf-8")
    log("done", best=pos["best"], history=pos["history"])
    save_all(done=True)
    # a finished run is never resumed, and the export holds the best weights: drop the 300M-parameter checkpoint
    # (weights + optimizer, ~4.8 GB) so the Mini's pull is the export alone
    for f in ("state.pt", "best.pt"):
        (ck / f).unlink(missing_ok=True)


main()
