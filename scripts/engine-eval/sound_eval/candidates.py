"""How well Apple's classifier hears sounds Seal doesn't label yet (#388, docs/perf/sound-candidates-apple.md).

  python -m sound_eval.candidates fetch ROOT       # ROOT/src holds FSD50K's csv/json and ami.zip, ROOT/ami the meetings,
                                                   # <meeting>.<microphone>.wav, 16 kHz mono
  cd ROOT/wavs && KEEP=all apple-classify ../candidates.json 0 *.wav
                                                   # or split over processes: candidates-1.json, -2.json ...
  the same in ROOT/wavs-talk, into ROOT/talk.json (or talk-1.json ...)
  python -m sound_eval.candidates score ROOT OUT.json OUT.md

Same data, clip rule, threshold and repeat rule as the five sounds in #161 (data.py, score.py). Test clips are FSD50K's
own evaluation set; fire alarms also use its dev set, because only a few qualify and no threshold is picked for them.
"""
from __future__ import annotations

import concurrent.futures
import csv
import json
import math
import random
import re
import statistics
import sys
import urllib.request
import wave
import zipfile
from pathlib import Path

import numpy as np

from . import THRESHOLD
from .data import CLIPS_URL, LEAD_S, PER_LABEL, TAIL_S, is_open, laughs, to_16k
from .score import SLACK_S, captions, wilson

# Seal label -> (FSD50K classes that carry it, Apple's names for it). Apple's names were chosen from its list before
# any scoring. Every FSD50K clip carries its class's parents, so Dog covers Bark and Water_tap covers Sink_(filling).
CANDIDATES = {
    "crying": (["Crying_and_sobbing"], ["crying_sobbing", "baby_crying"]),
    "coughing": (["Cough"], ["cough"]),
    "sneezing": (["Sneeze"], ["sneeze"]),
    "cheering": (["Cheering"], ["cheering"]),
    "screaming": (["Screaming"], ["screaming"]),
    "dog": (["Dog"], ["dog", "dog_bark", "dog_bow_wow", "dog_growl", "dog_howl", "dog_whimper"]),
    "door_slam": (["Slam"], ["door_slam"]),
    "glass_breaking": (["Shatter"], ["glass_breaking"]),
    "microwave": (["Microwave_oven"], ["microwave_oven"]),
    "running_water": (["Water_tap_and_faucet"], ["water_tap_faucet", "sink_filling_washing", "bathtub_filling_washing"]),
    "siren": (["Siren"], ["siren", "police_siren", "ambulance_siren", "fire_engine_siren", "emergency_vehicle",
                          "civil_defense_siren"]),
    "car_horn": (["Vehicle_horn_and_car_horn_and_honking"], ["car_horn"]),
    "music": (["Music"], ["music"]),
    "crowd": (["Crowd"], ["crowd"]),
    "rain": (["Rain"], ["rain", "raindrop"]),
    "thunder": (["Thunder"], ["thunder", "thunderstorm"]),
    "smoke_alarm": ([], ["smoke_detector"]),
    "alarm_clock": ([], ["alarm_clock"]),
}
# FSD50K has one Alarm class, so these two are found by the uploader's title or tags, within that class.
BY_TITLE = {"smoke_alarm": r"(smoke|fire).?(alarm|detector)|alarm-fire", "alarm_clock": r"alarm.?clock|clock.?alarm"}
FIVE = {"laughter": ["Laughter"], "applause": ["Applause"], "doorbell": ["Doorbell"],
        "phone_ringing": ["Ringtone", "Telephone"], "knock": ["Knock"]}
OTHER_CLIPS = 200       # everyday clips that carry none of the sounds: every caption on them is wrong
ENOUGH = 25             # fewer test clips than this: too few to judge


MEETINGS = [f"{s}{x}" for s in ("EN2002", "ES2004", "IS1009", "TS3003") for x in "abcd"]     # AMI's test meetings
MICS = ("Mix-Headset", "Array1-01")      # worn microphones mixed; one on the table, nearest to a phone


def labels_of(classes: set[str], info: dict) -> list[str]:
    out = [x for x, (fsd, _) in CANDIDATES.items() if classes & set(fsd)]
    text = info["title"] + " " + " ".join(info["tags"])
    if "Alarm" in classes and "Siren" not in classes:
        out += [x for x, pattern in BY_TITLE.items() if re.search(pattern, text, re.I)]
    return out


