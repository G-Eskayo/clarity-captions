"""#332: the shipped-path language scorer must score the app's lines, and refuse a run that wasn't Parakeet."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import languages as L  # noqa: E402


def clip(i, ref="один два три четыре"):
    return {"clip_id": f"c{i}", "group": f"g{i}", "reference": ref, "audio_seconds": 1.0}


def session(text, **over):
    return {"plan": {"engine": "parakeet"}, "enginesSeen": [{"name": "parakeet-tdt"}], "finalEngine": "parakeet-tdt",
            "fallbacks": [], "lines": [{"text": text}], **over}


def row(i, engine, text, **over):
    return {"clip_id": f"c{i}", "engine": engine, "hypothesis": text, **over}


def test_pick_is_fixed_whatever_the_input_order_and_skips_digits():
    rows = [clip(i) for i in range(20)] + [clip(99, "в 1990 году")]
    a = [r["clip_id"] for r in L.pick(rows, 5)]
    assert a == [r["clip_id"] for r in L.pick(rows[::-1], 5)] and len(a) == 5
    assert "c99" not in [r["clip_id"] for r in L.pick(rows, 100)]


def test_scores_the_lines_she_reads_against_both_engines():
    picked = [clip(1), clip(2)]
    s = {"c1": session("Один, два, три четыре."), "c2": session("один два три пять")}
    only = [row(i, L.PARAKEET_ENGINE, "один два три четыре") for i in (1, 2)] + [row(i, L.APPLE_ENGINE, "") for i in (1, 2)]
    r = L.score("ru", picked, s, only)
    assert r["app_wer"] == pytest.approx(1 / 8)
    assert r["parakeet_alone_wer"] == 0 and r["apple_wer"] == 1
    assert r["app_minus_apple"][0] == pytest.approx(-7 / 8)


def test_lines_split_mid_sentence_are_joined():
    s = {"c1": session("", lines=[{"text": "Один два"}, {"text": "[music]", "soundLabel": "music"}, {"text": "три четыре"}])}
    assert L.score("ru", [clip(1)], s, [])["app_wer"] == 0


@pytest.mark.parametrize("bad", [
    session("x", plan={"engine": "apple"}),
    session("x", fallbacks=[{"reason": "memory", "at": 1}]),
    session("x", finalEngine="apple-speechanalyzer"),
    session("x", finalEngine=""),
])
def test_a_session_that_left_parakeet_fails_the_run(bad):
    with pytest.raises(ValueError, match="did not stay on Parakeet"):
        L.score("ru", [clip(1)], {"c1": bad}, [])


def test_missing_and_errored_sessions_are_never_scored_as_silence():
    with pytest.raises(ValueError, match="missing"):
        L.score("ru", [clip(1)], {}, [])
    with pytest.raises(ValueError, match="error"):
        L.score("ru", [clip(1)], {"c1": session("x", error="boom")}, [])


def test_an_engine_without_every_clip_is_left_out_not_half_scored():
    r = L.score("ru", [clip(1), clip(2)], {f"c{i}": session("один") for i in (1, 2)}, [row(1, L.APPLE_ENGINE, "один")])
    assert r["apple_wer"] is None and "app_minus_apple" not in r


def test_serbian_is_scored_the_same_in_either_script():
    """#204: the app writes Cyrillic, the engine alone writes Latin, the reference is Cyrillic; only words count."""
    picked = [clip(1, "Љубав је џеп за Његоша")]
    only = [row(1, L.PARAKEET_ENGINE, "Ljubav je džep za Njegoša."), row(1, L.APPLE_ENGINE, "ljubav je cep za Njegoša")]
    r = L.score("sr", picked, {"c1": session("Љубав је џеп за Његоша.")}, only)
    assert (r["app_wer"], r["parakeet_alone_wer"]) == (0, 0) and r["apple_wer"] == pytest.approx(1 / 5)
    assert L.score("sr", picked, {"c1": session("Ljubav je džep za Njegoša")}, only)["app_wer"] == 0


# --- #428: Hindi, ours on the live path against Apple's DictationTranscriber (which the app can't run live) ---

def hi_clip(i, ref="नमस्ते भारत के लोग", group=None):
    return {"clip_id": f"c{i}", "group": group or f"g{i}", "reference": ref, "audio_seconds": 1.0}


def hi_session(text, **over):
    return {"plan": {"engine": "parakeet"}, "enginesSeen": [{"name": "fastconformer-ctc"}],
            "finalEngine": "fastconformer-ctc", "fallbacks": [], "lines": [{"text": text}], **over}


def test_hindi_scores_live_lines_against_apple_rows_with_a_paired_interval():
    picked = [hi_clip(i) for i in range(30)]
    ours = {f"c{i}": hi_session("नमस्ते भारत के लोग") for i in range(30)}
    apple = [row(i, "apple-dictation", "नमस्ते भारत लोग") for i in range(30)]
    res = L.score_hindi(picked, ours, apple)
    assert res["ours_live"]["wer"] == 0
    assert res["apple"]["wer"] == pytest.approx(0.25)
    d, lo, hi = res["ours_live_minus_apple"]
    assert d == pytest.approx(-0.25) and lo <= d <= hi and hi < 0
    assert res["verdict"] == "ours"


def test_hindi_normalises_both_sides_alike_danda_candrabindu_nukta_punctuation():
    picked = [hi_clip(0, "चाँद, ज़मीन।")]
    ours = {"c0": hi_session("चांद जमीन")}
    apple = [row(0, "apple-dictation", "चाँद ज़मीन।")]
    res = L.score_hindi(picked, ours, apple)
    assert res["ours_live"]["wer"] == 0 and res["apple"]["wer"] == 0


