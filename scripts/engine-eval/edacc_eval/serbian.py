"""#204: Serbian captions, step 1. Scores Serbian ASR candidates on FLEURS sr_rs, script-independent.

Serbian is written in Cyrillic and Latin, a deterministic 1:1 mapping (one table for every platform:
Packages/CaptionCore/Tables/serbian-script.tsv, the same rules as CaptionCore's SerbianScript.swift). FLEURS references
are Cyrillic; Parakeet (no Serbian of its own, heard as Croatian) writes Latin. So both sides are transliterated to
Latin before scoring, and the Cyrillic score is reported beside it. Method: docs/perf/serbian-asr-design.md.
"""
from __future__ import annotations

import hashlib
import json
import math
import re
import tarfile
import unicodedata
from collections import defaultdict
from dataclasses import asdict, dataclass
from pathlib import Path

TABLE = Path(__file__).resolve().parents[3] / "Packages" / "CaptionCore" / "Tables" / "serbian-script.tsv"


# --- the table -----------------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class ScriptTable:
    cyr_to_lat: dict        # "љ" -> "lj"
    lat_to_cyr: dict        # "lj" -> "љ", "a" -> "а"
    splits: tuple           # (latin start, cyrillic), longest first
    latin_letters: frozenset


def load_table(path: Path = TABLE) -> ScriptTable:
    letters, splits = [], []
    for n, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip() or line.startswith("#"):
            continue
        cols = line.split("\t")
        if len(cols) != 3 or cols[0] not in ("letter", "split"):
            raise ValueError(f"{path} line {n}: expected 'letter|split<TAB>cyrillic<TAB>latin'")
        kind, cyr, lat = cols
        if cyr != cyr.lower() or lat != lat.lower():
            raise ValueError(f"{path} line {n}: the table is lowercase only")
        (letters if kind == "letter" else splits).append((cyr, lat))
    c2l = dict(letters)
    l2c = {lat: cyr for cyr, lat in letters}
    if len(c2l) != len(letters) or len(l2c) != len(letters):
        raise ValueError(f"{path}: a letter row repeats")
    return ScriptTable(c2l, l2c, tuple(sorted(((lat, cyr) for cyr, lat in splits), key=lambda p: -len(p[0]))),
                       frozenset(ch for lat in l2c for ch in lat))


_T = load_table()
# Unicode's one-code-point digraph letters (DŽ Dž dž LJ Lj lj NJ Nj nj), read as the two letters they stand for.
_LIGATURES = str.maketrans({"Ǆ": "DŽ", "ǅ": "Dž", "ǆ": "dž", "Ǉ": "LJ", "ǈ": "Lj", "ǉ": "lj",
                            "Ǌ": "NJ", "ǋ": "Nj", "ǌ": "nj"})


def _prep(text: str) -> str:
    return unicodedata.normalize("NFC", text).translate(_LIGATURES)


def to_latin(text: str, t: ScriptTable = _T) -> str:
    """Cyrillic -> Latin, letter by letter (rule 1 of the table). O(n)."""
    s = _prep(text)
    out = []
    for i, ch in enumerate(s):
        lat = t.cyr_to_lat.get(ch.lower())
        if lat is None:
            out.append(ch)
            continue
        if ch != ch.lower():
            if len(lat) == 1:
                lat = lat.upper()
            else:
                nxt = s[i + 1] if i + 1 < len(s) else ""
                prv = s[i - 1] if i > 0 else ""
                caps = (nxt.isalpha() and nxt.isupper()) or (not nxt.isalpha() and prv.isalpha() and prv.isupper())
                lat = lat.upper() if caps else lat[0].upper() + lat[1:]
        out.append(lat)
    return "".join(out)


def _case_like(src: str, cyr: str) -> str:
    if len(src) > 1 and src.isupper():
        return cyr.upper()
    return cyr[0].upper() + cyr[1:] if src[0].isupper() else cyr


def _foreign(tok: str, t: ScriptTable) -> bool:
    """A letter outside the Serbian Latin alphabet (q w x y, ä, another script) anywhere in the token."""
    return any(ch.isalpha() and ch.lower() not in t.latin_letters for ch in tok)


