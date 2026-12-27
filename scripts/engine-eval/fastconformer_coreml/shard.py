"""Whole-file scoring of a FastConformer CTC build on an engine-eval shard (#428, Hindi first).

    python -m fastconformer_coreml.shard run --shard-dir SHARD --results OUT.jsonl --vocab vocab.txt \
        (--onnx model.onnx | --mlpackage hi-pal4.mlpackage) --model NAME [--threads 4]
    python -m fastconformer_coreml.shard report --shard-dir SHARD --lang hi --results A.jsonl B.jsonl ... --out R.json

`run` writes the engine-eval result format (one JSON line a clip: clip_id, engine, model, hypothesis, audio_seconds,
processing_seconds), resumable, so `edacc_eval.wave4.score_language` scores it with Apple's DictationTranscriber rows
from the Swift engine-eval binary: #323's normaliser (`normalize_wave4`, Devanagari-safe), pooled WER and CER, paired
bootstrap 95% intervals over FLEURS sentences. ONNX Runtime runs the export (the Android build); Core ML runs the
converted package in a fixed window, padded and masked. One clip in memory at a time.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import socket
import time
from pathlib import Path

import numpy as np

from . import frontend
from .ctc import Vocab, greedy

ENGINE_ONNX, ENGINE_COREML = "onnxruntime", "coreml"


def result_row(clip: dict, engine: str, model: str, hypothesis: str, seconds: float) -> dict:
    return {"clip_id": clip["clip_id"], "shard": 1, "accent": clip.get("accent", ""), "engine": engine, "model": model,
            "engine_version": "fastconformer_coreml", "repeat": 1, "hypothesis": hypothesis,
            "audio_seconds": clip["audio_seconds"], "processing_seconds": round(seconds, 4),
            "host": socket.gethostname(), "finished_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")}


def done(results: Path) -> set[str]:
    if not results.exists():
        return set()
    out = set()
    for line in results.read_text(encoding="utf-8").splitlines():
        try:
            out.add(json.loads(line)["clip_id"])
        except (json.JSONDecodeError, KeyError):
            continue  # a line cut short by a crash: that clip runs again
    return out


def output_frames(valid: int, subsampling: int) -> int:
    """Real output rows for `valid` feature frames: one stride-2 convolution (kernel 3, padding 1) per halving."""
    n, s = valid, subsampling
    while s > 1:
        n, s = (n - 1) // 2 + 1, s // 2
    return n


class OnnxRunner:
    engine = ENGINE_ONNX

    def __init__(self, path: Path, threads: int):
        import onnxruntime as ort
        o = ort.SessionOptions()
        o.intra_op_num_threads = threads
        self.sess = ort.InferenceSession(str(path), o, providers=["CPUExecutionProvider"])

    def logprobs(self, audio: np.ndarray) -> np.ndarray:
        feats, valid = frontend.features(audio)
        return self.sess.run(None, {"audio_signal": feats[None], "length": np.array([valid], np.int64)})[0][0]


class CoreMLRunner:
    engine = ENGINE_COREML

    def __init__(self, path: Path, compute_units: str = "ALL"):
        import coremltools as ct
        self.ml = ct.models.MLModel(str(path), compute_units=getattr(ct.ComputeUnit, compute_units))
        spec = self.ml.get_spec().description
        self.frames = spec.input[0].type.multiArrayType.shape[-1]
        self.out = spec.output[0].name
        rows = spec.output[0].type.multiArrayType.shape[1]
        self.subsampling = self.frames // rows   # 4 for IndicConformer, 8 for NVIDIA's FastConformers

    def logprobs(self, audio: np.ndarray) -> np.ndarray:
        """Clips longer than the window are cut into whole windows, each normalised on its own (as the app's live
        path does); none of FLEURS hi_in is (its longest test clip is 26.8 s, the window 30 s)."""
        step = self.frames * frontend.HOP
        parts = []
        for start in range(0, max(len(audio), 1), step):
            chunk = audio[start:start + step]
            window, valid = frontend.features(chunk, frames=self.frames)
            if valid == 0:
                continue
            got = self.ml.predict({"audio_signal": window[None], "length": np.array([valid], np.int32)})[self.out][0]
            parts.append(got[: output_frames(valid, self.subsampling)])
        return np.concatenate(parts) if parts else np.zeros((0, 1), np.float32)


def run_shard(shard_dir: Path, results: Path, vocab_path: Path, runner, model: str) -> dict:
    import soundfile as sf
    vocab = Vocab.load(vocab_path)
    rows = [json.loads(l) for l in (shard_dir / "manifest.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
    skip = done(results)
    results.parent.mkdir(parents=True, exist_ok=True)
    n = 0
    with results.open("a", encoding="utf-8") as fh:
        for clip in rows:
            if clip["clip_id"] in skip:
                continue
            audio, sr = sf.read(shard_dir / clip["file"], dtype="float32", always_2d=True)
            if sr != frontend.SR:
                raise ValueError(f"{clip['file']}: {sr} Hz, expected {frontend.SR}")
            t = time.time()
            hyp = greedy(runner.logprobs(audio.mean(axis=1)), vocab)
            fh.write(json.dumps(result_row(clip, runner.engine, model, hyp, time.time() - t), ensure_ascii=False) + "\n")
            fh.flush()
            n += 1
    return {"model": model, "new": n, "total": len(rows)}


def report(shard_dir: Path, lang: str, results: list[Path], out: Path) -> dict:
    from edacc_eval.wave4 import score_language
    manifest = [json.loads(l) for l in (shard_dir / "manifest.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
    rows = [json.loads(l) for p in results for l in p.read_text(encoding="utf-8").splitlines() if l.strip()]
    res = score_language(lang, manifest, rows)
    out.write_text(json.dumps(res, ensure_ascii=False, indent=1, default=float) + "\n", encoding="utf-8")
    return res


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--shard-dir", type=Path, required=True)
    r.add_argument("--results", type=Path, required=True)
    r.add_argument("--vocab", type=Path, required=True)
    g = r.add_mutually_exclusive_group(required=True)
    g.add_argument("--onnx", type=Path)
    g.add_argument("--mlpackage", type=Path)
    r.add_argument("--model", required=True)
    r.add_argument("--threads", type=int, default=4)
    r.add_argument("--compute-units", default="ALL")
    s = sub.add_parser("report")
    s.add_argument("--shard-dir", type=Path, required=True)
    s.add_argument("--lang", required=True)
    s.add_argument("--results", type=Path, nargs="+", required=True)
    s.add_argument("--out", type=Path, required=True)
    a = p.parse_args(argv)
    if a.cmd == "run":
        runner = OnnxRunner(a.onnx, a.threads) if a.onnx else CoreMLRunner(a.mlpackage, a.compute_units)
        print(json.dumps(run_shard(a.shard_dir, a.results, a.vocab, runner, a.model)))
    else:
        res = report(a.shard_dir, a.lang, a.results, a.out)
        print(json.dumps({"models": {k: {"wer": v["wer"], "wer_ci": v["wer_ci"], "cer": v["cer"]} for k, v in res["models"].items()},
                          "apple": res["apple"] and {"wer": res["apple"]["wer"], "wer_ci": res["apple"]["wer_ci"]},
                          "vs_apple": res["vs_apple"]}, default=float, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
