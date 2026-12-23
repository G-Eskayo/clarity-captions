"""The #220 report: every Core ML build of the zipformer next to #217's sherpa-onnx int8 build and Apple, with sizes,
latency and the recommended build.

    python -m zipformer_coreml.report --shards <dir> --results <dir> --builds <dir> --latency <dir> --out <md>
        [--json-out <json>]

Scoring is #217's (`score_hebrew`: the #202 normaliser, strict CER and WER, 95% bootstrap over recordings). The rule
the owner set (2026-10-30): recommend the smallest build whose CER interval still overlaps the int8 build's, and still
beats Apple by a wide margin. Here that is, on both eval-d1 and eval-whatsapp: the CER intervals overlap int8's, the
build's upper CER bound is below Apple's lower bound, and its CER is at most half of Apple's.
"""
from __future__ import annotations

import argparse
import json
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Callable

from edacc_eval.hebrew import lenient_hebrew, normalize_he
from edacc_eval.normalize import normalize, strip_accents
from edacc_eval.report_hebrew import SET_NAMES, HebrewCell, _ci, _pct, score_hebrew
from edacc_eval.results import load_results


@dataclass(frozen=True)
class Profile:
    """One language's zipformer: its result labels, test sets, normaliser and the rule that picks a build."""
    language: str
    title: str
    design: str
    model_prefix: str                 # Core ML result lines are "<prefix>-<variant>"
    reference: str                    # the row every build must overlap (CER interval)
    reference_name: str
    reference_size: str
    baseline: str
    baseline_name: str
    sets: tuple
    set_names: dict = field(default_factory=dict)
    baseline_margin: bool = True      # Hebrew/Estonian: also well clear of baseline (owner, 2026-10-30); others compare to reference only
    normalizer: Callable = normalize_he
    lenient: Callable = lenient_hebrew
    extra_rows: tuple = ()            # (display name, label, size) shown under the builds

    def model_name(self, variant: str) -> str:
        return f"{self.model_prefix}-{variant}"


HEBREW = Profile("he", "Hebrew zipformer on Core ML: compressed builds (#220)", "docs/perf/hebrew-coreml-design.md",
                 "zipformer2-66m-he-coreml", "zipformer2-66m-streaming-he-int8",
                 "sherpa-onnx int8 (#217, what the owner compared)", "70.6 MB", "DictationTranscriber he-IL",
                 "Apple DictationTranscriber he-IL (#217)", ("eval-d1", "eval-whatsapp"))
# #319. The reference is the published ONNX in fp32 through sherpa-onnx: the conversion is checked against the
# export itself. Baseline (Apple) is reported, not part of the pick: by ADR 0032 a loss to baseline opens the work that beats it.
VIETNAMESE = Profile("vi", "Vietnamese gipformer on Core ML: compressed builds (#319)",
                     "docs/perf/vietnamese-coreml-design.md", "gipformer1.5-68m-vi-coreml",
                     "gipformer1.5-68m-vi-onnx-fp32", "ONNX fp32 through sherpa-onnx (reference)", "270.3 MB",
                     "DictationTranscriber vi-VN", "Apple DictationTranscriber vi-VN", ("vi_vn",),
                     {"vi_vn": "FLEURS vi (read speech)"}, baseline_margin=False,
                     normalizer=lambda t: normalize(t, "vi"), lenient=strip_accents,
                     extra_rows=(("ONNX int8 through sherpa-onnx (the Android build)", "gipformer1.5-68m-vi-onnx-int8",
                                  "73.2 MB"),))
# #366. TalTech streaming model for Estonian, baseline is Parakeet (no Apple on-device Estonian engine exists).
# The recommended build must overlap the Parakeet reference on all test sets and beat Parakeet by a margin.
ESTONIAN = Profile("et", "Estonian zipformer on Core ML: compressed builds (#366)",
                   "docs/perf/estonian-coreml-design.md", "zipformer-et-coreml",
                   "ultra-pal6", "Parakeet Ultra (#332, baseline)", "498.0 MB",
                   "ultra-pal6", "Parakeet Ultra (no Apple on-device Estonian)", ("et_fleurs", "et_voxpopuli", "et_common_voice"),
                   {"et_fleurs": "FLEURS et (read)", "et_voxpopuli": "VoxPopuli et (parliament)", "et_common_voice": "Common Voice 22 et (crowd)"},
                   baseline_margin=True, normalizer=lambda t: normalize(t, "et"), lenient=strip_accents)
