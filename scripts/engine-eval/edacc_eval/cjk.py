"""#385: Japanese, Korean, Mandarin and Cantonese. Open ONNX models (the Android path; sherpa-onnx as a runtime, model
files as data) against Apple's SpeechTranscriber (the engine the iPhone uses for these four today), FLEURS read
speech, the same digit-free clips for every engine. Method and results: docs/perf/cjk-vs-apple.md.

Headline: character error rate (CER) after one normaliser on both sides:
  - NFKC (full-width letters and digits become ASCII), casefold;
  - Chinese and Cantonese: OpenCC Traditional -> Simplified (`t2s`) on both sides, so a model is never charged for
    writing 說 where the reference has 说; `两` -> `二` (the same number either way);
  - digits read out in the language's own numerals (2023 -> 二千零二十三 / 二千二十三 / 이천이십삼; a 4-digit year
    before 年 digit by digit in Chinese: 二零二三年), decimals with 点 / 점, N% as 百分之N / Nパーセント / N퍼센트.
    References with a digit are left out (europe.select_clips), so only hypotheses are read;
  - every punctuation, symbol, separator and control character removed (spaces too: none of the four marks word
    boundaries the same way in every transcript; Korean spacing is inconsistent across engines).
Japanese gets no script conversion: kana against kanji is a real spelling difference, charged to every engine alike.

Verdict rule (ADR 0032): a paired bootstrap of ours minus Apple's CER over FLEURS sentences (1,000 resamples); the
whole 95% interval below 0 is ours, above 0 Apple's, else a tie. Cantonese is scored only against Cantonese
references and Apple's Cantonese locales, never Mandarin's.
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
from .wer import _align, bootstrap_ci

APPLE_ENGINE = "apple-speechanalyzer"  # engine-eval's `--engines apple`: SpeechTranscriber, the app's path


@dataclass(frozen=True)
class CjkLanguage:
    name: str
    config: str        # FLEURS config
    locales: tuple     # Apple SpeechTranscriber locales for this language (and only this language)
    script: str        # "hans": fold to Simplified with OpenCC; "ja" / "ko": no script fold


LANGUAGES = {
    "ja": CjkLanguage("Japanese", "ja_jp", ("ja-JP",), "ja"),
    "ko": CjkLanguage("Korean", "ko_kr", ("ko-KR",), "ko"),
    "zh": CjkLanguage("Mandarin", "cmn_hans_cn", ("zh-CN",), "hans"),
    # Cantonese: Apple's yue-CN and zh-HK (Hong Kong Cantonese). Never zh-CN / zh-TW, which are Mandarin.
    "yue": CjkLanguage("Cantonese", "yue_hant_hk", ("yue-CN", "zh-HK"), "hans"),
}
MANDARIN_LOCALES = frozenset({"zh-CN", "zh-TW", "cmn-Hans-CN", "cmn-Hant-TW"})


# --- numbers -------------------------------------------------------------------------------------------------------

_ZH_DIGITS = "零一二三四五六七八九"
_KO_DIGITS = ["", "일", "이", "삼", "사", "오", "육", "칠", "팔", "구"]
_KO_ZERO = "영"


def _section(n: int, lang: str) -> str:
    """0 < n < 10,000 in the units 千百十. Chinese keeps 零 for an inner gap (一百零五) and 一 before 十 inside a
    number; Japanese and Korean drop zeros and the 1 before 十/百/千 (百五, 백오)."""
    units = (("千", "천"), ("百", "백"), ("十", "십"))
    out, zero_gap = [], False
    for i, (zh_u, ko_u) in enumerate(units):
        d = n // (10 ** (3 - i)) % 10
        if d == 0:
            zero_gap = bool(out)
            continue
        if lang == "ko":
            out.append(("" if d == 1 else _KO_DIGITS[d]) + ko_u)
        elif lang == "ja":
            out.append(("" if d == 1 else _ZH_DIGITS[d]) + zh_u)
        else:
            if zero_gap:
                out.append("零")
            out.append(_ZH_DIGITS[d] + zh_u)
        zero_gap = False
    d = n % 10
    if d:
        if lang == "ko":
            out.append(_KO_DIGITS[d])
        else:
            if lang not in ("ja",) and zero_gap:
                out.append("零")
            out.append(_ZH_DIGITS[d])
    return "".join(out)


def read_integer(n: int, lang: str) -> str:
    """A non-negative integer in the language's numerals. zh and yue share the Chinese reading. O(digits)."""
    if n == 0:
        return _KO_ZERO if lang == "ko" else "零"
    big = (("兆", "조"), ("亿", "억"), ("万", "만")) if lang != "ja" else (("兆", "조"), ("億", "억"), ("万", "만"))
    scales = [(10 ** 12, big[0]), (10 ** 8, big[1]), (10 ** 4, big[2])]
    out, need_zero = [], False
    rest = n
    for value, (zh_u, ko_u) in scales:
        head, rest = divmod(rest, value)
        if head:
            if lang not in ("ja", "ko") and out and need_zero:
                out.append("零")  # 一亿零五百万
            if lang == "ko" and head == 1 and ko_u == "만":
                out.append("만")
            else:
                out.append(read_integer(head, lang) + (ko_u if lang == "ko" else zh_u))
            need_zero = 0 < rest < value // 10
        elif out and rest:
            need_zero = True
    if rest:
        if lang not in ("ja", "ko") and out and need_zero:
            out.append("零")
        s = _section(rest, lang)
        if lang not in ("ja", "ko") and not out and 10 <= rest < 20:
            s = s[1:]  # 十五, not 一十五, at the head of a number
        out.append(s)
    return "".join(out)


