"""Scores classifier output the way the app would show it, and writes the tables (#161).

  python -m sound_eval.score ROOT OUT.json OUT.md

A clip is a hit when its sound is captioned at least once. In meetings every caption is a false alarm, except laughter
within a window of a laugh AMI's annotators marked. Thresholds are picked on the dev files and reported on the test
files.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

from . import DEBOUNCE_S, LABELS, THRESHOLD, mapping

RUNS = [("Apple, 3 s windows (the app)", "apple", "apple-3.json"),
        ("Apple, 0.975 s windows", "apple", "apple-0.975.json"),
        ("YAMNet, 0.975 s windows", "yamnet", "yamnet.json")]
STEPS = [round(0.05 * i, 2) for i in range(1, 20)]
FALSE_ALARMS_OK = 1.0       # per hour, for picking a threshold: a wrong sound line an hour is the most we'd accept
SLACK_S = 1.0               # annotators' laugh times are hand-marked


def captions(rows: list, names: dict[str, str], threshold: float) -> list[tuple[float, str]]:
    """SoundLabelDetector: the threshold, then the same sound again within 3 s is dropped. (time, label)."""
    out, last = [], None
    for t, scores in rows:
        for name, confidence in sorted(scores.items(), key=lambda x: -x[1]):
            label = names.get(name)
            if label is None or confidence < threshold or (last and last[1] == label and t - last[0] < DEBOUNCE_S):
                continue
            last = (t, label)
            out.append(last)
    return out


def is_real_laugh(t: float, window: float, laughs: list) -> bool:
    return any(t - window - SLACK_S <= end and t + SLACK_S >= start for start, end in laughs)


def wilson(k: int, n: int) -> tuple[float, float]:
    if n == 0:
        return (0.0, 1.0)
    z, p = 1.96, k / n
    mid, half = (p + z * z / (2 * n)), z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))
    return (max(0.0, (mid - half) / (1 + z * z / n)), min(1.0, (mid + half) / (1 + z * z / n)))


def evaluate(files: list[dict], result: dict, names: dict[str, str], threshold: float) -> dict:
    hits, total, false = (dict.fromkeys(LABELS, 0) for _ in range(3))
    wrong = laughs_shown = 0
    hours = 0.0
    for f in files:
        r = result[f["file"]]           # a file the classifier skipped is an error, never a miss
        got = captions(r["rows"], names, threshold)
        if f["kind"] == "clip":
            shown = {label for _, label in got}
            for label in f["labels"]:
                total[label] += 1
                hits[label] += label in shown
            wrong += bool(shown - set(f["labels"]))
        else:
            hours += f["seconds"] / 3600
            for t, label in got:
                if label == "laughter" and is_real_laugh(t, r["window"], f["laughs"]):
                    laughs_shown += 1
                else:
                    false[label] += 1
    return {"threshold": threshold, "hits": hits, "clips": total, "false_alarms": false, "hours": round(hours, 3),
            "false_per_hour": sum(false.values()) / hours if hours else None, "real_laughs_shown": laughs_shown,
            "clips_with_a_wrong_label": wrong}


def mean_recall(e: dict) -> float:
    """Each sound counts the same, however many clips it has."""
    return sum(e["hits"][x] / e["clips"][x] for x in LABELS) / len(LABELS)


def paired_difference(files: list[dict], a, b, draws: int = 2000) -> tuple[float, float, float]:
    """Mean recall of b minus a, with a 95% bootstrap over the clips. a, b = (result, names, threshold)."""
    by_label = {x: [] for x in LABELS}
    for f in files:
        if f["kind"] == "clip":
            shown = [{label for _, label in captions(r[f["file"]]["rows"], n, t)} for r, n, t in (a, b)]
            for x in f["labels"]:
                by_label[x].append((x in shown[1]) - (x in shown[0]))
    rng = random.Random(161)
    mean = lambda pick: sum(sum(pick(v)) / len(v) for v in by_label.values()) / len(LABELS)  # noqa: E731
    d = sorted(mean(lambda v: rng.choices(v, k=len(v))) for _ in range(draws))
    return mean(lambda v: v), d[int(0.025 * draws)], d[int(0.975 * draws) - 1]


def best_threshold(files: list[dict], result: dict, names: dict[str, str]) -> float:
    ok = [e for e in (evaluate(files, result, names, t) for t in STEPS) if e["false_per_hour"] <= FALSE_ALARMS_OK]
    return max(ok, key=lambda e: (mean_recall(e), e["threshold"]))["threshold"] if ok else STEPS[-1]


def main(root: Path, out_json: Path, out_md: Path) -> None:
    manifest = json.loads((root / "manifest.json").read_text())
    split = {s: [f for f in manifest if f["split"] == s] for s in ("dev", "test")}
    runs, app = [], None
    for title, engine, file in RUNS:
        result = json.loads((root / file).read_text())
        for width in ("exact", "wide"):
            names = mapping(engine, width)
            tuned = best_threshold(split["dev"], result, names)
            for how, t in (("0.65", THRESHOLD), ("tuned", tuned)):
                app = app or (result, names, t)     # the first run is the app as it is
                runs.append({"run": title, "names": width, "how": how, **evaluate(split["test"], result, names, t),
                             "minus_app": paired_difference(split["test"], app, (result, names, t))})
    out_json.write_text(json.dumps({"runs": runs, "files": [
        {k: v for k, v in f.items() if k != "file"} for f in manifest]}, indent=1))

    def cell(e, x):
        lo, hi = wilson(e["hits"][x], e["clips"][x])
        return f"{e['hits'][x]}/{e['clips'][x]} ({100 * lo:.0f}–{100 * hi:.0f}%)"
    lines = ["| Classifier | Names | Threshold | " + " | ".join(x.replace("_", " ") for x in LABELS)
             + " | Mean | Minus the app (95%) | Clips with a wrong label | False alarms per hour of meeting | Real laughs shown |",
             "|---|---|---|" + "---|" * len(LABELS) + "---:|---|---:|---|---:|"]
    for e in runs:
        kinds = ", ".join(f"{v} {k.replace('_', ' ')}" for k, v in e["false_alarms"].items() if v) or "none"
        diff = "the app" if e is runs[0] else "{:+.0f} ({:+.0f} to {:+.0f})".format(*(100 * x for x in e["minus_app"]))
        lines.append(f"| {e['run']} | {e['names']} | {e['threshold']:.2f}{' (picked on dev)' if e['how'] == 'tuned' else ''} | "
                     + " | ".join(cell(e, x) for x in LABELS)
                     + f" | {100 * mean_recall(e):.0f}% | {diff} | {e['clips_with_a_wrong_label']} | {e['false_per_hour']:.1f} ({kinds}) "
                       f"| {e['real_laughs_shown']} |")
    out_md.write_text("\n".join(lines) + "\n")
    print(out_md.read_text())


if __name__ == "__main__":
    main(*(Path(a).expanduser() for a in sys.argv[1:4]))
