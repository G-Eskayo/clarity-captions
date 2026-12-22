"""Score a NeMo Parakeet TDT ONNX export (onnx-asr layout: encoder-model.onnx, decoder_joint-model.onnx, vocab.txt,
nemo128.onnx) on a #318 shard, through ONNX Runtime or through our own Core ML conversion of the encoder (#331).

    python -m parakeet_tdt.run frontend-check --export DIR --shard-dir SHARD [--clips 5]
    python -m parakeet_tdt.run convert --export DIR --frames 2600 --variant fp16|fp32|pal4 --out Encoder.mlpackage
        (--frames 1501 is the app's 15 s window; parakeet_tdt/pack.py makes the app's model folder from it)
    python -m parakeet_tdt.run score --export DIR --shard-dir SHARD --results FILE.jsonl --model NAME
        [--mlpackage Encoder.mlpackage] [--status FILE]

No NeMo or PyTorch runs: the export is read as data. ONNX Runtime executes the encoder graph for the fp32 reference
(the Android build's shape); `convert` rebuilds the encoder in Core ML MIL with zipformer_coreml/onnx_mil.py and, for
palN, palettizes it with zipformer_coreml/convert.py's `compress` (2-D front-end convolutions left alone, as for
Hebrew). The decoder_joint (LSTM prediction net + joint, 18M parameters) runs in ONNX Runtime fp32 in every case.
Front end: fastconformer_coreml/frontend.py with 128 mels (checked against the export's own nemo128.onnx by
`frontend-check`). Result lines are the engine-eval format, so edacc_eval scores them like every other engine.
Resumable; one clip at a time, files only.

`convert` holds the 2.4 GB fp32 graph several times over (about 8 GB at peak): on the 16 GB Mini it pushed swap past
the 1 GB guard, so run it on a bigger machine (it needs no Mac: coremltools converts and palettizes on Linux with
`skip_model_load`) and copy the .mlpackage back; greek-driver.sh skips the convert when the package is there."""
from __future__ import annotations

import argparse
import datetime as dt
import json
import socket
import time
from pathlib import Path

import numpy as np

from fastconformer_coreml import frontend
from fastconformer_coreml.ctc import Vocab

from . import tdt

N_MELS = 128
STATE = (2, 1, 640)


def _wav(path: Path) -> np.ndarray:
    import soundfile as sf
    audio, sr = sf.read(str(path), dtype="float32", always_2d=True)
    if sr != frontend.SR:
        raise ValueError(f"{path}: {sr} Hz, expected {frontend.SR}")
    return audio.mean(axis=1)


def _session(path: Path):
    import onnxruntime as ort
    o = ort.SessionOptions()
    o.intra_op_num_threads = 4  # the Mini is shared with the pipeline and another engine agent
    return ort.InferenceSession(str(path), o, providers=["CPUExecutionProvider"])


class OnnxJoint:
    def __init__(self, path: Path):
        self.s = _session(path)

    def init_state(self):
        return (np.zeros(STATE, np.float32), np.zeros(STATE, np.float32))

    def __call__(self, frame, last, state):
        out, _, s1, s2 = self.s.run(None, {"encoder_outputs": frame[None, :, None].astype(np.float32),
                                           "targets": np.array([[last]], np.int32),
                                           "target_length": np.array([1], np.int32),
                                           "input_states_1": state[0], "input_states_2": state[1]})
        return out.ravel(), (s1, s2)


class OnnxEncoder:
    def __init__(self, path: Path):
        self.s = _session(path)

    def __call__(self, feats: np.ndarray, valid: int) -> tuple[np.ndarray, int]:
        out, lens = self.s.run(None, {"audio_signal": feats[None, :, :valid], "length": np.array([valid], np.int64)})
        return out[0], int(lens[0])


class CoreMLEncoder:
    def __init__(self, path: Path, compute_units: str = "ALL"):
        import coremltools as ct
        self.m = ct.models.MLModel(str(path), compute_units=getattr(ct.ComputeUnit, compute_units))
        spec = self.m.get_spec().description
        self.frames = spec.input[0].type.multiArrayType.shape[-1]
        self.outs = [o.name for o in spec.output]

    def __call__(self, feats: np.ndarray, valid: int) -> tuple[np.ndarray, int]:
        if valid > self.frames:
            raise ValueError(f"{valid} frames > window {self.frames}")
        window = np.zeros((N_MELS, self.frames), np.float32)
        window[:, :valid] = feats[:, :valid]
        r = self.m.predict({"audio_signal": window[None], "length": np.array([valid], np.int32)})
        out, lens = r[self.outs[0]], r[self.outs[1]]
        n = int(np.asarray(lens).ravel()[0])
        return np.asarray(out, np.float32)[0], n


def transcribe(audio: np.ndarray, encoder, joint, vocab: Vocab) -> str:
    feats, valid = frontend.features(audio, n_mels=N_MELS)
    enc, n = encoder(feats, valid)
    ids = tdt.greedy(enc, n, joint, blank=vocab.blank, init_state=joint.init_state())
    return tdt.text(ids, vocab)


