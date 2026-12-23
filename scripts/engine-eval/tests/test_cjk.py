"""#385: Japanese, Korean, Mandarin, Cantonese. The ticket's "how we'll try to break it": Simplified against
Traditional, numbers and spaces written differently, Cantonese scored as Mandarin; plus the scorer and verdict."""
import math

import pytest

from edacc_eval import cjk
from edacc_eval.cjk import char_errors, normalize_cjk, read_integer, read_numbers, score_language

pytest.importorskip("opencc")


# --- Simplified vs Traditional ---------------------------------------------------------------------------------------

@pytest.mark.parametrize("lang", ["zh", "yue"])
def test_traditional_and_simplified_are_the_same_characters(lang):
    assert normalize_cjk("廣東話說得好，後來去了臺灣。", lang) == normalize_cjk("广东话说得好 后来去了台湾", lang)
    assert char_errors("佢哋係香港人", "佢地系香港人", lang).errors == 1  # 哋/地 is a real difference; 係/系 is not


def test_japanese_is_not_folded_to_chinese():
    # 気 (Japanese) must not become 气, and kana vs kanji stays a difference charged to everyone.
    assert normalize_cjk("天気がいい", "ja") == "天気がいい"
    assert char_errors("私は", "わたしは", "ja").errors > 0


def test_two_is_two_either_way():
    assert normalize_cjk("两千", "zh") == normalize_cjk("二千", "zh")
    assert normalize_cjk("兩個", "yue") == normalize_cjk("二个", "yue")


# --- numbers ---------------------------------------------------------------------------------------------------------

@pytest.mark.parametrize("n,zh,ja,ko", [
    (0, "零", "零", "영"),
    (7, "七", "七", "칠"),
    (10, "十", "十", "십"),
    (15, "十五", "十五", "십오"),
    (105, "一百零五", "百五", "백오"),
    (110, "一百一十", "百十", "백십"),
    (1000, "一千", "千", "천"),
    (2023, "二千零二十三", "二千二十三", "이천이십삼"),
    (10000, "一万", "一万", "만"),
    (10005, "一万零五", "一万五", "만오"),
    (100000, "十万", "十万", "십만"),
    (1000005, "一百万零五", "百万五", "백만오"),
    (105000000, "一亿零五百万", "一億五百万", "일억오백만"),
])
def test_integers_read_in_each_language(n, zh, ja, ko):
    assert read_integer(n, "zh") == zh
    assert read_integer(n, "yue") == zh
    assert read_integer(n, "ja") == ja
    assert read_integer(n, "ko") == ko


def test_years_decimals_percent_and_grouping():
    assert read_numbers("2023年", "zh") == "二零二三年"
    assert read_numbers("2023年", "ja") == "二千二十三年"  # Japanese reads the year as a number
    assert read_numbers("3.5", "zh") == "三点五"
    assert read_numbers("3.5", "ko") == "삼점오"
    assert read_numbers("50%", "zh") == "百分之五十"
    assert read_numbers("50%", "ja") == "五十パーセント"
    assert read_numbers("50 %", "ko") == "오십퍼센트"
    assert read_numbers("1,000", "zh") == "一千"


def test_full_width_digits_and_words_score_the_same():
    assert normalize_cjk("１０５人", "zh") == normalize_cjk("一百零五人", "zh")
    assert normalize_cjk("3개", "ko") == normalize_cjk("삼 개", "ko")


# --- spaces, punctuation, tags ---------------------------------------------------------------------------------------

def test_spaces_and_punctuation_cost_nothing():
    assert normalize_cjk("你好，世界！", "zh") == normalize_cjk("你 好 世 界", "zh") == "你好世界"
    assert normalize_cjk("「こんにちは」、世界。", "ja") == "こんにちは世界"
    assert normalize_cjk("안녕하세요. 반갑습니다!", "ko") == normalize_cjk("안녕 하세요 반갑 습니다", "ko")


def test_model_tags_and_latin_case():
    assert normalize_cjk("<|zh|><|NEUTRAL|>我用iPhone", "zh") == normalize_cjk("我用 IPHONE", "zh") == "我用iphone"
    assert normalize_cjk("", "zh") == ""
    assert normalize_cjk(None, "ko") == ""
    assert normalize_cjk("。。 ", "ja") == ""


