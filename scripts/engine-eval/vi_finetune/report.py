"""The VietASR fine-tune against its base, gipformer and Apple on FLEURS vi test and VIVOS test (#319).

    python -m vi_finetune.report --work <VI_WORK> --tag <run tag> --out <md> [--json-out <json>]

Reads the fine-tune's results under <work>/alt/ft-<tag>/results (vietnamese-alternatives-driver.sh with
VI_ALT_MODELS=ft-<tag>), gipformer's and Apple's from vietnamese-driver.sh, and the base VietASR's from the
alternatives run. Same normaliser, clips and paired bootstrap as `zipformer_coreml.vi_alternatives`; adds "minus
base" (did training help?) and "minus gipformer" (the accuracy it aims for), each paired the same way against that
model's build of the same kind.

FLEURS is the fine-tune's own domain (it trained on FLEURS train), so VIVOS (edacc_eval.vivos, results under
<work>/results-vivos from vietnamese-vivos-driver.sh) is scored next to it, resampled by speaker. Only rates are
written out, never a VIVOS transcript: the corpus is CC BY-NC-SA.
"""
from __future__ import annotations

import argparse
import json
from dataclasses import dataclass
from pathlib import Path

from edacc_eval.normalize import normalize, strip_accents
from edacc_eval.report_hebrew import score_hebrew
from edacc_eval.results import load_results
from edacc_eval.shards import read_manifest
from zipformer_coreml.vi_alternatives import APPLE, _group_counts, paired_diff_ci

BUILDS = {"fp32": "ONNX fp32 (sherpa-onnx)", "int8": "ONNX int8 (Android, sherpa-onnx)", "fp16": "Core ML fp16",
          "pal4": "Core ML 4-bit (iPhone)"}
ONNX = ("fp32", "int8")
BASE, GIPFORMER = "VietASR 68M base (zzasdf)", "gipformer 1.5 68M (MIT at dd9227dc)"


@dataclass(frozen=True)
class TestSet:
    shards: str            # under <work>/shards
    accent: str            # the manifests' accent field
    results: tuple         # globs under <work>
    title: str
    groups: str            # what the bootstrap resamples


SETS = (TestSet("vi", "vi_vn", ("results/*.jsonl", "alt/*/results/*.jsonl"), "FLEURS vi test", "sentence"),
        TestSet("vivos", "vivos", ("results-vivos/*.jsonl",), "VIVOS test", "speaker"))


def labels(tag: str) -> list[tuple[str, str, str]]:
    """(row name, build key, result label) for every engine in the table, fine-tune first."""
    out = []
    for key in BUILDS:
        kind = "onnx" if key in ONNX else "coreml"
        out.append((f"VietASR fine-tune ({tag})", key, f"vietasr-ft-{tag}-vi-{kind}-{key}"))
    for key in BUILDS:
        kind = "onnx" if key in ONNX else "coreml"
        out.append((BASE, key, f"zzasdf-vietasr-68m-vi-{kind}-{key}"))
        out.append((GIPFORMER, key, f"gipformer1.5-68m-vi-{kind}-{key}"))
    return out


