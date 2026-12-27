"""The fine-tune's table (#319): both test sets, paired against its base, gipformer and Apple."""
import json

import pytest

from vi_finetune.report import APPLE, SETS, collect, render_all

FT, BASE, GIP = "vietasr-ft-e5-vi", "zzasdf-vietasr-68m-vi", "gipformer1.5-68m-vi"


def work(tmp_path, test, hyps, drop=()):
    """hyps: result label -> {clip id: hypothesis}; the reference is always 'một hai ba bốn'."""
    clips = [("c1", "A"), ("c2", "A"), ("c3", "B")]
    shard = tmp_path / "shards" / test.shards / "shard-001"
    shard.mkdir(parents=True)
    (shard.parent / "index.json").write_text(json.dumps({"shards": ["shard-001"]}))
    (shard / "manifest.jsonl").write_text("".join(json.dumps(
        {"clip_id": c, "file": f"audio/{c}.wav", "accent": test.accent, "group": g, "language": "vi",
         "reference": "MỘT HAI BA BỐN", "audio_seconds": 1.0}) + "\n" for c, g in clips))
    out = tmp_path / test.results[0].replace("*.jsonl", "r.jsonl")
    out.parent.mkdir(parents=True)
    out.write_text("".join(json.dumps(
        {"clip_id": c, "engine": "e", "model": m, "hypothesis": h, "processing_seconds": 0.1, "audio_seconds": 1.0,
         "repeat": 1, "shard": 1, "accent": test.accent}) + "\n"
        for m, h in hyps.items() for c, _ in clips if (m, c) not in drop))
    return tmp_path


PERFECT, ONE_WRONG = "một hai ba bốn", "một hai ba năm"
HYPS = {APPLE: ONE_WRONG, f"{FT}-onnx-int8": PERFECT, f"{BASE}-onnx-int8": ONE_WRONG, f"{GIP}-onnx-int8": PERFECT,
        f"{FT}-coreml-pal4": ONE_WRONG, f"{BASE}-coreml-pal4": PERFECT}


@pytest.mark.parametrize("test", SETS, ids=lambda t: t.shards)
def test_each_build_is_compared_with_the_same_kind_of_build(tmp_path, test):
    d = collect(work(tmp_path, test, HYPS), "e5", test)
    rows = {r["label"]: r for r in d["rows"]}
    assert (d["clips"], d["n_groups"], d["groups"]) == (3, 2, test.groups)
    int8, pal4 = rows[f"{FT}-onnx-int8"], rows[f"{FT}-coreml-pal4"]
    assert int8["wer"][0] == 0 and pal4["wer"][0] == pytest.approx(0.25)
    assert int8["minus_base"]["wer"] == pytest.approx((-0.25, -0.25, -0.25))
    assert pal4["minus_base"]["wer"] == pytest.approx((0.25, 0.25, 0.25))   # worse is shown as worse
    assert int8["minus_gipformer"]["wer"][0] == 0 and "minus_gipformer" not in pal4   # no 4-bit gipformer here
    assert "minus_base" not in rows[f"{BASE}-onnx-int8"]


def test_a_clip_one_engine_missed_is_dropped_for_every_engine(tmp_path):
    d = collect(work(tmp_path, SETS[1], HYPS, drop={(APPLE, "c3")}), "e5", SETS[1])
    assert d["clips"] == 2 and d["n_groups"] == 1


def test_the_page_never_carries_a_transcript(tmp_path):
    d = collect(work(tmp_path, SETS[1], HYPS), "e5", SETS[1])
    page = render_all([d])
    assert "VIVOS test: 3 clips, 2 speakers" in page
    assert "năm" not in page + json.dumps(d, ensure_ascii=False) and "BỐN" not in page


def test_against_an_earlier_fine_tune_pairs_each_build_with_its_own_kind(tmp_path):
    """Round 2 against round 1 (#319): same build kind only, and the old run's rows carry no 'minus' of their own."""
    r2 = "vietasr-ft-r2-vi"
    hyps = {**HYPS, f"{r2}-onnx-int8": ONE_WRONG, f"{r2}-coreml-pal4": PERFECT}
    d = collect(work(tmp_path, SETS[0], hyps), "r2", SETS[0], against="e5")
    rows = {r["label"]: r for r in d["rows"]}
    assert rows[f"{r2}-onnx-int8"]["minus_prev"]["wer"] == pytest.approx((0.25, 0.25, 0.25))
    assert rows[f"{r2}-coreml-pal4"]["minus_prev"]["wer"] == pytest.approx((-0.25, -0.25, -0.25))
    assert "minus_prev" not in rows[f"{FT}-onnx-int8"]
    page = render_all([d])
    assert "WER minus e5" in page and "VietASR fine-tune (e5)" in page


def test_without_against_the_page_is_unchanged(tmp_path):
    page = render_all([collect(work(tmp_path, SETS[0], HYPS), "e5", SETS[0])])
    assert "minus e5" not in page and page.count("| WER minus gipformer |") == 1
