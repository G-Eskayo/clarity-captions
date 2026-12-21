"""Scores live-replay.swift's captions (#394, docs/perf/sound-captions-live.md).

  python3 score_live.py ROOT OUT.json

ROOT holds candidates-manifest.json (scripts/engine-eval/sound_eval/candidates.py), long/manifest.json (long_mixes.py) and
live-replay's live-clips-*.json, live-meet-*.json and live-long-*.json.
"""
import collections, glob, json, statistics, sys

root, out = sys.argv[1:3]
load = lambda name: {k: v for f in glob.glob(f"{root}/live-{name}-*.json") for k, v in json.load(open(f)).items()}
LABEL = {"music": "music", "thunder": "thunder", "dog": "dogBarking", "crying": "crying", "glass_breaking": "glassBreaking",
         "running_water": "runningWater", "coughing": "coughing", "sneezing": "sneezing"}
STOP = {k: k + "Stops" for k in ("music", "crying", "runningWater")}
files = json.load(open(f"{root}/candidates-manifest.json"))
got, res = load("clips") | load("meet"), {"clips": {}, "meetings": {}, "long": {}}

for name, kind in LABEL.items():
    r = dict(caught=0, clips=0, wrong=0, others=0)
    for f in files:
        if f["kind"] == "clip":
            hit, mine = any(k == kind for _, k in got[f["file"]]), name in f["labels"]
            r["clips" if mine else "others"] += 1
            r["caught" if mine else "wrong"] += hit
    res["clips"][kind] = r

for mic in ("Mix-Headset", "Array1-01"):
    n, hours = collections.Counter(), 0
    for f in files:
        if f.get("mic") == mic:
            hours += f["seconds"] / 3600
            n.update(k for _, k in got[f["file"]])
            n["coughing, near a marked cough"] += sum(k == "coughing" and any(a - 1 <= t and t - 4 <= b for a, b in f["coughs"]) for t, k in got[f["file"]])
    res["meetings"][mic] = {"hours": round(hours, 2), **dict(sorted(n.items()))}

# 0-60 s the sound alone, 60-120 s with equally loud talk over it, 120-180 s only talk.
long, live = json.load(open(f"{root}/long/manifest.json")), load("long")
for half in ("dev", "test"):
    for name in dict.fromkeys(z["label"] for z in long):
        kind, r, delay = LABEL[name], collections.Counter(), []
        for z in long:
            if (z["label"], z["half"]) != (name, half):
                continue
            rows = live[z["file"]]
            starts = [t for t, k in rows if k == kind and t <= 120]
            stops = [t for t, k in rows if k == STOP.get(kind)]
            r["files"] += 1
            r["shown"] += bool(starts)
            r["start lines while it plays"] += len(starts)
            r["start lines after it ended"] += sum(t > 123 for t, k in rows if k == kind)
            if kind in STOP:
                r["false stops alone"] += sum(t <= 60 for t in stops)
                r["false stops under talk"] += sum(60 < t <= 120 for t in stops)
                right = [t - 120 for t in stops if t > 120]
                r["stopped after it ended"] += bool(right)
                delay += right[:1]
        res["long"][f"{kind}, {half}"] = {**r, **({"median seconds to the stop line": statistics.median(delay)} if delay else {})}
json.dump(res, open(out, "w"), indent=1)
print(json.dumps(res, indent=1))
