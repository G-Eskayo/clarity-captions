"""Greek against Apple (#331): every Greek build on #318's 300 FLEURS clips, each paired with Apple's
DictationTranscriber el-GR on the same sentences.

    python -m edacc_eval.cli report-greek --shard-dir <europe>/shards/el/shard-001 \
        --results <europe>/results/el-swift.jsonl <greek>/results/el-sigma.jsonl <greek>/results/el-finetune.jsonl \
        --out docs/perf/greek-vs-apple.md --json-out docs/perf/greek-vs-apple.json

Same normalizer as #318 (`normalize_gap`, Greek: casefold, so `ς` and `σ` score the same), same paired bootstrap
(1,000 resamples of FLEURS sentences), same verdict rule: the whole gap interval below 0 is a win. Every build is
scored only on the clips every build and Apple finished, so the rows compare like with like.
O(builds x (result lines + words² per clip) + builds x 1,000 x sentences)."""
from __future__ import annotations

import json
import math
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

from .europe import normalize_gap, paired_difference, verdict
from .wer import align_counts, bootstrap_ci, char_counts

LANG = "el"
APPLE = ("apple-dictation", "DictationTranscriber el-GR")


@dataclass
class Row:
    key: tuple          # (engine, model)
    wer: float
    lo: float
    hi: float
    cer: float
    gap: tuple          # (build minus Apple, lo, hi) in WER
    winner: str
    clips: int
    x_realtime: float


def _sums(manifest: dict, hyps: dict, counter) -> dict:
    out: dict = defaultdict(lambda: [0, 0])
    for clip, hyp in hyps.items():
        m = manifest[clip]
        c = counter(normalize_gap(m["reference"], LANG), normalize_gap(hyp, LANG))
        g = out[m.get("group") or clip]
        g[0] += c.errors
        g[1] += c.n
    return {k: tuple(v) for k, v in out.items()}


def _rate(sums: dict) -> float:
    n = sum(v[1] for v in sums.values())
    return sum(v[0] for v in sums.values()) / n if n else math.nan


def score(manifest_rows: list[dict], result_rows: list[dict], builds: list[tuple]) -> list[Row]:
    """builds: (engine, model) keys in table order; Apple is added if missing. A build with no lines is skipped."""
    manifest = {m["clip_id"]: m for m in manifest_rows}
    by: dict = defaultdict(dict)
    secs: dict = defaultdict(lambda: [0.0, 0.0])
    for r in result_rows:
        if r["clip_id"] in manifest and r.get("hypothesis") is not None:
            k = (r["engine"], r["model"])
            by[k].setdefault(r["clip_id"], r["hypothesis"])
            secs[k][0] += r.get("audio_seconds") or 0
            secs[k][1] += r.get("processing_seconds") or 0
    keys = [k for k in dict.fromkeys(list(builds) + [APPLE]) if by.get(k)]
    if APPLE not in keys:
        raise ValueError("no Apple el-GR lines")
    common = set(manifest)
    for k in keys:
        common &= set(by[k])
    rows = []
    apple = _sums(manifest, {c: by[APPLE][c] for c in sorted(common)}, align_counts)  # sorted: same CI every run
    for k in keys:
        hyps = {c: by[k][c] for c in sorted(common)}
        w = _sums(manifest, hyps, align_counts)
        lo, hi = bootstrap_ci(w)
        gap = (0.0, 0.0, 0.0) if k == APPLE else paired_difference(w, apple)
        win = "–" if k == APPLE else verdict(*gap, has_apple=True).winner.replace("Parakeet", "ours")
        a, p = secs[k]
        rows.append(Row(k, _rate(w), lo, hi, _rate(_sums(manifest, hyps, char_counts)), gap, win, len(common),
                        a / p if p else math.nan))
    return rows


def _pc(x: float) -> str:
    return "–" if math.isnan(x) else f"{100 * x:.1f}%"


def render(rows: list[Row], labels: dict) -> str:
    out = ["| Build | WER (95% CI) | CER | Minus Apple, WER points (95% CI) | Verdict | Speed (x real time) |",
           "|---|---|---:|---|---|---:|"]
    for r in rows:
        g = "–" if r.key == APPLE else f"{100 * r.gap[0]:+.1f} ({100 * r.gap[1]:+.1f} to {100 * r.gap[2]:+.1f})"
        sp = "–" if math.isnan(r.x_realtime) else f"{r.x_realtime:.0f}x"
        out.append(f"| {labels.get(r.key, ' '.join(r.key))} | {_pc(r.wer)} ({_pc(r.lo)}–{_pc(r.hi)}) | {_pc(r.cer)} "
                   f"| {g} | {'**' + r.winner + '**' if r.winner not in ('–', 'tie') else r.winner} | {sp} |")
    out.append(f"\n{rows[0].clips} clips, the ones every build finished.")
    return "\n".join(out) + "\n"


LABELS = {
    ("parakeet-fluidaudio", "ultra-pal6"): "Shipped Parakeet Ultra (`ultra-pal6`, Core ML)",
    ("parakeet-fluidaudio+sigma", "ultra-pal6"): "Shipped Ultra + final-sigma rule (`GreekFinalSigma`, Swift)",
    ("parakeet-tdt-onnx", "myned-greek-onnx-fp32"): "Greek fine-tune, ONNX Runtime fp32",
    ("parakeet-tdt-coreml", "myned-greek-coreml-fp32"): "Greek fine-tune, our Core ML fp32",
    ("parakeet-tdt-coreml", "myned-greek-coreml-fp16"): "Greek fine-tune, our Core ML fp16",
    ("parakeet-tdt-coreml", "myned-greek-coreml-pal6"): "Greek fine-tune, our Core ML 6-bit (pal6)",
    ("parakeet-tdt-coreml", "myned-greek-coreml-pal4"): "Greek fine-tune, our Core ML 4-bit (pal4)",
    APPLE: "Apple DictationTranscriber el-GR",
}


def write(shard_dir: Path, result_files: list[Path], out: Path, json_out: Path | None = None) -> list[Row]:
    manifest = [json.loads(l) for l in (shard_dir / "manifest.jsonl").read_text().splitlines() if l.strip()]
    results = [json.loads(l) for f in result_files if f.exists() for l in f.read_text().splitlines() if l.strip()]
    rows = score(manifest, results, list(LABELS))
    out.write_text("<!-- generated by `edacc_eval.cli report-greek` (#331); do not edit by hand -->\n"
                   + render(rows, LABELS), encoding="utf-8")
    if json_out:
        json_out.write_text(json.dumps([{"engine": r.key[0], "model": r.key[1], "label": LABELS.get(r.key),
                                         "wer": r.wer, "wer_ci": [r.lo, r.hi], "cer": r.cer,
                                         "minus_apple": list(r.gap), "verdict": r.winner, "clips": r.clips,
                                         "x_realtime": r.x_realtime} for r in rows], indent=1) + "\n")
    return rows