def read_digits(digits: str, lang: str) -> str:
    """Digit by digit: 二零二三, 이공이삼."""
    if lang == "ko":
        return "".join(_KO_DIGITS[int(d)] if d != "0" else "공" for d in digits)
    return "".join(_ZH_DIGITS[int(d)] for d in digits)


_GROUPED = re.compile(r"(?<=\d),(?=\d{3}\b)")
_PERCENT = re.compile(r"(\d+(?:\.\d+)?)\s*%")
_YEAR = re.compile(r"(\d{4})(?=\s*年)")
_DECIMAL = re.compile(r"(\d+)\.(\d+)")
_INTEGER = re.compile(r"\d+")


def read_numbers(text: str, lang: str) -> str:
    """Every ASCII digit run read in `lang` (after NFKC, so full-width digits are ASCII). O(len(text))."""
    s = _GROUPED.sub("", text)

    def num(m: str) -> str:
        if "." in m:
            whole, frac = m.split(".", 1)
            point = "점" if lang == "ko" else "点"
            return read_integer(int(whole), lang) + point + read_digits(frac, lang)
        return read_integer(int(m), lang)

    def percent(m: re.Match) -> str:
        v = num(m.group(1))
        return {"ja": v + "パーセント", "ko": v + "퍼센트"}.get(lang, "百分之" + v)

    s = _PERCENT.sub(percent, s)
    if lang in ("zh", "yue"):
        s = _YEAR.sub(lambda m: read_digits(m.group(1), lang), s)
    s = _DECIMAL.sub(lambda m: num(m.group(0)), s)
    return _INTEGER.sub(lambda m: num(m.group(0)), s)


# --- normaliser ----------------------------------------------------------------------------------------------------

_TAG = re.compile(r"<\|[^|]*\|>|<[^>]*>|\[[^\]]*\]|\{[^}]*\}")
_T2S = None


def to_simplified(text: str) -> str:
    global _T2S
    if _T2S is None:
        import opencc
        _T2S = opencc.OpenCC("t2s")
    return _T2S.convert(text)


def normalize_cjk(text: str | None, lang: str) -> str:
    """The scored character string: see the module docstring. Same function on the reference and every engine."""
    if not text:
        return ""
    if lang not in LANGUAGES:
        raise KeyError(f"not a #385 language: {lang!r}")
    s = unicodedata.normalize("NFKC", text).casefold()
    s = _TAG.sub(" ", s)
    s = read_numbers(s, lang)
    if LANGUAGES[lang].script == "hans":
        s = to_simplified(s).replace("两", "二")
    return "".join(ch for ch in s if unicodedata.category(ch)[0] not in "PSZC")


