"""#318: Parakeet (the shipped ultra-pal6 Core ML build) vs Apple's DictationTranscriber on the 19 European languages
Parakeet covers and SpeechTranscriber doesn't (docs/research/languages-batch.md §3a). Method and results:
docs/perf/europe-gap-languages-design.md and europe-gap-languages-comparison.md.

Verdict rule (ADR 0032, owner 2026-12-17): Seal's engine has to beat Apple's in every language. A paired bootstrap of
Parakeet's WER minus Apple's, resampling FLEURS sentences: the whole 95% interval below 0 is a Parakeet win, above 0 an
Apple win, straddling 0 a tie. There is no 15% gate (the #328 review): a loss is a loss at any WER, and every loss
gets a follow-up ticket.
"""
from __future__ import annotations

import datetime as dt
import hashlib
import json
import math
import random
import re
import unicodedata
from collections import defaultdict
from dataclasses import asdict, dataclass, field
from pathlib import Path


@dataclass(frozen=True)
class GapLanguage:
    name: str
    config: str             # FLEURS config
    locales: tuple          # DictationTranscriber locales on macOS 26.5.1 (empty: Apple has no on-device model)


# Russian and Ukrainian first (the ticket's order), then languages-batch.md §3a's order. Locales from
# docs/research/apple-speech-locales-macos-26.5.1.json (DictationTranscriber.supportedLocales); SpeechTranscriber has none.
GAP_LANGUAGES = {
    "ru": GapLanguage("Russian", "ru_ru", ("ru-RU",)),
    "uk": GapLanguage("Ukrainian", "uk_ua", ("uk-UA",)),
    "pl": GapLanguage("Polish", "pl_pl", ("pl-PL",)),
    "nl": GapLanguage("Dutch", "nl_nl", ("nl-NL", "nl-BE")),
    "ro": GapLanguage("Romanian", "ro_ro", ("ro-RO",)),
    "el": GapLanguage("Greek", "el_gr", ("el-GR",)),
    "cs": GapLanguage("Czech", "cs_cz", ("cs-CZ",)),
    "hu": GapLanguage("Hungarian", "hu_hu", ("hu-HU",)),
    "sv": GapLanguage("Swedish", "sv_se", ("sv-SE",)),
    "sk": GapLanguage("Slovak", "sk_sk", ("sk-SK",)),
    "da": GapLanguage("Danish", "da_dk", ("da-DK",)),
    "hr": GapLanguage("Croatian", "hr_hr", ("hr-HR",)),
    "fi": GapLanguage("Finnish", "fi_fi", ("fi-FI",)),
    "bg": GapLanguage("Bulgarian", "bg_bg", ()),
    "lt": GapLanguage("Lithuanian", "lt_lt", ()),
    "sl": GapLanguage("Slovenian", "sl_si", ()),
    "lv": GapLanguage("Latvian", "lv_lv", ()),
    "et": GapLanguage("Estonian", "et_ee", ()),
    "mt": GapLanguage("Maltese", "mt_mt", ()),
}

PARAKEET_ENGINE, APPLE_ENGINE, ONNX_ENGINE = "parakeet-fluidaudio", "apple-dictation", "sherpa-onnx"


# --- clip selection ------------------------------------------------------------------------------------------------

def has_digit(text: str) -> bool:
    return any(ch.isdigit() for ch in text)


def select_clips(clips: list, n: int | None) -> list:
    """References with a digit are left out (no number reader exists for every language here, and a digit-vs-words
    mismatch would charge both engines for formatting); then the first n by sha1(clip_id), so the choice is fixed and
    independent of input order. Returned in clip-id order. O(k log k)."""
    free = [c for c in clips if not has_digit(c.reference)]
    free.sort(key=lambda c: hashlib.sha1(c.clip_id.encode()).hexdigest())
    return sorted(free[:n] if n is not None else free, key=lambda c: c.clip_id)