PROFILES = {"he": HEBREW, "vi": VIETNAMESE, "et": ESTONIAN}

SHERPA_INT8 = HEBREW.reference
BASELINE = HEBREW.baseline
SETS = HEBREW.sets


def model_name(variant: str) -> str:
    return HEBREW.model_name(variant)


ORDER = ("fp32", "fp16", "int8", "pal6", "pal4", "pal3", "pal2")
LABELS = {"fp32": "Core ML fp32 (conversion check)", "fp16": "Core ML fp16", "int8": "Core ML int8 (linear)",
          "pal6": "Core ML 6-bit palettized", "pal4": "Core ML 4-bit palettized", "pal3": "Core ML 3-bit palettized",
          "pal2": "Core ML 2-bit palettized"}


def _overlaps(a, b) -> bool:
    return a.cer.low <= b.cer.high and b.cer.low <= a.cer.high


def qualifies(cell: HebrewCell, int8: HebrewCell, baseline: HebrewCell | None, baseline_margin: bool = True) -> bool:
    if not _overlaps(cell, int8):
        return False
    if not baseline_margin:
        return True
    return baseline is not None and cell.cer.high < baseline.cer.low and cell.cer.value <= baseline.cer.value / 2


def choose(scores: dict, sizes: dict[str, int], profile: Profile = HEBREW) -> str | None:
    """The smallest variant (by bytes on disk) that qualifies on every set of the profile; None if none does or a
    reference row is missing. scores: set → {label: HebrewCell}."""
    p = profile
    for v in sorted(sizes, key=lambda k: (sizes[k], ORDER.index(k) if k in ORDER else 99)):
        ok = True
        for s in p.sets:
            cells = scores.get(s, {})
            c, i8, baseline = cells.get(p.model_name(v)), cells.get(p.reference), cells.get(p.baseline)
            if c is None or i8 is None or (p.baseline_margin and baseline is None) or not qualifies(c, i8, baseline, p.baseline_margin):
                ok = False
                break
        if ok:
            return v
    return None


def read_sizes(builds: Path) -> dict[str, int]:
    out = {}
    for p in sorted(Path(builds).glob("*/sizes.json")):
        out[p.parent.name] = sum(json.loads(p.read_text()).values())
    return out


def _mb(n: int) -> str:
    return f"{n / 1e6:.1f} MB"