def char_errors(ref: str, hyp: str, lang: str):
    """Edit counts over the normalised characters (n = reference characters)."""
    return _align(list(normalize_cjk(ref, lang)), list(normalize_cjk(hyp, lang)))


# --- verdict -------------------------------------------------------------------------------------------------------

def verdict(diff: float, lo: float, hi: float) -> tuple[str, str]:
    if math.isnan(diff):
        return "not scored", "no clips both engines finished"
    pts = f"{100 * diff:+.1f} points (95% CI {100 * lo:+.1f} to {100 * hi:+.1f})"
    if hi < 0:
        return "ours", pts
    if lo > 0:
        return "Apple", pts
    return "tie", pts


# --- scoring -------------------------------------------------------------------------------------------------------

def _group_sums(manifest: dict, hyps: dict, lang: str) -> dict:
    out: dict[str, list] = defaultdict(lambda: [0, 0])
    for cid, hyp in hyps.items():
        m = manifest[cid]
        c = char_errors(m["reference"], hyp, lang)
        g = out[m.get("group") or cid]
        g[0] += c.errors
        g[1] += c.n
    return {k: tuple(v) for k, v in out.items()}


def _apple_locale(model: str) -> str:
    """engine-eval names Apple's model after its locale (AppleLocale.modelName), e.g. "speechtranscriber-yue-CN"."""
    for lang in LANGUAGES.values():
        for loc in lang.locales + tuple(MANDARIN_LOCALES):
            if model.endswith(loc) or model.endswith(loc.replace("-", "_")):
                return loc
    return ""


def score_language(lang: str, manifest_rows: list[dict], result_rows: list[dict],
                   model_info: dict | None = None) -> dict:
    """Every model on every clip it finished; each open model paired with Apple's best locale for this language on
    the clips both finished. Apple lines from a locale of another language (Mandarin for Cantonese) are refused.
    O(rows * clip length^2) alignments, O(1,000 * sentences) per bootstrap."""
    manifest = {m["clip_id"]: m for m in manifest_rows}
    if any(m.get("language") not in (None, lang) for m in manifest_rows):
        raise ValueError(f"{lang}: manifest holds clips of another language")
    model_info = model_info or {}
    by_model: dict[tuple, dict] = defaultdict(dict)
    meta: dict[str, dict] = {}
    for r in result_rows:
        if r.get("clip_id") not in manifest or int(r.get("repeat", 1)) != 1:
            continue
        if r["engine"] == APPLE_ENGINE:
            loc = _apple_locale(r["model"])
            if loc and loc not in LANGUAGES[lang].locales:
                raise ValueError(f"{lang}: Apple locale {loc} is not a {LANGUAGES[lang].name} locale")
        by_model[(r["engine"], r["model"])][r["clip_id"]] = r.get("hypothesis") or ""
        mm = meta.setdefault(r["model"], {"version": str(r.get("engine_version", "")), "audio": 0.0, "proc": 0.0})
        mm["audio"] += float(r.get("audio_seconds", 0))
        mm["proc"] += float(r.get("processing_seconds", 0))

    def summary(engine, model, hyps):
        sums = _group_sums(manifest, hyps, lang)
        e = sum(v[0] for v in sums.values())
        n = sum(v[1] for v in sums.values())
        lo, hi = bootstrap_ci(sums, seed=385)
        info = model_info.get(model, {})
        return {"engine": engine, "clips": len(hyps), "cer": e / n if n else math.nan, "cer_ci": [lo, hi],
                "x_realtime": meta[model]["audio"] / meta[model]["proc"] if meta[model]["proc"] else math.nan,
                "version": meta[model]["version"], "fleurs_trained": info.get("fleurs_trained", "unknown"),
                "size_mb": info.get("size_mb"), "licence": info.get("licence")}

    models, apple = {}, None
    for (engine, model), hyps in sorted(by_model.items()):
        s = summary(engine, model, hyps)
        if engine == APPLE_ENGINE:
            if apple is None or s["cer"] < apple["cer"]:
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
            mine = _group_sums(manifest, {k: hyps[k] for k in common}, lang)
            theirs = _group_sums(manifest, {k: ahyps[k] for k in common}, lang)
            d = paired_difference(mine, theirs, seed=385) if common else (math.nan,) * 3
            win, reason = verdict(*d)
            vs[model] = {"clips": len(common), "diff": d[0], "ci": [d[1], d[2]], "winner": win, "reason": reason}
    return {"language": lang, "headline": "cer", "models": models, "apple": apple, "vs_apple": vs}


