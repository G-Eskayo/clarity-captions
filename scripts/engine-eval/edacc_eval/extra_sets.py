"""#332: the six languages Apple has no on-device model for, on two more test sets, with what kind of mistakes are made.

  python -m edacc_eval.extra_sets build --corpus DIR --out DIR [--max-clips 300]
  python -m edacc_eval.extra_sets score --fleurs-shards DIR --fleurs-results DIR --shards DIR --results DIR --json-out F

Sets: VoxPopuli test (European Parliament speech; facebook/voxpopuli 42f0187, CC0; of the six only Slovenian, Lithuanian
and Estonian are transcribed) and Common Voice 22 test (read prompts on people's own microphones, CC0). Clips come from
#318's rule (no digits in the reference, first n by sha1 of the clip id) and are scored with #318's normalizer, so the
numbers sit next to FLEURS's. The bootstrap unit is the speaker, and the sentence on FLEURS, which has no speaker ids.
"""
from __future__ import annotations

import argparse
import csv
import json
import random
import re
import sys
import tarfile
import unicodedata
from dataclasses import dataclass
from pathlib import Path

from .europe import PARAKEET_ENGINE, has_digit, normalize_gap, paired_difference, select_clips

VOXPOPULI = ("sl", "lt", "et")
COMMON_VOICE = ("bg", "lt", "sl", "lv", "et", "mt")


@dataclass(frozen=True)
class Clip:
    clip_id: str
    reference: str
    speaker: str
    gender: str
    source: str             # member name in the tar, or row number in the parquet


def _safe(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]", "_", s)


def read_cv_tsv(path: Path, lang: str) -> list[Clip]:
    with Path(path).open(encoding="utf-8", newline="") as fh:
        rows = list(csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE))
    return [Clip(f"{lang}-cv-{_safe(Path(r['path']).stem)}", r["sentence"], r["client_id"],
                 (r.get("gender") or "").split("_")[0], r["path"]) for r in rows
            if has_digit(r["sentence"]) or normalize_gap(r["sentence"], lang)]


def read_voxpopuli(rows: list[dict], lang: str) -> list[Clip]:
    """Human-checked transcripts only. A clip whose speaker isn't given is its own speaker."""
    out = []
    for i, r in enumerate(rows):
        text = r.get("raw_text") or r.get("normalized_text") or ""
        if not r.get("is_gold_transcript") or has_digit(text) or not normalize_gap(text, lang):
            continue
        cid = f"{lang}-vp-{_safe(r['audio_id'])}"
        spk = r.get("speaker_id")
        out.append(Clip(cid, text, cid if spk in (None, "", "None") else spk, r.get("gender") or "", str(i)))
    return out


def _write(out: Path, lang: str, chosen: list[Clip], audio, summary: dict) -> dict:
    import soundfile as sf
    from .fleurs import _to_16k_mono
    from .shards import TARGET_SR
    shard = out / lang / "shard-001"
    (shard / "audio").mkdir(parents=True, exist_ok=True)
    want, rows = {c.source: c for c in chosen}, []
    for source, data in audio(set(want)):
        c = want.pop(source)
        pcm = _to_16k_mono(data)
        sf.write(shard / "audio" / f"{c.clip_id}.wav", pcm, TARGET_SR, format="WAV", subtype="PCM_16")
        rows.append({"clip_id": c.clip_id, "file": f"audio/{c.clip_id}.wav", "split": "test", "speaker": c.speaker,
                     "accent": lang, "gender": c.gender, "language": lang, "locale": [], "group": c.speaker,
                     "reference": c.reference, "audio_seconds": round(len(pcm) / TARGET_SR, 3)})
    if want:
        raise FileNotFoundError(f"{lang}: {len(want)} clips have no audio, e.g. {next(iter(want))}")
    rows.sort(key=lambda r: r["clip_id"])
    (shard / "manifest.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")
    summary.update(language=lang, clips=len(rows), speakers=len({r["speaker"] for r in rows}),
                   audio_minutes=round(sum(r["audio_seconds"] for r in rows) / 60, 1))
    (out / lang / "index.json").write_text(json.dumps(summary, indent=2) + "\n")
    return summary