def collect(work: Path, tag: str, test: TestSet = SETS[0], against: str | None = None) -> dict:
    """`against`: an earlier fine-tune's tag (round 1 is `e5`), shown as its own rows and as "minus <tag>" on this
    run's rows, each build against the same kind of build."""
    work = Path(work)
    root = work / "shards" / test.shards
    index = json.loads((root / "index.json").read_text())
    manifest = [m for s in index["shards"] for m in read_manifest(root / s)]
    clips = {m["clip_id"]: m for m in manifest}
    files = [f for g in test.results for f in sorted(work.glob(g))]
    rows, _ = load_results(files)
    want = labels(tag)
    prev_name = f"VietASR fine-tune ({against})" if against else None
    if against:
        want = want[:len(BUILDS)] + labels(against)[:len(BUILDS)] + want[len(BUILDS):]
    wanted = {APPLE} | {lab for _, _, lab in want}
    rows = [r for r in rows if r["model"] in wanted]
    by_label: dict = {}
    for r in rows:
        by_label.setdefault(r["model"], {}).setdefault(r["clip_id"], r)
    present = [w for w in want if w[2] in by_label]
    compared = sorted(c for c in clips if all(c in by_label[lab] for lab in [APPLE] + [w[2] for w in present]))
    keep = set(compared)
    rows = [r for r in rows if r["clip_id"] in keep]
    cells = score_hebrew([m for m in manifest if m["clip_id"] in keep], rows, lambda t: normalize(t, "vi"),
                         strip_accents)[test.accent].cells
    counts = {lab: {k: _group_counts(by_label[lab], clips, compared, k) for k in ("cer", "wer")}
              for lab in [APPLE] + [w[2] for w in present]}
    rivals = {field: {key: lab for name, key, lab in present if name == model}
              for field, model in (("minus_base", BASE), ("minus_gipformer", GIPFORMER), ("minus_prev", prev_name))
              if model}
    this_run = f"VietASR fine-tune ({tag})"
    table = []
    for name, key, lab in present:
        c = cells[lab]
        row = {"model": name, "build": BUILDS[key], "label": lab,
               "cer": [c.cer.value, c.cer.low, c.cer.high], "wer": [c.wer.value, c.wer.low, c.wer.high],
               "minus_apple": {k: paired_diff_ci(counts[lab][k], counts[APPLE][k]) for k in ("cer", "wer")},
               "x_realtime_scoring": c.x_realtime}
        for field, by_build in rivals.items():
            if field == "minus_prev" and name != this_run:
                continue
            if key in by_build and by_build[key] != lab:
                row[field] = {k: paired_diff_ci(counts[lab][k], counts[by_build[key]][k]) for k in ("cer", "wer")}
        table.append(row)
    a = cells[APPLE]
    return {"test_set": test.title, "groups": test.groups, "n_groups": len(counts[APPLE]["wer"]),
            "clips": len(compared), "tag": tag, "against": against, "rows": table,
            "apple": {"cer": [a.cer.value, a.cer.low, a.cer.high], "wer": [a.wer.value, a.wer.low, a.wer.high],
                      "x_realtime_scoring": a.x_realtime}}


def _r(v) -> str:
    return f"{100 * v[0]:.1f}% ({100 * v[1]:.1f}–{100 * v[2]:.1f})"


def _d(v) -> str:
    return f"{100 * v[0]:+.1f} ({100 * v[1]:+.1f} to {100 * v[2]:+.1f})"


def render(data: dict) -> str:
    prev = data.get("against")
    fields = ("minus_apple", "minus_base", "minus_gipformer") + (("minus_prev",) if prev else ())
    names = ["Apple", "base", "gipformer"] + ([prev] if prev else [])
    head = " | ".join(f"{m} minus {n}" for m in ("WER", "CER") for n in names)
    L = [f"### {data['test_set']}: {data['clips']} clips, {data['n_groups']} {data['groups']}s", "",
         f"| Model | Build | CER (95% CI) | WER (95% CI) | {head} |", "|---|---|---|---|" + "---|" * (2 * len(fields))]
    for r in data["rows"]:
        d = [_d(r[f][k]) if f in r else "–" for k in ("wer", "cer") for f in fields]
        L.append(f"| {r['model']} | {r['build']} | {_r(r['cer'])} | {_r(r['wer'])} | {' | '.join(d)} |")
    a = data["apple"]
    L.append(f"| Apple DictationTranscriber vi-VN | system | {_r(a['cer'])} | {_r(a['wer'])} |" + " – |" * (2 * len(fields)))
    return "\n".join(L) + "\n"


def render_all(sets: list[dict]) -> str:
    return ("<!-- generated by `python -m vi_finetune.report` (#319); do not edit by hand -->\n"
            "# Vietnamese fine-tune: every build, both test sets (#319)\n\n"
            "Method: [`vietnamese-finetune.md`](vietnamese-finetune.md). Within a table every row is scored on the same "
            "clips; M4 Mac mini, Core ML on CPU_AND_GPU. Differences are percentage points with a paired 95% "
            "bootstrap over the groups named in the heading (negative = fewer errors), against the build of the same "
            "kind.\n\n" + "\n".join(render(d) for d in sets))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--work", type=Path, required=True)
    ap.add_argument("--tag", required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--json-out", type=Path)
    ap.add_argument("--against", help="an earlier fine-tune's tag to compare with, e.g. e5")
    a = ap.parse_args(argv)
    sets = [collect(a.work, a.tag, t, a.against) for t in SETS]
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text(render_all(sets), encoding="utf-8")
    if a.json_out:
        a.json_out.write_text(json.dumps(sets, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(render_all(sets))


if __name__ == "__main__":
    main()
