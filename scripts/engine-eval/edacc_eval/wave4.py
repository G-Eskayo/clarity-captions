"""#323: wave 4 screen. Open ONNX models (the Android path; sherpa-onnx or onnx-asr runtimes, model files as data) vs
Apple's DictationTranscriber where Apple has an on-device model, FLEURS read speech, 100 digit-free clips a language.
Method and results: docs/perf/wave4-screen.md and wave4-fleurs-results.md.

Verdict rule (ADR 0032): Seal's own engine has to beat Apple's in every language. A paired bootstrap of ours minus
Apple's error rate over FLEURS sentences: the whole 95% interval below 0 is ours, above 0 Apple's, else a tie.
"""
from __future__ import annotations

import datetime as dt
import json
import math
import re
import socket
import unicodedata
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

from .europe import paired_difference
from .wer import align_counts, bootstrap_ci, char_counts


@dataclass(frozen=True)
class Wave4Language:
    name: str
    config: str             # FLEURS config
    locales: tuple          # DictationTranscriber locales on macOS 26.7.3 (docs/research/apple-speech-locales-macos-26.7.3.json)
    region: str


LANGUAGES = {
    "hi": Wave4Language("Hindi", "hi_in", ("hi-IN",), "Asia"),
    "id": Wave4Language("Indonesian", "id_id", ("id-ID",), "Asia"),
    "tr": Wave4Language("Turkish", "tr_tr", ("tr-TR",), "Asia"),
    "th": Wave4Language("Thai", "th_th", ("th-TH",), "Asia"),
    "sw": Wave4Language("Swahili", "sw_ke", (), "Africa"),
    "am": Wave4Language("Amharic", "am_et", (), "Africa"),
    "ha": Wave4Language("Hausa", "ha_ng", (), "Africa"),
    "yo": Wave4Language("Yoruba", "yo_ng", (), "Africa"),
    # #427: Malay (DictationTranscriber ms-MY) and Tagalog/Filipino (Apple has nothing; FLEURS calls it fil_ph).
    "ms": Wave4Language("Malay", "ms_my", ("ms-MY",), "Asia"),
    "tl": Wave4Language("Tagalog/Filipino", "fil_ph", (), "Asia"),
    # #421: the rest of the wave 4 Africa table that FLEURS has (Kinyarwanda isn't in FLEURS), plus Luganda and
    # Lingala, which cost one more download each. Apple has none of them on device.
    "om": Wave4Language("Oromo", "om_et", (), "Africa"),
    "ig": Wave4Language("Igbo", "ig_ng", (), "Africa"),
    "so": Wave4Language("Somali", "so_so", (), "Africa"),
    "zu": Wave4Language("Zulu", "zu_za", (), "Africa"),
    "xh": Wave4Language("Xhosa", "xh_za", (), "Africa"),
    "wo": Wave4Language("Wolof", "wo_sn", (), "Africa"),
    "af": Wave4Language("Afrikaans", "af_za", (), "Africa"),
    "lg": Wave4Language("Luganda", "lg_ug", (), "Africa"),
    "ln": Wave4Language("Lingala", "ln_cd", (), "Africa"),
}
# Thai is written without spaces between words, and FLEURS' Thai spacing is phrase-level and inconsistent, so its
# headline is CER over characters with every space removed. Every other language: WER.
NO_SPACE_SCRIPTS = frozenset({"th"})

# Spelling variants folded on both sides, so a model isn't charged for an orthographic choice the language allows:
# Hindi chandrabindu (ँ) = anusvara (ं) and the nukta (़) dropped (चाँदी / चांदी, फ़ोटो / फोटो: both in print);
# Amharic homophone letters, whose choice is etymological (the common Amharic ASR folding: ሐ ኀ ኸ → ሀ, ሠ → ሰ,
# ዐ → አ, ፀ → ጸ, each with its vowel orders).
_HINDI_FOLD = str.maketrans({"ँ": "ं", "़": None})


def _ethiopic_fold() -> dict:
    table = {}
    for src, dst in ((0x1210, 0x1200), (0x1280, 0x1200), (0x12B8, 0x1200), (0x1220, 0x1230), (0x12D0, 0x12A0),
                     (0x1340, 0x1338)):
        for order in range(7):  # the seven vowel orders of each consonant row
            table[src + order] = dst + order
    return table