# --- report --------------------------------------------------------------------------------------------------------

def _p(x) -> str:
    return "–" if x is None or (isinstance(x, float) and math.isnan(x)) else f"{100 * x:.1f}%"


def render_report(results: dict, index: dict) -> str:
    now = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    out = ["# Japanese, Korean, Mandarin, Cantonese: open models vs Apple on FLEURS (#385)", "",
           "Generated by `scripts/engine-eval` (`report-cjk`). Do not edit by hand. Method: "
           "[cjk-vs-apple.md](cjk-vs-apple.md).", "",
           f"{now}. FLEURS test, digit-free clips fixed by sha1(clip_id). CER over characters after one normaliser "
           "on both sides (OpenCC to Simplified for Mandarin and Cantonese, digits read out, spaces and punctuation "
           "out). 95% intervals: 1,000 bootstrap resamples of FLEURS sentences. **Gap** = ours minus Apple's best "
           "locale for the language (SpeechTranscriber), paired on the clips both finished; below 0 ours is ahead. "
           "**FLEURS in training**: yes means the score likely flatters the model.", ""]
    for lang, r in results.items():
        L = LANGUAGES[lang]
        i = index.get(lang, {})
        out += [f"## {L.name} (`{L.config}`)", "",
                f"{i.get('clips', '?')} clips ({i.get('clips_in_split', '?')} in the split, "
                f"{i.get('excluded_digits', '?')} with digits left out). Apple locales tried: "
                f"{', '.join(L.locales)}.", "",
                "| Model | Clips | CER (95% CI) | Gap vs Apple, points (95% CI) | Verdict | FLEURS in training | "
                "Size | Speed (x real time, M4 CPU) |", "|---|---:|---|---|---|---|---:|---:|"]
        rows = sorted(r["models"].items(), key=lambda kv: kv[1]["cer"])
        if r["apple"]:
            rows.append((r["apple"]["model"], r["apple"]))
        for model, s in rows:
            v = r["vs_apple"].get(model)
            gap = "–" if not v or math.isnan(v["diff"]) else \
                f"{100 * v['diff']:+.1f} ({100 * v['ci'][0]:+.1f} to {100 * v['ci'][1]:+.1f})"
            win = "(Apple)" if s["engine"] == APPLE_ENGINE else (v["winner"] if v else "Apple not scored yet")
            size = "–" if not s.get("size_mb") else f"{s['size_mb']:.0f} MB"
            ft = "–" if s["engine"] == APPLE_ENGINE else s.get("fleurs_trained", "unknown")
            out.append(f"| `{model}` | {s['clips']} | {_p(s['cer'])} ({_p(s['cer_ci'][0])}–{_p(s['cer_ci'][1])}) | "
                       f"{gap} | {win} | {ft} | {size} | {s['x_realtime']:.0f}x |")
        out.append("")
    return "\n".join(out)


def write_report(shards_root: Path, results_dir: Path, out: Path, json_out: Path | None = None,
                 models_json: Path | None = None) -> dict:
    from .results import load_results
    from .shards import read_manifest

    info = json.loads(Path(models_json).read_text(encoding="utf-8")) if models_json else {}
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
            results[lang] = score_language(lang, manifest, mine, info)
    Path(out).write_text(render_report(results, index), encoding="utf-8")
    if json_out:
        Path(json_out).write_text(json.dumps(results, indent=2, ensure_ascii=False,
                                             default=lambda x: None).replace("NaN", "null") + "\n", encoding="utf-8")
    return results


