"""#427 held-out Tagalog: segmenting aligned words into caption-sized pieces."""
import json

from edacc_eval import sea427
from edacc_eval.silencio import segment_words


def _w(text, start, end):
    return {"text": text, "start": start, "end": end}


def test_cuts_at_pause_once_long_enough():
    words = [_w("a", 0.5, 1.0), _w("b", 1.1, 2.0), _w("c", 2.1, 4.0), _w("d", 5.0, 5.5), _w("e", 5.6, 6.0)]
    segs = segment_words(words, 7.0, max_seconds=20, pause=0.5, min_seconds=3)
    assert [s.words for s in segs] == [("a", "b", "c"), ("d", "e")]
    # boundaries in the gap, never overlapping, padded, inside the clip
    assert segs[0].start == 0.25 and segs[0].end == 4.25 and segs[1].start == 4.75 and segs[1].end == 6.25
    assert segs[0].end <= segs[1].start


def test_short_segment_is_not_cut_at_a_pause():
    words = [_w("a", 0.0, 0.5), _w("b", 2.0, 2.5)]
    assert len(segment_words(words, 3.0, pause=0.5, min_seconds=3)) == 1


def test_never_longer_than_max_even_without_pauses():
    words = [_w(f"w{k}", k * 0.5, k * 0.5 + 0.45) for k in range(100)]   # 50 s, gaps of 0.05 s
    segs = segment_words(words, 50.0, max_seconds=20)
    assert all(s.end - s.start <= 20 + 2 * 0.25 for s in segs)
    assert sum(len(s.words) for s in segs) == 100 and len(segs) == 3


def test_bad_timings_and_empty_words_dropped_and_unsorted_input():
    words = [_w("b", 1.0, 1.5), _w("", 0.2, 0.3), {"text": "x", "start": None, "end": 1},
             _w("bad", 2.0, 1.0), _w("a", 0.1, 0.5)]
    segs = segment_words(words, 2.0)
    assert [s.words for s in segs] == [("a", "b")]
    assert segment_words([], 5.0) == []


def test_single_overlong_word_stays_whole():
    segs = segment_words([_w("mmm", 0.0, 30.0)], 30.0, max_seconds=20)
    assert len(segs) == 1 and segs[0].words == ("mmm",)


def _write_set(root, folder, rows, index):
    d = root / folder / "shard-001"
    d.mkdir(parents=True)
    (d / "manifest.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
    (root / folder / "index.json").write_text(json.dumps(dict(index, shards=["shard-001"])))


def test_report_427_end_to_end_with_apple_on_malay_only(tmp_path):
    m = lambda cid, ref, g: {"clip_id": cid, "reference": ref, "group": g, "audio_seconds": 2.0}
    r = lambda cid, eng, mod, hyp: {"clip_id": cid, "engine": eng, "model": mod, "repeat": 1, "hypothesis": hyp,
                                    "audio_seconds": 2.0, "processing_seconds": 0.1}
    sh = tmp_path / "shards"
    _write_set(sh, "ms", [m("ms-a", "saya suka makan", "s1"), m("ms-b", "dia pergi", "s2")],
               {"clips": 2, "clips_in_split": 3, "excluded_digits": 1})
    _write_set(sh, "tl-silencio", [m("tl-silencio-000-000", "hindi ako", "TGL_1")],
               {"clips": 1, "source_clips": 1, "speakers": 1, "max_seconds": 20})
    res = tmp_path / "results"
    res.mkdir()
    (res / "x.jsonl").write_text("".join(json.dumps(x) + "\n" for x in [
        r("ms-a", "sherpa-onnx", "scicom", "Saya suka makan."), r("ms-b", "sherpa-onnx", "scicom", "dia pergi"),
        r("ms-a", "apple-dictation", "DictationTranscriber ms-MY", "saya makan"),
        r("ms-b", "apple-dictation", "DictationTranscriber ms-MY", "dia"),
        r("tl-silencio-000-000", "onnx-asr", "ncspeech", "hindi ako")]))
    out = sea427.write_report(sh, res, tmp_path / "r.md", tmp_path / "r.json")
    assert [x["set"] for x in out] == ["FLEURS test", "Silencio held-out (spontaneous, phones)"]
    ms = out[0]["score"]
    assert ms["models"]["scicom"]["wer"] == 0.0 and ms["vs_apple"]["scicom"]["diff"] < 0
    assert out[1]["score"]["apple"] is None
    text = (tmp_path / "r.md").read_text()
    assert "Malay: FLEURS test" in text and "ours (Apple has no model)" in text and "speakers" in text
    json.loads((tmp_path / "r.json").read_text())