_AMHARIC_FOLD = _ethiopic_fold()
APPLE_ENGINE = "apple-dictation"
# Latin-script languages also get an accent-blind WER (combining marks stripped after NFD): Yoruba's tone marks and
# under-dots are often left off in everyday writing, so it shows how much of a gap is diacritics. Never for scripts
# whose vowels are marks (Devanagari, Thai), where stripping them would erase letters.
LATIN = frozenset({"id", "tr", "sw", "ha", "yo", "ms", "tl", "om", "ig", "so", "zu", "xh", "wo", "af", "lg", "ln"})


def strip_marks(text: str) -> str:
    return unicodedata.normalize("NFC", "".join(ch for ch in unicodedata.normalize("NFD", text)
                                                 if not unicodedata.combining(ch)))


# --- normalizer ----------------------------------------------------------------------------------------------------

_TAG = re.compile(r"<[^>]*>|\[[^\]]*\]|\{[^}]*\}")
_INTEGER = re.compile(r"\d+")
_NUM2WORDS_OK: dict[str, bool] = {}


def _num_words(digits: str, lang: str) -> str:
    from num2words import num2words
    if _NUM2WORDS_OK.get(lang) is False:
        return f" {digits} "
    try:
        w = num2words(int(digits), lang=lang)
    except NotImplementedError:
        _NUM2WORDS_OK[lang] = False
        return f" {digits} "
    except (OverflowError, ValueError):
        return f" {digits} "
    _NUM2WORDS_OK[lang] = True
    return f" {w.casefold()} "


def normalize_wave4(text: str | None, lang: str) -> str:
    """NFKC + casefold; <...> [...] {...} markers dropped; every punctuation, symbol, separator or control character
    becomes a space. Letters, marks and numbers stay: unlike #318's `[\\W_]+`, which splits Devanagari and Thai words
    at every vowel sign (combining marks are not `\\w` in Python). Hypothesis digits are read as words where num2words
    has the language (references with digits are never scored); otherwise a digit stays a token, the same for every
    engine. O(len(text))."""
    if not text:
        return ""
    s = unicodedata.normalize("NFKC", text).casefold()
    if lang == "hi":
        s = s.translate(_HINDI_FOLD)
    elif lang == "am":
        s = s.translate(_AMHARIC_FOLD)
    s = _TAG.sub(" ", s)
    s = _INTEGER.sub(lambda m: _num_words(m.group(0), lang), s)
    s = "".join(" " if unicodedata.category(ch)[0] in "PSZC" else ch for ch in s)
    return " ".join(s.split())


def cer_text(normalized: str, lang: str) -> str:
    return normalized.replace(" ", "") if lang in NO_SPACE_SCRIPTS else " ".join(normalized.split())


# --- verdict -------------------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Verdict:
    winner: str
    reason: str


def verdict(diff: float, lo: float, hi: float, has_apple: bool) -> Verdict:
    if not has_apple:
        return Verdict("ours (Apple has no model)", "Apple has no on-device model for this language")
    if math.isnan(diff):
        return Verdict("not scored", "no clips both engines finished")
    pts = f"{100 * diff:+.1f} points (95% CI {100 * lo:+.1f} to {100 * hi:+.1f})"
    if hi < 0:
        return Verdict("ours", pts)
    if lo > 0:
        return Verdict("Apple", pts)
    return Verdict("tie", pts)


# --- scoring -------------------------------------------------------------------------------------------------------

def _group_sums(manifest: dict, hyps: dict, lang: str, metric: str) -> dict:
    out: dict[str, list] = defaultdict(lambda: [0, 0])
    for cid, hyp in hyps.items():
        m = manifest[cid]
        ref, h = normalize_wave4(m["reference"], lang), normalize_wave4(hyp, lang)
        if metric == "blind":
            c = align_counts(strip_marks(ref), strip_marks(h))
        elif metric == "wer":
            c = align_counts(ref, h)
        else:
            c = char_counts(cer_text(ref, lang), cer_text(h, lang)) if lang not in NO_SPACE_SCRIPTS else \
                _char_counts_nospace(cer_text(ref, lang), cer_text(h, lang))
        g = out[m.get("group") or cid]
        g[0] += c.errors
        g[1] += c.n
    return {k: tuple(v) for k, v in out.items()}