def test_hindi_refuses_a_session_that_left_our_engine_or_is_missing():
    picked = [hi_clip(0), hi_clip(1)]
    apple = [row(0, "apple-dictation", "x"), row(1, "apple-dictation", "x")]
    with pytest.raises(ValueError, match="missing"):
        L.score_hindi(picked, {"c0": hi_session("x")}, apple)
    bad = hi_session("x", fallbacks=[{"reason": "memoryWarning"}])
    with pytest.raises(ValueError, match="did not stay"):
        L.score_hindi(picked, {"c0": hi_session("x"), "c1": bad}, apple)
    with pytest.raises(ValueError, match="Apple"):
        L.score_hindi(picked, {"c0": hi_session("x"), "c1": hi_session("x")}, apple[:1])


def test_hindi_adds_whole_file_arms_when_given():
    picked = [hi_clip(i) for i in range(5)]
    ours = {f"c{i}": hi_session("नमस्ते भारत के लोग") for i in range(5)}
    apple = [row(i, "apple-dictation", "नमस्ते") for i in range(5)]
    whole = [row(i, "coreml", "नमस्ते भारत के", model="coreml-pal4") for i in range(5)]
    res = L.score_hindi(picked, ours, apple, whole)
    assert res["whole_file"]["coreml-pal4"]["wer"] == pytest.approx(0.25)
    assert "live_minus_whole_file" in res["whole_file"]["coreml-pal4"]


# --- #417: Mandarin, both engines on the shipped path, scored by #385's character rules -----------------------------

def zh_clip(i, ref="这里几乎都是沙滩"):
    return {"clip_id": f"c{i}", "group": f"g{i}", "reference": ref, "audio_seconds": 1.0}


def ours(text, **over):
    return {"plan": {"engine": "parakeet"}, "enginesSeen": [{"name": "offline-zipformer"}],
            "finalEngine": "offline-zipformer", "fallbacks": [], "lines": [{"text": text}], **over}


def apple(text, **over):
    return {"plan": {"engine": "apple"}, "enginesSeen": [{"name": "apple-speechanalyzer"}],
            "finalEngine": "apple-speechanalyzer", "fallbacks": [], "lines": [{"text": text}], **over}


def test_cjk_scores_both_live_arms_by_characters_with_a_paired_interval():
    pytest.importorskip("opencc")
    picked = [zh_clip(1), zh_clip(2)]
    r = L.score_cjk("zh", picked, {"c1": ours("这里几乎都是沙滩"), "c2": ours("这里几乎都是沙")},
                    {"c1": apple("這裡幾乎都是沙灘。"), "c2": apple("这里")})
    assert r["clips"] == 2 and r["chars"] == 16
    assert r["app_cer"] == pytest.approx(1 / 16)
    assert r["apple_cer"] == pytest.approx(6 / 16), "Traditional characters and punctuation cost nothing"
    assert r["app_minus_apple"][0] == pytest.approx(-5 / 16)
    assert len(r["app_cer_ci"]) == 2 and len(r["apple_cer_ci"]) == 2
    assert r["winner"] in ("ours", "tie", "Apple")


def test_cjk_spaces_and_line_breaks_cost_nothing():
    pytest.importorskip("opencc")
    s = {"c1": ours("", lines=[{"text": "这里几"}, {"text": "[music]", "soundLabel": "music"}, {"text": "乎 都 是 沙 滩"}])}
    assert L.score_cjk("zh", [zh_clip(1)], s, {"c1": apple("这里几乎都是沙滩")})["app_cer"] == 0


@pytest.mark.parametrize("bad", [
    ours("x", plan={"engine": "apple"}),
    ours("x", fallbacks=[{"reason": "noWordsFromSpeech", "at": 3}]),
    ours("x", finalEngine="apple-speechanalyzer"),
    ours("x", enginesSeen=[{"name": "offline-zipformer"}, {"name": "apple-speechanalyzer"}]),
])
def test_cjk_refuses_a_session_of_ours_that_left_our_engine(bad):
    with pytest.raises(ValueError, match="did not stay on offline-zipformer"):
        L.score_cjk("zh", [zh_clip(1)], {"c1": bad}, {"c1": apple("这里")})


def test_cjk_refuses_an_apple_session_that_was_not_apple():
    with pytest.raises(ValueError, match="did not stay on apple"):
        L.score_cjk("zh", [zh_clip(1)], {"c1": ours("这里")}, {"c1": ours("这里")})


def test_cjk_never_scores_a_missing_or_failed_session_as_silence():
    with pytest.raises(ValueError, match="missing"):
        L.score_cjk("zh", [zh_clip(1)], {}, {"c1": apple("这里")})
    with pytest.raises(ValueError, match="missing"):
        L.score_cjk("zh", [zh_clip(1)], {"c1": ours("这里")}, {})
    with pytest.raises(ValueError, match="error"):
        L.score_cjk("zh", [zh_clip(1)], {"c1": ours("x", error="timed out")}, {"c1": apple("这里")})


def test_cjk_adds_the_engine_only_numbers_for_the_same_clips():
    pytest.importorskip("opencc")
    only = [row(1, "coreml", "这 里 几 乎 都 是 沙 滩"), row(1, L.APPLE_ENGINE, "这里")]
    r = L.score_cjk("zh", [zh_clip(1)], {"c1": ours("这里几乎都是沙滩")}, {"c1": apple("这里几乎都是沙滩")},
                    engine_only=only, ours_engine="coreml")
    assert r["ours_alone_cer"] == 0 and r["apple_alone_cer"] == pytest.approx(6 / 8)
