"""Greek report (#331): builds compared with Apple on the same clips, verdict from the paired interval."""
import pytest

from edacc_eval import greek

MANIFEST = [{"clip_id": f"c{i}", "reference": "της εποχής των τυφώνων", "group": f"g{i}"} for i in range(20)]


def lines(engine, model, hyp, clips=range(20), secs=1.0):
    return [{"clip_id": f"c{i}", "engine": engine, "model": model, "hypothesis": hyp, "audio_seconds": 10.0,
             "processing_seconds": secs} for i in clips]


def test_a_better_build_wins_and_sigma_scores_like_final_sigma():
    rows = greek.score(MANIFEST, lines(*greek.APPLE, "της εποχής")
                       + lines("x", "good", "τησ εποχήσ των τυφωνων")       # σ for ς: free; accent missing on one word
                       + lines("x", "bad", "τη<unk> εποχή<unk>"), [("x", "good"), ("x", "bad")])
    by = {r.key: r for r in rows}
    assert by[("x", "good")].wer == pytest.approx(0.25)  # only τυφωνων (accent) wrong
    assert by[("x", "good")].winner == "ours"
    assert by[("x", "bad")].wer == pytest.approx(1.0)
    assert by[("x", "bad")].winner == "Apple"
    assert by[greek.APPLE].winner == "–" and by[greek.APPLE].gap == (0.0, 0.0, 0.0)


def test_only_clips_every_build_finished_are_scored():
    rows = greek.score(MANIFEST, lines(*greek.APPLE, "της εποχής των τυφώνων")
                       + lines("x", "half", "της εποχής των τυφώνων", clips=range(10)), [("x", "half")])
    assert {r.clips for r in rows} == {10}


def test_equal_builds_tie_and_missing_apple_is_an_error():
    rows = greek.score(MANIFEST, lines(*greek.APPLE, "της") + lines("x", "same", "της"), [("x", "same")])
    assert rows[0].winner == "tie"
    with pytest.raises(ValueError):
        greek.score(MANIFEST, lines("x", "same", "της"), [("x", "same")])


def test_a_build_with_no_lines_is_left_out_and_render_has_every_row():
    rows = greek.score(MANIFEST, lines(*greek.APPLE, "της") + lines("x", "a", "της"), [("x", "a"), ("x", "none")])
    assert [r.key for r in rows] == [("x", "a"), greek.APPLE]
    md = greek.render(rows, {("x", "a"): "A"})
    assert "| A |" in md and "20 clips" in md