def _word_to_cyrillic(w: str, t: ScriptTable) -> str:
    low = w.lower()
    out, i = [], 0
    for lat, cyr in t.splits:
        if low.startswith(lat):
            out.append(_case_like(w[:len(lat)], cyr))
            i = len(lat)
            break
    while i < len(w):
        two = low[i:i + 2]
        if len(two) == 2 and two in t.lat_to_cyr:
            cyr = t.lat_to_cyr[two]
            out.append(cyr.upper() if w[i].isupper() else cyr)
            i += 2
            continue
        cyr = t.lat_to_cyr[low[i]]
        out.append(cyr.upper() if w[i].isupper() else cyr)
        i += 1
    return "".join(out)


_TOKEN = re.compile(r"\S+|\s+")
_WORD = re.compile(r"[^\W\d_]+")


def to_cyrillic(text: str, t: ScriptTable = _T) -> str:
    """Latin -> Cyrillic (rule 2): per word, longest match, split rows at the word start; a token (whitespace to
    whitespace) with a foreign letter, an email or a link stays Latin whole, so "Wi-Fi" is not half Cyrillic.
    O(n * splits)."""
    out = []
    for tok in _TOKEN.findall(_prep(text)):
        if tok.isspace() or "@" in tok or "://" in tok or tok.lower().startswith("www.") or _foreign(tok, t):
            out.append(tok)
        else:
            out.append(_WORD.sub(lambda m: _word_to_cyrillic(m.group(0), t), tok))
    return "".join(out)


# --- normalizer ----------------------------------------------------------------------------------------------------

_TAG = re.compile(r"<[^>]*>|\[[^\]]*\]|\{[^}]*\}")
_APOSTROPHES = re.compile(r"['’‘ʼʹ`´′]")
_BLIND = str.maketrans({"č": "c", "ć": "c", "š": "s", "ž": "z", "đ": "d"})


def normalize_sr(text: str | None, script: str = "latin", diacritics: bool = True) -> str:
    """Script-independent: both sides go to Latin first (and to Cyrillic from there for the Cyrillic score), then
    NFKC + casefold, markers dropped, apostrophes and punctuation become spaces. diacritics=False also folds
    č ć -> c, š -> s, ž -> z, đ -> d (Latin only), to show how much is just the hooks."""
    if not text:
        return ""
    s = to_latin(text)
    s = unicodedata.normalize("NFKC", s).casefold()
    if script == "cyrillic":
        s = to_cyrillic(s)
    elif not diacritics:
        s = s.translate(_BLIND)
    s = _TAG.sub(" ", s)
    s = _APOSTROPHES.sub(" ", s)
    s = re.sub(r"[\W_]+", " ", s)
    return " ".join(s.split())


# --- data ----------------------------------------------------------------------------------------------------------

def has_digit(text: str) -> bool:
    return any(ch.isdigit() for ch in text)


def select_clips(clips: list, n: int | None) -> list:
    """#318's rule: references with a digit left out, then the first n by sha1(clip_id); returned in clip-id order."""
    free = [c for c in clips if not has_digit(c.reference)]
    free.sort(key=lambda c: hashlib.sha1(c.clip_id.encode()).hexdigest())
    return sorted(free[:n] if n is not None else free, key=lambda c: c.clip_id)