# --- normalizer ----------------------------------------------------------------------------------------------------

_TAG = re.compile(r"<[^>]*>")
_SQUARE = re.compile(r"\[[^\]]*\]|\{[^}]*\}")
_APOSTROPHES = re.compile(r"['’‘ʼʹ`´′]")
_SPACE_GROUPS = re.compile(r"\b\d{1,3}(?: \d{3})+\b")
_DOT_COMMA_GROUPS = re.compile(r"\b\d{1,3}(?:([.,])\d{3})(?:\1\d{3})*\b")
_INTEGER = re.compile(r"\d+")
_ROMANIAN = str.maketrans({"ş": "ș", "ţ": "ț"})
_NUM2WORDS_OK: dict[str, bool] = {}


def _num_words(digits: str, lang: str) -> str:
    """Hypothesis digits read in the language when num2words has it (references with digits are never scored);
    otherwise the digits stay a token, charged the same to every engine."""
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


def normalize_gap(text: str | None, lang: str) -> str:
    """The #158 rules, minus the per-language number reading: NFKC + casefold, markers dropped, every apostrophe form
    and all punctuation become spaces, accents kept (the accent-blind WER strips them), Romanian cedilla letters = comma
    letters, Russian ё = е (Russian print mostly writes е), Greek final sigma = sigma (casefold)."""
    if not text:
        return ""
    s = unicodedata.normalize("NFKC", text).casefold()
    if lang == "ro":
        s = s.translate(_ROMANIAN)
    if lang == "ru":
        s = s.replace("ё", "е")
    s = _TAG.sub(" ", s)
    s = _SQUARE.sub(" ", s)
    s = _APOSTROPHES.sub(" ", s)
    s = _SPACE_GROUPS.sub(lambda m: m.group(0).replace(" ", ""), s)
    s = _DOT_COMMA_GROUPS.sub(lambda m: m.group(0).replace(m.group(1), ""), s)
    s = _INTEGER.sub(lambda m: _num_words(m.group(0), lang), s)
    s = re.sub(r"[\W_]+", " ", s)
    return " ".join(s.split())


# --- paired verdict -----------------------------------------------------------------------------------------------

def paired_difference(a: dict, b: dict, n_boot: int = 1000, seed: int = 318,
                      alpha: float = 0.05) -> tuple[float, float, float]:
    """Pooled error rate of a minus b, with a percentile CI from resampling groups (FLEURS sentences) jointly, so each
    resample compares both engines on the same sentences. a, b: group -> (errors, reference units). O(n_boot * groups)."""
    if set(a) != set(b):
        raise ValueError("paired difference needs the same groups on both sides")
    keys = sorted(a)
    if not keys:
        return math.nan, math.nan, math.nan

    def diff(sample):
        ea = sum(a[k][0] for k in sample); na = sum(a[k][1] for k in sample)
        eb = sum(b[k][0] for k in sample); nb = sum(b[k][1] for k in sample)
        return ea / na - eb / nb if na and nb else math.nan

    point = diff(keys)
    rng = random.Random(seed)
    stats = sorted(d for d in (diff([keys[rng.randrange(len(keys))] for _ in keys]) for _ in range(n_boot))
                   if not math.isnan(d))
    lo = stats[int(math.floor((alpha / 2) * (len(stats) - 1)))]
    hi = stats[int(math.ceil((1 - alpha / 2) * (len(stats) - 1)))]
    return point, lo, hi


@dataclass
class Verdict:
    winner: str             # "Parakeet", "Apple", "tie" or "Parakeet (Apple has no model)"
    follow_up: bool         # a beat-Apple ticket is owed (ADR 0032)
    reason: str


