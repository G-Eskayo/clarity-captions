"""#318: Parakeet vs Apple's DictationTranscriber on the 19 European gap languages. FLEURS selection, the gap-language
normalizer, CER, the paired verdict (ADR 0032: a loss is a loss, no 15% gate), the report and the swap guard.
Temp dirs only; tries to break each piece with the cases that bit earlier runs."""
import json
import math

import pytest

from edacc_eval.europe import (GAP_LANGUAGES, Verdict, paired_difference, render_report, score_gap_language,
                               select_clips, verdict)
from edacc_eval.fleurs import LANGUAGES, FleursClip, build_fleurs_shards
from edacc_eval.normalize import normalize, strip_accents
from edacc_eval.shards import read_manifest
from edacc_eval.swapguard import parse_swapusage, should_pause
from edacc_eval.wer import char_counts
from tests.test_fleurs import make_corpus

APPLE_LESS = {"bg", "lt", "sl", "lv", "et", "mt"}


# --- the language table ---------------------------------------------------------------------------------------

def test_nineteen_gap_languages_with_their_dictation_locales():
    assert len(GAP_LANGUAGES) == 19
    assert {l for l, g in GAP_LANGUAGES.items() if not g.locales} == APPLE_LESS
    assert GAP_LANGUAGES["ru"].locales == ("ru-RU",) and GAP_LANGUAGES["uk"].locales == ("uk-UA",)
    assert GAP_LANGUAGES["nl"].locales == ("nl-NL", "nl-BE")
    # Russian and Ukrainian first (the ticket's order).
    assert list(GAP_LANGUAGES)[:2] == ["ru", "uk"]


def test_gap_languages_are_fleurs_languages_on_apples_dictation_engine():
    for lang, g in GAP_LANGUAGES.items():
        assert LANGUAGES[lang].config == g.config
        assert LANGUAGES[lang].locales == g.locales
        assert LANGUAGES[lang].apple_engine == "apple-dictation"
    # The #158 / #234 languages keep SpeechTranscriber.
    assert LANGUAGES["es"].apple_engine == "apple"


# --- clip selection ----------------------------------------------------------------------------------------------

def clip(i, ref="слово"):
    return FleursClip(clip_id=f"ru-test-{i}", file_name=f"{i}.wav", group=f"ru-{i // 3}", reference=ref,
                      audio_seconds=5.0, gender="female")


def test_select_is_a_fixed_number_and_independent_of_input_order():
    clips = [clip(i) for i in range(50)]
    a = select_clips(clips, 20)
    b = select_clips(list(reversed(clips)), 20)
    assert len(a) == 20 and [c.clip_id for c in a] == [c.clip_id for c in b]


def test_select_drops_references_with_digits_before_counting():
    clips = [clip(i, "в 1990 году" if i % 2 else "в году") for i in range(10)]
    got = select_clips(clips, 100)
    assert len(got) == 5 and all(not any(ch.isdigit() for ch in c.reference) for c in got)


def test_select_with_no_cap_keeps_every_digit_free_clip():
    assert len(select_clips([clip(i) for i in range(7)], None)) == 7


def test_build_shards_with_a_cap_writes_one_shard_and_records_the_exclusions(tmp_path):
    rows = [(i, f"{i}.wav", "Привет 2 мира" if i < 3 else "Привет мир", 16000, "FEMALE" if i % 2 else "MALE")
            for i in range(12)]
    make_corpus(tmp_path / "corpus", "ru_ru", rows)
    s = build_fleurs_shards(tmp_path / "corpus", tmp_path / "shards", ["ru"], max_clips=5)["ru"]
    assert s["clips"] == 5 and s["n_shards"] == 1
    assert s["clips_in_split"] == 12 and s["excluded_digits"] == 3 and s["locales"] == ["ru-RU"]
    assert s["apple_engine"] == "apple-dictation"
    m = read_manifest(tmp_path / "shards" / "ru" / "shard-001", check_audio=True)
    assert len(m) == 5 and all(r["language"] == "ru" for r in m)


def test_build_shards_without_cap_is_unchanged_for_the_old_languages(tmp_path):
    make_corpus(tmp_path / "corpus", "de_de", [(1, "a.wav", "Um 12 Uhr", 16000, "MALE")])
    s = build_fleurs_shards(tmp_path / "corpus", tmp_path / "shards", ["de"])["de"]
    assert s["clips"] == 1  # digits kept: #158's normalizer reads them