# --- runners (sherpa-onnx as a runtime; model files are data, no upstream model code runs) ------------------------

KINDS = ("sense-voice", "transducer", "nemo-transducer", "nemo-ctc", "streaming-transducer", "paraformer", "zipformer-ctc", "whisper",
         "fire-red-asr", "fire-red-ctc", "qwen3-asr", "funasr-nano", "moonshine", "cohere", "wenet-ctc",
         "dolphin", "omnilingual", "nemotron")
# The language hint each runtime takes. Cantonese gets Cantonese ("yue"), never Mandarin; a model with no Cantonese
# mode is not run on Cantonese (whisper below large-v3 has no "yue" token).
HINTS = {"sense-voice": {"ja": "ja", "ko": "ko", "zh": "zh", "yue": "yue"},
         "whisper": {"ja": "ja", "ko": "ko", "zh": "zh", "yue": "yue"},
         "cohere": {"ja": "ja", "ko": "ko", "zh": "zh"},
         "funasr-nano": {"ja": "日文", "zh": "中文", "yue": "粤语"}}


def language_hint(kind: str, lang: str) -> str:
    table = HINTS.get(kind)
    if table is None:
        return ""
    if lang not in table:
        raise ValueError(f"{kind} has no {LANGUAGES[lang].name} mode")
    return table[lang]


def pick(model_dir: Path, stem: str, prefer_int8: bool = True) -> str:
    """The one file in model_dir whose name starts with `stem` and ends .onnx, int8 first. Refuses a guess between
    several. O(files)."""
    files = sorted(p for p in Path(model_dir).iterdir() if p.name.startswith(stem) and p.suffix == ".onnx")
    int8 = [p for p in files if ".int8." in p.name]
    plain = [p for p in files if ".int8." not in p.name and ".fp16." not in p.name]
    for group in ((int8, plain) if prefer_int8 else (plain, int8)):
        if len(group) == 1:
            return str(group[0])
        if len(group) > 1:
            raise FileNotFoundError(f"{model_dir}: several {stem}*.onnx: {[p.name for p in group]}")
    raise FileNotFoundError(f"{model_dir}: no {stem}*.onnx")


