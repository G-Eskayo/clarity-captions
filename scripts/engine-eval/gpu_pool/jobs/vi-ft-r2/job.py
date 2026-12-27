# VietASR fine-tune, round 2, on Kaggle's GPU (#319). Round 1 (docs/perf/vietnamese-finetune.md) trained on FLEURS
# vi train alone on the owner's laptop and gained far less on VIVOS than on FLEURS. Round 2 starts again from stock
# VietASR (zzasdf, Apache-2.0) and adds FOSD, read Vietnamese that isn't FLEURS and may be used commercially
# (vi_finetune/corpora.py has the licence). Same model code as round 1 (vi_finetune: our ONNX-as-PyTorch interpreter),
# same targets and features; the loss is torchaudio's RNN-T on CUDA (ours is the fallback; the two are checked equal
# in tests/test_vi_finetune.py).
#
# Everything comes from pinned public sources, checked by SHA-256: the model from Hugging Face, FLEURS vi_vn
# train + dev (never test), FOSD. Nothing private goes in; the test sets stay on the Mini (only hashes of their
# sentences travel, to drop matching training clips). Output: ckpt/ (state.pt, best.pt), log.jsonl, and at the end
# export/ (the best epoch's weights written back into the three ONNX files). gpu_pool resumes cut runs from ckpt/.
#
# Settings come from job.json `env`: VI_FT_SMOKE=1 runs a short end-to-end check (a few hundred clips, a few steps).
import hashlib
import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

SMOKE = os.environ.get("VI_FT_SMOKE") == "1"
WORK = Path(SEAL_WORK)  # noqa: F821  (from the inlined checkpoint helper)
SCRATCH = Path(os.environ.get("VI_FT_SCRATCH", "/tmp/vi-ft"))
EPOCHS = int(os.environ.get("VI_FT_EPOCHS", "4"))
LR = float(os.environ.get("VI_FT_LR", "3e-5"))
MAX_FRAMES = int(os.environ.get("VI_FT_MAX_FRAMES", "12000"))
MAX_BATCH = int(os.environ.get("VI_FT_MAX_BATCH", "24"))
CKPT_MIN = float(os.environ.get("VI_FT_CKPT_MIN", "20"))
SEED = 319

HF = "https://huggingface.co"
MODEL_REV = "e827965a37aab92a4455566fac49c0e80a23afef"
MODEL = {  # name in the run -> (url path, sha256)
    "encoder.onnx": (f"zzasdf/viet_iter3_pseudo_label/resolve/{MODEL_REV}/exp/encoder-epoch-12-avg-8.onnx",
                     "d56645616305ceee63a1fa63a4da32e688130e937e67b11f69adf79712377717"),
    "decoder.onnx": (f"zzasdf/viet_iter3_pseudo_label/resolve/{MODEL_REV}/exp/decoder-epoch-12-avg-8.onnx",
                     "d1d27cca84c824a8acf5ce6edf0f2c0880cfe295d2e69b95134de1707e1d9998"),
    "joiner.onnx": (f"zzasdf/viet_iter3_pseudo_label/resolve/{MODEL_REV}/exp/joiner-epoch-12-avg-8.onnx",
                    "a186d4ddf04cac3ddfb095dc6e7f705dcd08bd79d4c67334f43c3a7337bf8d9a"),
    "tokens.txt": (f"zzasdf/viet_iter3_pseudo_label/resolve/{MODEL_REV}/data/Vietnam_bpe_2000_new/tokens.txt",
                   "f536d03c2e95ebd2930cf0abec88e823bd17d3c1933da7ae6a82db3b80605e15"),
    "bpe.model": (f"zzasdf/viet_iter3_pseudo_label/resolve/{MODEL_REV}/data/Vietnam_bpe_2000_new/bpe.model",
                  "289dbb44527c13c419ae3a4d8ce6a349f01a97f8777e69934a77e3692d2f10db"),
}
FLEURS = {
    "train.tsv": ("datasets/google/fleurs/resolve/70bb2e8/data/vi_vn/train.tsv",
                  "c714df11001942e0d1b3a00c0928828b30beb2e6331786032f7bf75d8ff88563"),
    "dev.tsv": ("datasets/google/fleurs/resolve/70bb2e8/data/vi_vn/dev.tsv",
                "c9bc17cede9765b1c75cb7a608f7066cb6bb6f8245cc75d721a5217a5dffb414"),
    "audio/train.tar.gz": ("datasets/google/fleurs/resolve/70bb2e8/data/vi_vn/audio/train.tar.gz",
                           "016a568afc1909cfaf9efb1a2fc2f1d3311e646d9b52d05dc2e84ac0c17c34ce"),
    "audio/dev.tar.gz": ("datasets/google/fleurs/resolve/70bb2e8/data/vi_vn/audio/dev.tar.gz",
                         "8821a394c99069409b3ce7bb5cd14b10b709f2ee2fea16f42b4701e1cc9ef673"),
}
FOSD_REV = "e6ff950456eeaef7a257e79bf7f4597bb39c264c"
FOSD = {
    "train-00000-of-00002.parquet": (f"datasets/doof-ferb/fpt_fosd/resolve/{FOSD_REV}/data/train-00000-of-00002.parquet",
                                     "9f59b39da7980878e07e02887f207556e59f411512bcaca31d3c3b9bed32fa9f"),
    "train-00001-of-00002.parquet": (f"datasets/doof-ferb/fpt_fosd/resolve/{FOSD_REV}/data/train-00001-of-00002.parquet",
                                     "6291cfc09f54efe20439dedc3a4eff38c0f9991a345078ac0ea42000dbe4c1d9"),
}
PIP = ["onnx==1.24.0", "sentencepiece==0.2.3", "num2words==0.5.14"]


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
    if os.environ.get("VI_FT_NO_PIP") == "1":  # a local dry run in a venv that already has them
        p = subprocess.CompletedProcess([], 0)
    else:
        p = subprocess.run([sys.executable, "-m", "pip", "install", "-q", *PIP], capture_output=True, text=True)
    if p.returncode != 0:  # a pin this image's Python can't take: fall back to the latest, and say so
        log("pip-unpinned", error=p.stderr[-300:])
        subprocess.run([sys.executable, "-m", "pip", "install", "-q", *[x.split("==")[0] for x in PIP]], check=True)
    import numpy, torch, torchaudio  # noqa: E401
    log("env", python=sys.version.split()[0], torch=torch.__version__, torchaudio=torchaudio.__version__,
        numpy=numpy.__version__, cuda=torch.cuda.is_available(),
        gpu=torch.cuda.get_device_name(0) if torch.cuda.is_available() else None, smoke=SMOKE)