# --- normalizer ----------------------------------------------------------------------------------------------------

@pytest.mark.parametrize("lang,ref,hyp", [
    ("ru", "Ёлка стоит «у дома».", "елка стоит у дома"),                # ё = е, guillemets
    ("uk", "Мʼясо й пір’я, м'ята", "м ясо й пір я м ята"),              # every apostrophe form splits the same way
    ("ro", "Şcoala şi ţara", "școala și țara"),                         # cedilla and comma-below are one letter
    ("el", "ΟΔΟΣ Οδός", "οδοσ οδόσ"),                                   # final sigma = sigma; tonos kept
    ("pl", "Dwa (2) domy - nowe", "dwa dwa domy nowe"),                  # hypothesis digit read in Polish
    ("mt", "Ta' Ħal Għargħur", "ta ħal għargħur"),                       # Maltese letters kept
    ("cs", "Je to [noise] <unk> pravda", "je to pravda"),               # markers dropped
])
def test_gap_normalizer_matches_equivalent_writing(lang, ref, hyp):
    assert normalize(ref, lang) == normalize(hyp, lang)


def test_gap_normalizer_keeps_accents_in_the_primary_score():
    assert normalize("čaj", "cs") != normalize("caj", "cs")
    assert strip_accents(normalize("čaj", "cs")) == strip_accents(normalize("caj", "cs"))


def test_gap_normalizer_leaves_digits_where_num2words_has_no_language():
    # Bulgarian: num2words has no "bg"; the digit stays a token (charged equally to every engine).
    assert normalize("2 котки", "bg") == "2 котки"


def test_gap_normalizer_thousands_and_empty():
    assert normalize("1 000", "pl") == normalize("tysiąc", "pl")
    assert normalize("", "ru") == "" and normalize(None, "ru") == ""


# --- scoring, paired verdict, report ---------------------------------------------------------------------------

def man(c, ref, lang="ru", group=None):
    return {"clip_id": c, "reference": ref, "language": lang, "group": group or c, "speaker": "", "gender": "f",
            "accent": "x", "audio_seconds": 5.0, "file": f"audio/{c}.wav"}


def res(c, engine, model, hyp):
    return {"clip_id": c, "engine": engine, "model": model, "engine_version": "1", "repeat": 1, "hypothesis": hyp,
            "audio_seconds": 5.0, "processing_seconds": 0.05, "shard": 1}


P, A = ("parakeet-fluidaudio", "ultra-pal6"), ("apple-dictation", "DictationTranscriber ru-RU")


def two_engines(n, p_wrong, a_wrong):
    m = [man(f"c{i}", "один два три четыре") for i in range(n)]
    rows = []
    for i in range(n):
        rows.append(res(f"c{i}", *P, "один два три пять" if i < p_wrong else "один два три четыре"))
        rows.append(res(f"c{i}", *A, "один два три пять" if i < a_wrong else "один два три четыре"))
    return m, rows


def test_paired_difference_sign_and_interval():
    d, lo, hi = paired_difference({"g1": (1, 10), "g2": (0, 10)}, {"g1": (3, 10), "g2": (2, 10)})
    assert d == pytest.approx(-0.2) and lo <= d <= hi and hi < 0


def test_paired_difference_needs_the_same_groups():
    with pytest.raises(ValueError):
        paired_difference({"g1": (1, 10)}, {"g2": (1, 10)})


def test_verdict_parakeet_wins_apple_wins_tie_and_no_apple():
    assert verdict(-0.02, -0.03, -0.01, has_apple=True).winner == "Parakeet"
    assert verdict(0.02, 0.01, 0.03, has_apple=True).winner == "Apple"
    assert verdict(0.005, -0.01, 0.02, has_apple=True).winner == "tie"
    v = verdict(math.nan, math.nan, math.nan, has_apple=False)
    assert v.winner == "Parakeet (Apple has no model)"


def test_a_loss_above_fifteen_percent_is_still_a_loss_not_not_ready():
    # ADR 0032 (#328 review): the trigger for a follow-up is losing to Apple, whatever the WER.
    m, rows = two_engines(60, p_wrong=50, a_wrong=10)
    g = score_gap_language("ru", m, rows)
    assert g.parakeet.wer > 0.15 and g.verdict.winner == "Apple" and g.verdict.follow_up