def make_transcriber(model_dir: Path, kind: str, lang: str, threads: int):
    import numpy as np
    import sherpa_onnx
    import soundfile as sf

    model_dir = Path(model_dir)
    tokens = str(model_dir / "tokens.txt")
    hint = language_hint(kind, lang)
    if kind in ("dolphin", "omnilingual", "nemotron"):
        from .wave4 import make_transcriber as w4
        return w4(model_dir, kind, threads)
    if kind == "streaming-transducer":
        rec = sherpa_onnx.OnlineRecognizer.from_transducer(
            encoder=pick(model_dir, "encoder"), decoder=pick(model_dir, "decoder"), joiner=pick(model_dir, "joiner"),
            tokens=tokens, num_threads=threads, decoding_method="greedy_search")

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
    R = sherpa_onnx.OfflineRecognizer
    if kind == "sense-voice":
        rec = R.from_sense_voice(model=pick(model_dir, "model"), tokens=tokens, num_threads=threads, language=hint,
                                 use_itn=False)
    elif kind == "transducer":
        rec = R.from_transducer(encoder=pick(model_dir, "encoder"), decoder=pick(model_dir, "decoder"),
                                joiner=pick(model_dir, "joiner"), tokens=tokens, num_threads=threads,
                                model_type="", decoding_method="greedy_search")
    elif kind == "nemo-transducer":
        rec = R.from_transducer(encoder=pick(model_dir, "encoder"), decoder=pick(model_dir, "decoder"),
                                joiner=pick(model_dir, "joiner"), tokens=tokens, num_threads=threads,
                                model_type="nemo_transducer", decoding_method="greedy_search")
    elif kind == "nemo-ctc":
        rec = R.from_nemo_ctc(model=pick(model_dir, "model"), tokens=tokens, num_threads=threads)
    elif kind == "paraformer":
        rec = R.from_paraformer(paraformer=pick(model_dir, "model"), tokens=tokens, num_threads=threads)
    elif kind == "zipformer-ctc":
        rec = R.from_zipformer_ctc(model=pick(model_dir, "model"), tokens=tokens, num_threads=threads)
    elif kind == "wenet-ctc":
        rec = R.from_wenet_ctc(model=pick(model_dir, "model"), tokens=tokens, num_threads=threads)
    elif kind == "whisper":
        stem = next(p.name.split("-encoder")[0] for p in model_dir.iterdir() if "-encoder" in p.name)
        rec = R.from_whisper(encoder=pick(model_dir, f"{stem}-encoder"), decoder=pick(model_dir, f"{stem}-decoder"),
                             tokens=str(model_dir / f"{stem}-tokens.txt"), language=hint, num_threads=threads)
    elif kind == "fire-red-asr":
        rec = R.from_fire_red_asr(encoder=pick(model_dir, "encoder"), decoder=pick(model_dir, "decoder"),
                                  tokens=tokens, num_threads=threads)
    elif kind == "fire-red-ctc":
        rec = R.from_fire_red_asr_ctc(model=pick(model_dir, "model"), tokens=tokens, num_threads=threads)
    elif kind == "qwen3-asr":
        rec = R.from_qwen3_asr(conv_frontend=pick(model_dir, "conv_frontend"), encoder=pick(model_dir, "encoder"),
                               decoder=pick(model_dir, "decoder"), tokenizer=str(model_dir / "tokenizer"),
                               num_threads=threads)
    elif kind == "funasr-nano":
        rec = R.from_funasr_nano(encoder_adaptor=pick(model_dir, "encoder_adaptor"), llm=pick(model_dir, "llm"),
                                 embedding=pick(model_dir, "embedding"), tokenizer=str(model_dir / "Qwen3-0.6B"),
                                 num_threads=threads, language=hint, itn=False)
    elif kind == "moonshine":
        rec = R.from_moonshine(preprocessor=pick(model_dir, "preprocess"), encoder=pick(model_dir, "encode"),
                               uncached_decoder=pick(model_dir, "uncached_decode"),
                               cached_decoder=pick(model_dir, "cached_decode"), tokens=tokens, num_threads=threads)
    elif kind == "cohere":
        rec = R.from_cohere_transcribe(encoder=pick(model_dir, "cohere-encoder"), decoder=pick(model_dir, "cohere-decoder"),
                                       tokens=tokens, num_threads=threads, language=hint, use_itn=False)
    else:
        raise ValueError(f"unknown kind {kind!r}; one of {KINDS}")

    def transcribe(path: Path) -> str:
        samples, sr = sf.read(str(path), dtype="float32")
        stream = rec.create_stream()
        stream.accept_waveform(sr, samples)
        rec.decode_stream(stream)
        return stream.result.text.strip()
    return transcribe, f"sherpa-onnx {sherpa_onnx.__version__}, {threads} threads"


def run_shard(shard_dir: Path, results: Path, model_dir: Path, kind: str, lang: str, threads: int,
              model_name: str | None = None) -> dict:
    from .runner import run_loop
    from .shards import read_manifest
    manifest = read_manifest(Path(shard_dir))
    if any(m.get("language") != lang for m in manifest):
        raise ValueError(f"{shard_dir} is not a {lang} shard")
    transcribe, version = make_transcriber(model_dir, kind, lang, threads)
    return run_loop(manifest, Path(shard_dir), Path(results), engine="sherpa-onnx",
                    model=model_name or Path(model_dir).name, version=version, repeats=1, transcribe=transcribe,
                    shard_number=int(Path(shard_dir).name.split("-")[-1]), host=socket.gethostname())
