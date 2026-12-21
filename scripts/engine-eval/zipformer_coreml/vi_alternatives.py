"""Licence-clean alternatives to gipformer for Vietnamese (#319): one table, every model and build next to Apple.

    python -m zipformer_coreml.vi_alternatives --work <VI_WORK> --out <md> [--json-out <json>]

Reads vietnamese-driver.sh's results (gipformer, Apple) under <work>/results and vietnamese-alternatives-driver.sh's
under <work>/alt/<model>/results; scores them on the same clips with the #319 Vietnamese normaliser (`score_hebrew`,
95% bootstrap over FLEURS sentence groups). "Minus Apple" is a paired bootstrap over the same groups: each resample
draws sentence groups once and takes both engines' pooled rates on them, so the interval is that of the difference,
not two intervals side by side. Method: docs/perf/vietnamese-alternatives.md.
"""
from __future__ import annotations

import argparse
import json
import random
from dataclasses import dataclass
from pathlib import Path

from edacc_eval.normalize import normalize, strip_accents
from edacc_eval.report_hebrew import _ci, _pct, score_hebrew
from edacc_eval.results import load_results
from edacc_eval.shards import read_manifest
from edacc_eval.wer import align_counts, char_counts

APPLE = "DictationTranscriber vi-VN"


@dataclass(frozen=True)
class Model:
    key: str
    name: str
    licence: str
    onnx_dir: str          # under <work>/models
    onnx_prefix: str       # sherpa-onnx result lines: <prefix>-fp32 / -int8
    coreml_prefix: str     # Core ML result lines: <prefix>-<variant>
    onnx_note: dict        # precision -> how that ONNX came to be


MODELS = (
    Model("gipformer", "gipformer 1.5 68M (PR #334)", "MIT at dd9227dc; CC BY-NC 4.0 from 2026-12-17",
          "gipformer1.5-68M-rnnt-dd9227dc", "gipformer1.5-68m-vi-onnx", "gipformer1.5-68m-vi-coreml",
          {"fp32": "published", "int8": "published"}),
    Model("vietasr", "viet-asr 86M (dangvansam)", "Apache-2.0", "viet-asr-fe418359", "viet-asr-86m-vi-onnx",
          "viet-asr-86m-vi-coreml", {"fp32": "int8 export folded back (zipformer_coreml.dequantize)",
                                     "int8": "published (the only build)"}),
    Model("zzasdf", "VietASR 68M (zzasdf; sherpa-onnx vi-2025-04-20)", "Apache-2.0",
          "sherpa-onnx-zipformer-vi-2025-04-20", "zzasdf-vietasr-68m-vi-onnx", "zzasdf-vietasr-68m-vi-coreml",
          {"fp32": "published", "int8": "published (encoder, joiner)"}),
    Model("hynt", "Zipformer-30M-6000h (hynt; sherpa-onnx vi-30M-2026-02-09)", "CC BY-NC-ND 4.0 (not shippable)",
          "sherpa-onnx-zipformer-vi-30M-2026-02-09", "hynt-zipformer-30m-vi-onnx", "hynt-zipformer-30m-vi-coreml",
          {"fp32": "published", "int8": "published (encoder, joiner)"}),
)
COREML = {"fp16": "Core ML fp16", "pal4": "Core ML 4-bit"}


def paired_diff_ci(a: dict, b: dict, n_boot: int = 1000, seed: int = 145) -> tuple[float, float, float]:
    """(a - b, low, high) of pooled rates, a and b: group -> (errors, n) over the same groups. O(n_boot x groups)."""
    groups = sorted(set(a) & set(b))
    if not groups:
        raise ValueError("no shared groups")
    pooled = lambda d, gs: sum(d[g][0] for g in gs) / sum(d[g][1] for g in gs)  # noqa: E731
    rng = random.Random(seed)
    stats = sorted(pooled(a, s) - pooled(b, s) for s in
                   ([groups[rng.randrange(len(groups))] for _ in groups] for _ in range(n_boot)))
    return pooled(a, groups) - pooled(b, groups), stats[int(0.025 * n_boot)], stats[int(0.975 * n_boot) - 1]


def _group_counts(rows: dict, clips: dict, compared: list, kind: str) -> dict:
    """label rows (clip -> row) -> group -> (errors, n), with the Vietnamese normaliser."""
    out: dict = {}
    count = char_counts if kind == "cer" else align_counts
    for c in compared:
        ref, hyp = normalize(clips[c]["reference"], "vi"), normalize(rows[c]["hypothesis"], "vi")
        k = count(ref, hyp)
        g = clips[c].get("group") or c
        e, n = out.get(g, (0, 0))
        out[g] = (e + k.errors, n + k.n)
    return out


def _bytes(paths) -> int:
    return sum(Path(p).stat().st_size for p in paths)


