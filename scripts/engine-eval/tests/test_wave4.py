"""#323: wave 4 screen (Asia + Africa). Normalizer, clip choice, scoring and the verdict, tried hard."""
import json
import math
from pathlib import Path

import pytest

from edacc_eval import wave4
from edacc_eval.wave4 import normalize_wave4, score_language, verdict


# --- normalizer ----------------------------------------------------------------------------------------------------

def test_devanagari_vowel_signs_survive():
    # The #318 normalizer's [\W_]+ splits Hindi words at every matra (Mc/Mn are not \w); this one must not.
    assert normalize_wave4("हिन्दी भाषा।", "hi") == "हिन्दी भाषा"


def test_thai_marks_survive_and_cer_text_drops_spaces():
    assert normalize_wave4("ภาษาไทย ง่ายมาก", "th") == "ภาษาไทย ง่ายมาก"
    assert wave4.cer_text("ภาษา ไทย", "th") == "ภาษาไทย"
    assert wave4.cer_text("ab  cd", "sw") == "ab cd"


def test_ethiopic_punctuation_is_a_space():
    assert normalize_wave4("ሰላም፣ እንዴት ነህ።", "am") == "ሰላም እንዴት ነህ"


def test_casefold_punctuation_apostrophes():
    assert normalize_wave4("Habari, Yako? Ni'mefika!", "sw") == "habari yako ni mefika"
    assert normalize_wave4("Türkçe İstanbul'da", "tr") == normalize_wave4("türkçe i̇stanbul da", "tr")


def test_markers_dropped_and_empty():
    assert normalize_wave4("<unk> neno [noise] jingine", "sw") == "neno jingine"
    assert normalize_wave4("", "hi") == ""
    assert normalize_wave4(None, "hi") == ""
    assert normalize_wave4("।।  ", "hi") == ""


def test_hypothesis_digits_read_where_num2words_can_and_kept_otherwise():
    assert normalize_wave4("ada 42 orang", "id") == "ada empat puluh dua orang"
    assert normalize_wave4("watu 42", "sw") == "watu 42"   # no Swahili in num2words: a token, same for all engines


def test_nukta_forms_compare_equal():
    # U+0958 (precomposed QA) vs KA + NUKTA: NFKC makes them one form on both sides.
    assert normalize_wave4("क़", "hi") == normalize_wave4("क़", "hi")


def test_hindi_spelling_variants_fold():
    assert normalize_wave4("चाँदी फ़ोटो", "hi") == normalize_wave4("चांदी फोटो", "hi")
    assert normalize_wave4("चाँदी", "sw") != normalize_wave4("चांदी", "sw")   # only for Hindi


def test_amharic_homophones_fold_every_vowel_order():
    assert normalize_wave4("ሐሙስ ሠላም ዐይን ፀሐይ", "am") == normalize_wave4("ሀሙስ ሰላም አይን ጸሀይ", "am")
    assert normalize_wave4("ሑ", "am") == normalize_wave4("ሁ", "am")
    assert normalize_wave4("ሀ", "am") != normalize_wave4("ለ", "am")


# --- verdict -------------------------------------------------------------------------------------------------------

def test_verdict_sides_and_no_apple():
    assert verdict(-0.05, -0.08, -0.01, True).winner == "ours"
    assert verdict(0.05, 0.01, 0.08, True).winner == "Apple"
    assert verdict(0.0, -0.01, 0.01, True).winner == "tie"
    assert verdict(math.nan, math.nan, math.nan, False).winner == "ours (Apple has no model)"
    assert verdict(math.nan, math.nan, math.nan, True).winner == "not scored"


# --- scoring -------------------------------------------------------------------------------------------------------

def _m(cid, ref, group=None):
    return {"clip_id": cid, "reference": ref, "group": group or cid, "audio_seconds": 2.0}


def _r(cid, engine, model, hyp):
    return {"clip_id": cid, "engine": engine, "model": model, "repeat": 1, "hypothesis": hyp,
            "audio_seconds": 2.0, "processing_seconds": 0.5}


def test_score_pairs_only_common_clips_and_picks_apple_best_locale():
    man = [_m("a", "moja mbili tatu"), _m("b", "nne tano sita"), _m("c", "saba nane tisa")]
    rows = [_r("a", "sherpa-onnx", "omni", "moja mbili tatu"), _r("b", "sherpa-onnx", "omni", "nne tano sita"),
            _r("c", "sherpa-onnx", "omni", "x y z"),
            _r("a", "apple-dictation", "DictationTranscriber sw-KE", "moja x tatu"),
            _r("b", "apple-dictation", "DictationTranscriber sw-KE", "nne x sita"),
            _r("a", "apple-dictation", "DictationTranscriber sw-TZ", "x x x"),
            _r("b", "apple-dictation", "DictationTranscriber sw-TZ", "x x x")]
    res = score_language("sw", man, rows)
    assert res["apple"]["model"] == "DictationTranscriber sw-KE"
    omni = res["models"]["omni"]
    assert omni["clips"] == 3 and math.isclose(omni["wer"], 3 / 9)
    # paired against Apple only on a and b, where omni is perfect and Apple is 1/3 wrong
    d = res["vs_apple"]["omni"]
    assert d["clips"] == 2 and math.isclose(d["diff"], -1 / 3)
    assert d["winner"] in ("ours", "tie")