def verdict(diff: float, lo: float, hi: float, has_apple: bool) -> Verdict:
    if not has_apple:
        return Verdict("Parakeet (Apple has no model)", False, "Apple has no on-device model for this language")
    if math.isnan(diff):
        return Verdict("not scored", False, "no clips both engines finished")
    pts = f"{100 * diff:+.1f} points (95% CI {100 * lo:+.1f} to {100 * hi:+.1f})"
    if hi < 0:
        return Verdict("Parakeet", False, f"Parakeet minus Apple {pts}")
    if lo > 0:
        return Verdict("Apple", True, f"Parakeet minus Apple {pts}: Apple is clearly ahead")
    return Verdict("tie", False, f"Parakeet minus Apple {pts}: within noise")


# --- scoring -------------------------------------------------------------------------------------------------------

@dataclass
class GapResult:
    language: str
    parakeet: object                 # report.Cell (WER)
    parakeet_cer: object
    apple: object | None
    apple_cer: object | None
    apple_label: str | None          # Apple model name, e.g. "DictationTranscriber ru-RU"
    parakeet_model: str
    diff: tuple
    cer_diff: tuple
    verdict: Verdict
    clips_compared: int
    audio_seconds: float
    accent_blind: dict = field(default_factory=dict)  # "parakeet" / "apple" -> WER
    speed: dict = field(default_factory=dict)         # "parakeet" / "apple" -> x real time
    onnx: dict = field(default_factory=dict)          # model -> Cell, scored on its own finished clips
    onnx_diff: dict = field(default_factory=dict)     # model -> (ONNX minus Apple, lo, hi), paired, ADR 0032
    onnx_verdict: dict = field(default_factory=dict)  # model -> Verdict against Apple
    apple_locales: dict = field(default_factory=dict) # Apple model -> Cell
    index: dict = field(default_factory=dict)
    versions: dict = field(default_factory=dict)      # model -> engine version

    def to_json(self) -> dict:
        def c(x):
            return asdict(x) if x is not None else None
        return {"language": self.language, "winner": self.verdict.winner, "follow_up": self.verdict.follow_up,
                "reason": self.verdict.reason, "parakeet_wer": c(self.parakeet), "parakeet_cer": c(self.parakeet_cer),
                "apple_wer": c(self.apple), "apple_cer": c(self.apple_cer), "apple_label": self.apple_label,
                "parakeet_model": self.parakeet_model, "wer_diff": list(self.diff), "cer_diff": list(self.cer_diff),
                "clips_compared": self.clips_compared, "audio_seconds": self.audio_seconds,
                "accent_blind": self.accent_blind, "speed": self.speed,
                "onnx": {k: c(v) for k, v in self.onnx.items()},
                "onnx_diff": {k: list(v) for k, v in self.onnx_diff.items()},
                "onnx_winner": {k: v.winner for k, v in self.onnx_verdict.items()},
                "apple_locales": {k: c(v) for k, v in self.apple_locales.items()}, "versions": self.versions}


def _groups(manifest: dict, hyps: dict, lang: str, counter) -> dict:
    from .normalize import normalize
    out: dict[str, list] = defaultdict(list)
    for clip, hyp in hyps.items():
        m = manifest[clip]
        out[m.get("group") or clip].append(counter(normalize(m["reference"], lang), normalize(hyp, lang)))
    return out


def _sums(groups: dict) -> dict:
    return {g: (sum(c.errors for c in cs), sum(c.n for c in cs)) for g, cs in groups.items()}