def collect(work: Path) -> dict:
    work = Path(work)
    index = json.loads((work / "shards/vi/index.json").read_text())
    manifest = [m for s in index["shards"] for m in read_manifest(work / "shards/vi" / s)]
    clips = {m["clip_id"]: m for m in manifest}
    files = sorted(work.glob("results/*.jsonl")) + sorted(work.glob("alt/*/results/*.jsonl"))
    rows, _ = load_results(files)
    wanted = {APPLE} | {f"{m.onnx_prefix}-{p}" for m in MODELS for p in ("fp32", "int8")} | \
             {f"{m.coreml_prefix}-{v}" for m in MODELS for v in COREML}
    rows = [r for r in rows if r["model"] in wanted]
    cells = score_hebrew(manifest, rows, lambda t: normalize(t, "vi"), strip_accents)["vi_vn"].cells
    by_label: dict = {}
    for r in rows:
        by_label.setdefault(r["model"], {}).setdefault(r["clip_id"], r)
    compared = sorted(c for c in clips if all(c in by_label[lab] for lab in cells))
    apple = {k: _group_counts(by_label[APPLE], clips, compared, k) for k in ("cer", "wer")}
    table = []
    for m in MODELS:
        mdir = work / "models" / m.onnx_dir
        alt = work / ("alt/" + m.key if m.key != "gipformer" else "")
        for kind, key, label in ([("onnx", p, f"{m.onnx_prefix}-{p}") for p in ("fp32", "int8")]
                                 + [("coreml", v, f"{m.coreml_prefix}-{v}") for v in COREML]):
            if label not in cells:
                continue
            if kind == "onnx":
                suffix = ".onnx" if key == "fp32" else ".int8.onnx"
                size = _bytes((mdir / f"{p}{suffix}").resolve() for p in ("encoder", "decoder", "joiner"))
                build = f"ONNX {key} (sherpa-onnx, {m.onnx_note[key]})"
                lat = None
            else:
                size = sum(json.loads((alt / "builds" / key / "sizes.json").read_text()).values())
                build = COREML[key]
                lf = alt / "latency" / f"{key}.json"
                lat = json.loads(lf.read_text()) if lf.exists() else None
            c = cells[label]
            diff = {k: paired_diff_ci(_group_counts(by_label[label], clips, compared, k), apple[k])
                    for k in ("cer", "wer")}
            table.append({"model": m.key, "model_name": m.name, "licence": m.licence, "build": build, "label": label,
                          "bytes": size, "cer": [c.cer.value, c.cer.low, c.cer.high],
                          "wer": [c.wer.value, c.wer.low, c.wer.high], "minus_apple": diff,
                          "x_realtime_scoring": c.x_realtime,
                          "window_ms_median": lat and lat.get("chunk_compute_ms_median"),
                          "x_realtime_latency": lat and lat.get("x_realtime")})
    a = cells[APPLE]
    return {"clips": len(compared), "apple": {"cer": [a.cer.value, a.cer.low, a.cer.high],
                                              "wer": [a.wer.value, a.wer.low, a.wer.high],
                                              "x_realtime_scoring": a.x_realtime}, "rows": table}


def _r(v) -> str:
    return f"{100 * v[0]:.1f}% ({100 * v[1]:.1f}–{100 * v[2]:.1f})"


def _d(v) -> str:
    return f"{100 * v[0]:+.1f} ({100 * v[1]:+.1f} to {100 * v[2]:+.1f})"


def render(data: dict) -> str:
    L = ["# Vietnamese: licence-clean alternatives to gipformer (#319)", "",
         "Generated by `python -m zipformer_coreml.vi_alternatives`. Method: `docs/perf/vietnamese-alternatives.md`.",
         f"{data['clips']} FLEURS vi clips, the same clips for every row; M4 Mac mini. Minus Apple: percentage points, "
         "paired 95% bootstrap over sentence groups (negative = fewer errors than Apple). Speed: audio ÷ processing "
         "time over the scoring run (whole clips, Python fbank included for Core ML).", "",
         "| Model | Licence | Build | Size | CER (95% CI) | WER (95% CI) | CER minus Apple | WER minus Apple | "
         "Faster than real time |", "|---|---|---|---|---|---|---|---|---|"]
    for r in data["rows"]:
        L.append(f"| {r['model_name']} | {r['licence']} | {r['build']} | {r['bytes'] / 1e6:.1f} MB | {_r(r['cer'])} | "
                 f"{_r(r['wer'])} | {_d(r['minus_apple']['cer'])} | {_d(r['minus_apple']['wer'])} | "
                 f"{r['x_realtime_scoring']:.0f}× |")
    a = data["apple"]
    L.append(f"| Apple DictationTranscriber vi-VN | system | macOS 26.7.3 | 0 MB to Seal | {_r(a['cer'])} | "
             f"{_r(a['wer'])} | – | – | {a['x_realtime_scoring']:.0f}× |")
    lat = [r for r in data["rows"] if r["window_ms_median"]]
    if lat:
        L += ["", "Core ML compute per 30 s encoder window (median, one build per process, first of six clips a "
                  "warm-up): " + "; ".join(f"{r['model']} {r['build']} {r['window_ms_median']:.0f} ms" for r in lat)
              + "."]
    return "\n".join(L) + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--work", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--json-out", type=Path)
    a = ap.parse_args(argv)
    data = collect(a.work)
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text(render(data), encoding="utf-8")
    if a.json_out:
        a.json_out.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(render(data))


if __name__ == "__main__":
    main()