def test_score_gap_language_wer_cer_and_win():
    m, rows = two_engines(60, p_wrong=5, a_wrong=30)
    g = score_gap_language("ru", m, rows)
    assert g.parakeet.wer == pytest.approx(5 / 240) and g.apple.wer == pytest.approx(30 / 240)
    per_clip = char_counts("один два три четыре", "один два три пять").errors
    assert per_clip == 5  # че/пя substituted, т kept, ыре -> ь
    assert g.parakeet_cer.wer == pytest.approx(5 * per_clip / (60 * len("один два три четыре")))
    assert g.verdict.winner == "Parakeet" and not g.verdict.follow_up
    assert g.clips_compared == 60 and g.apple_label == "DictationTranscriber ru-RU"


def test_score_gap_language_only_compares_clips_both_engines_finished():
    m, rows = two_engines(10, 0, 0)
    rows = [r for r in rows if not (r["clip_id"] == "c0" and r["engine"] == "apple-dictation")]
    assert score_gap_language("ru", m, rows).clips_compared == 9


def test_score_gap_language_picks_apples_best_locale():
    m = [man(f"c{i}", "een twee", "nl") for i in range(20)]
    rows = [res(f"c{i}", *P, "een twee") for i in range(20)]
    rows += [res(f"c{i}", "apple-dictation", "DictationTranscriber nl-NL", "een") for i in range(20)]
    rows += [res(f"c{i}", "apple-dictation", "DictationTranscriber nl-BE", "een twee" if i else "een") for i in range(20)]
    g = score_gap_language("nl", m, rows)
    assert g.apple_label == "DictationTranscriber nl-BE"


def test_score_gap_language_without_apple():
    m = [man(f"c{i}", "viens divi", "lv") for i in range(5)]
    g = score_gap_language("lv", m, [res(f"c{i}", *P, "viens divi") for i in range(5)])
    assert g.apple is None and g.verdict.winner.startswith("Parakeet") and g.clips_compared == 5


def test_android_build_gets_its_own_verdict_against_apple():
    # ADR 0032: every model must also run on Android, scored the same way, so the ONNX build is judged against Apple too.
    m, rows = two_engines(60, p_wrong=2, a_wrong=10)
    rows += [res(f"c{i}", "sherpa-onnx", "v3-int8", "один два три пять" if i < 30 else "один два три четыре")
             for i in range(60)]
    g = score_gap_language("ru", m, rows)
    assert g.verdict.winner == "Parakeet"
    assert g.onnx_verdict["v3-int8"].winner == "Apple" and g.onnx_diff["v3-int8"][0] == pytest.approx(20 / 240)
    md = render_report({"ru": g}, meta={"generated_at": "x"})
    assert "Android vs Apple" in md


def test_report_has_a_row_per_language_and_the_beat_apple_section():
    m, rows = two_engines(40, p_wrong=20, a_wrong=2)
    lose = score_gap_language("ru", m, rows)
    m2, rows2 = two_engines(40, p_wrong=1, a_wrong=20)
    win = score_gap_language("uk", [dict(x, language="uk") for x in m2], rows2)
    md = render_report({"ru": lose, "uk": win}, meta={"generated_at": "2026-12-18 00:00 UTC"})
    assert "| Russian |" in md and "| Ukrainian |" in md
    assert "**Apple**" in md and "**Parakeet**" in md
    assert "## Where Apple wins" in md and "Russian" in md.split("## Where Apple wins")[1]
    json.dumps({k: v.to_json() for k, v in {"ru": lose}.items()})  # serialisable


# --- swap guard ---------------------------------------------------------------------------------------------------

def test_parse_swapusage():
    s = "vm.swapusage: total = 3072.00M  used = 1806.19M  free = 1265.81M  (encrypted)"
    assert parse_swapusage(s) == pytest.approx(1806.19)
    assert parse_swapusage("vm.swapusage: total = 2.00G  used = 1.50G  free = 0.50G") == pytest.approx(1536)
    with pytest.raises(ValueError):
        parse_swapusage("garbage")


def test_should_pause_on_growth_over_a_gigabyte_in_ten_minutes():
    hist = [(0, 1000.0), (300, 1500.0)]
    assert not should_pause(hist, now=500, used=1900.0)        # +900 MB
    assert should_pause(hist, now=500, used=2100.0)            # +1100 MB within 10 min
    assert not should_pause([(0, 1000.0)], now=700, used=2100.0)  # the old sample is outside the window
    assert not should_pause([], now=0, used=5000.0)