def test_unknown_language_refused():
    with pytest.raises(KeyError):
        normalize_cjk("x", "cmn")


def test_empty_hypothesis_is_every_character_wrong():
    c = char_errors("你好世界", "", "zh")
    assert (c.errors, c.n) == (4, 4)


# --- Cantonese is never Mandarin -------------------------------------------------------------------------------------

def test_cantonese_uses_cantonese_data_and_locales_only():
    yue = cjk.LANGUAGES["yue"]
    assert yue.config == "yue_hant_hk"
    assert not set(yue.locales) & cjk.MANDARIN_LOCALES
    assert cjk.LANGUAGES["zh"].config == "cmn_hans_cn"


def test_cantonese_hint_is_cantonese_and_a_model_without_one_is_refused():
    assert cjk.language_hint("sense-voice", "yue") == "yue"
    assert cjk.language_hint("whisper", "yue") == "yue"
    with pytest.raises(ValueError):
        cjk.language_hint("cohere", "yue")  # no Cantonese mode: never run it as Mandarin
    assert cjk.language_hint("transducer", "yue") == ""


def _manifest(lang, n=6):
    return [{"clip_id": f"{lang}-{i}", "group": f"{lang}-s{i // 2}", "reference": "你好世界", "language": lang,
             "audio_seconds": 1.0} for i in range(n)]


def _row(cid, engine, model, hyp):
    return {"clip_id": cid, "engine": engine, "model": model, "hypothesis": hyp, "repeat": 1, "audio_seconds": 1.0,
            "processing_seconds": 0.1}


def test_a_mandarin_apple_line_is_refused_for_cantonese():
    m = _manifest("yue")
    rows = [_row(c["clip_id"], cjk.APPLE_ENGINE, "SpeechTranscriber zh-CN", "你好世界") for c in m]
    with pytest.raises(ValueError, match="not a Cantonese locale"):
        score_language("yue", m, rows)


def test_a_mandarin_manifest_is_refused_for_cantonese():
    with pytest.raises(ValueError):
        score_language("yue", _manifest("zh"), [])


# --- scoring and verdict ---------------------------------------------------------------------------------------------

def test_paired_verdicts_and_best_apple_locale():
    m = _manifest("yue", 40)
    rows = []
    for c in m:
        cid = c["clip_id"]
        rows.append(_row(cid, "sherpa-onnx", "perfect", "妳好世界" if False else "你好世界"))
        rows.append(_row(cid, "sherpa-onnx", "awful", ""))
        rows.append(_row(cid, cjk.APPLE_ENGINE, "SpeechTranscriber yue-CN", "你好世"))
        rows.append(_row(cid, cjk.APPLE_ENGINE, "SpeechTranscriber zh-HK", "你好"))
    r = score_language("yue", m, rows, {"perfect": {"fleurs_trained": "yes", "size_mb": 10}})
    assert r["apple"]["model"] == "SpeechTranscriber yue-CN"  # the better Cantonese locale is the bar
    assert math.isclose(r["apple"]["cer"], 0.25)
    assert r["vs_apple"]["perfect"]["winner"] == "ours"
    assert r["vs_apple"]["awful"]["winner"] == "Apple"
    assert r["models"]["perfect"]["fleurs_trained"] == "yes"
    assert r["models"]["awful"]["fleurs_trained"] == "unknown"
    text = cjk.render_report({"yue": r}, {"yue": {"clips": 40}})
    assert "| `perfect` | 40 | 0.0%" in text and "yes" in text


def test_tie_when_interval_spans_zero():
    assert cjk.verdict(0.001, -0.01, 0.012)[0] == "tie"
    assert cjk.verdict(math.nan, math.nan, math.nan)[0] == "not scored"


def test_pick_prefers_int8_and_refuses_to_guess(tmp_path):
    for name in ("encoder.onnx", "encoder.int8.onnx", "decoder-a.int8.onnx", "decoder-b.int8.onnx"):
        (tmp_path / name).write_bytes(b"")
    assert cjk.pick(tmp_path, "encoder").endswith("encoder.int8.onnx")
    assert cjk.pick(tmp_path, "encoder", prefer_int8=False).endswith("encoder.onnx")
    with pytest.raises(FileNotFoundError):
        cjk.pick(tmp_path, "decoder")
    with pytest.raises(FileNotFoundError):
        cjk.pick(tmp_path, "joiner")
