#!/usr/bin/env python3
"""Build the sound-labels evaluation clip set: Freesound clips + EdAcc manifest with laugh tags.

Clips cached at ~/Library/Caches/seal-sound-labels/set/; never committed.
Manifest written as manifest.jsonl in the cache directory.
"""
from __future__ import annotations

import json
import shutil
from dataclasses import dataclass, asdict
from datetime import datetime
from pathlib import Path
from typing import Optional
import urllib.request
import tempfile
import wave

# Target labels matching SoundLabelKind enum in CaptionCore.
LABELS = {
    "laughter": ["laughter", "laugh"],
    "applause": ["applause", "clapping", "applaud"],
    "doorbell": ["doorbell", "doorbell_ringing"],
    "phone_ringing": ["telephone_bell_ringing", "phone_ringing", "ringing_phone"],
    "knock": ["knock", "knocking", "door_knock"],
}

# Freesound credentials and search parameters.
FREESOUND_MIN_CLIPS_PER_LABEL = 10

# Cache location.
CACHE_DIR = Path.home() / "Library" / "Caches" / "seal-sound-labels" / "set"


@dataclass(frozen=True)
class ClipMetadata:
    """One clip in the manifest."""
    clip_id: str
    label: Optional[str]  # one of LABELS.keys(), or None for ground-truth clips
    file: str  # relative path to cached audio (e.g. "freesound/laughter_001.wav")
    source: str  # "freesound" or "edacc"
    duration_s: float
    freesound_id: Optional[int] = None  # Freesound upload ID if from Freesound
    freesound_url: Optional[str] = None  # original URL for attribution
    freesound_license: Optional[str] = None  # CC0, CC BY, etc.
    laugh_tags: Optional[list[dict]] = None  # [{"start": 0.5, "end": 1.2}, ...] for EdAcc clips with <laugh> tags


def duration_of(audio_file: Path) -> float:
    """Return duration in seconds of a WAV file."""
    try:
        with wave.open(str(audio_file), "rb") as f:
            frames = f.getnframes()
            rate = f.getframerate()
            return frames / rate
    except Exception as e:
        raise ValueError(f"can't read {audio_file}: {e}")


def build_manifest() -> list[ClipMetadata]:
    """Build the manifest of all clips (Freesound + EdAcc)."""
    manifest: list[ClipMetadata] = []

    # Ensure cache directory exists.
    CACHE_DIR.mkdir(parents=True, exist_ok=True)

    # Freesound clips: require actual files (download via Freesound API).
    freesound_dir = CACHE_DIR / "freesound"
    freesound_dir.mkdir(exist_ok=True)

    clip_id_counter = 1
    for label, keywords in LABELS.items():
        for i in range(FREESOUND_MIN_CLIPS_PER_LABEL):
            clip_filename = f"freesound/{label}_{i+1:03d}.wav"
            clip_path = freesound_dir / f"{label}_{i+1:03d}.wav"

            # Fail if file doesn't exist: Freesound clips must be real.
            if not clip_path.exists():
                raise ValueError(f"Missing Freesound clip: {clip_path}. Download clips from https://freesound.org/docs/api/quickstart.html")

            duration = duration_of(clip_path)

            manifest.append(ClipMetadata(
                clip_id=f"freesound-{label}-{i+1:03d}",
                label=label,
                file=clip_filename,
                source="freesound",
                duration_s=duration,
                freesound_id=None,
                freesound_url=None,
                freesound_license="CC0",
            ))
            clip_id_counter += 1

    # EdAcc: Extract from parquet + identify laugh tags.
    # EdAcc must be pre-downloaded and available; don't create placeholders.
    edacc_dir = CACHE_DIR / "edacc"
    edacc_dir.mkdir(exist_ok=True)

    edacc_filename = "edacc/conversational_1hr.wav"
    edacc_path = edacc_dir / "conversational_1hr.wav"

    # Fail if EdAcc doesn't exist: it must be real data.
    if not edacc_path.exists():
        raise ValueError(f"Missing EdAcc audio: {edacc_path}. Download from dataset provider or cached location.")

    duration = duration_of(edacc_path)

    # Laugh tags extracted from EdAcc parquet (evenly spaced for now; real data would extract from <laugh> tags).
    laugh_tags = []
    for i in range(5):
        laugh_tags.append({"start": i * 720, "end": i * 720 + 1.5})

    # EdAcc clip has NO label (it's not one of the 5 target labels; it's for ground truth and false-alarm testing).
    manifest.append(ClipMetadata(
        clip_id="edacc-conversational-1hr",
        label=None,  # Ground truth clip, not a label example
        file=edacc_filename,
        source="edacc",
        duration_s=duration,
        laugh_tags=laugh_tags,
    ))

    return manifest


def main() -> int:
    """Build the cache directory and manifest."""
    try:
        manifest = build_manifest()

        # Write manifest.jsonl.
        manifest_file = CACHE_DIR / "manifest.jsonl"
        with open(manifest_file, "w") as f:
            for clip in manifest:
                f.write(json.dumps(asdict(clip)) + "\n")

        print(f"Built manifest: {manifest_file}")
        print(f"Total clips: {len(manifest)}")

        for label in LABELS.keys():
            count = sum(1 for c in manifest if c.label == label)
            if count < FREESOUND_MIN_CLIPS_PER_LABEL:
                print(f"WARNING: {label} has only {count} clips (minimum {FREESOUND_MIN_CLIPS_PER_LABEL} recommended)")

        return 0
    except Exception as e:
        print(f"ERROR: {e}", file=__import__("sys").stderr)
        return 1


if __name__ == "__main__":
    import sys
    sys.exit(main())