def build_report(scores: dict, sizes: dict, parts: dict, latency: dict, pick: str | None,
                 profile: Profile = HEBREW) -> str:
    p = profile
    names = {**SET_NAMES, **p.set_names}
    L = [f"# {p.title}", "",
         f"Generated by `python -m zipformer_coreml.report`. Method: `{p.design}`.", ""]
    head = "| Build | Size on disk | " + " | ".join(f"{names.get(s, s)} CER | WER" for s in p.sets) + " |"
    L += [head, "|" + "---|" * (2 + 2 * len(p.sets))]
    rows = [(LABELS.get(v, v), p.model_name(v), _mb(sizes[v])) for v in ORDER if v in sizes]
    rows += [(p.reference_name, p.reference, p.reference_size), *p.extra_rows, (p.baseline_name, p.baseline, "0 MB to Seal")]
    for name, label, size in rows:
        cells = []
        for s in p.sets:
            c = scores.get(s, {}).get(label)
            cells += [f"{_pct(c.cer.value)} ({_ci(c.cer)})", f"{_pct(c.wer.value)} ({_ci(c.wer)})"] if c else ["–", "–"]
        bold = "**" if pick and label == p.model_name(pick) else ""
        L.append(f"| {bold}{name}{bold} | {size} | " + " | ".join(cells) + " |")
    L += ["", "Sizes are the three `.mlpackage` folders (encoder, decoder, joiner). Parts per build:", ""]
    L += [f"- {LABELS.get(v, v)}: " + ", ".join(f"{k} {_mb(n)}" for k, n in parts[v].items()) for v in ORDER
          if v in parts]
    if latency and any(r.get("offline") for r in latency.values()):
        L += ["", "## Speed and memory on the Mac (one build per process)", "",
              "An offline model shows a segment's words once the segment is decoded, so there is no per-word latency; "
              "the encoder takes one fixed window per call.", "",
              "| Build | Load | Compute per window (median, p95) | Faster than real time | Peak memory |",
              "|---|---|---|---|---|"]
        for v in ORDER:
            r = latency.get(v)
            if r:
                L.append(f"| {LABELS.get(v, v)} | {r['load_seconds']:.2f} s | {r['chunk_compute_ms_median']:.0f} ms, "
                         f"{r['chunk_compute_ms_p95']:.0f} ms | {r['x_realtime']:.0f}× | {r['peak_rss_mb']:.0f} MB |")
    elif latency:
        L += ["", "## Latency and memory on the Mac (one build per process)", "",
              "| Build | Load | First word (median) | Steady (median, p95) | Compute per 1.28 s chunk (median, p95) "
              "| Faster than real time | Peak memory |", "|---|---|---|---|---|---|---|"]
        for v in ORDER:
            r = latency.get(v)
            if not r:
                continue
            L.append(f"| {LABELS.get(v, v)} | {r['load_seconds']:.2f} s | {r['first_word_seconds_median']:.2f} s | "
                     f"{r['steady_seconds_median']:.2f} s, {r['steady_seconds_p95']:.2f} s | "
                     f"{r['chunk_compute_ms_median']:.0f} ms, {r['chunk_compute_ms_p95']:.0f} ms | "
                     f"{r['x_realtime']:.0f}× | {r['peak_rss_mb']:.0f} MB |")
    L += ["", "## Recommendation", ""]
    if pick and p.baseline_margin:
        L.append(f"**{LABELS.get(pick, pick)}, {_mb(sizes[pick])}**: the smallest build whose CER interval overlaps "
                 "the int8 build's on both sets and whose CER stays under half of the baseline, with the intervals apart.")
    elif pick:
        L.append(f"**{LABELS.get(pick, pick)}, {_mb(sizes[pick])}**: the smallest build whose CER interval overlaps "
                 f"the {p.reference_name} row's on every set.")
    else:
        L.append("No build met the rule; see the table.")
    return "\n".join(L) + "\n"


def write(shards: Path, results: Path, builds: Path, latency_dir: Path | None, out: Path,
          json_out: Path | None = None, profile: Profile = HEBREW) -> str | None:
    from edacc_eval.shards import read_manifest
    p = profile
    manifest = []
    for s in (p.sets if p is HEBREW else [p.language]):  # FLEURS shards live under <lang>/, the set is its config
        index = json.loads((Path(shards) / s / "index.json").read_text())
        manifest += [m for name in index["shards"] for m in read_manifest(Path(shards) / s / name)]
    rows, _ = load_results(sorted(Path(results).glob("*.jsonl")))
    scores = {k: v.cells for k, v in score_hebrew(manifest, rows, p.normalizer, p.lenient).items()}
    sizes = read_sizes(builds)
    parts = {f.parent.name: json.loads(f.read_text()) for f in Path(builds).glob("*/sizes.json")}
    latency = {}
    if latency_dir and Path(latency_dir).is_dir():
        for f in Path(latency_dir).glob("*.json"):
            r = json.loads(f.read_text())
            latency[r["variant"]] = r
    pick = choose(scores, {k: v for k, v in sizes.items() if k != "fp32"}, p)
    Path(out).write_text(build_report(scores, sizes, parts, latency, pick, p), encoding="utf-8")
    if json_out:
        Path(json_out).write_text(json.dumps({
            "recommended": pick, "sizes": sizes, "parts": parts, "latency": latency,
            "scores": {s: {lab: asdict(c) for lab, c in cells.items()} for s, cells in scores.items()}},
            indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return pick


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--shards", type=Path, required=True)
    ap.add_argument("--results", type=Path, required=True)
    ap.add_argument("--builds", type=Path, required=True)
    ap.add_argument("--latency", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--json-out", type=Path)
    ap.add_argument("--language", choices=sorted(PROFILES), default="he",
                    help="Language profile to use (he=Hebrew, vi=Vietnamese, et=Estonian)")
    a = ap.parse_args(argv)
    print("recommended:", write(a.shards, a.results, a.builds, a.latency, a.out, a.json_out, PROFILES[a.language]))


if __name__ == "__main__":
    main()