def test_score_without_apple_and_garbage_rows():
    man = [_m("a", "ሰላም ነህ")]
    rows = [_r("a", "sherpa-onnx", "omni", "ሰላም"), _r("zzz", "sherpa-onnx", "omni", "not in manifest")]
    res = score_language("am", man, rows)
    assert res["apple"] is None
    assert res["models"]["omni"]["clips"] == 1
    assert math.isclose(res["models"]["omni"]["wer"], 0.5)
    assert res["vs_apple"] == {}


def test_score_thai_uses_cer_without_spaces_as_headline():
    man = [_m("a", "ภาษา ไทย")]
    rows = [_r("a", "sherpa-onnx", "omni", "ภาษาไทย")]
    res = score_language("th", man, rows)
    assert res["models"]["omni"]["cer"] == 0.0
    assert res["headline"] == "cer"


def test_score_empty_hypothesis_is_all_deletions():
    man = [_m("a", "habari yako")]
    res = score_language("sw", man, [_r("a", "sherpa-onnx", "omni", "")])
    assert res["models"]["omni"]["wer"] == 1.0


def test_languages_table_is_consistent():
    for code, lang in wave4.LANGUAGES.items():
        assert lang.config.startswith({"tl": "fil"}.get(code, code))   # FLEURS calls Tagalog/Filipino fil_ph
        for loc in lang.locales:
            assert loc.split("-")[0] == code
    assert wave4.LANGUAGES["sw"].locales == ()   # Apple has no Swahili on device (macOS 26.7.3 probe)
    assert set(wave4.LANGUAGES["hi"].locales) == {"hi-IN"}


def test_write_report_end_to_end(tmp_path):
    shards = tmp_path / "shards" / "sw"
    (shards / "shard-001").mkdir(parents=True)
    (shards / "shard-001" / "manifest.jsonl").write_text(json.dumps(_m("a", "habari yako")) + "\n")
    (shards / "index.json").write_text(json.dumps({"shards": ["shard-001"], "clips_in_split": 10,
                                                    "excluded_digits": 2}))
    res = tmp_path / "results"
    res.mkdir()
    (res / "sw-omni.jsonl").write_text(json.dumps(_r("a", "sherpa-onnx", "omni", "habari yako")) + "\n" + "{bad\n")
    out = tmp_path / "r.md"
    data = wave4.write_report(tmp_path / "shards", res, out, tmp_path / "r.json")
    assert data["sw"]["models"]["omni"]["wer"] == 0.0
    text = out.read_text()
    assert "Swahili" in text and "0.0%" in text


def test_accent_blind_only_for_latin_scripts():
    man = [_m("a", "Ọjọ́ dára")]
    res = score_language("yo", man, [_r("a", "sherpa-onnx", "omni", "ojo dara")])
    assert res["models"]["omni"]["wer"] == 1.0 and res["models"]["omni"]["wer_accent_blind"] == 0.0
    res = score_language("hi", [_m("a", "हिन्दी")], [_r("a", "sherpa-onnx", "omni", "हिन्दी")])
    assert res["models"]["omni"]["wer_accent_blind"] is None
    assert wave4.strip_marks("ọ́") == "o"


def test_427_languages_malay_on_apple_tagalog_not():
    assert wave4.LANGUAGES["ms"].locales == ("ms-MY",)   # DictationTranscriber ms-MY (macOS 26.7.3 probe)
    assert wave4.LANGUAGES["tl"].locales == () and wave4.LANGUAGES["tl"].config == "fil_ph"
    assert {"ms", "tl"} <= wave4.LATIN
    assert normalize_wave4("Makipag-away, ako!", "tl") == "makipag away ako"


def test_unknown_kind_is_refused(tmp_path):
    import pytest
    with pytest.raises(ValueError):
        wave4.make_transcriber(tmp_path, "whisper", 1)


def test_africa_languages_have_no_apple_locale_on_device():
    """#421: every African language in the table is checked against the macOS 26.7.3 locale probe, not assumed."""
    probe = Path(__file__).resolve().parents[3] / "docs/research/apple-speech-locales-macos-26.7.3.json"
    data = json.loads(probe.read_text(encoding="utf-8"))
    on_device = {str(loc).replace("_", "-").split("-")[0].lower()
                 for key, locs in data.items() if key.endswith("Locales") for loc in locs}
    africa = {code for code, lang in wave4.LANGUAGES.items() if lang.region == "Africa"}
    assert {"sw", "ha", "am", "yo", "om", "ig", "so", "zu", "xh", "wo", "af"} <= africa
    for code in africa:
        assert wave4.LANGUAGES[code].locales == ()
        assert code not in on_device, f"{code}: Apple lists it; the screen must compare against Apple"
        assert code in wave4.LATIN or code == "am"   # Amharic is Ethiopic; the rest are Latin-script