def build(corpus: Path, out: Path, max_clips: int) -> list[dict]:
    import pyarrow.parquet as pq
    done = []
    for lang in VOXPOPULI:
        rows = pq.read_table(corpus / f"vp-{lang}.parquet").to_pylist()
        clips = read_voxpopuli(rows, lang)

        def audio(want, rows=rows):
            for i in sorted(want, key=int):
                yield i, rows[int(i)]["audio"]["bytes"]
        done.append(_write(out / "voxpopuli", lang, select_clips(clips, max_clips), audio,
                           {"set": "voxpopuli", "in_split": len(rows), "usable": len(clips)}))
    for lang in COMMON_VOICE:
        clips = read_cv_tsv(corpus / f"cv-{lang}.tsv", lang)

        def audio(want, lang=lang):
            with tarfile.open(corpus / f"cv-{lang}.tar") as tar:    # read in memory; nothing is extracted to disk
                for m in tar:
                    if m.isfile() and Path(m.name).name in want:
                        yield Path(m.name).name, tar.extractfile(m).read()
        done.append(_write(out / "common-voice", lang, select_clips(clips, max_clips), audio,
                           {"set": "common-voice-22", "in_split": len(clips),
                            "usable": sum(not has_digit(c.reference) for c in clips)}))
    return done


# --- what kind of mistakes ----------------------------------------------------------------------------------------

def align(ref: list[str], hyp: list[str]) -> list[tuple[str | None, str | None]]:
    """Word pairs of one minimum-edit alignment; None marks a missing or extra word. O(len(ref) * len(hyp))."""
    n, m = len(ref), len(hyp)
    d = [[i + j if not i or not j else 0 for j in range(m + 1)] for i in range(n + 1)]
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            d[i][j] = min(d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]), d[i - 1][j] + 1, d[i][j - 1] + 1)
    out, i, j = [], n, m
    while i or j:
        if i and j and d[i][j] == d[i - 1][j - 1] + (ref[i - 1] != hyp[j - 1]):
            out.append((ref[i - 1], hyp[j - 1])); i -= 1; j -= 1
        elif i and d[i][j] == d[i - 1][j] + 1:
            out.append((ref[i - 1], None)); i -= 1
        else:
            out.append((None, hyp[j - 1])); j -= 1
    return out[::-1]


def _plain(w: str) -> str:
    return "".join(c for c in unicodedata.normalize("NFD", w) if not unicodedata.combining(c)).translate(
        str.maketrans({"ħ": "h", "ł": "l", "đ": "d", "ı": "i"}))


def mistakes(ref: str, hyp: str) -> dict[str, int]:
    """Edits by kind; they add up to the WER's errors. spacing: the same letters, split or joined differently. accent:
    right but for a mark. ending: the same start (3+ letters and at least half the word), a different ending. other:
    another word. missed / extra: no counterpart."""
    out = dict.fromkeys(("spacing", "accent", "ending", "other", "missed", "extra"), 0)
    run: list[tuple[str | None, str | None]] = []

    def close():
        if not run:
            return
        r, h = [a for a, _ in run if a], [b for _, b in run if b]
        if len(r) != len(h) and r and h and "".join(r) == "".join(h):
            out["spacing"] += len(run)
        else:
            for a, b in run:
                if a is None:
                    out["extra"] += 1
                elif b is None:
                    out["missed"] += 1
                elif _plain(a) == _plain(b):
                    out["accent"] += 1
                else:
                    k = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
                    out["ending" if k >= 3 and 2 * k >= max(len(a), len(b)) else "other"] += 1
        run.clear()
    for a, b in align(ref.split(), hyp.split()):
        if a == b:
            close()
        else:
            run.append((a, b))
    close()
    return out


def interval(groups: dict[str, tuple[int, int]], n_boot: int = 1000, seed: int = 332) -> tuple[float, float]:
    keys, rng, stats = sorted(groups), random.Random(seed), []
    for _ in range(n_boot):
        s = [groups[keys[rng.randrange(len(keys))]] for _ in keys]
        stats.append(sum(e for e, _ in s) / sum(n for _, n in s))
    stats.sort()
    return stats[int(0.025 * (n_boot - 1))], stats[int(0.975 * (n_boot - 1))]


