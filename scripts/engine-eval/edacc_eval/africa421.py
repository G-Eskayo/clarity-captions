"""#421 Africa screen: Omnilingual 300M CTC v1 and v2 on FLEURS and on held-out sets that are not FLEURS, and a
"readable" verdict per language.

  python -m edacc_eval.africa421 waxal --parquet F [F ...] --lang am --out DIR [--max-clips 300]
  python -m edacc_eval.africa421 bibletts --tgz F --lang yo --out DIR [--max-clips 300]
  python -m edacc_eval.africa421 report --fleurs-shards D --fleurs-results D --heldout-shards D --heldout-results D \
      --out F.md --json-out F.json

Held-out sets (method and licences: docs/perf/africa421-screen.md):
- WAXAL ASR test split (google/WaxalNLP at v2.0, 735f368; natural speech describing pictures, CC BY-SA 4.0 for the four
  languages used here): Amharic, Oromo, Lingala, Luganda. The bootstrap unit is the speaker.
- BibleTTS test and dev splits (OpenSLR 129, CC BY-SA 4.0; one studio speaker reading Bible verses; Yoruba's test
  split is only 40 verses, so dev is scored with it, and neither is trained on): Yoruba, Hausa. The unit is
  the chapter, since there is one speaker.

Clips follow #318's rule (no digit in the reference, then the first n by sha1 of the clip id), shards are wave4's
format, so `wave4-run` scores them and `wave4.score_language` does the arithmetic (normaliser, accent-blind WER, 95%
bootstrap intervals). Audio and transcripts are data: decoded with soundfile, never executed, never committed.
"""
from __future__ import annotations

import argparse
import io
import json
import math
import re
import sys
import tarfile
from dataclasses import dataclass
from pathlib import Path

from .europe import select_clips
from .wave4 import LANGUAGES, LATIN, score_language

# --- the readable bar ----------------------------------------------------------------------------------------------
# The weakest language the app ships on its own engine is Serbian: Parakeet ultra-pal6 on FLEURS sr_rs, 300 clips,
# 19.0% WER / 4.7% CER whole file (docs/perf/serbian-asr-comparison.md), 21.8% live (shipped-path-languages.md).
# "Readable" = no worse than that, with a small margin: WER <= 20%. Zulu, Xhosa and Luganda write a whole phrase's
# worth of morphemes as one word (conjunctive orthography), so one wrong letter costs more than in Serbian; for them the
# bar is CER <= 6% instead (Serbian's CER plus its interval). "Close" = WER <= 30% and CER <= 8%: what a word list or
# a short fine-tune usually closes. Anything else falls short.
READABLE_WER = 0.20
READABLE_CER = 0.06
CLOSE_WER = 0.30
CLOSE_CER = 0.08
CONJUNCTIVE = frozenset({"zu", "xh", "lg"})


def readable(lang: str, wer: float, cer: float) -> str:
    """'readable', 'close' or 'falls short' for one model on one set. NaN (not scored) -> 'not scored'."""
    if wer is None or cer is None or math.isnan(wer) or math.isnan(cer):
        return "not scored"
    if (cer <= READABLE_CER) if lang in CONJUNCTIVE else (wer <= READABLE_WER):
        return "readable"
    if (cer <= CLOSE_CER) if lang in CONJUNCTIVE else (wer <= CLOSE_WER and cer <= CLOSE_CER):
        return "close"
    return "falls short"


# --- held-out shard builders ---------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Clip:
    clip_id: str
    group: str
    reference: str
    gender: str
    source: str     # where the audio is inside the download (parquet row key or tar member name)


def _safe(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]", "_", s)


def _to_16k_mono(data: bytes):
    from .fleurs import _to_16k_mono as conv
    return conv(data)


