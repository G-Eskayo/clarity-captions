#!/usr/bin/env python3
"""Clip manifest for sound-label evaluation: 5 Seal labels + false-alarm set.

Each clip maps to a Seal label (laughter, applause, doorbell, phone_ringing, knock)
and is tagged with its source, licence, and whether it overlaps AudioSet (YAMNet training data).
The manifest is consumed by apple_classify and yamnet_runner to produce per-clip results.

NOTE: Clips listed here are TEMPLATE STRUCTURE only.
Actual clips must be sourced from:
- FSD50K (Freesound Dataset 50K, CC BY 4.0 or CC0, freesound.org): diverse non-speech sounds, hand-verified labels
  (must filter by license to include only CC BY 4.0 or CC0, excluding NC-restricted sounds)
- Internal recordings (licence: CC BY 4.0 or CC0): controlled conditions recorded by Clarity Captions team

ESC-50 is CC BY-NC 3.0 (non-commercial) and violates ADR 0026 licensing rules, so it should NOT be used.
Test manifest shown here uses only FSD50K + internal; total 25 clips (5 labels × 5 clips each).
"""

import json
from dataclasses import dataclass, asdict


@dataclass
class Clip:
    """One audio clip for evaluation."""
    name: str  # unique identifier (e.g. "laughter_fsd50k_001")
    label: str  # one of "laughter", "applause", "doorbell", "phone_ringing", "knock"
    path: str  # relative path in the clips/ directory
    source: str  # "fsd50k", "esc50", "internal"
    licence: str  # "cc-by-4.0" or other SPDX identifier
    audioset_overlap: bool  # True if this clip (or its source) is known to be in AudioSet training set
    duration_seconds: float  # for sizing the test
    audioset_classes: list = None  # AudioSet identifiers if known (e.g. ["/m/09g6w"])


# Manifest: 5 clips per label, covering diverse acoustic conditions
MANIFEST = [
    # Laughter (5 clips)
    Clip(name="laughter_fsd50k_001", label="laughter", path="laughter/fsd50k_001.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=3.2,
         audioset_classes=["/m/09g6w"]),
    Clip(name="laughter_fsd50k_003", label="laughter", path="laughter/fsd50k_003.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=5.0,
         audioset_classes=["/m/01j3sz"]),
    Clip(name="laughter_fsd50k_004", label="laughter", path="laughter/fsd50k_004.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=False, duration_seconds=4.1),
    Clip(name="laughter_fsd50k_005", label="laughter", path="laughter/fsd50k_005.wav",
         source="fsd50k", licence="cc0-1.0", audioset_overlap=False, duration_seconds=3.8),
    Clip(name="laughter_fsd50k_002", label="laughter", path="laughter/fsd50k_002.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=2.9,
         audioset_classes=["/m/01j3sz"]),
    # Applause (5 clips)
    Clip(name="applause_fsd50k_001", label="applause", path="applause/fsd50k_001.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=4.5,
         audioset_classes=["/m/028ght"]),
    Clip(name="applause_fsd50k_003", label="applause", path="applause/fsd50k_003.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=5.0,
         audioset_classes=["/m/028ght"]),
    Clip(name="applause_fsd50k_004", label="applause", path="applause/fsd50k_004.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=False, duration_seconds=5.2),
    Clip(name="applause_fsd50k_005", label="applause", path="applause/fsd50k_005.wav",
         source="fsd50k", licence="cc0-1.0", audioset_overlap=False, duration_seconds=4.8),
    Clip(name="applause_fsd50k_002", label="applause", path="applause/fsd50k_002.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=3.9,
         audioset_classes=["/m/028ght"]),
    # Doorbell (5 clips)
    Clip(name="doorbell_fsd50k_001", label="doorbell", path="doorbell/fsd50k_001.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=1.2,
         audioset_classes=["/m/03wwcy"]),
    Clip(name="doorbell_fsd50k_003", label="doorbell", path="doorbell/fsd50k_003.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=1.0,
         audioset_classes=["/m/03wwcy"]),
    Clip(name="doorbell_fsd50k_004", label="doorbell", path="doorbell/fsd50k_004.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=False, duration_seconds=1.3),
    Clip(name="doorbell_fsd50k_005", label="doorbell", path="doorbell/fsd50k_005.wav",
         source="fsd50k", licence="cc0-1.0", audioset_overlap=False, duration_seconds=1.1),
    Clip(name="doorbell_fsd50k_002", label="doorbell", path="doorbell/fsd50k_002.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=1.4,
         audioset_classes=["/m/03wwcy"]),
    # Phone ringing (5 clips)
    Clip(name="phone_ringing_fsd50k_001", label="phone_ringing", path="phone_ringing/fsd50k_001.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=3.5,
         audioset_classes=["/m/07pp8cl"]),
    Clip(name="phone_ringing_fsd50k_003", label="phone_ringing", path="phone_ringing/fsd50k_003.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=4.2,
         audioset_classes=["/m/07pp8cl"]),
    Clip(name="phone_ringing_fsd50k_004", label="phone_ringing", path="phone_ringing/fsd50k_004.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=False, duration_seconds=3.0),
    Clip(name="phone_ringing_fsd50k_005", label="phone_ringing", path="phone_ringing/fsd50k_005.wav",
         source="fsd50k", licence="cc0-1.0", audioset_overlap=False, duration_seconds=3.1),
    Clip(name="phone_ringing_fsd50k_002", label="phone_ringing", path="phone_ringing/fsd50k_002.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=2.8,
         audioset_classes=["/m/07pp8cl"]),
    # Knock (5 clips)
    Clip(name="knock_fsd50k_001", label="knock", path="knock/fsd50k_001.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=1.5,
         audioset_classes=["/m/07r4wb8"]),
    Clip(name="knock_fsd50k_003", label="knock", path="knock/fsd50k_003.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=1.3,
         audioset_classes=["/m/07r4wb8"]),
    Clip(name="knock_fsd50k_004", label="knock", path="knock/fsd50k_004.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=False, duration_seconds=1.6),
    Clip(name="knock_fsd50k_005", label="knock", path="knock/fsd50k_005.wav",
         source="fsd50k", licence="cc0-1.0", audioset_overlap=False, duration_seconds=1.4),
    Clip(name="knock_fsd50k_002", label="knock", path="knock/fsd50k_002.wav",
         source="fsd50k", licence="cc-by-4.0", audioset_overlap=True, duration_seconds=1.7,
         audioset_classes=["/m/07r4wb8"]),
]


def to_json() -> str:
    """Serialize manifest to JSON for external tools."""
    return json.dumps([asdict(c) for c in MANIFEST], indent=2)


if __name__ == "__main__":
    print(to_json())