def choose(src: Path) -> list[dict]:
    chosen = []
    for name in ("eval", "dev"):
        info = json.loads((src / f"{name}_clips_info_FSD50K.json").read_text())
        count, others = dict.fromkeys(CANDIDATES, 0), []
        for row in csv.DictReader(open(src / f"{name}.csv")):
            meta, classes = info[row["fname"]], set(row["labels"].split(","))
            if not is_open(meta["license"]):
                continue
            labels = labels_of(classes, meta)
            clip = {"clip": row["fname"], "set": name, "labels": labels, "classes": sorted(classes),
                    "title": meta["title"], "by": meta["uploader"], "licence": meta["license"]}
            wanted = labels if name == "eval" else [x for x in labels if x == "smoke_alarm"]
            if any(count[x] < PER_LABEL for x in wanted):
                chosen.append(clip)
                for x in wanted:
                    count[x] += 1
            elif name == "eval" and not labels and not classes & {c for v in FIVE.values() for c in v}:
                others.append(clip)
        chosen += random.Random(388).sample(others, min(OTHER_CLIPS, len(others)))
    return chosen


def coughs(archive: zipfile.ZipFile, meeting: str) -> list[tuple[float, float]]:
    out = []
    for name in archive.namelist():
        if re.fullmatch(rf"words/{meeting}\.[A-Z]\.words\.xml", name):
            for tag in re.findall(r"<vocalsound[^>]*>", archive.read(name).decode("latin-1")):
                at = dict(re.findall(r'(\w+)="([^"]*)"', tag))
                if at.get("type") == "cough" and "starttime" in at:
                    out.append((float(at["starttime"]), float(at.get("endtime", at["starttime"]))))
    return sorted(out)


def fetch(root: Path) -> None:
    clips = choose(root / "src")
    for d in ("orig", "wavs"):
        (root / d).mkdir(exist_ok=True)

    def one(c: dict) -> dict:
        orig, path = root / "orig" / f"{c['clip']}.wav", root / "wavs" / f"fsd-{c['clip']}.wav"
        if not orig.exists():
            part = orig.with_suffix(".part")
            urllib.request.urlretrieve(f"{CLIPS_URL}/{c['set']}/{c['clip']}.wav", part)
            part.rename(orig)
        return {**c, "file": path.name, "kind": "clip", "seconds": to_16k(orig, path, pad=True)}

    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        manifest = list(pool.map(one, clips))
    with zipfile.ZipFile(root / "src" / "ami.zip") as z:
        for m in MEETINGS:
            for mic in MICS:
                path = root / "wavs" / f"ami-{m}-{mic}.wav"
                manifest.append({"file": path.name, "kind": "meeting", "mic": mic, "meeting": m, "coughs": coughs(z, m),
                                 "laughs": laughs(z, m), "licence": "CC BY 4.0",
                                 "seconds": to_16k(root / "ami" / f"{m}.{mic}.wav", path, pad=False)})
    (root / "candidates-manifest.json").write_text(json.dumps(manifest, indent=1))
    mix(root, manifest)
    print(len(manifest), "files")


def read(path: Path) -> np.ndarray:
    with wave.open(str(path)) as w:
        assert (w.getframerate(), w.getnchannels(), w.getsampwidth()) == (16000, 1, 2), path
        return np.frombuffer(w.readframes(w.getnframes()), np.int16).astype(np.float64)


def over_talk(clip: np.ndarray, talk: np.ndarray) -> np.ndarray:
    """The padded clip with talk of the same loudness (RMS over the clip itself) under all of it."""
    core = clip[int(LEAD_S * 16000):len(clip) - int(TAIL_S * 16000)]
    rms = lambda x: math.sqrt(float(np.mean(x * x))) or 1.0  # noqa: E731
    out = clip + talk * rms(core) / rms(talk)
    return (out * min(1.0, 32000 / np.max(np.abs(out)))).astype(np.int16)


def mix(root: Path, manifest: list[dict]) -> None:
    rng = random.Random(388)
    meetings = [read(root / "wavs" / f["file"]) for f in manifest if f.get("mic") == MICS[0]]
    (root / "wavs-talk").mkdir(exist_ok=True)
    for f in manifest:
        if f["kind"] != "clip":
            continue
        clip = read(root / "wavs" / f["file"])
        while True:         # a stretch where somebody is talking: louder than that meeting's average
            m = rng.choice(meetings)
            at = rng.randrange(len(m) - len(clip))
            talk = m[at:at + len(clip)]
            if np.mean(talk * talk) >= np.mean(m * m):
                break
        with wave.open(str(root / "wavs-talk" / f["file"]), "wb") as w:
            w.setnchannels(1), w.setsampwidth(2), w.setframerate(16000)
            w.writeframes(over_talk(clip, talk).tobytes())


def near(t: float, window: float, marks: list) -> bool:
    return any(t - window - SLACK_S <= end and t + SLACK_S >= start for start, end in marks)