def score_gap_language(lang: str, manifest_rows: list[dict], result_rows: list[dict],
                       index: dict | None = None) -> GapResult:
    from .report import _cell, score
    from .wer import align_counts, char_counts

    manifest = {m["clip_id"]: m for m in manifest_rows}
    rows = [r for r in result_rows if r["clip_id"] in manifest]
    para = [r for r in rows if r["engine"] == PARAKEET_ENGINE]
    apple = [r for r in rows if r["engine"] == APPLE_ENGINE]
    pmodels = sorted({r["model"] for r in para})
    pmodel = next((m for m in pmodels if "pal6" in m), pmodels[0] if pmodels else "")
    para = [r for r in para if r["model"] == pmodel]
    versions = {r["model"]: str(r.get("engine_version", "")) for r in rows}

    # Apple's best locale, each scored on the clips it and Parakeet both finished.
    apple_locales, best = {}, None
    for model in sorted({r["model"] for r in apple}):
        s = score(manifest_rows, para + [r for r in apple if r["model"] == model], dropped={})
        lab = next(l for l in s.labels if s.models[l]["engine"] == APPLE_ENGINE)
        apple_locales[model] = s.overall[lab]
        if best is None or s.overall[lab].wer < apple_locales[best].wer:
            best = model
    chosen = para + [r for r in apple if r["model"] == best] if best else para
    s = score(manifest_rows, chosen, dropped={}) if chosen else None

    def lab_of(engine):
        return next((l for l in s.labels if s.models[l]["engine"] == engine), None) if s else None

    pl, al = lab_of(PARAKEET_ENGINE), lab_of(APPLE_ENGINE)
    nan = (math.nan, math.nan, math.nan)
    if pl is None:
        raise ValueError(f"{lang}: no Parakeet results")
    pw, pc = _groups(manifest, s.hypotheses[pl], lang, align_counts), _groups(manifest, s.hypotheses[pl], lang, char_counts)
    res = GapResult(language=lang, parakeet=s.overall[pl], parakeet_cer=_cell(pc), apple=None, apple_cer=None,
                    apple_label=best, parakeet_model=pmodel, diff=nan, cer_diff=nan,
                    verdict=verdict(math.nan, math.nan, math.nan, has_apple=False),
                    clips_compared=s.clips_compared, audio_seconds=s.audio_seconds_compared,
                    apple_locales=apple_locales, index=index or {}, versions=versions)
    res.accent_blind["parakeet"] = s.accent_blind.get(pl, math.nan)
    res.speed["parakeet"] = s.speed[pl].x_realtime
    if al is not None:
        aw, ac = _groups(manifest, s.hypotheses[al], lang, align_counts), _groups(manifest, s.hypotheses[al], lang, char_counts)
        res.apple, res.apple_cer = s.overall[al], _cell(ac)
        res.diff = paired_difference(_sums(pw), _sums(aw))
        res.cer_diff = paired_difference(_sums(pc), _sums(ac))
        res.verdict = verdict(*res.diff, has_apple=True)
        res.accent_blind["apple"] = s.accent_blind.get(al, math.nan)
        res.speed["apple"] = s.speed[al].x_realtime
    for model in sorted({r["model"] for r in rows if r["engine"] == ONNX_ENGINE}):
        mine = [r for r in rows if r["engine"] == ONNX_ENGINE and r["model"] == model]
        so = score(manifest_rows, mine, dropped={})
        res.onnx[model] = so.overall[so.labels[0]]
        if best:  # the Android build against Apple's best locale, on the clips both finished
            sa = score(manifest_rows, mine + [r for r in apple if r["model"] == best], dropped={})
            ol = next(l for l in sa.labels if sa.models[l]["engine"] == ONNX_ENGINE)
            al2 = next(l for l in sa.labels if sa.models[l]["engine"] == APPLE_ENGINE)
            d = paired_difference(_sums(_groups(manifest, sa.hypotheses[ol], lang, align_counts)),
                                  _sums(_groups(manifest, sa.hypotheses[al2], lang, align_counts)))
            res.onnx_diff[model] = d
            res.onnx_verdict[model] = verdict(*d, has_apple=True)
    return res


# --- report --------------------------------------------------------------------------------------------------------

def _p(x) -> str:
    return "–" if x is None or (isinstance(x, float) and math.isnan(x)) else f"{100 * x:.1f}%"


def _ci(c) -> str:
    return "–" if c is None else f"{_p(c.wer)} ({_p(c.ci_low)}–{_p(c.ci_high)})"


