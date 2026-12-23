"""Convert a NeMo FastConformer CTC ONNX export to Core ML and score it against ONNX Runtime on FLEURS (#320).

    python -m fastconformer_coreml.run convert --onnx model.onnx --frames 2600 --precision fp16 --out ar.mlpackage
    python -m fastconformer_coreml.run score --onnx model.onnx --mlpackage ar.mlpackage --vocab vocab.txt \
        --fleurs <dir with test.tsv + test.tar.gz> --lang ar --limit 30 --out results.json

The ONNX export is read as data (zipformer_coreml/onnx_mil.py), never run through NeMo or PyTorch. The Core ML model
takes a fixed window of `frames` 10 ms feature frames plus the valid length, so a shorter clip is zero-padded and
masked exactly as the ONNX graph masks it. ONNX Runtime on the unpadded features is the reference (and is the
Android build). One clip at a time: memory is one model plus one window.
"""
from __future__ import annotations

import argparse
import io
import json
import re
import tarfile
import time
import unicodedata
from pathlib import Path

import numpy as np

from . import frontend
from .ctc import Vocab, greedy

# Provisional Arabic normaliser for this first measurement only: no shared Arabic normaliser exists yet
# (edacc_eval/normalize.py has none). Drops tashkeel and tatweel, unifies alef forms, maps Arabic-Indic digits,
# drops punctuation. Numbers are not read out as words, so digit-vs-word mismatches still count as errors.
_TASHKEEL = re.compile("[ؐ-ًؚ-ٰٟۖ-ۭـ]")
_ALEF = str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ٱ": "ا", "ى": "ي",
                       **{chr(0x0660 + d): str(d) for d in range(10)}, **{chr(0x06f0 + d): str(d) for d in range(10)}})


def normalize_ar_provisional(text: str) -> str:
    s = unicodedata.normalize("NFKC", text).casefold()
    s = _TASHKEEL.sub("", s).translate(_ALEF)
    return " ".join(re.sub(r"[\W_]+", " ", s).split())


VARIANTS = ("fp32", "fp16", "int8", "pal6", "pal4")


def convert(onnx_path: Path, frames: int, precision: str, out: Path, variant: str | None = None) -> dict:
    """One Core ML encoder + CTC head. `variant` (#428) compresses the weights after conversion with the Hebrew
    zipformer's `compress` (zipformer_coreml/convert.py): int8 linear, or palN k-means palettization with one table
    per 16 output channels; the 2-D subsampling convolutions over the mel (the front end) are never compressed.
    Without it, `precision` alone (fp32 or fp16), as #320 did."""
    import coremltools as ct
    import onnx

    from zipformer_coreml import onnx_mil
    from zipformer_coreml.convert import compress
    variant = variant or precision
    if variant not in VARIANTS:
        raise ValueError(f"variant {variant!r}: one of {VARIANTS}")
    precision = "fp32" if variant == "fp32" else "fp16"
    t = time.time()
    m = onnx.load(str(onnx_path))
    prog = onnx_mil.to_program(m, {"audio_signal": ((1, 80, frames), np.float32), "length": ((1,), np.int64)},
                               upper_bounds={"length": np.array([frames], np.int64)})
    ml = ct.convert(prog, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18,
                    compute_precision=ct.precision.FLOAT32 if precision == "fp32" else ct.precision.FLOAT16,
                    skip_model_load=True)
    if variant.startswith("pal"):
        from .kmeans import install
        install()   # scikit-learn's KMeans if it's there, else the numpy one
    ml = compress(ml, variant)
    ml.save(str(out))
    size = sum(f.stat().st_size for f in Path(out).rglob("*") if f.is_file())
    return {"frames": frames, "variant": variant, "bytes": size, "seconds": round(time.time() - t, 1), "out": str(out)}


def _clips(fleurs: Path, lang: str, limit: int):
    """(clip, 16 kHz mono audio) for the first `limit` rows of test.tsv, read from the tarball in one pass."""
    import soundfile as sf

    from edacc_eval.fleurs import read_tsv
    wanted = {c.file_name: c for c in read_tsv(fleurs / "test.tsv", lang)[:limit]}
    with tarfile.open(fleurs / "test.tar.gz", "r:gz") as tar:
        for member in tar:
            name = Path(member.name).name
            if member.isfile() and name in wanted:
                audio, sr = sf.read(io.BytesIO(tar.extractfile(member).read()), dtype="float32", always_2d=True)
                if sr != frontend.SR:
                    raise ValueError(f"{name}: {sr} Hz, expected {frontend.SR}")
                yield wanted.pop(name), audio.mean(axis=1)
                if not wanted:
                    return