def _write(out: Path, lang: str, set_name: str, chosen: list[Clip], audio_of, summary: dict) -> dict:
    """One shard, wave4 format: <out>/shard-001/{audio/*.wav, manifest.jsonl} + <out>/index.json."""
    import soundfile as sf
    from .shards import TARGET_SR
    shard = Path(out) / "shard-001"
    (shard / "audio").mkdir(parents=True, exist_ok=True)
    rows = []
    for c in chosen:
        wav = shard / "audio" / f"{c.clip_id}.wav"
        if not wav.exists():
            samples = _to_16k_mono(audio_of(c))
            tmp = wav.with_suffix(".wav.tmp")
            sf.write(tmp, samples, TARGET_SR, format="WAV", subtype="PCM_16")
            tmp.replace(wav)
        secs = sf.info(str(wav)).duration
        rows.append({"clip_id": c.clip_id, "file": f"audio/{c.clip_id}.wav", "split": "test", "speaker": c.group,
                     "accent": set_name, "gender": c.gender, "language": lang, "locale": [], "group": c.group,
                     "reference": c.reference, "audio_seconds": round(secs, 3)})
    manifest = shard / "manifest.jsonl"
    tmp = manifest.with_suffix(".jsonl.tmp")
    tmp.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows), encoding="utf-8")
    tmp.replace(manifest)
    summary = {"language": lang, "set": set_name, "clips": len(rows), "groups": len({r["group"] for r in rows}),
               "audio_hours": round(sum(r["audio_seconds"] for r in rows) / 3600, 3), "shards": ["shard-001"],
               "selection": "references with no digit, then the first max_clips by sha1(clip_id)", **summary}
    (Path(out) / "index.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return summary


def waxal_clips(rows: list[dict], lang: str) -> list[Clip]:
    """WAXAL ASR rows (id, speaker_id, transcription, gender) -> clips. Rows with an empty transcript are dropped;
    duplicate ids raise."""
    out, seen = [], set()
    for r in rows:
        text = (r.get("transcription") or "").strip()
        if not text:
            continue
        cid = f"{lang}-waxal-{_safe(str(r['id']))}"
        if cid in seen:
            raise ValueError(f"duplicate WAXAL id {r['id']}")
        seen.add(cid)
        out.append(Clip(cid, f"{lang}-spk-{_safe(str(r.get('speaker_id') or r['id']))}", text,
                        (r.get("gender") or "").strip().lower(), str(r["id"])))
    return out


def build_waxal(parquets: list[Path], lang: str, out: Path, max_clips: int = 300) -> dict:
    import pyarrow.parquet as pq
    meta = []
    for p in parquets:
        meta += pq.read_table(str(p), columns=["id", "speaker_id", "transcription", "gender"]).to_pylist()
    clips = waxal_clips(meta, lang)
    chosen = select_clips(clips, max_clips)
    want = {c.source for c in chosen}
    audio: dict[str, bytes] = {}
    for p in parquets:  # small batches (the Mini is short of memory); only the chosen rows' bytes are kept
        for t in pq.ParquetFile(str(p)).iter_batches(batch_size=32, columns=["id", "audio"]):
            for rid, a in zip(t.column("id").to_pylist(), t.column("audio").to_pylist()):
                if rid in want:
                    audio[rid] = a["bytes"]
    missing = want - set(audio)
    if missing:
        raise FileNotFoundError(f"{lang}: {len(missing)} chosen WAXAL rows have no audio")
    return _write(out, lang, "waxal", chosen, lambda c: audio[c.source],
                  {"rows_in_split": len(meta), "with_transcript": len(clips),
                   "excluded_digits": sum(any(ch.isdigit() for ch in c.reference) for c in clips),
                   "max_clips": max_clips, "source": "google/WaxalNLP v2.0 735f3682, test split"})


BIBLETTS_SPLITS = ("test", "dev")


def _split_of(name: str) -> str | None:
    return next((s for s in BIBLETTS_SPLITS if f"/{s}/" in name), None)


def bibletts_clips(names: list[str], read_text, lang: str) -> list[Clip]:
    """BibleTTS members: <lang>/{test,dev}/<BOOK>/<BOOK>_<chapter>_Verse_<n>.flac with a .txt beside it. The group is the
    chapter (one speaker)."""
    out = []
    have = set(names)
    flacs = {n[:-5]: n for n in names if n.endswith(".flac") and _split_of(n)}
    for stem in sorted(flacs):
        txt = stem + ".txt"
        if txt not in have:
            continue
        text = " ".join(read_text(txt).split())
        if not text:
            continue
        base = Path(stem).name
        parts = base.split("_")
        chapter = "_".join(parts[:2]) if len(parts) >= 3 else base
        out.append(Clip(f"{lang}-bibletts-{_split_of(stem)}-{_safe(base)}", f"{lang}-ch-{_safe(chapter)}", text, "",
                        flacs[stem]))
    return out


def build_bibletts(tgz: Path, lang: str, out: Path, max_clips: int = 300) -> dict:
    """Two streamed passes over the tarball: test transcripts first, then the chosen clips' audio."""
    texts: dict[str, str] = {}
    names: list[str] = []
    with tarfile.open(tgz, "r:gz") as tar:
        for m in tar:
            if not m.isfile() or not _split_of(m.name):
                continue
            names.append(m.name)
            if m.name.endswith(".txt"):
                texts[m.name] = tar.extractfile(m).read().decode("utf-8")
    nameset = set(names)
    clips = bibletts_clips(sorted(nameset), lambda n: texts[n], lang)
    chosen = select_clips(clips, max_clips)
    want = {c.source: c for c in chosen}
    import soundfile as sf
    from .shards import TARGET_SR
    (Path(out) / "shard-001" / "audio").mkdir(parents=True, exist_ok=True)
    with tarfile.open(tgz, "r:gz") as tar:  # each chosen clip straight to its WAV: one in memory at a time
        for m in tar:
            c = want.get(m.name)
            if c is None:
                continue
            wav = Path(out) / "shard-001" / "audio" / f"{c.clip_id}.wav"
            tmp = wav.with_suffix(".wav.tmp")
            sf.write(tmp, _to_16k_mono(tar.extractfile(m).read()), TARGET_SR, format="WAV", subtype="PCM_16")
            tmp.replace(wav)

    def missing(c: Clip) -> bytes:
        raise FileNotFoundError(f"{lang}: {c.source} not in {tgz}")
    return _write(out, lang, "bibletts", chosen, missing,
                  {"clips_in_split": len(clips), "excluded_digits": sum(any(ch.isdigit() for ch in c.reference)
                                                                         for c in clips),
                   "max_clips": max_clips, "source": f"OpenSLR 129 {Path(tgz).name}, test + dev splits"})


# --- report --------------------------------------------------------------------------------------------------------

# Amharic writes the one-letter prepositions የ (of), በ (in), ከ (from) and ለ (for) joined to the next word (የቤተ, በሮም).
# v2 often writes them as their own word (የ ቤተ), which FLEURS counts as two errors per word; the FLEURS and WAXAL
# references almost never do (2 and 5 times in 1,597 and 8,124 words). Joining them back is a display rule like Greek's
# final sigma: it changes spacing only, never a letter.
AMHARIC_PROCLITICS = frozenset({"የ", "በ", "ከ", "ለ"})
JOIN = "+am-join"


def join_amharic_proclitics(text: str) -> str:
    """'የ ቤተ ክርስቲያን' -> 'የቤተ ክርስቲያን'. A proclitic at the end stays. O(words)."""
    words, out, i = text.split(), [], 0
    while i < len(words):
        if words[i] in AMHARIC_PROCLITICS and i + 1 < len(words):
            out.append(words[i] + words[i + 1])
            i += 2
        else:
            out.append(words[i])
            i += 1
    return " ".join(out)


def with_amharic_join(rows: list[dict]) -> list[dict]:
    """Each Omnilingual row again, under `<model>+am-join`, with the join rule applied to the hypothesis."""
    return rows + [dict(r, model=r["model"] + JOIN, hypothesis=join_amharic_proclitics(r.get("hypothesis") or ""))
                   for r in rows if "omnilingual" in r.get("model", "") and not r["model"].endswith(JOIN)]


def version_gap(lang: str, manifest_rows: list[dict], result_rows: list[dict], joined: bool = False) -> dict | None:
    """v2 minus v1, paired over the clips both finished (95% bootstrap over the set's groups), for WER and CER.
    None unless both versions were run. O(rows * clip length^2 + 1,000 * groups)."""
    from .europe import paired_difference
    from .wave4 import _group_sums
    manifest = {m["clip_id"]: m for m in manifest_rows}
    hyps: dict[str, dict] = {"v1": {}, "v2": {}}
    for r in result_rows:
        if r.get("clip_id") in manifest and int(r.get("repeat", 1)) == 1 and "omnilingual" in r.get("model", "") \
                and r["model"].endswith(JOIN) == joined:
            hyps[version_of(r["model"])[:2]][r["clip_id"]] = r.get("hypothesis") or ""
    common = sorted(set(hyps["v1"]) & set(hyps["v2"]))
    if not common:
        return None
    out = {"clips": len(common)}
    for metric in ("wer", "cer"):
        a = _group_sums(manifest, {k: hyps["v2"][k] for k in common}, lang, metric)
        b = _group_sums(manifest, {k: hyps["v1"][k] for k in common}, lang, metric)
        d, lo, hi = paired_difference(a, b, seed=421)
        out[metric] = {"diff": d, "ci": [lo, hi],
                       "better": "v2" if hi < 0 else "v1" if lo > 0 else "tie"}
    return out


# WAXAL v3's audit removed "~1.0 s recording cutoffs (lin, mlg, sna)": recordings that end after a second while the
# transcript runs on. 20 of our 300 Lingala clips are 1.0 s long (none in am, om or lg); they are left out of scoring.
WAXAL_MIN_SECONDS = 1.1


def _load(shards_root: Path, results_dir: Path) -> dict:
    from .results import load_results
    from .shards import read_manifest
    rows, _ = load_results(sorted(Path(results_dir).glob("*.jsonl"))) if Path(results_dir).exists() else ([], None)
    out = {}
    for lang in LANGUAGES:
        ip = Path(shards_root) / lang / "index.json"
        if not ip.exists():
            continue
        index = json.loads(ip.read_text(encoding="utf-8"))
        manifest = [m for name in index["shards"] for m in read_manifest(Path(shards_root) / lang / name)]
        if index.get("set") == "waxal":  # WAXAL's own v3 audit: some Lingala recordings stop at about 1.0 s
            kept = [m for m in manifest if float(m.get("audio_seconds", 0)) >= WAXAL_MIN_SECONDS]
            index = dict(index, excluded_truncated=len(manifest) - len(kept))
            manifest = kept
        ids = {m["clip_id"] for m in manifest}
        mine = [r for r in rows if r["clip_id"] in ids]
        if mine:
            res = score_language(lang, manifest, with_amharic_join(mine) if lang == "am" else mine)
            for s in res["models"].values():
                s["readable"] = readable(lang, s["wer"], s["cer"])
            out[lang] = {"index": index, "result": res, "v2_minus_v1": version_gap(lang, manifest, mine)}
            if lang == "am":
                out[lang]["v2_minus_v1_joined"] = version_gap(lang, manifest, with_amharic_join(mine), joined=True)
    return out


def version_of(model: str) -> str:
    """'v1' / 'v2' (+ ' + join rule') for Omnilingual; a specialist is named by its folder."""
    if "omnilingual" not in model:
        return f"specialist: {model}"
    v = "v2" if "-v2-" in model else "v1"
    return v + " + join rule" if model.endswith(JOIN) else v


def score_all(fleurs_shards: Path, fleurs_results: Path, heldout_shards: Path | None,
              heldout_results: Path | None) -> dict:
    sets = {"fleurs": _load(fleurs_shards, fleurs_results)}
    if heldout_shards:
        sets["heldout"] = _load(heldout_shards, heldout_results)
    return sets


def _p(x) -> str:
    return "–" if x is None or (isinstance(x, float) and math.isnan(x)) else f"{100 * x:.1f}%"


def _ci(rate, ci) -> str:
    return f"{_p(rate)} ({_p(ci[0])}–{_p(ci[1])})"


def render(sets: dict) -> str:
    out = ["<!-- generated by `python -m edacc_eval.africa421 report` (#421); do not edit by hand -->", "",
           "# Africa screen: Omnilingual 300M CTC v1 and v2 per language (#421)", "",
           "Method, bar and reading: [africa421-screen.md](africa421-screen.md). sherpa-onnx int8, whole files, M4 Mac "
           "mini. FLEURS test: digit-free clips, first 300 by sha1(clip id), 95% CI by sentence. WAXAL test: same rule, "
           "CI by speaker, 1-second cut-off recordings left out. BibleTTS test + dev: CI by chapter. Readable = WER <= "
           "20% (CER <= 6% for Zulu, Xhosa, Luganda); close = WER <= 30% and CER <= 8%.", "",
           "| Language | Set | Version | Clips | WER (95% CI) | CER (95% CI) | Accent-blind WER (95% CI) | "
           "Speed (x real time) | Readable? |", "|---|---|---|---:|---|---|---|---:|---|"]
    for lang, L in LANGUAGES.items():
        if L.region != "Africa":
            continue
        for set_name in ("fleurs", "heldout"):
            got = sets.get(set_name, {}).get(lang)
            if not got:
                continue
            label = "FLEURS" if set_name == "fleurs" else {"waxal": "WAXAL", "bibletts": "BibleTTS"}.get(
                got["index"].get("set"), got["index"].get("set", "held-out"))
            for model, s in sorted(got["result"]["models"].items(), key=lambda kv: version_of(kv[0])):
                blind = _ci(s["wer_accent_blind"], s["wer_accent_blind_ci"]) if s.get("wer_accent_blind_ci") \
                    else _p(s.get("wer_accent_blind"))
                out.append(f"| {L.name} | {label} | {version_of(model)} | {s['clips']} | {_ci(s['wer'], s['wer_ci'])} "
                           f"| {_ci(s['cer'], s['cer_ci'])} | {blind if lang in LATIN else '–'} | "
                           f"{s['x_realtime']:.1f}x | {s['readable']} |")
    out += ["", "**v2 minus v1**, paired over the same clips, points (95% CI); below 0 v2 is better.", "",
            "| Language | Set | Clips | WER | CER | Better (WER) |", "|---|---|---:|---|---|---|"]
    for lang, L in LANGUAGES.items():
        if L.region != "Africa":
            continue
        for set_name in ("fleurs", "heldout"):
            got = sets.get(set_name, {}).get(lang)
            if not got:
                continue
            label = "FLEURS" if set_name == "fleurs" else {"waxal": "WAXAL", "bibletts": "BibleTTS"}.get(
                got["index"].get("set"), "held-out")
            for key, note in (("v2_minus_v1", ""), ("v2_minus_v1_joined", ", both with the join rule")):
                g = got.get(key)
                if not g:
                    continue
                pts = lambda m: f"{100 * g[m]['diff']:+.1f} ({100 * g[m]['ci'][0]:+.1f} to {100 * g[m]['ci'][1]:+.1f})"
                out.append(f"| {L.name}{note} | {label} | {g['clips']} | {pts('wer')} | {pts('cer')} | "
                           f"{g['wer']['better']} |")
    return "\n".join(out) + "\n"


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="africa421")
    sub = ap.add_subparsers(dest="cmd", required=True)
    w = sub.add_parser("waxal")
    w.add_argument("--parquet", type=Path, nargs="+", required=True)
    w.add_argument("--lang", required=True)
    w.add_argument("--out", type=Path, required=True)
    w.add_argument("--max-clips", type=int, default=300)
    b = sub.add_parser("bibletts")
    b.add_argument("--tgz", type=Path, required=True)
    b.add_argument("--lang", required=True)
    b.add_argument("--out", type=Path, required=True)
    b.add_argument("--max-clips", type=int, default=300)
    r = sub.add_parser("report")
    r.add_argument("--fleurs-shards", type=Path, required=True)
    r.add_argument("--fleurs-results", type=Path, required=True)
    r.add_argument("--heldout-shards", type=Path)
    r.add_argument("--heldout-results", type=Path)
    r.add_argument("--out", type=Path, required=True)
    r.add_argument("--json-out", type=Path)
    a = ap.parse_args(argv)
    if a.cmd == "waxal":
        print(json.dumps(build_waxal(a.parquet, a.lang, a.out, a.max_clips), ensure_ascii=False))
    elif a.cmd == "bibletts":
        print(json.dumps(build_bibletts(a.tgz, a.lang, a.out, a.max_clips), ensure_ascii=False))
    else:
        sets = score_all(a.fleurs_shards, a.fleurs_results, a.heldout_shards, a.heldout_results)
        a.out.write_text(render(sets), encoding="utf-8")
        if a.json_out:
            a.json_out.write_text(json.dumps(sets, indent=2, ensure_ascii=False, default=lambda x: None)
                                  .replace("NaN", "null") + "\n", encoding="utf-8")
        print(a.out)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