def _gap(d) -> str:
    return "–" if math.isnan(d[0]) else f"{100 * d[0]:+.1f} ({100 * d[1]:+.1f} to {100 * d[2]:+.1f})"


def render_report(results: dict, meta: dict) -> str:
    now = meta.get("generated_at") or dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    names = [GAP_LANGUAGES[l].name for l in results]
    onnx_models = sorted({m for r in results.values() for m in r.onnx})
    out = [
        "# European gap languages: Parakeet vs Apple's DictationTranscriber (FLEURS)",
        "",
        "Generated by `scripts/engine-eval` (`report-europe`) for #318. Do not edit by hand. Method: "
        "[europe-gap-languages-design.md](europe-gap-languages-design.md).",
        "",
        f"**Languages:** {', '.join(names)} · {now}.",
        "",
        "**Parakeet** is the build the app ships (`ultra-pal6`: Parakeet Ultra, 6-bit palettized encoder, Core ML, "
        "FluidAudio), its files checked byte for byte against `scripts/models/ultra-pal6.sha256`. **Apple** is "
        "`DictationTranscriber` (on-device; `SpeechTranscriber` has none of these languages), every locale it offers, "
        "best locale compared. WER = (S + D + I) / N and CER (characters, single spaces included), pooled over clips, "
        "accents kept. **Gap** = Parakeet minus Apple in WER points, paired 95% bootstrap over FLEURS sentences "
        "(1,000 resamples): below 0 Parakeet is ahead. **Winner**: the whole gap interval on one side of 0; otherwise "
        "a tie. Under ADR 0032 every Apple win needs a follow-up to beat it; there is no 15% gate.",
        "",
        "**Read speech only.** FLEURS is Wikipedia sentences read in quiet rooms. It flatters every engine (Hebrew's "
        "gap widened from about 40% to about 75% on conversation, #201), so every row here is flagged read-speech; the "
        "ranking is the useful part. References with digits are left out (see the design). Mac numbers (M4 Mac mini).",
        "",
        "## Summary",
        "",
        "| Language | Apple engine | Clips | Parakeet WER (95% CI) | Apple WER (95% CI) | Parakeet CER | Apple CER | "
        "Gap, WER points (95% CI) | Winner |" + "".join(f" Android: {m} WER |" for m in onnx_models),
        "|---|---|---:|---|---|---:|---:|---|---|" + "---|" * len(onnx_models),
    ]
    for lang, r in results.items():
        engine = f"Dictation {r.apple_label.split()[-1]}" if r.apple_label else "none on device"
        row = (f"| {GAP_LANGUAGES[lang].name} | {engine} | {r.clips_compared} | {_ci(r.parakeet)} | {_ci(r.apple)} | "
               f"{_p(r.parakeet_cer.wer)} | {_p(r.apple_cer.wer) if r.apple_cer else '–'} | {_gap(r.diff)} | "
               f"**{r.verdict.winner}** |")
        row += "".join(f" {_ci(r.onnx.get(m))} |" for m in onnx_models)
        out.append(row)
    if onnx_models:
        out += ["", "### Android vs Apple", "",
                "The Android build (ADR 0032: every model must run on Android, scored the same way) against Apple's "
                "best locale, paired the same way.", "",
                "| Language | " + " | ".join(f"{m}: gap (95% CI) | winner" for m in onnx_models) + " |",
                "|---|" + "---|---|" * len(onnx_models)]
        for lang, r in results.items():
            cells = []
            for m in onnx_models:
                v = r.onnx_verdict.get(m)
                cells.append(f"{_gap(r.onnx_diff[m])} | **{v.winner}**" if v else
                             ("– | Apple has no model" if not r.apple_label else "– | –"))
            out.append(f"| {GAP_LANGUAGES[lang].name} | " + " | ".join(cells) + " |")
    wins = sum(r.verdict.winner == "Parakeet" for r in results.values())
    losses = [l for l, r in results.items() if r.verdict.winner == "Apple"]
    ties = [l for l, r in results.items() if r.verdict.winner == "tie"]
    alone = [l for l, r in results.items() if r.verdict.winner.startswith("Parakeet (")]
    out += ["", f"Parakeet wins {wins}, Apple wins {len(losses)}, ties {len(ties)}, Apple has no model in "
                f"{len(alone)}.", ""]

    out += ["## Where Apple wins", ""]
    if losses:
        out.append("Each needs a beat-Apple ticket (ADR 0032). Largest gap first:")
        out.append("")
        for l in sorted(losses, key=lambda l: -results[l].diff[0]):
            r = results[l]
            out.append(f"- **{GAP_LANGUAGES[l].name}**: {_ci(r.parakeet)} vs Apple {_ci(r.apple)}; {r.verdict.reason}.")
    else:
        out.append("None.")
    if ties:
        out += ["", "Ties (not a win either; ADR 0026 would route them to Parakeet): "
                + ", ".join(f"{GAP_LANGUAGES[l].name} ({_gap(results[l].diff)})" for l in ties) + "."]
    out.append("")

    out += ["## Per language", "",
            "| Language | FLEURS config | Clips in split | Digit refs left out | Scored clips | Audio (h) | "
            "Parakeet accent-blind | Apple accent-blind | CER gap (95% CI) | Apple locales | Speed P / A (x real time) |",
            "|---|---|---:|---:|---:|---:|---:|---:|---|---|---|"]
    for lang, r in results.items():
        i = r.index
        locs = "; ".join(f"{m.split()[-1]} {_p(c.wer)}" for m, c in r.apple_locales.items()) or "–"
        sp = f"{r.speed.get('parakeet', math.nan):.0f}x / " + (f"{r.speed['apple']:.0f}x" if "apple" in r.speed else "–")
        out.append(f"| {GAP_LANGUAGES[lang].name} | `{GAP_LANGUAGES[lang].config}` | {i.get('clips_in_split', '?')} | "
                   f"{i.get('excluded_digits', '?')} | {r.clips_compared} | {r.audio_seconds / 3600:.2f} | "
                   f"{_p(r.accent_blind.get('parakeet'))} | {_p(r.accent_blind.get('apple'))} | {_gap(r.cer_diff)} | "
                   f"{locs} | {sp} |")
    out += ["", "## Engines and models", "", "| Model | Version |", "|---|---|"]
    seen = {}
    for r in results.values():
        seen.update(r.versions)
    for m in sorted(seen):
        out.append(f"| `{m}` | {seen[m]} |")
    return "\n".join(out) + "\n"


def write_report(shards_root: Path, results_dir: Path, out: Path, json_out: Path | None = None) -> dict:
    from .results import load_results
    from .shards import read_manifest

    shards_root = Path(shards_root)
    rows, _ = load_results(sorted(Path(results_dir).glob("*.jsonl")))
    results = {}
    for lang in GAP_LANGUAGES:
        ip = shards_root / lang / "index.json"
        if not ip.exists():
            continue
        index = json.loads(ip.read_text(encoding="utf-8"))
        manifest = [m for name in index["shards"] for m in read_manifest(shards_root / lang / name)]
        ids = {m["clip_id"] for m in manifest}
        mine = [r for r in rows if r["clip_id"] in ids]
        if not any(r["engine"] == PARAKEET_ENGINE for r in mine):
            continue
        results[lang] = score_gap_language(lang, manifest, mine, index)
    Path(out).write_text(render_report(results, {}), encoding="utf-8")
    if json_out:
        Path(json_out).write_text(json.dumps({k: v.to_json() for k, v in results.items()}, indent=2,
                                             ensure_ascii=False, default=lambda x: None) + "\n", encoding="utf-8")
    return results
