import random

import pytest

from edacc_eval.extra_sets import align, mistakes, read_cv_tsv, read_voxpopuli, score_set
from edacc_eval.wer import align_counts


def test_every_kind_of_mistake():
    assert mistakes("lahko noč", "lahkonoč")["spacing"] == 2
    assert mistakes("nistgħu nkunu", "nistghu nkunu")["accent"] == 1
    assert mistakes("gerai žinoma", "gerai žinomas")["ending"] == 1
    assert mistakes("hiša gori", "miza gori")["other"] == 1
    assert mistakes("a b c", "a c")["missed"] == 1
    assert mistakes("a c", "a b c")["extra"] == 1
    assert sum(mistakes("", "").values()) == 0


def test_kinds_always_add_up_to_the_wer_errors():
    rng = random.Random(1)
    for _ in range(300):
        r, h = (" ".join(rng.choices(["a", "ab", "abcd", "abce", "ábcd", "b"], k=rng.randrange(9))) for _ in "rh")
        assert sum(mistakes(r, h).values()) == align_counts(r, h).errors, (r, h)


def test_align_keeps_both_sides_in_order():
    pairs = align("a b c".split(), "x a c d".split())
    assert [p[0] for p in pairs if p[0]] == ["a", "b", "c"] and [p[1] for p in pairs if p[1]] == ["x", "a", "c", "d"]


def test_common_voice_quotes_are_text_not_csv_quoting(tmp_path):
    p = tmp_path / "t.tsv"
    p.write_text('client_id\tpath\tsentence\tgender\ns1\ta.mp3\t"Labdien\tmale_masculine\ns2\tb.mp3\t?!\t\ns1\tc.mp3\tjā\t\n', encoding="utf-8")
    c = read_cv_tsv(p, "lv")
    assert [x.source for x in c] == ["a.mp3", "c.mp3"]   # nothing to score in "?!"
    assert c[0].reference == '"Labdien' and c[0].gender == "male"


def test_voxpopuli_keeps_checked_transcripts_and_never_pools_unknown_speakers():
    row = {"audio_id": "x/1", "raw_text": "Dober dan", "normalized_text": "dober dan", "is_gold_transcript": True, "speaker_id": "None"}
    got = read_voxpopuli([row, {**row, "audio_id": "x/2"}, {**row, "is_gold_transcript": False},
                          {**row, "raw_text": "leta 2010"}, {**row, "audio_id": "x/3", "raw_text": "", "speaker_id": "9"}], "sl")
    assert [c.source for c in got] == ["0", "1", "4"]
    assert got[0].speaker != got[1].speaker and got[2].speaker == "9" and got[2].reference == "dober dan"


def test_a_clip_with_no_transcript_stops_the_score():
    m = [{"clip_id": "a", "reference": "ena dva", "group": "s"}]
    with pytest.raises(ValueError, match="not transcribed"):
        score_set("sl", m, [])
    r = score_set("sl", m, [{"clip_id": "a", "engine": "parakeet-fluidaudio", "hypothesis": ""}])
    assert r["wer"] == 1 and r["lost_clips"] == 1 and r["points"]["missed"] == 1


def test_a_candidate_is_compared_on_the_same_clips():
    m = [{"clip_id": str(i), "reference": "ena dva", "group": str(i)} for i in range(5)]
    para = [{"clip_id": str(i), "engine": "parakeet-fluidaudio", "hypothesis": "ena"} for i in range(5)]
    cand = [{"clip_id": str(i), "engine": "sherpa-onnx", "hypothesis": "ena dva"} for i in range(5)]
    r = score_set("sl", m, cand, "sherpa-onnx", para)
    assert r["wer"] == 0 and r["minus_parakeet"] == pytest.approx([-0.5, -0.5, -0.5])


def test_published_results_carry_no_speaker_hashes():
    from edacc_eval.extra_sets import _public
    assert _public({"et": {"fleurs": {"wer": 1, "by_group": {"abc": (1, 2)}}}}) == {"et": {"fleurs": {"wer": 1}}}