def prepare_data():
    from vi_finetune import corpora, data
    model = fetch(MODEL, SCRATCH / "model")
    fl = fetch(FLEURS, SCRATCH / "fleurs")
    fo = fetch(FOSD, SCRATCH / "fosd")
    t0 = time.time()
    if SMOKE:  # a small FLEURS: the first 150 train and 60 dev rows, in a copy (the downloads stay as pinned)
        small = SCRATCH / "fleurs-smoke"
        (small / "audio").mkdir(parents=True, exist_ok=True)
        for split, n in (("train", 150), ("dev", 60)):
            lines = (fl / f"{split}.tsv").read_text(encoding="utf-8").splitlines()[:n]
            (small / f"{split}.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
            link = small / "audio" / f"{split}.tar.gz"
            if not link.exists():
                link.symlink_to(fl / "audio" / f"{split}.tar.gz")
        fl = small
    s_fl = data.prepare(fl, model / "bpe.model", SCRATCH / "prep-fleurs")
    rows = corpora.iter_parquet(sorted(fo.glob("*.parquet")))
    s_fo = corpora.prepare_fosd(rows, model / "bpe.model", SCRATCH / "prep-fosd", limit=600 if SMOKE else None)
    s_all = corpora.merge([SCRATCH / "prep-fleurs", SCRATCH / "prep-fosd"], SCRATCH / "data", names=["fleurs", "fosd"])
    log("data", seconds=round(time.time() - t0), fleurs=s_fl, fosd=s_fo, merged=s_all)
    return model, SCRATCH / "data"


def main():
    setup()
    model_dir, data_dir = prepare_data()
    import numpy as np
    import torch
    from torch.utils.checkpoint import checkpoint as ckpt_fn

    from vi_finetune.train import Split, Transducer, contexts, edit_distance, lr_at, pad_batch, spec_augment
    from zipformer_coreml.decode import read_tokens, to_text
    from edacc_eval.normalize import normalize

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    torch.manual_seed(SEED)
    train_set, dev = Split(data_dir, "train"), Split(data_dir, "dev")
    table = read_tokens(model_dir / "tokens.txt")
    model = Transducer(model_dir).to(device)
    model.train()
    params = list(model.parameters())
    opt = torch.optim.AdamW(params, lr=LR, betas=(0.9, 0.98), weight_decay=0.0)
    batches = train_set.batches(MAX_FRAMES, MAX_BATCH)
    if SMOKE:
        batches = batches[:12]
    epochs = 1 if SMOKE else EPOCHS
    total = epochs * len(batches)
    warmup = min(500, max(10, total // 20))
    try:
        import torchaudio.functional as AF
        has_ta = hasattr(AF, "rnnt_loss")
    except ImportError:
        has_ta = False
    log("start", clips=len(train_set.rows), hours=round(train_set.frames() / 360000, 2), dev_clips=len(dev.rows),
        batches_per_epoch=len(batches), epochs=epochs, lr=LR, warmup=warmup, max_frames=MAX_FRAMES,
        loss="torchaudio" if has_ta and device.type == "cuda" else "ours")

    def utt_loss(e, d, y):
        logits = model.join(e[:, None, :], d[None, :, :])
        return AF.rnnt_loss(logits[None].float(), y[None], torch.tensor([e.shape[0]], dtype=torch.int32, device=device),
                            torch.tensor([y.shape[0]], dtype=torch.int32, device=device), blank=0, reduction="sum")

    def batch_loss(x, x_lens, toks):
        if not (has_ta and device.type == "cuda"):
            return model.loss(x, x_lens, toks, device)
        enc, enc_lens = model.encode(x.to(device), x_lens)
        ctx = [c for t in toks for c in contexts(t)]
        dec_all = model.decode(torch.tensor(ctx, dtype=torch.int64, device=device))
        k, losses = 0, []
        for b, t in enumerate(toks):
            T, U = int(enc_lens[b]), len(t)
            d = dec_all[k:k + U + 1]
            k += U + 1
            y = torch.tensor(t, dtype=torch.int32, device=device)
            losses.append(ckpt_fn(utt_loss, enc[b, :T], d, y, use_reentrant=False))
        return torch.stack(losses).mean()

    def dev_eval():
        model.eval()
        per = {}
        for batch in dev.batches(MAX_FRAMES, 32):
            x, x_lens = pad_batch([dev.get(i) for i in batch])
            for i, h in zip(batch, model.greedy(x, x_lens, device)):
                c = dev.rows[i].get("corpus", "fleurs")
                ref = normalize(dev.rows[i]["text"], "vi").split()
                hyp = normalize(to_text(h, table), "vi").split()
                e = per.setdefault(c, [0, 0, 0])
                e[0] += edit_distance(ref, hyp)
                e[1] += len(ref)
                e[2] += 1
        model.train()
        res = {c: {"clips": n, "wer": er / max(1, w)} for c, (er, w, n) in per.items()}
        # epoch choice: the mean of the corpora's word error rates, so the bigger dev slice doesn't drown FLEURS
        res["choice"] = sum(r["wer"] for r in res.values()) / max(1, len(res))
        return res

    ck = Path(ckpt_dir())  # noqa: F821
    pos = {"epoch": 0, "batch": 0, "step": 0, "best": None, "history": []}
    r = resume_dir()  # noqa: F821
    if r and (Path(r) / "state.pt").exists():
        st = torch.load(Path(r) / "state.pt", map_location="cpu")
        model.load(st["weights"])
        opt.load_state_dict(st["opt"])
        pos = {k: st[k] for k in pos}
        log("resumed", **{k: pos[k] for k in ("epoch", "batch", "step")})

    def save_all(done=False):
        tmp = ck / "state.pt.part"
        torch.save({"weights": model.state(), "opt": opt.state_dict(), **pos}, tmp)
        os.replace(tmp, ck / "state.pt")
        save(pos["step"], done=done, epoch=pos["epoch"], batch=pos["batch"], best=pos["best"])  # noqa: F821

    if pos["best"] is None:
        t0 = time.time()
        base = dev_eval()
        pos["best"] = base["choice"]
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
                loss = batch_loss(x, x_lens, toks)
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
        if out_of_time(45 * 60):  # noqa: F821  (not enough left for a dev pass: do it after the resume)
            save_all()
            log("paused", reason="session deadline before dev", step=pos["step"])
            return
        t0 = time.time()
        res = dev_eval()
        pos["epoch"] += 1
        pos["batch"] = 0
        pos["history"].append({"epoch": pos["epoch"], **res})
        log("dev", epoch=pos["epoch"], seconds=round(time.time() - t0), **res)
        if res["choice"] < pos["best"]:
            pos["best"] = res["choice"]
            torch.save(model.state(), ck / "best.pt.part")
            os.replace(ck / "best.pt.part", ck / "best.pt")
            log("best", epoch=pos["epoch"], choice=res["choice"])
        save_all()
        last = time.time()

    # export the best epoch into the three ONNX files (the converter and scorers take them unchanged)
    from vi_finetune.onnx_torch import OnnxModule
    best = torch.load(ck / "best.pt", map_location="cpu")
    out = WORK / "export"
    out.mkdir(exist_ok=True)
    for part in ("encoder", "decoder", "joiner"):
        m = OnnxModule(model_dir / f"{part}.onnx")
        with torch.no_grad():
            for n, w in zip(m.names, m.weights):
                w.copy_(best[f"{part}/{n}"])
        m.write_onnx(model_dir / f"{part}.onnx", out / f"{part}.onnx")
    for f in ("tokens.txt", "bpe.model"):
        (out / f).write_bytes((model_dir / f).read_bytes())
    (out / "SOURCES").write_text((data_dir / "SOURCES").read_text(encoding="utf-8") + json.dumps(
        {"base": f"zzasdf/viet_iter3_pseudo_label@{MODEL_REV} (Apache-2.0)", "history": pos["history"]}) + "\n",
        encoding="utf-8")
    log("done", best=pos["best"], history=pos["history"])
    save_all(done=True)


main()
