"""The test audio: FSD50K clips for each sound, AMI meetings for false alarms. All 16 kHz mono WAV.

  python -m sound_eval.data ROOT      # ROOT/src holds FSD50K's csv/json, ami.zip; ROOT/ami the Mix-Headset WAVs

FSD50K audio comes from Freesound and AudioSet's (YAMNet's training set) from YouTube, so the recordings don't
overlap by source; a sound posted to both sites can't be ruled out. Only clips marked CC0 or CC BY are used.
"""
from __future__ import annotations

import csv
import json
import re
import subprocess
import sys
import urllib.request
import wave
import zipfile
from pathlib import Path

CLIPS_URL = "https://huggingface.co/datasets/Fhrozen/FSD50k/resolve/main/clips"
FSD_CLASS = {"Laughter": "laughter", "Applause": "applause", "Doorbell": "doorbell", "Ringtone": "phone_ringing",
             "Knock": "knock"}
OPEN_LICENCES = ("/publicdomain/zero/", "/licenses/by/")
PER_LABEL = 60
MEETINGS = {"dev": ["ES2011a", "IS1008a", "TS3004a"], "test": ["ES2004a", "IS1009a", "TS3003a", "EN2002a"]}
LEAD_S, TAIL_S = 1.0, 3.0    # silence around a clip: in the app a short knock still fills a whole window


def is_open(licence: str) -> bool:
    return any(x in licence for x in OPEN_LICENCES)


def pick(rows: list[dict], info: dict, per_label: int = PER_LABEL) -> dict[str, list[str]]:
    """Clip id -> the Seal labels it carries; the first `per_label` openly licensed clips of each, in file order."""
    chosen: dict[str, list[str]] = {}
    count = dict.fromkeys(FSD_CLASS.values(), 0)
    for row in rows:
        labels = [FSD_CLASS[c] for c in row["labels"].split(",") if c in FSD_CLASS]
        if labels and is_open(info[row["fname"]]["license"]) and any(count[x] < per_label for x in labels):
            chosen[row["fname"]] = labels
            for x in labels:
                count[x] += 1
    return chosen


def laughs(archive: zipfile.ZipFile, meeting: str) -> list[tuple[float, float]]:
    """Every laugh the AMI annotators marked, any speaker, as (start, end)."""
    out = []
    for name in archive.namelist():
        if re.fullmatch(rf"words/{meeting}\.[A-Z]\.words\.xml", name):
            for tag in re.findall(r"<vocalsound[^>]*>", archive.read(name).decode("latin-1")):
                at = dict(re.findall(r'(\w+)="([^"]*)"', tag))
                if at.get("type") == "laugh" and "starttime" in at:
                    out.append((float(at["starttime"]), float(at.get("endtime", at["starttime"]))))
    return sorted(out)


def to_16k(src: Path, dst: Path, pad: bool) -> float:
    """Converts with macOS afconvert, optionally pads with silence. Returns the length in seconds."""
    raw = dst.with_suffix(".raw.wav")
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", str(src), str(raw)], check=True)
    with wave.open(str(raw)) as w:
        frames = w.readframes(w.getnframes())
    raw.unlink()
    if pad:
        frames = bytes(int(LEAD_S * 16000) * 2) + frames + bytes(int(TAIL_S * 16000) * 2)
    with wave.open(str(dst), "wb") as w:
        w.setnchannels(1), w.setsampwidth(2), w.setframerate(16000)
        w.writeframes(frames)
    return len(frames) / 32000


def build(root: Path) -> None:
    src, wavs = root / "src", root / "wavs"
    (root / "orig").mkdir(exist_ok=True), wavs.mkdir(exist_ok=True)
    manifest = []
    for split, name in (("dev", "dev"), ("test", "eval")):      # FSD50K's own dev and eval sets
        info = json.loads((src / f"{name}_clips_info_FSD50K.json").read_text())
        rows = list(csv.DictReader(open(src / f"{name}.csv")))
        for clip, labels in pick(rows, info).items():
            orig = root / "orig" / f"{clip}.wav"
            if not orig.exists():
                urllib.request.urlretrieve(f"{CLIPS_URL}/{name}/{clip}.wav", orig)
            path = wavs / f"fsd-{clip}.wav"
            manifest.append({"file": str(path), "kind": "clip", "split": split, "labels": labels,
                             "seconds": to_16k(orig, path, pad=True), "source": f"freesound.org/s/{clip}",
                             "by": info[clip]["uploader"], "licence": info[clip]["license"]})
    with zipfile.ZipFile(src / "ami.zip") as z:
        for split, meetings in MEETINGS.items():
            for m in meetings:
                path = wavs / f"ami-{m}.wav"
                manifest.append({"file": str(path), "kind": "meeting", "split": split, "laughs": laughs(z, m),
                                 "seconds": to_16k(root / "ami" / f"{m}.Mix-Headset.wav", path, pad=False),
                                 "source": f"AMI {m}", "licence": "CC BY 4.0"})
    (root / "manifest.json").write_text(json.dumps(manifest, indent=1))
    print(f"{len(manifest)} files")


if __name__ == "__main__":
    build(Path(sys.argv[1]).expanduser())
