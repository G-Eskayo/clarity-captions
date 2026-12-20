"""#342: can a small open Russian model match Parakeet? One table, every build on the same FLEURS ru clips.

    python -m edacc_eval.ru_small --shard <shard dir> --results <dir> --models <dir> --out <md> --json-out <json>
        [--builds <Core ML builds dir>]

The owner's bar, against Parakeet *on the same runtime* (Core ML against Core ML, ONNX against ONNX): the 95% WER
intervals overlap (PR #338), and the paired difference is at most 1.0 point at the top of its 95% interval (2026-12-19,
after a model 1.3 points worse passed on overlap alone). The clip set is checked against the manifest: a build with any clip missing is listed as incomplete and never judged. O(builds x resamples x sentences).
"""
from __future__ import annotations

import argparse
import json
import random
from pathlib import Path

from .europe import paired_difference
from .normalize import normalize
from .results import load_results
from .shards import read_manifest
from .wer import align_counts, char_counts

PARAKEET = {"coreml": "ultra-pal6", "onnx": "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8"}
MAX_WORSE = 0.01  # WER, upper end of the paired 95% interval
APPLE = "DictationTranscriber ru-RU"
MODELS = {"vosk-big": "Vosk big", "vosk-small": "Vosk small", "vosk-small-streaming": "Vosk small, streaming"}


def label(model: str) -> tuple[str, str]:
    """(display name, runtime) of a result line's model field."""
    if model == PARAKEET["coreml"]:
        return "Parakeet Ultra, 6-bit (ships)", "coreml"
    if model == PARAKEET["onnx"]:
        return "Parakeet v3, int8", "onnx"
    if model == APPLE:
        return "Apple DictationTranscriber", "apple"
    for key in sorted(MODELS, key=len, reverse=True):
        for runtime in ("coreml", "onnx"):
            prefix = f"{key}-ru-{runtime}-"
            if model.startswith(prefix):
                return f"{MODELS[key]}, {model[len(prefix):]}", runtime
    raise ValueError(f"unknown model {model!r}")


def counts(hyps: dict, clips: dict, counter) -> dict:
    """clip -> hypothesis to sentence group -> (errors, reference units)."""
    out: dict = {}
    for c, hyp in hyps.items():
        k = counter(normalize(clips[c]["reference"], "ru"), normalize(hyp, "ru"))
        g = clips[c].get("group") or c
        e, n = out.get(g, (0, 0))
        out[g] = (e + k.errors, n + k.n)
    return out


def interval(groups: dict, n_boot: int = 1000, seed: int = 342) -> tuple[float, float, float]:
    """Pooled rate with a 95% percentile interval from resampling sentences."""
    keys = sorted(groups)
    rate = lambda ks: sum(groups[k][0] for k in ks) / sum(groups[k][1] for k in ks)  # noqa: E731
    rng = random.Random(seed)
    s = sorted(rate([keys[rng.randrange(len(keys))] for _ in keys]) for _ in range(n_boot))
    return rate(keys), s[int(0.025 * n_boot)], s[int(0.975 * n_boot) - 1]


def overlaps(a: tuple, b: tuple) -> bool:
    return a[1] <= b[2] and b[1] <= a[2]


def score(manifest: list[dict], rows: list[dict]) -> dict:
    clips = {m["clip_id"]: m for m in manifest}
    by: dict = {}
    for r in rows:
        if r["clip_id"] in clips:
            by.setdefault(r["model"], {}).setdefault(r["clip_id"], r)
    table, incomplete, wer_groups = {}, {}, {}
    for model, rs in sorted(by.items()):
        name, runtime = label(model)
        if len(rs) < len(clips):
            incomplete[model] = len(rs)
            continue
        hyps = {c: r["hypothesis"] for c, r in rs.items()}
        wer_groups[model] = counts(hyps, clips, align_counts)
        proc = sum(r["processing_seconds"] for r in rs.values())
        table[model] = {"name": name, "runtime": runtime, "wer": interval(wer_groups[model]),
                        "cer": interval(counts(hyps, clips, char_counts)),
                        "empty": sum(not normalize(h, "ru") for h in hyps.values()),
                        "x_realtime": sum(r["audio_seconds"] for r in rs.values()) / proc if proc else None}
    for model, t in table.items():
        ref = PARAKEET.get(t["runtime"])
        t["minus_parakeet"] = t["passes"] = t["minus_apple"] = None
        if ref in table and ref != model:
            t["minus_parakeet"] = paired_difference(wer_groups[model], wer_groups[ref])
            t["passes"] = overlaps(t["wer"], table[ref]["wer"]) and t["minus_parakeet"][2] <= MAX_WORSE
        if APPLE in table and model != APPLE:
            t["minus_apple"] = paired_difference(wer_groups[model], wer_groups[APPLE])
    return {"clips": len(clips), "sentences": len({m.get("group") for m in manifest}), "table": table,
            "incomplete": incomplete}