def _char_counts_nospace(ref: str, hyp: str):
    from .wer import _align
    return _align(list(ref), list(hyp))


def _cell(sums: dict) -> dict:
    e = sum(v[0] for v in sums.values())
    n = sum(v[1] for v in sums.values())
    lo, hi = bootstrap_ci(sums, seed=323)
    return {"rate": e / n if n else math.nan, "ci": [lo, hi]}


def score_language(lang: str, manifest_rows: list[dict], result_rows: list[dict]) -> dict:
    """Every model on every clip it finished; each open model paired with Apple's best locale on the clips both
    finished. O(rows * clip length^2) for the alignments, O(1,000 * sentences) per bootstrap."""
    manifest = {m["clip_id"]: m for m in manifest_rows}
    headline = "cer" if lang in NO_SPACE_SCRIPTS else "wer"
    by_model: dict[tuple, dict] = defaultdict(dict)
    meta: dict[str, dict] = {}
    for r in result_rows:
        if r.get("clip_id") not in manifest or int(r.get("repeat", 1)) != 1:
            continue
        by_model[(r["engine"], r["model"])][r["clip_id"]] = r.get("hypothesis") or ""
        mm = meta.setdefault(r["model"], {"engine": r["engine"], "version": str(r.get("engine_version", "")),
                                          "audio": 0.0, "proc": 0.0})
        mm["audio"] += float(r.get("audio_seconds", 0))
        mm["proc"] += float(r.get("processing_seconds", 0))

    def summary(hyps):
        w, c = _group_sums(manifest, hyps, lang, "wer"), _group_sums(manifest, hyps, lang, "cer")
        cw, cc = _cell(w), _cell(c)
        blind = _cell(_group_sums(manifest, hyps, lang, "blind")) if lang in LATIN else None
        return {"clips": len(hyps), "wer": cw["rate"], "wer_ci": cw["ci"], "cer": cc["rate"], "cer_ci": cc["ci"],
                "wer_accent_blind": blind["rate"] if blind else None,
                "wer_accent_blind_ci": blind["ci"] if blind else None}, w, c

    models, apple = {}, None
    for (engine, model), hyps in sorted(by_model.items()):
        s, _, _ = summary(hyps)
        s["engine"] = engine
        s["x_realtime"] = meta[model]["audio"] / meta[model]["proc"] if meta[model]["proc"] else math.nan
        s["version"] = meta[model]["version"]
        if engine == APPLE_ENGINE:
            if apple is None or s[headline] < apple[headline]:
                apple = dict(s, model=model)
        else:
            models[model] = s
    vs = {}
    if apple:
        ahyps = by_model[(APPLE_ENGINE, apple["model"])]
        for (engine, model), hyps in by_model.items():
            if engine == APPLE_ENGINE:
                continue
            common = sorted(set(hyps) & set(ahyps))
            mine = _group_sums(manifest, {k: hyps[k] for k in common}, lang, headline)
            theirs = _group_sums(manifest, {k: ahyps[k] for k in common}, lang, headline)
            d = paired_difference(mine, theirs, seed=323) if common else (math.nan,) * 3
            v = verdict(*d, has_apple=True)
            vs[model] = {"clips": len(common), "diff": d[0], "ci": [d[1], d[2]], "winner": v.winner,
                         "reason": v.reason}
    return {"language": lang, "headline": headline, "models": models, "apple": apple, "vs_apple": vs}


# --- report --------------------------------------------------------------------------------------------------------

def _p(x) -> str:
    return "–" if x is None or (isinstance(x, float) and math.isnan(x)) else f"{100 * x:.1f}%"


def _ci(rate, ci) -> str:
    return f"{_p(rate)} ({_p(ci[0])}–{_p(ci[1])})"


