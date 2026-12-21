"""sherpa-onnx engine (Linux CPU, 2012 Mac mini) over one shard (#145)."""
from __future__ import annotations

import datetime as dt
import json
import socket
from pathlib import Path

from .runner import run_loop
from .shards import read_manifest

ENGINE = "sherpa-onnx"


def model_files(model_dir: Path, precision: str = "int8") -> dict[str, Path]:
    """encoder/decoder/joiner paths: "<part>.int8.onnx" (the default, #145) or "<part>.onnx" for fp32 (#319)."""
    if precision not in ("int8", "fp32"):
        raise ValueError(f"precision {precision!r}: int8 or fp32")
    suffix = ".int8.onnx" if precision == "int8" else ".onnx"
    return {p: Path(model_dir) / f"{p}{suffix}" for p in ("encoder", "decoder", "joiner")}


def make_transcriber(model_dir: Path, threads: int, model_type: str = "nemo_transducer", precision: str = "int8"):
    """model_type "" lets sherpa-onnx read it from the export's metadata (icefall zipformers, #319)."""
    import sherpa_onnx
    import soundfile as sf

    model_dir = Path(model_dir)
    f = model_files(model_dir, precision)
    rec = sherpa_onnx.OfflineRecognizer.from_transducer(
        encoder=str(f["encoder"]), decoder=str(f["decoder"]), joiner=str(f["joiner"]),
        tokens=str(model_dir / "tokens.txt"), num_threads=threads, model_type=model_type,
        decoding_method="greedy_search")

    def transcribe(path: Path) -> str:
        samples, sr = sf.read(str(path), dtype="float32")
        stream = rec.create_stream()
        stream.accept_waveform(sr, samples)
        rec.decode_stream(stream)
        return stream.result.text.strip()

    return transcribe, sherpa_onnx.__version__


def make_streaming_transcriber(model_dir: Path, threads: int, precision: str = "int8", chunk_seconds: float = 0.64):
    """A streaming export (#342): the clip plus two chunks of trailing silence, so the last words come out (#217)."""
    import sherpa_onnx
    from .hebrew_run import SR, _load, padded_for_streaming

    f = model_files(model_dir, precision)
    rec = sherpa_onnx.OnlineRecognizer.from_transducer(
        encoder=str(f["encoder"]), decoder=str(f["decoder"]), joiner=str(f["joiner"]),
        tokens=str(Path(model_dir) / "tokens.txt"), num_threads=threads, decoding_method="greedy_search")

    def transcribe(path: Path) -> str:
        stream = rec.create_stream()
        stream.accept_waveform(SR, padded_for_streaming(_load(path), chunk_seconds))
        stream.input_finished()
        while rec.is_ready(stream):
            rec.decode_stream(stream)
        return rec.get_result(stream).strip()

    return transcribe, f"{sherpa_onnx.__version__}, streaming"


def run_shard(shard_dir: Path, results: Path, model_dir: Path, repeats: int, threads: int,
              status: Path | None = None, model_type: str = "nemo_transducer", precision: str = "int8",
              model_name: str | None = None, streaming: bool = False) -> dict:
    shard_dir = Path(shard_dir)
    manifest = read_manifest(shard_dir)
    if streaming:
        transcribe, version = make_streaming_transcriber(model_dir, threads, precision)
    else:
        transcribe, version = make_transcriber(model_dir, threads, model_type, precision)
    shard_number = int(shard_dir.name.split("-")[-1])

    def progress(done: int, total: int, eta: float | None) -> None:
        if status:
            Path(status).write_text(json.dumps({
                "engine": ENGINE, "shard": shard_dir.name, "done": done, "total": total,
                "eta_seconds": None if eta is None else round(eta),
                "updated": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")}) + "\n")

    return run_loop(manifest, shard_dir, results, engine=ENGINE, model=model_name or Path(model_dir).name,
                    version=f"sherpa-onnx {version}, {threads} threads", repeats=repeats, transcribe=transcribe,
                    shard_number=shard_number, host=socket.gethostname(), on_progress=progress)


def stream_latency_loop(manifest: list[dict], shard_dir: Path, out: Path, *, decode, load, engine: str, model: str,
                        hop: float, max_clip_seconds: float) -> int:
    """Growing-window latency lines for clips up to max_clip_seconds, resumable by (stream, clip, engine, model).
    decode(samples, n) transcribes samples[:n]; load(path) returns 16 kHz float samples."""
    import time
    from .latency import growing_window

    out = Path(out)
    done = set()
    if out.exists():
        for raw in out.read_text(encoding="utf-8").splitlines():
            try:
                d = json.loads(raw)
            except json.JSONDecodeError:
                continue
            if isinstance(d, dict) and d.get("kind") == "stream":
                done.add((d.get("clip_id"), d.get("engine"), d.get("model")))
    method = f"growing window, re-decode all audio so far, hop {hop} s, simulated clock + measured compute"
    ran = 0
    with out.open("a", encoding="utf-8") as fh:
        for c in manifest:
            if float(c["audio_seconds"]) > max_clip_seconds or (c["clip_id"], engine, model) in done:
                continue
            samples = load(Path(shard_dir) / c["file"])

            def dec(a: float):
                n = min(len(samples), int(round(a * 16000)))
                t0 = time.perf_counter()
                text = decode(samples, n)
                return text, time.perf_counter() - t0

            ups = growing_window(len(samples) / 16000, hop, dec)
            fh.write(json.dumps({"kind": "stream", "clip_id": c["clip_id"], "engine": engine, "model": model,
                                 "method": method, "audio_seconds": c["audio_seconds"],
                                 "updates": [{"t": t, "text": x} for t, x in ups]}, ensure_ascii=False) + "\n")
            fh.flush()
            ran += 1
    return ran


def run_latency(shard_dir: Path, out: Path, model_dir: Path, threads: int, hop: float = 0.5,
                max_clip_seconds: float = 30.0) -> int:
    import sherpa_onnx
    import soundfile as sf

    model_dir = Path(model_dir)
    rec = sherpa_onnx.OfflineRecognizer.from_transducer(
        encoder=str(model_dir / "encoder.int8.onnx"), decoder=str(model_dir / "decoder.int8.onnx"),
        joiner=str(model_dir / "joiner.int8.onnx"), tokens=str(model_dir / "tokens.txt"),
        num_threads=threads, model_type="nemo_transducer", decoding_method="greedy_search")

    def decode(samples, n):
        stream = rec.create_stream()
        stream.accept_waveform(16000, samples[:n])
        rec.decode_stream(stream)
        return stream.result.text.strip()

    def load(path: Path):
        data, sr = sf.read(str(path), dtype="float32")
        return data

    return stream_latency_loop(read_manifest(Path(shard_dir)), shard_dir, out, decode=decode, load=load,
                               engine=ENGINE, model=model_dir.name, hop=hop, max_clip_seconds=max_clip_seconds)
