# Malay fine-tune of Scicom's Tiny-Malaysian-STT-CTC on Kaggle's GPU (#453, for #427). Scicom v6 ties Apple's ms-MY
# dictation on FLEURS (docs/perf/malay-tagalog-screen.md); ADR 0032 asks our own engine to beat it. Base: Scicom
# Tiny-Malaysian-STT-CTC v6 (Apache-2.0), published only as dynamic int8: it is turned back into fp32 here
# (vi_finetune.dequant) and trained whole with CTC (vi_finetune.ctc) through our ONNX-as-PyTorch interpreter.
#
# Data: FLEURS ms_my train (CC BY 4.0), never test. FLEURS dev chooses the epoch. Any clip whose sentence matches a
# FLEURS ms test sentence (vi_finetune/heldout-ms.json, hashes only) is dropped. Everything is pinned and checked by
# SHA-256. Output: ckpt/ (state.pt, best.pt), log.jsonl, export/ (model.fp32.onnx with the best epoch's weights, the
# tokens; the int8 Android build is made on the Mini with vi_finetune.dequant --requantize).
#
# Settings from job.json `env`: MS_FT_SMOKE=1 runs a short end-to-end check; MS_FT_EPOCHS, MS_FT_LR.
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

SMOKE = os.environ.get("MS_FT_SMOKE") == "1"
WORK = Path(SEAL_WORK)  # noqa: F821  (from the inlined checkpoint helper)
SCRATCH = Path(os.environ.get("MS_FT_SCRATCH", "/tmp/ms-ft"))
EPOCHS = int(os.environ.get("MS_FT_EPOCHS", "8"))
LR = float(os.environ.get("MS_FT_LR", "3e-5"))
MAX_FRAMES = int(os.environ.get("MS_FT_MAX_FRAMES", "16000"))
MAX_BATCH = int(os.environ.get("MS_FT_MAX_BATCH", "32"))
CKPT_MIN = float(os.environ.get("MS_FT_CKPT_MIN", "20"))
SEED = 453

HF = "https://huggingface.co"
MODEL_REV = "c190b4a61a36d93a25344eae25da518a419178cd"
MODEL = {
    "model.int8.onnx": (f"Scicom-intl/Tiny-Malaysian-STT-CTC/resolve/{MODEL_REV}/model.int8.onnx",
                        "1984167553972fb06c3f1685fe8dd9d80c653422bc8c581a2804f9723509e9b3"),
    "tokens.txt": (f"Scicom-intl/Tiny-Malaysian-STT-CTC/resolve/{MODEL_REV}/tokens.txt",
                   "5e45859f93c2ee11bbc52cd8394a1c845814f7110fb25b25b68441187d585604"),
}
FLEURS = {
    "train.tsv": ("datasets/google/fleurs/resolve/70bb2e8/data/ms_my/train.tsv",
                  "ed5c7287753b5b9bb98aa8980ef78c7dddaf83be5d8e3807d7eca3a10f9e28c1"),
    "dev.tsv": ("datasets/google/fleurs/resolve/70bb2e8/data/ms_my/dev.tsv",
                "1cfc21ad1cf78c56a5c331c7b3337b9b26febb73df0be09d115d6db930eabbc7"),
    "audio/train.tar.gz": ("datasets/google/fleurs/resolve/70bb2e8/data/ms_my/audio/train.tar.gz",
                           "e489d03ad39c6e55c184eb1e8454134c91eeb48e4cecc41249f2dd9c2237dba9"),
    "audio/dev.tar.gz": ("datasets/google/fleurs/resolve/70bb2e8/data/ms_my/audio/dev.tar.gz",
                         "609ff21def5760f5a96af59ae652db31b10a53d6120432b7d8996783ef29c474"),
}
SOURCE = "google/fleurs@70bb2e8 data/ms_my train + dev (CC BY 4.0); FLEURS ms_my test held out by sentence hash"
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
    if os.environ.get("MS_FT_NO_PIP") == "1":  # a local dry run in a venv that already has them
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
    from vi_finetune import ctc, dequant
    model = fetch(MODEL, SCRATCH / "model")
    fp32 = model / "model.fp32.onnx"
    if not fp32.exists():
        log("dequantized", **dequant.dequantize(model / "model.int8.onnx", fp32))
    fl = fetch(FLEURS, SCRATCH / "fleurs")
    data = SCRATCH / "data"
    if not (data / "SOURCES").exists():
        t0 = time.time()
        vocab = ctc.Vocab(model / "tokens.txt")
        s = ctc.prepare_fleurs(fl, vocab, data, source=SOURCE, limit=120 if SMOKE else None)
        log("data", seconds=round(time.time() - t0), **s)
    return model, fp32, data