def build_shard(corpus_dir: Path, out_dir: Path, max_clips: int = 300, lang: str = "sr", config: str = "sr_rs") -> dict:
    """FLEURS <config>/test.{tsv,tar.gz} -> <out>/shard-001/{audio/*.wav, manifest.jsonl} + index.json. Rerunnable."""
    import soundfile as sf

    from .fleurs import _to_16k_mono, read_tsv
    from .shards import TARGET_SR

    src = Path(corpus_dir) / config
    all_clips = read_tsv(src / "test.tsv", lang)
    clips = select_clips(all_clips, max_clips)
    shard = Path(out_dir) / "shard-001"
    (shard / "audio").mkdir(parents=True, exist_ok=True)
    where = {c.file_name: c for c in clips}
    written = set()
    with tarfile.open(src / "test.tar.gz", "r:gz") as tar:
        for member in tar:
            c = where.get(Path(member.name).name) if member.isfile() else None
            if c is None:
                continue
            wav = shard / "audio" / f"{c.clip_id}.wav"
            tmp = wav.with_suffix(".wav.tmp")
            sf.write(tmp, _to_16k_mono(tar.extractfile(member).read()), TARGET_SR, format="WAV", subtype="PCM_16")
            tmp.replace(wav)
            written.add(c.file_name)
    if set(where) - written:
        raise FileNotFoundError(f"{len(set(where) - written)} clip(s) not in the tarball")
    with (shard / "manifest.jsonl").open("w", encoding="utf-8") as fh:
        for c in clips:
            fh.write(json.dumps({"clip_id": c.clip_id, "file": f"audio/{c.clip_id}.wav", "split": "test", "speaker": "",
                                 "accent": config, "gender": c.gender, "language": lang, "locale": [],
                                 "group": c.group, "reference": c.reference, "audio_seconds": c.audio_seconds},
                                ensure_ascii=False) + "\n")
    summary = {"language": lang, "config": config, "clips": len(clips), "sentences": len({c.group for c in clips}),
               "audio_hours": round(sum(c.audio_seconds for c in clips) / 3600, 3), "clips_in_split": len(all_clips),
               "excluded_digits": sum(has_digit(c.reference) for c in all_clips), "max_clips": max_clips,
               "selection": "references with no digit, then the first max_clips by sha1(clip_id)"}
    (Path(out_dir) / "index.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    return summary


# --- scoring -------------------------------------------------------------------------------------------------------

@dataclass
class Rate:
    rate: float
    ci_low: float
    ci_high: float
    errors: int
    n: int


@dataclass
class EngineScore:
    label: str
    clips: int
    wer_latin: Rate
    cer_latin: Rate
    wer_cyrillic: Rate
    cer_cyrillic: Rate
    wer_no_diacritics: Rate
    cyrillic_output_share: float   # share of hypothesis letters that were Cyrillic (Parakeet heard Russian, ...)
    x_realtime: float
    ijekavian_share: float = 0.0   # share of Latin word errors that are only the yat reflex (mjesto for mesto)


def _reflex_variants(word: str) -> set:
    """The word with each ije / je read as e: Croatian and Bosnian write the old yat as ije / je (ijekavian), Serbian
    as spoken in Serbia (FLEURS sr_rs) as e (ekavian): mjesto / mesto, vrijeme / vreme."""
    out = set()
    for a in ("ije", "je"):
        i = word.find(a)
        while i >= 0:
            out.add(word[:i] + "e" + word[i + len(a):])
            i = word.find(a, i + 1)
    return out


def yat_only(ref_word: str, hyp_word: str) -> bool:
    """A substitution that is only ekavian vs ijekavian, in either direction."""
    return ref_word in _reflex_variants(hyp_word) or hyp_word in _reflex_variants(ref_word)


def _rate(per_group: dict) -> Rate:
    from .wer import bootstrap_ci
    e = sum(v[0] for v in per_group.values())
    n = sum(v[1] for v in per_group.values())
    lo, hi = bootstrap_ci(per_group, seed=204)
    return Rate(e / n if n else math.nan, lo, hi, e, n)


def score_engine(label: str, manifest: dict, rows: list[dict]) -> EngineScore:
    """manifest: clip_id -> manifest row; rows: this engine's result lines on the clips being compared."""
    from .wer import align_counts, char_counts
    groups = {k: defaultdict(lambda: [0, 0]) for k in ("wl", "cl", "wc", "cc", "wb")}
    from .wer import align_pairs
    cyr = letters = yat = 0
    audio = proc = 0.0
    for r in rows:
        m = manifest[r["clip_id"]]
        g, ref, hyp = m["group"], m["reference"], r.get("hypothesis") or ""
        for key, script, dia, fn in (("wl", "latin", True, align_counts), ("cl", "latin", True, char_counts),
                                     ("wc", "cyrillic", True, align_counts), ("cc", "cyrillic", True, char_counts),
                                     ("wb", "latin", False, align_counts)):
            c = fn(normalize_sr(ref, script, dia), normalize_sr(hyp, script, dia))
            groups[key][g][0] += c.errors
            groups[key][g][1] += c.n
        rw, hw = normalize_sr(ref).split(), normalize_sr(hyp).split()
        yat += sum(1 for i, j in align_pairs(rw, hw) if i is not None and j is not None and rw[i] != hw[j]
                   and yat_only(rw[i], hw[j]))
        cyr += sum("Ѐ" <= ch <= "ӿ" for ch in hyp)
        letters += sum(ch.isalpha() for ch in hyp)
        audio += float(m["audio_seconds"])
        proc += float(r.get("processing_seconds") or 0)
    rates = {k: _rate({g: tuple(v) for g, v in d.items()}) for k, d in groups.items()}
    return EngineScore(label, len(rows), rates["wl"], rates["cl"], rates["wc"], rates["cc"], rates["wb"],
                       cyr / letters if letters else 0.0, audio / proc if proc else math.nan,
                       yat / rates["wl"].errors if rates["wl"].errors else 0.0)


def _load(paths) -> dict:
    """(engine, model) -> clip_id -> row (first repeat, rows with an error dropped)."""
    by = defaultdict(dict)
    for p in paths:
        for line in Path(p).read_text(encoding="utf-8").splitlines():
            try:
                r = json.loads(line)
            except json.JSONDecodeError:
                continue
            if r.get("error") or int(r.get("repeat", 1)) != 1:
                continue
            by[(r.get("engine", "?"), r.get("model", "?"))].setdefault(r["clip_id"], r)
    return by


MIN_SUBSET = 50  # an engine too slow for all 300 clips is compared on the clips it finished, if at least this many


def score_all(shard_dir: Path, results_dir: Path) -> tuple[list[EngineScore], int, dict, dict]:
    """Every finished engine on all clips; then, for each unfinished engine with MIN_SUBSET clips or more, every
    engine (it included) on that engine's clips, so the comparison stays paired."""
    manifest = {}
    for line in (Path(shard_dir) / "manifest.jsonl").read_text(encoding="utf-8").splitlines():
        m = json.loads(line)
        manifest[m["clip_id"]] = m
    by = _load(sorted(Path(results_dir).glob("sr-*.jsonl")))
    done = {k: v for k, v in by.items() if set(manifest) <= set(v)}  # only engines that finished every clip
    common = set(manifest)
    scores = [score_engine(f"{e} / {m}", manifest, [rows[c] for c in sorted(common)]) for (e, m), rows in
              sorted(done.items())]
    partial = {f"{e} / {m}": len(v) for (e, m), v in by.items() if (e, m) not in done}
    subsets = {}
    for (e, m), rows in sorted(by.items()):
        clips = sorted(set(rows) & set(manifest))
        if (e, m) in done or len(clips) < MIN_SUBSET:
            continue
        subsets[f"{e} / {m}"] = [score_engine(f"{e2} / {m2}", manifest, [r2[c] for c in clips])
                                  for (e2, m2), r2 in sorted(by.items()) if (e2, m2) in done or (e2, m2) == (e, m)]
    return scores, len(common), partial, subsets


def _pct(r: Rate) -> str:
    return f"{100 * r.rate:.1f}% ({100 * r.ci_low:.1f}–{100 * r.ci_high:.1f})"


def write_report(shard_dir: Path, results_dir: Path, out: Path, json_out: Path | None = None) -> list[EngineScore]:
    scores, clips, partial, subsets = score_all(shard_dir, results_dir)

    def table(rows):
        out = ["| Engine | WER, Latin | CER, Latin | WER, Cyrillic | CER, Cyrillic | WER, no hooks (č→c) | "
               "Cyrillic in output | errors that are only ije/je for e | x real time |",
               "|---|---|---|---|---|---|---|---|---|"]
        for s in sorted(rows, key=lambda s: s.wer_latin.rate):
            out.append(f"| {s.label} | {_pct(s.wer_latin)} | {_pct(s.cer_latin)} | {_pct(s.wer_cyrillic)} | "
                       f"{_pct(s.cer_cyrillic)} | {_pct(s.wer_no_diacritics)} | {100 * s.cyrillic_output_share:.1f}% | "
                       f"{100 * s.ijekavian_share:.0f}% | {s.x_realtime:.0f} |")
        return out

    lines = [f"FLEURS sr_rs, {clips} clips (95% CI: bootstrap over sentences, 1,000 resamples). Generated by "
             "`edacc_eval.cli report-serbian`.", ""] + table(scores)
    for name, rows in subsets.items():
        n = rows[0].clips if rows else 0
        lines += ["", f"### On the {n} clips {name} finished (paired subset)", ""] + table(rows)
    if partial:
        lines += ["", f"Not finished: {', '.join(f'{k} ({v} clips)' for k, v in sorted(partial.items()))}."]
    Path(out).write_text("\n".join(lines) + "\n", encoding="utf-8")
    if json_out:
        Path(json_out).write_text(json.dumps({"clips": clips, "engines": [asdict(s) for s in scores],
                                              "partial": partial,
                                              "subsets": {k: [asdict(s) for s in v] for k, v in subsets.items()}},
                                             indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return scores