def render_report(results: dict, index: dict) -> str:
    now = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    out = ["# Wave 4 screen: open ONNX models vs Apple on FLEURS (#323)", "",
           "Generated by `scripts/engine-eval` (`report-wave4`). Do not edit by hand. Method and reading: "
           "[wave4-screen.md](wave4-screen.md).", "", f"{now}. Read speech (FLEURS test, 100 digit-free clips a "
           "language, fixed by sha1(clip_id)). WER pooled over clips; CER over characters (Thai: spaces removed, "
           "Thai's headline). 95% intervals: 1,000 bootstrap resamples of FLEURS sentences. **Gap** = ours minus "
           "Apple's best locale on the clips both finished, paired; below 0 ours is ahead.", ""]
    for lang, r in results.items():
        L = LANGUAGES[lang]
        i = index.get(lang, {})
        out += [f"## {L.name} (`{L.config}`, {L.region})", "",
                f"Clips in split {i.get('clips_in_split', '?')}, digit references left out "
                f"{i.get('excluded_digits', '?')}. Headline: **{r['headline'].upper()}**.", "",
                "| Engine / model | Clips | WER (95% CI) | CER (95% CI) | Accent-blind WER | Speed (x real time, Mac mini CPU) | "
                "Gap vs Apple, headline points (95% CI) | Winner |", "|---|---:|---|---|---:|---:|---|---|"]
        rows = list(r["models"].items())
        if r["apple"]:
            rows.append((r["apple"]["model"], r["apple"]))
        for model, s in rows:
            v = r["vs_apple"].get(model)
            gap = "–" if not v or math.isnan(v["diff"]) else \
                f"{100 * v['diff']:+.1f} ({100 * v['ci'][0]:+.1f} to {100 * v['ci'][1]:+.1f})"
            win = v["winner"] if v else ("ours (Apple has no model)" if not L.locales else "Apple not scored yet")
            out.append(f"| `{model}` | {s['clips']} | {_ci(s['wer'], s['wer_ci'])} | {_ci(s['cer'], s['cer_ci'])} | "
                       f"{_p(s.get('wer_accent_blind'))} | {s['x_realtime']:.0f}x | {gap} | {win if s.get('engine') != APPLE_ENGINE else '(Apple)'} |")
        out.append("")
    return "\n".join(out)


def write_report(shards_root: Path, results_dir: Path, out: Path, json_out: Path | None = None) -> dict:
    from .results import load_results
    from .shards import read_manifest

    rows, _ = load_results(sorted(Path(results_dir).glob("*.jsonl")))
    results, index = {}, {}
    for lang in LANGUAGES:
        ip = Path(shards_root) / lang / "index.json"
        if not ip.exists():
            continue
        index[lang] = json.loads(ip.read_text(encoding="utf-8"))
        manifest = [m for name in index[lang]["shards"] for m in read_manifest(Path(shards_root) / lang / name)]
        ids = {m["clip_id"] for m in manifest}
        mine = [r for r in rows if r["clip_id"] in ids]
        if mine:
            results[lang] = score_language(lang, manifest, mine)
    Path(out).write_text(render_report(results, index), encoding="utf-8")
    if json_out:
        Path(json_out).write_text(json.dumps(results, indent=2, ensure_ascii=False,
                                             default=lambda x: None).replace("NaN", "null") + "\n", encoding="utf-8")
    return results


# --- runners (ONNX as data; sherpa-onnx / onnx-asr are runtimes, no upstream model code) ----------------------------

KINDS = ("omnilingual", "dolphin", "onnx-asr", "nemotron", "zipformer-ctc", "zipformer2-ctc-streaming")


