"""#204: the Serbian candidates that run as ONNX (the Android path), one engine over one shard, resumable.

Every model is a published ONNX export read as data by sherpa-onnx or ONNX Runtime; no NeMo, PyTorch or upstream
model code runs. Engines and pinned commits: docs/perf/serbian-asr-design.md. Run with a venv that has both
sherpa-onnx and onnxruntime (seal-engines/wave4/venv on the Mini).
"""
from __future__ import annotations

import datetime as dt
import json
import socket
from dataclasses import dataclass
from pathlib import Path

from .runner import run_loop
from .shards import read_manifest

SR = 16000


@dataclass(frozen=True)
class Spec:
    engine: str             # result line's engine field
    model: str              # result line's model field and the folder under the models dir
    kind: str               # sherpa-transducer | sherpa-online | sherpa-whisper | ort-ctc | ort-whisper
    language: str = ""      # language told to the model, where it takes one


ENGINES = {
    # NVIDIA's Croatian FastConformer (ParlaSpeech-HR), CC BY 4.0; transducer head, int8.
    "fastconformer-hr": Spec("sherpa-onnx", "fastconformer-hr-int8", "sherpa-transducer"),
    # NVIDIA Nemotron 3.5 streaming, OpenMDW 1.1: has Croatian, not Serbian; told "hr".
    "nemotron-hr": Spec("sherpa-onnx-online", "nemotron-3.5-1120ms-int8", "sherpa-online", "hr"),
    # OpenAI Whisper large-v3-turbo, MIT, int8; Whisper has Serbian ("sr").
    "whisper-turbo-sr": Spec("sherpa-onnx", "whisper-turbo-int8", "sherpa-whisper", "sr"),
    # CLASSLA wav2vec2 XLS-R fine-tuned on Serbian (Južne vesti); licence unspecified: measured, not shippable as is.
    "juznevesti-sr": Spec("onnxruntime", "juznevesti-sr", "ort-ctc"),
    # Sagicc's Serbian fine-tune of Whisper large-v3 (Common Voice 13 + FLEURS sr train), MIT; int8 ONNX.
    "whisper-large-v3-sr": Spec("onnxruntime", "whisper-large-v3-sr-int8", "ort-whisper", "sr"),
}


def _load(path: Path):
    import soundfile as sf
    samples, sr = sf.read(str(path), dtype="float32")
    if sr != SR:
        raise ValueError(f"{path}: {sr} Hz, shards are 16 kHz")
    return samples


def ctc_greedy(ids, vocab: list[str], blank: int) -> str:
    """Collapse repeats, drop blanks; "▁" is a word break. O(frames)."""
    out, prev = [], None
    for i in ids:
        if i != prev and i != blank:
            tok = vocab[i]
            if not (tok.startswith("<") or tok.startswith("[")):
                out.append(" " if tok == "▁" else tok)
        prev = i
    return " ".join("".join(out).split())


def _ort_ctc(folder: Path, threads: int):
    import numpy as np
    import onnxruntime as ort
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = threads
    sess = ort.InferenceSession(str(folder / "model.onnx"), opts, providers=["CPUExecutionProvider"])
    vocab = [line.rsplit(" ", 1)[0] for line in (folder / "vocab.txt").read_text(encoding="utf-8").splitlines()]
    blank = vocab.index("<blk>")

    def transcribe(path: Path) -> str:
        x = _load(path)[None, :].astype(np.float32)
        logp = sess.run(None, {"input_values": x, "input_lengths": np.array([x.shape[1]], dtype=np.int64)})[0][0]
        return ctc_greedy(logp.argmax(axis=-1).tolist(), vocab, blank)

    return transcribe, f"onnxruntime {ort.__version__}, {threads} threads"


def _ort_whisper(spec: Spec, folder: Path, threads: int):
    import onnxruntime as ort

    from .whisper_onnx import WhisperOnnx
    w = WhisperOnnx(folder, spec.language, threads)
    return (lambda path: w.transcribe(_load(path))), f"onnxruntime {ort.__version__}, greedy, {threads} threads, " \
        f"language {spec.language}"


def _sherpa(spec: Spec, folder: Path, threads: int):
    import sherpa_onnx as so
    if spec.kind == "sherpa-online":
        import numpy as np
        rec = so.OnlineRecognizer.from_transducer(
            tokens=str(folder / "tokens.txt"), encoder=str(folder / "encoder.int8.onnx"),
            decoder=str(folder / "decoder.int8.onnx"), joiner=str(folder / "joiner.int8.onnx"),
            num_threads=threads, decoding_method="greedy_search")

        def transcribe(path: Path) -> str:
            s = rec.create_stream()
            if spec.language:
                s.set_option("language", spec.language)
            s.accept_waveform(SR, np.concatenate([_load(path), np.zeros(int(2.74 * SR), dtype=np.float32)]))
            s.input_finished()
            while rec.is_ready(s):
                rec.decode_stream(s)
            return rec.get_result(s).strip()
    else:
        if spec.kind == "sherpa-whisper":
            rec = so.OfflineRecognizer.from_whisper(
                encoder=str(folder / "turbo-encoder.int8.onnx"), decoder=str(folder / "turbo-decoder.int8.onnx"),
                tokens=str(folder / "turbo-tokens.txt"), language=spec.language, task="transcribe",
                num_threads=threads)
        else:
            rec = so.OfflineRecognizer.from_transducer(
                encoder=str(folder / "encoder.int8.onnx"), decoder=str(folder / "decoder.int8.onnx"),
                joiner=str(folder / "joiner.int8.onnx"), tokens=str(folder / "tokens.txt"), num_threads=threads,
                model_type="nemo_transducer", decoding_method="greedy_search")

        def transcribe(path: Path) -> str:
            s = rec.create_stream()
            s.accept_waveform(SR, _load(path))
            rec.decode_stream(s)
            return s.result.text.strip()

    lang = f", language {spec.language}" if spec.language else ""
    return transcribe, f"sherpa-onnx {so.__version__}, {threads} threads{lang}"


def run_engine(name: str, shard_dir: Path, results: Path, models_dir: Path, threads: int = 8,
               status: Path | None = None) -> dict:
    spec = ENGINES[name]  # KeyError for an unknown engine, before anything loads
    shard_dir = Path(shard_dir)
    folder = Path(models_dir) / spec.model
    if spec.kind == "ort-ctc":
        transcribe, version = _ort_ctc(folder, threads)
    elif spec.kind == "ort-whisper":
        transcribe, version = _ort_whisper(spec, folder, threads)
    else:
        transcribe, version = _sherpa(spec, folder, threads)

    def progress(done: int, total: int, eta: float | None) -> None:
        if status:
            Path(status).write_text(json.dumps({
                "engine": f"{spec.engine} {spec.model}", "shard": shard_dir.name, "done": done, "total": total,
                "eta_seconds": None if eta is None else round(eta),
                "updated": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")}) + "\n")

    return run_loop(read_manifest(shard_dir), shard_dir, results, engine=spec.engine, model=spec.model,
                    version=version, repeats=1, transcribe=transcribe,
                    shard_number=int(shard_dir.name.split("-")[-1]), host=socket.gethostname(), on_progress=progress)