def evaluate(files: list[dict], result: dict, threshold: float) -> dict:
    """Per label: clips caught, clips of other sounds that show it wrongly, and captions in meetings by microphone.

    The labels are scored together, each with its own repeat rule, so one sound never hides another's caption."""
    rows = {}
    for label, (_, apple) in CANDIDATES.items():
        names = dict.fromkeys(apple, label)
        hit = total = wrong = others = 0
        wrong_on, meetings, lines = {}, {}, []
        for f in files:
            r = result[f["file"]]
            got = captions(r["rows"], names, threshold)
            if f["kind"] == "meeting":
                m = meetings.setdefault(f["mic"], {"captions": 0, "near_a_marked_cough": 0, "hours": 0.0})
                m["hours"] += f["seconds"] / 3600
                m["captions"] += len(got)
                m["near_a_marked_cough"] += sum(near(t, r["window"], f["coughs"]) for t, _ in got) if label == "coughing" else 0
            elif label in f["labels"]:
                total += 1
                hit += bool(got)
                if f["seconds"] >= 20 and got:
                    lines.append(len(got))
            else:
                others += 1
                if got:
                    wrong += 1
                    key = "/".join(f["labels"]) or "/".join(f["classes"][:3])
                    wrong_on[key] = wrong_on.get(key, 0) + 1
        rows[label] = {"hits": hit, "clips": total, "wrong_clips": wrong, "other_clips": others,
                       "wrong_on": dict(sorted(wrong_on.items(), key=lambda x: -x[1])[:8]), "meetings": meetings,
                       "median_lines_on_a_long_clip": statistics.median(lines) if lines else None, "long_clips": len(lines)}
    return rows


def lasting(rows: list, apple: list[str], threshold: float, windows: int) -> int:
    """How many times a sound starts, if it counts only after `windows` windows in a row (they step by 1.5 s)."""
    starts = run = 0
    for _, scores in rows:
        run = run + 1 if any(scores.get(a, 0) >= threshold for a in apple) else 0
        starts += run == windows
    return starts


def music_by_length(files: list[dict], result: dict, threshold: float) -> dict:
    count = lambda f, n: lasting(result[f["file"]]["rows"], CANDIDATES["music"][1], threshold, n)  # noqa: E731
    clips = [f for f in files if f["kind"] == "clip"]
    music, others = ([f for f in clips if ("music" in f["labels"]) == want] for want in (True, False))
    hours = sum(f["seconds"] for f in files if f.get("mic") == MICS[0]) / 3600
    return {n: {"hits": sum(count(f, n) > 0 for f in music), "clips": len(music), "wrong_clips": sum(count(f, n) > 0 for f in others),
                "other_clips": len(others), "per_hour": {m: round(sum(count(f, n) for f in files if f.get("mic") == m) / hours, 2) for m in MICS}}
            for n in (1, 2, 3, 4)}


def main(root: Path, out_json: Path, out_md: Path) -> None:
    manifest = json.loads((root / "candidates-manifest.json").read_text())
    load = lambda name: {Path(k).name: v for f in sorted(root.glob(f"{name}*.json")) if f.name != "candidates-manifest.json"  # noqa: E731
                         for k, v in json.loads(f.read_text()).items()}
    result, talk = load("candidates"), load("talk")
    runs = {str(t): evaluate(manifest, result, t) for t in (0.4, THRESHOLD, 0.8)}
    clips = [f for f in manifest if f["kind"] == "clip"]
    runs["0.65, over talk"] = evaluate(clips, talk, THRESHOLD)
    keep = ("clip", "set", "labels", "by", "licence", "meeting", "mic")
    listed = ",\n".join(json.dumps({k: f[k] for k in keep if k in f}, ensure_ascii=False) for f in manifest)
    out_json.write_text(json.dumps({"apple_names": {k: v[1] for k, v in CANDIDATES.items()}, "thresholds": runs,
                                    "music_only_after_n_windows": music_by_length(manifest, result, THRESHOLD)}, indent=1)[:-2]
                        + ',\n "files": [\n' + listed + "\n]}\n")
    md = []
    for t, rows in runs.items():
        md += [f"\nThreshold {t}", "", "| Sound | Caught | Rate (95%) | Wrong on other clips | Meeting captions per hour, headset mix | far microphone |",
               "|---|---:|---|---:|---:|---:|"]
        for label, e in sorted(rows.items(), key=lambda x: -x[1]["hits"] / max(1, x[1]["clips"])):
            lo, hi = wilson(e["hits"], e["clips"])
            rate = [f"{e['meetings'][m]['captions'] / e['meetings'][m]['hours']:.1f}" if e["meetings"] else "" for m in MICS]
            md.append(f"| {label.replace('_', ' ')}{'' if e['clips'] >= ENOUGH else ' (too few)'} | {e['hits']}/{e['clips']} | "
                      f"{100 * e['hits'] / max(1, e['clips']):.0f}% ({100 * lo:.0f}–{100 * hi:.0f}%) | "
                      f"{e['wrong_clips']}/{e['other_clips']} | {rate[0]} | {rate[1]} |")
    out_md.write_text("\n".join(md) + "\n")
    print(out_md.read_text())


if __name__ == "__main__":
    if sys.argv[1] == "fetch":
        fetch(Path(sys.argv[2]))
    else:
        main(*(Path(a) for a in sys.argv[2:5]))