def make_transcriber(model_dir: Path, kind: str, threads: int, quantization: str | None = "int8",
                     model_type: str | None = None):
    """quantization: the onnx-asr export variant ("int8" = <part>.int8.onnx, None = the fp32 <part>.onnx; #427 scores
    both). model_type overrides config.json's, e.g. "nemo-conformer-ctc" for a hybrid export's CTC head (#427)."""
    import soundfile as sf
    model_dir = Path(model_dir)
    if kind not in KINDS:
        raise ValueError(f"kind {kind!r}: one of {KINDS}")
    if kind == "onnx-asr":
        import onnx_asr
        mtype = model_type or json.loads((model_dir / "config.json").read_text())["model_type"]  # nemo-conformer-tdt
        mdl = onnx_asr.load_model(mtype, str(model_dir), quantization=quantization)

        def t(path: Path) -> str:
            return str(mdl.recognize(str(path))).strip()
        return t, f"onnx-asr {onnx_asr.__version__} {mtype} {quantization or 'fp32'}"
    import sherpa_onnx
    if kind == "zipformer-ctc":  # #427 Scicom Tiny-Malaysian-STT-CTC: whole clips, as its card runs it
        rec = sherpa_onnx.OfflineRecognizer.from_zipformer_ctc(
            model=str(model_dir / "model.int8.onnx"), tokens=str(model_dir / "tokens.txt"), num_threads=threads,
            sample_rate=16000, feature_dim=80)
    elif kind == "zipformer2-ctc-streaming":  # #427 the same weights exported for live audio, chunked
        import numpy as np
        orec = sherpa_onnx.OnlineRecognizer.from_zipformer2_ctc(
            model=str(model_dir / "model.int8.onnx"), tokens=str(model_dir / "tokens.txt"), num_threads=threads,
            sample_rate=16000, feature_dim=80, decoding_method="greedy_search")

        def live_t(path: Path) -> str:
            samples, sr = sf.read(str(path), dtype="float32")
            st = orec.create_stream()
            st.accept_waveform(sr, samples)
            st.accept_waveform(sr, np.zeros(int(sr * 1.0), dtype=np.float32))  # flush the look-ahead
            st.input_finished()
            while orec.is_ready(st):
                orec.decode_stream(st)
            return str(orec.get_result(st)).strip()
        return live_t, f"sherpa-onnx {sherpa_onnx.__version__} streaming, {threads} threads"
    if kind == "nemotron":  # streaming transducer, language auto-detected; whole clip fed, then 1.5 s of silence
        import numpy as np
        rec = sherpa_onnx.OnlineRecognizer.from_transducer(
            tokens=str(model_dir / "tokens.txt"), encoder=str(model_dir / "encoder.int8.onnx"),
            decoder=str(model_dir / "decoder.int8.onnx"), joiner=str(model_dir / "joiner.int8.onnx"),
            num_threads=threads, feature_dim=128)

        def stream_t(path: Path) -> str:
            samples, sr = sf.read(str(path), dtype="float32")
            st = rec.create_stream()
            st.accept_waveform(sr, samples)
            st.accept_waveform(sr, np.zeros(int(sr * 1.5), dtype=np.float32))
            st.input_finished()
            while rec.is_ready(st):
                rec.decode_stream(st)
            return str(rec.get_result(st)).strip()
        return stream_t, f"sherpa-onnx {sherpa_onnx.__version__} streaming, {threads} threads"
    if kind != "zipformer-ctc":
        factory = {"omnilingual": sherpa_onnx.OfflineRecognizer.from_omnilingual_asr_ctc,
                   "dolphin": sherpa_onnx.OfflineRecognizer.from_dolphin_ctc}[kind]
        rec = factory(model=str(model_dir / "model.int8.onnx"), tokens=str(model_dir / "tokens.txt"),
                      num_threads=threads)

    def transcribe(path: Path) -> str:
        samples, sr = sf.read(str(path), dtype="float32")
        stream = rec.create_stream()
        stream.accept_waveform(sr, samples)
        rec.decode_stream(stream)
        return stream.result.text.strip()
    return transcribe, f"sherpa-onnx {sherpa_onnx.__version__}, {threads} threads"


def run_shard(shard_dir: Path, results: Path, model_dir: Path, kind: str, threads: int,
              quantization: str | None = "int8", model_type: str | None = None, model_name: str | None = None) -> dict:
    """model_name labels the results (default: the model folder's name); #427 runs one folder as several builds."""
    from .runner import run_loop
    from .shards import read_manifest
    transcribe, version = make_transcriber(model_dir, kind, threads, quantization, model_type)
    engine = "onnx-asr" if kind == "onnx-asr" else "sherpa-onnx"
    return run_loop(read_manifest(Path(shard_dir)), Path(shard_dir), Path(results), engine=engine,
                    model=model_name or Path(model_dir).name, version=version, repeats=1, transcribe=transcribe,
                    shard_number=int(Path(shard_dir).name.split("-")[-1]), host=socket.gethostname())