def frontend_check(export: Path, shard: Path, clips: int) -> dict:
    s = _session(export / "nemo128.onnx")
    worst = 0.0
    rows = [json.loads(l) for l in (shard / "manifest.jsonl").read_text().splitlines()][:clips]
    for r in rows:
        audio = _wav(shard / r["file"])
        want, wl = s.run(None, {"waveforms": audio[None], "waveforms_lens": np.array([len(audio)], np.int64)})
        got, valid = frontend.features(audio, n_mels=N_MELS)
        n = min(int(wl[0]), valid)
        worst = max(worst, float(np.abs(want[0][:, :n] - got[:, :n]).max()))
        if int(wl[0]) != valid:
            print(f"{r['clip_id']}: valid frames ours {valid}, export {int(wl[0])}")
    return {"clips": len(rows), "max_abs_diff": worst}


def convert(export: Path, frames: int, variant: str, out: Path) -> dict:
    import shutil

    import coremltools as ct
    import onnx

    from zipformer_coreml import onnx_mil
    from zipformer_coreml.convert import compress, front_end_ops
    t = time.time()
    m = onnx.load(str(export / "encoder-model.onnx"))  # picks up encoder-model.onnx.data beside it
    prog = onnx_mil.to_program(m, {"audio_signal": ((1, N_MELS, frames), np.float32), "length": ((1,), np.int64)})
    del m
    ml = ct.convert(prog, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18,
                    compute_precision=ct.precision.FLOAT32 if variant == "fp32" else ct.precision.FLOAT16,
                    skip_model_load=True)
    excluded = front_end_ops(ml)
    ml = compress(ml, variant)
    if out.exists():
        shutil.rmtree(out)
    ml.save(str(out))
    size = sum(f.stat().st_size for f in out.rglob("*") if f.is_file())
    return {"frames": frames, "variant": variant, "seconds": round(time.time() - t, 1), "bytes": size,
            "front_end_left_alone": excluded, "out": str(out)}


def score(export: Path, shard: Path, results: Path, model: str, mlpackage: Path | None, status: Path | None,
          compute_units: str = "ALL") -> int:
    vocab = Vocab.load(export / "vocab.txt")
    joint = OnnxJoint(export / "decoder_joint-model.onnx")
    if mlpackage:
        encoder, engine = CoreMLEncoder(mlpackage, compute_units), "parakeet-tdt-coreml"
        version = f"coremltools Core ML, {compute_units}; joint ONNX Runtime fp32"
    else:
        import onnxruntime as ort
        encoder, engine = OnnxEncoder(export / "encoder-model.onnx"), "parakeet-tdt-onnx"
        version = f"onnxruntime {ort.__version__}, CPU, 4 threads"
    done = set()
    if results.exists():
        done = {(r["clip_id"], r["model"]) for r in (json.loads(l) for l in results.read_text().splitlines() if l.strip())}
    rows = [json.loads(l) for l in (shard / "manifest.jsonl").read_text().splitlines() if l.strip()]
    results.parent.mkdir(parents=True, exist_ok=True)
    n = 0
    with results.open("a", encoding="utf-8") as fh:
        for i, r in enumerate(rows):
            if (r["clip_id"], model) in done:
                continue
            audio = _wav(shard / r["file"])
            t = time.time()
            hyp = transcribe(audio, encoder, joint, vocab)
            line = {"accent": r.get("accent"), "audio_seconds": r["audio_seconds"], "clip_id": r["clip_id"],
                    "engine": engine, "engine_version": version,
                    "finished_at": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "host": socket.gethostname(), "hypothesis": hyp, "model": model,
                    "processing_seconds": round(time.time() - t, 4), "repeat": 1, "shard": 1}
            fh.write(json.dumps(line, ensure_ascii=False, sort_keys=True) + "\n")
            fh.flush()
            n += 1
            if status:
                status.write_text(json.dumps({"engine": engine, "model": model, "done": i + 1, "of": len(rows)}))
            if n % 25 == 0:
                print(f"{model}: {i + 1}/{len(rows)}", flush=True)
    return n


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    f = sub.add_parser("frontend-check")
    f.add_argument("--export", type=Path, required=True)
    f.add_argument("--shard-dir", type=Path, required=True)
    f.add_argument("--clips", type=int, default=5)
    c = sub.add_parser("convert")
    c.add_argument("--export", type=Path, required=True)
    c.add_argument("--frames", type=int, default=2600)
    c.add_argument("--variant", choices=("fp32", "fp16", "pal6", "pal4"), default="fp16")
    c.add_argument("--out", type=Path, required=True)
    s = sub.add_parser("score")
    s.add_argument("--export", type=Path, required=True)
    s.add_argument("--shard-dir", type=Path, required=True)
    s.add_argument("--results", type=Path, required=True)
    s.add_argument("--model", required=True)
    s.add_argument("--mlpackage", type=Path)
    s.add_argument("--compute-units", default="ALL", choices=("ALL", "CPU_ONLY", "CPU_AND_NE", "CPU_AND_GPU"))
    s.add_argument("--status", type=Path)
    a = p.parse_args(argv)
    if a.cmd == "frontend-check":
        print(json.dumps(frontend_check(a.export, a.shard_dir, a.clips)))
    elif a.cmd == "convert":
        print(json.dumps(convert(a.export, a.frames, a.variant, a.out)))
    else:
        print(json.dumps({"scored": score(a.export, a.shard_dir, a.results, a.model, a.mlpackage, a.status,
                                          a.compute_units)}))


if __name__ == "__main__":
    main()
