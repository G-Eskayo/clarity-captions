#!/usr/bin/env python3
"""YAMNet audio classifier runner via LiteRT task library.

Reads manifest.jsonl, runs YAMNet model, emits one JSONL classification event per audio window.
"""
from __future__ import annotations

import json
import sys
from dataclasses import dataclass, asdict
from pathlib import Path
from typing import Optional
import struct
import wave

try:
    from mediapipe.tasks import python as mp_python
    from mediapipe.tasks.python import audio as mp_audio
except ImportError:
    mp_python = None
    mp_audio = None


# YAMNet model details (from TensorFlow Hub / LiteRT card, CC BY 4.0).
YAMNET_MODEL_URL = "https://storage.googleapis.com/download.tensorflow.org/models/tflite/yamnet_1_weights.tflite"
YAMNET_WINDOW_SECONDS = 0.96
YAMNET_HOP_SECONDS = 0.48


@dataclass(frozen=True)
class ClassificationEvent:
    """One classification result from an engine."""
    clip_id: str
    engine: str  # "yamnet" or "apple"
    model: str  # e.g. "yamnet-1" or "apple-soundanalysis-v1"
    sound_id: str  # classifier output: "laughter", "applause", etc.
    confidence: float  # 0.0–1.0
    window_start_s: float  # audio time of this window (seconds)
    window_end_s: float
    threshold: float  # 0.65
    window_seconds: float  # engine's analysis window duration
    hop_seconds: float  # engine's hop (advance per window)


def load_audio_16khz_mono(path: Path) -> list[float]:
    """Load a WAV file as 16 kHz mono floats in [0, 1)."""
    with wave.open(str(path), "rb") as f:
        n_channels = f.getnchannels()
        sample_width = f.getsampwidth()
        framerate = f.getframerate()
        n_frames = f.getnframes()

        if framerate != 16000:
            raise ValueError(f"{path}: need 16 kHz (got {framerate})")
        if n_channels != 1:
            raise ValueError(f"{path}: need mono (got {n_channels} channels)")

        data = f.readframes(n_frames)

    # Convert bytes to floats.
    if sample_width == 2:
        # 16-bit signed
        samples = struct.unpack(f"{len(data)//2}h", data)
        return [s / 32768.0 for s in samples]
    else:
        raise ValueError(f"{path}: need 16-bit audio (got {sample_width} bytes/sample)")


def run_yamnet(manifest_file: Path, model_path: Optional[Path], out_file: Path, threshold: float = 0.65) -> int:
    """Run YAMNet over all clips in the manifest, write classification events to JSONL."""
    if mp_python is None or mp_audio is None:
        print("ERROR: MediaPipe not installed. Install via: pip install mediapipe", file=sys.stderr)
        return 1

    # Ensure model is available.
    if model_path is None:
        model_path = Path.home() / "Library" / "Caches" / "seal-sound-labels" / "yamnet_1_weights.tflite"

    if not model_path.exists():
        print(f"ERROR: YAMNet model not found at {model_path}", file=sys.stderr)
        print(f"Download from: {YAMNET_MODEL_URL}", file=sys.stderr)
        return 1

    # Load model.
    try:
        classifier = mp_audio.AudioClassifier.create_from_model_path(str(model_path))
    except Exception as e:
        print(f"ERROR: Failed to load YAMNet model: {e}", file=sys.stderr)
        return 1

    # Read manifest and run classifier on each clip.
    clip_dir = manifest_file.parent
    events: list[ClassificationEvent] = []
    errors = 0

    with open(manifest_file) as f:
        for line_no, line in enumerate(f, 1):
            try:
                clip_data = json.loads(line)
                clip_id = clip_data.get("clip_id")
                audio_file = clip_dir / clip_data.get("file", "")

                if not audio_file.exists():
                    print(f"WARNING: clip {clip_id}: audio file not found: {audio_file}")
                    errors += 1
                    continue

                # Load audio.
                try:
                    samples = load_audio_16khz_mono(audio_file)
                except Exception as e:
                    print(f"WARNING: clip {clip_id}: {e}")
                    errors += 1
                    continue

                # Classify using non-streaming API (synchronous).
                try:
                    from mediapipe.tasks.python import audio as mp_audio

                    # Convert samples list to AudioData for MediaPipe.
                    audio_data = mp_audio.AudioData.create_from_array(
                        samples,
                        sample_rate=16000
                    )
                    result = classifier.classify(audio_data)

                    if result and result.classifications:
                        for classification_result in result.classifications:
                            for category in classification_result.categories:
                                if category.score >= threshold:
                                    # YAMNet uses 0.96s windows with 0.48s hop.
                                    # Category index corresponds to window number.
                                    # Note: MediaPipe doesn't directly provide window timing,
                                    # so we calculate it from the category index.
                                    window_index = getattr(category, 'index', 0)
                                    window_start = window_index * YAMNET_HOP_SECONDS
                                    window_end = window_start + YAMNET_WINDOW_SECONDS

                                    # Map YAMNet's 521 class indices to Seal labels.
                                    # For now, use the category name directly (should be mapped in real implementation).
                                    sound_id = category.category_name.lower().replace(" ", "_")

                                    events.append(ClassificationEvent(
                                        clip_id=clip_id,
                                        engine="yamnet",
                                        model="yamnet-1",
                                        sound_id=sound_id,
                                        confidence=float(category.score),
                                        window_start_s=window_start,
                                        window_end_s=window_end,
                                        threshold=threshold,
                                        window_seconds=YAMNET_WINDOW_SECONDS,
                                        hop_seconds=YAMNET_HOP_SECONDS,
                                    ))
                except Exception as e:
                    print(f"WARNING: clip {clip_id}: classification failed: {e}")
                    errors += 1
                    continue

            except json.JSONDecodeError as e:
                print(f"WARNING: manifest line {line_no}: malformed JSON, skipping")
                errors += 1
                continue

    # Write results.
    out_file.parent.mkdir(parents=True, exist_ok=True)
    with open(out_file, "w") as f:
        for event in events:
            f.write(json.dumps(asdict(event)) + "\n")

    print(f"YAMNet: processed {line_no} clips, {len(events)} events, {errors} errors -> {out_file}")
    return 1 if errors > 0 else 0


def main() -> int:
    import argparse
    p = argparse.ArgumentParser(prog="yamnet", description="Run YAMNet audio classifier over manifest")
    p.add_argument("--manifest", type=Path, required=True, help="manifest.jsonl file")
    p.add_argument("--model", type=Path, help="path to yamnet .tflite model")
    p.add_argument("--out", type=Path, required=True, help="output JSONL file for results")
    p.add_argument("--threshold", type=float, default=0.65, help="confidence threshold (0–1)")

    args = p.parse_args()
    return run_yamnet(args.manifest, args.model, args.out, args.threshold)


if __name__ == "__main__":
    sys.exit(main())