def score_set(lang: str, manifest: list[dict], results: list[dict], engine: str = PARAKEET_ENGINE,
              base: list[dict] | None = None) -> dict:
    """With `base` (Parakeet's rows for the same clips), also this engine minus Parakeet, paired."""
    hyp = {r["clip_id"]: r["hypothesis"] for r in results if r["engine"] == engine and not r.get("error")}
    missing = [m["clip_id"] for m in manifest if m["clip_id"] not in hyp]
    if missing:
        raise ValueError(f"{lang}: {len(missing)} clips not transcribed, e.g. {missing[0]}")
    kinds: dict[str, int] = {}
    groups: dict[str, tuple[int, int]] = {}
    lost = 0
    for m in manifest:
        ref, h = normalize_gap(m["reference"], lang), normalize_gap(hyp[m["clip_id"]], lang)
        k = mistakes(ref, h)
        e, n = sum(k.values()), len(ref.split())
        for name, v in k.items():
            kinds[name] = kinds.get(name, 0) + v
        lost += e >= 0.8 * n
        a, b = groups.get(m["group"], (0, 0))
        groups[m["group"]] = (a + e, b + n)
    errors, words = sum(e for e, _ in groups.values()), sum(n for _, n in groups.values())
    lo, hi = interval(groups)
    out = {"clips": len(manifest), "groups": len(groups), "words": words, "wer": errors / words, "ci": [lo, hi],
            "points": {k: v / words for k, v in kinds.items()}, "lost_clips": lost, "by_group": groups}
    if base is not None:
        out["minus_parakeet"] = list(paired_difference(groups, score_set(lang, manifest, base)["by_group"]))
    return out


def _rows(p: Path) -> list[dict]:
    return [json.loads(l) for l in p.read_text(encoding="utf-8").splitlines() if l.strip()]


def score_all(fleurs_shards: Path, fleurs_results: Path, shards: Path, results: Path) -> dict:
    out: dict[str, dict] = {}
    for lang in COMMON_VOICE:
        out[lang] = {"fleurs": score_set(lang, _rows(fleurs_shards / lang / "shard-001/manifest.jsonl"),
                                         _rows(fleurs_results / f"{lang}-swift.jsonl"))}
        for name in ("voxpopuli", "common-voice"):
            m = shards / name / lang / "shard-001/manifest.jsonl"
            if m.exists():
                out[lang][name] = score_set(lang, _rows(m), _rows(results / f"{name}-{lang}.jsonl"))
    return out


def compare(lang: str, sets: list[tuple[str, Path, Path, Path]], engine: str = "sherpa-onnx") -> dict:
    """One candidate (`engine` names its rows) against Parakeet on each (name, manifest, Parakeet rows, candidate rows)."""
    return {name: score_set(lang, _rows(m), _rows(cand), engine, _rows(para)) for name, m, para, cand in sets}


def _public(x):
    """The same results without the per-group counts (they name speakers by hash)."""
    return {k: _public(v) for k, v in x.items() if k != "by_group"} if isinstance(x, dict) else x


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build")
    b.add_argument("--corpus", type=Path, required=True)
    b.add_argument("--out", type=Path, required=True)
    b.add_argument("--max-clips", type=int, default=300)
    s = sub.add_parser("score")
    for f in ("--fleurs-shards", "--fleurs-results", "--shards", "--results", "--json-out"):
        s.add_argument(f, type=Path, required=True)
    c = sub.add_parser("compare")
    c.add_argument("--lang", required=True)
    c.add_argument("--engine", default="sherpa-onnx")
    c.add_argument("--set", action="append", nargs=4, required=True, metavar=("NAME", "MANIFEST", "PARAKEET", "CANDIDATE"))
    c.add_argument("--json-out", type=Path, required=True)
    a = ap.parse_args(argv)
    if a.cmd == "compare":
        res = _public(compare(a.lang, [(n, Path(m), Path(p), Path(q)) for n, m, p, q in a.set], a.engine))
        a.json_out.write_text(json.dumps(res, indent=1) + "\n")
        print(json.dumps(res))
        return 0
    if a.cmd == "build":
        for r in build(a.corpus, a.out, a.max_clips):
            print(json.dumps(r))
        return 0
    res = _public(score_all(a.fleurs_shards, a.fleurs_results, a.shards, a.results))
    a.json_out.write_text(json.dumps(res, indent=1) + "\n")
    for lang, sets in res.items():
        for name, r in sets.items():
            print(lang, name, f"{100 * r['wer']:.1f}% ({100 * r['ci'][0]:.1f}-{100 * r['ci'][1]:.1f})",
                  {k: round(100 * v, 1) for k, v in r["points"].items()}, "lost", r["lost_clips"], "of", r["clips"])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
