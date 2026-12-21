import pytest

from edacc_eval import ru_small as rs


def manifest(n=40):
    return [{"clip_id": f"c{i}", "group": f"g{i // 2}", "reference": "ещё один день в городе", "file": "x"}
            for i in range(n)]


def rows(model, hyp, n=40):
    return [{"clip_id": f"c{i}", "model": model, "hypothesis": hyp(i), "audio_seconds": 5.0,
             "processing_seconds": 0.1} for i in range(n)]


GOOD = "Еще один день в городе."


def test_yo_and_punctuation_are_not_errors():
    t = rs.score(manifest(), rows("vosk-small-ru-onnx-int8", lambda i: GOOD))["table"]
    assert t["vosk-small-ru-onnx-int8"]["wer"] == (0, 0, 0)


def test_judged_against_parakeet_on_the_same_runtime():
    bad = lambda i: "совсем другие слова тут вот"  # noqa: E731
    r = (rows(rs.PARAKEET["coreml"], lambda i: GOOD) + rows(rs.PARAKEET["onnx"], bad)
         + rows("vosk-big-ru-coreml-pal4", bad) + rows("vosk-big-ru-onnx-int8", bad))
    t = rs.score(manifest(), r)["table"]
    assert t["vosk-big-ru-coreml-pal4"]["passes"] is False
    assert t["vosk-big-ru-onnx-int8"]["passes"] is True


def test_a_build_with_a_missing_clip_is_never_judged():
    r = rows(rs.PARAKEET["onnx"], lambda i: GOOD) + rows("vosk-big-ru-onnx-int8", lambda i: GOOD, n=39)
    res = rs.score(manifest(), r)
    assert res["incomplete"] == {"vosk-big-ru-onnx-int8": 39} and "vosk-big-ru-onnx-int8" not in res["table"]
    assert "39/40" in rs.render(res)


def test_empty_output_is_all_errors_and_counted():
    t = rs.score(manifest(), rows("vosk-small-ru-onnx-fp32", lambda i: ""))["table"]["vosk-small-ru-onnx-fp32"]
    assert t["wer"][0] == 1.0 and t["empty"] == 40


def test_labels_tell_streaming_from_small_and_reject_strangers():
    assert rs.label("vosk-small-streaming-ru-coreml-pal4") == ("Vosk small, streaming, pal4", "coreml")
    assert rs.label("vosk-small-ru-onnx-int8") == ("Vosk small, int8", "onnx")
    with pytest.raises(ValueError):
        rs.label("gipformer")


def test_touching_intervals_overlap():
    assert rs.overlaps((2, 1, 3), (4, 3, 5)) and not rs.overlaps((2, 1, 2.9), (4, 3, 5))


def test_overlap_alone_is_not_enough():
    """Wide overlapping intervals, but the candidate is worse on the same sentences every time."""
    ref = lambda i: GOOD if i % 8 else "совсем другие слова тут вот"  # noqa: E731
    worse = lambda i: ref(i) if i % 8 == 0 or i % 10 else "ещё один день в поле"  # noqa: E731
    t = rs.score(manifest(), rows(rs.PARAKEET["onnx"], ref) + rows("vosk-big-ru-onnx-int8", worse))["table"]
    c = t["vosk-big-ru-onnx-int8"]
    assert rs.overlaps(c["wer"], t[rs.PARAKEET["onnx"]]["wer"]) and c["minus_parakeet"][2] > rs.MAX_WORSE
    assert c["passes"] is False