def score(onnx_path: Path, mlpackage: Path, vocab_path: Path, fleurs: Path, lang: str, limit: int,
          compute_units: str = "ALL") -> dict:
    import coremltools as ct
    import onnxruntime as ort

    from edacc_eval.wer import align_counts, pooled_wer
    vocab = Vocab.load(vocab_path)
    sess = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
    ml = ct.models.MLModel(str(mlpackage), compute_units=getattr(ct.ComputeUnit, compute_units))
    frames = ml.get_spec().description.input[0].type.multiArrayType.shape[-1]
    out_name = ml.get_spec().description.output[0].name
    rows, ref_counts, onnx_counts, ml_counts = [], [], [], []
    for clip, audio in _clips(fleurs, lang, limit):
        feats, valid = frontend.features(audio)
        if valid > frames:
            rows.append({"clip": clip.clip_id, "skipped": f"{valid} frames > window {frames}"})
            continue
        t = time.time()
        want = sess.run(None, {"audio_signal": feats[None], "length": np.array([valid], np.int64)})[0][0]
        t_onnx = time.time() - t
        window, _ = frontend.features(audio, frames=frames)
        t = time.time()
        got = ml.predict({"audio_signal": window[None], "length": np.array([valid], np.int32)})[out_name][0]
        t_ml = time.time() - t
        n = len(want)
        got = got[:n]
        hyp_onnx, hyp_ml = greedy(want, vocab), greedy(got, vocab)
        ref = normalize_ar_provisional(clip.reference)
        c_onnx, c_ml = align_counts(ref, normalize_ar_provisional(hyp_onnx)), \
            align_counts(ref, normalize_ar_provisional(hyp_ml))
        onnx_counts.append(c_onnx)
        ml_counts.append(c_ml)
        rows.append({"clip": clip.clip_id, "seconds": clip.audio_seconds, "max_abs_logprob": float(np.abs(got - want).max()),
                     "argmax_agree": float((got.argmax(-1) == want.argmax(-1)).mean()), "same_text": hyp_onnx == hyp_ml,
                     "onnx_s": round(t_onnx, 3), "coreml_s": round(t_ml, 3), "reference": clip.reference,
                     "onnx": hyp_onnx, "coreml": hyp_ml})
        print(f"{clip.clip_id} {clip.audio_seconds:5.1f}s maxabs={rows[-1]['max_abs_logprob']:.4f} "
              f"agree={rows[-1]['argmax_agree']:.4f} same={rows[-1]['same_text']} coreml={t_ml:.3f}s", flush=True)
    scored = [r for r in rows if "skipped" not in r]
    return {"onnx": str(onnx_path), "mlpackage": str(mlpackage), "window_frames": frames, "lang": lang,
            "clips": len(scored), "skipped": len(rows) - len(scored),
            "wer_onnx_fp32": pooled_wer(onnx_counts) if onnx_counts else None,
            "wer_coreml": pooled_wer(ml_counts) if ml_counts else None,
            "same_text_rate": float(np.mean([r["same_text"] for r in scored])) if scored else None,
            "worst_max_abs_logprob": max((r["max_abs_logprob"] for r in scored), default=None),
            "normaliser": "normalize_ar_provisional (no number words)", "rows": rows}


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("convert")
    c.add_argument("--onnx", type=Path, required=True)
    c.add_argument("--frames", type=int, default=2600)
    c.add_argument("--precision", choices=("fp32", "fp16"), default="fp16")
    c.add_argument("--variant", choices=VARIANTS, help="#428: fp32, fp16, int8, pal6 or pal4 (overrides --precision)")
    c.add_argument("--out", type=Path, required=True)
    s = sub.add_parser("score")
    s.add_argument("--onnx", type=Path, required=True)
    s.add_argument("--mlpackage", type=Path, required=True)
    s.add_argument("--vocab", type=Path, required=True)
    s.add_argument("--fleurs", type=Path, required=True)
    s.add_argument("--lang", default="ar")
    s.add_argument("--limit", type=int, default=30)
    s.add_argument("--compute-units", default="ALL", choices=("ALL", "CPU_ONLY", "CPU_AND_NE", "CPU_AND_GPU"))
    s.add_argument("--out", type=Path, required=True)
    a = p.parse_args(argv)
    if a.cmd == "convert":
        print(json.dumps(convert(a.onnx, a.frames, a.precision, a.out, a.variant)))
    else:
        res = score(a.onnx, a.mlpackage, a.vocab, a.fleurs, a.lang, a.limit, a.compute_units)
        a.out.write_text(json.dumps(res, ensure_ascii=False, indent=1), encoding="utf-8")
        print(json.dumps({k: v for k, v in res.items() if k != "rows"}, ensure_ascii=False))


if __name__ == "__main__":
    main()