def main():
    setup()
    model_dir, fp32, data_dir = prepare()
    import numpy as np
    import torch

    from vi_finetune import ctc
    from vi_finetune.train import Split, edit_distance, lr_at, pad_batch, spec_augment

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    torch.manual_seed(SEED)
    train_set, dev = Split(data_dir, "train"), Split(data_dir, "dev")
    vocab = ctc.Vocab(model_dir / "tokens.txt")
    model = ctc.CtcModel(fp32).to(device)
    model.train()
    params = list(model.parameters())
    opt = torch.optim.AdamW(params, lr=LR, betas=(0.9, 0.98), weight_decay=0.0)
    batches = train_set.batches(MAX_FRAMES, MAX_BATCH)
    if SMOKE:
        batches = batches[:12]
    epochs = 1 if SMOKE else EPOCHS
    total = epochs * len(batches)
    warmup = min(300, max(10, total // 20))
    log("start", clips=len(train_set.rows), hours=round(train_set.frames() / 360000, 2), dev_clips=len(dev.rows),
        batches_per_epoch=len(batches), epochs=epochs, lr=LR, warmup=warmup, max_frames=MAX_FRAMES,
        params=sum(p.numel() for p in params))

    def dev_eval():
        model.eval()
        e = w = 0
        for batch in dev.batches(MAX_FRAMES, MAX_BATCH):
            x, x_lens = pad_batch([dev.get(i) for i in batch])
            for i, h in zip(batch, model.greedy(x, x_lens, device)):
                ref = ctc.plain(dev.rows[i]["text"]).split()
                e += edit_distance(ref, ctc.plain(vocab.decode(h)).split())
                w += len(ref)
        model.train()
        return {"clips": len(dev.rows), "wer": e / max(1, w)}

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
        pos["best"] = base["wer"]
        pos["history"].append({"epoch": 0, **base})
        torch.save(model.state(), ck / "best.pt")
        log("dev", epoch=0, seconds=round(time.time() - t0), **base)
        save_all()

    last = time.time()
    while pos["epoch"] < epochs:
        rng = np.random.default_rng(SEED + pos["epoch"])
        order = rng.permutation(len(batches))
        aug = np.random.default_rng(SEED * 1000 + pos["epoch"] * 100003 + pos["batch"])
        while pos["batch"] < len(batches):
            if out_of_time(20 * 60):  # noqa: F821
                save_all()
                log("paused", reason="session deadline", step=pos["step"])
                return
            batch = batches[order[pos["batch"]]]
            x, x_lens = pad_batch([spec_augment(train_set.get(i), aug) for i in batch])
            toks = [train_set.rows[i]["tokens"] for i in batch]
            for g in opt.param_groups:
                g["lr"] = lr_at(pos["step"], total, LR, warmup)
            t = time.time()
            try:
                loss = model.loss(x, x_lens, toks, device)
                opt.zero_grad(set_to_none=True)
                loss.backward()
                gn = torch.nn.utils.clip_grad_norm_(params, 5.0)
                if torch.isfinite(gn):
                    opt.step()
                else:
                    log("skip", step=pos["step"], reason="non-finite gradient")
            except torch.cuda.OutOfMemoryError:
                log("skip", step=pos["step"], reason="out of memory", padded=int(x.shape[0] * x.shape[1]))
                loss = gn = torch.tensor(float("nan"))
                opt.zero_grad(set_to_none=True)
                torch.cuda.empty_cache()
            pos["batch"] += 1
            pos["step"] += 1
            if pos["step"] % (1 if SMOKE else 25) == 0:
                log("step", step=pos["step"], epoch=pos["epoch"], loss=round(float(loss.detach()), 4),
                    grad=round(float(gn), 3), clips=len(batch), frames=int(x_lens.sum()),
                    padded=int(x.shape[0] * x.shape[1]), seconds=round(time.time() - t, 2),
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
        if res["wer"] < pos["best"]:
            pos["best"] = res["wer"]
            torch.save(model.state(), ck / "best.pt.part")
            os.replace(ck / "best.pt.part", ck / "best.pt")
            log("best", epoch=pos["epoch"], wer=res["wer"])
        save_all()
        last = time.time()

    # the best epoch's weights back into the fp32 graph; the scorers take it as they take the base
    out = WORK / "export"
    out.mkdir(exist_ok=True)
    model.load(torch.load(ck / "best.pt", map_location="cpu"))
    model.module.write_onnx(fp32, out / "model.fp32.onnx")
    (out / "tokens.txt").write_bytes((model_dir / "tokens.txt").read_bytes())
    (out / "SOURCES").write_text((data_dir / "SOURCES").read_text(encoding="utf-8") + json.dumps(
        {"base": f"Scicom-intl/Tiny-Malaysian-STT-CTC@{MODEL_REV} model.int8.onnx, dequantized (Apache-2.0)",
         "history": pos["history"]}) + "\n", encoding="utf-8")
    log("done", best=pos["best"], history=pos["history"])
    save_all(done=True)


main()