def _size(model: str, models: Path | None, builds: Path | None) -> int | None:
    """Encoder + decoder + joiner bytes of a Vosk build."""
    for key in sorted(MODELS, key=len, reverse=True):
        if model.startswith(f"{key}-ru-onnx-") and models:
            suffix = ".int8.onnx" if model.endswith("int8") else ".onnx"
            return sum((Path(models) / key / f"{p}{suffix}").stat().st_size for p in ("encoder", "decoder", "joiner"))
        if model.startswith(f"{key}-ru-coreml-") and builds:
            f = Path(builds) / key / model.rsplit("-", 1)[1] / "sizes.json"
            return sum(json.loads(f.read_text()).values()) if f.exists() else None
    return None


def render(res: dict) -> str:
    pct = lambda t: f"{100 * t[0]:.1f}% ({100 * t[1]:.1f}–{100 * t[2]:.1f})"  # noqa: E731
    gap = lambda t: "–" if t is None else f"{100 * t[0]:+.1f} ({100 * t[1]:+.1f} to {100 * t[2]:+.1f})"  # noqa: E731
    out = ["# Small open Russian models against Parakeet (FLEURS)", "",
           "Generated by `python -m edacc_eval.ru_small` (#342). Do not edit by hand.", "",
           f"{res['clips']} FLEURS ru test clips ({res['sentences']} sentences), every one without digits. WER and CER "
           "with 95% intervals; \"minus\" columns are paired WER differences in points (below 0 = fewer errors). "
           "**Bar (owner):** the interval overlaps Parakeet's on the same runtime, and the paired difference is at most "
           "1.0 point at the top of its interval. Read speech only.", "",
           "| Model | Runs on | Size | WER | CER | Minus Parakeet | Meets the bar | Minus Apple | Speed |",
           "|---|---|---:|---|---|---|---|---|---:|"]
    for t in sorted(res["table"].values(), key=lambda t: (t["runtime"], t["wer"][0])):
        size = f"{t['bytes'] / 1e6:.1f} MB" if t.get("bytes") else "–"
        ok = {None: "–", True: "**yes**", False: "no"}[t["passes"]]
        out.append(f"| {t['name']} | {t['runtime']} | {size} | {pct(t['wer'])} | {pct(t['cer'])} | "
                   f"{gap(t['minus_parakeet'])} | {ok} | {gap(t['minus_apple'])} | {t['x_realtime']:.0f}× |")
    if res["incomplete"]:
        out += ["", "Not judged, clips missing: " +
                ", ".join(f"`{m}` ({n}/{res['clips']})" for m, n in res["incomplete"].items()) + "."]
    return "\n".join(out) + "\n"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    for a in ("--shard", "--results", "--out"):
        ap.add_argument(a, type=Path, required=True)
    for a in ("--models", "--builds", "--json-out"):
        ap.add_argument(a, type=Path)
    a = ap.parse_args(argv)
    rows, _ = load_results(sorted(a.results.glob("*.jsonl")))
    res = score(read_manifest(a.shard), rows)
    for m, t in res["table"].items():
        t["bytes"] = _size(m, a.models, a.builds)
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text(render(res), encoding="utf-8")
    if a.json_out:
        a.json_out.write_text(json.dumps(res, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(render(res))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
