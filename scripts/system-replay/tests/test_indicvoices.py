"""#428: the IndicVoices sample is fixed by its seed, skips what can't be scored, and scores each scenario apart."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import indicvoices as IV  # noqa: E402
from test_languages import hi_session, row  # noqa: E402


def src(i, text="नमस्ते भारत के लोग"):
    return {"path": f"{i}_chunk_1.flac", "text": text, "speaker_id": f"S{i % 7}", "scenario": "Read",
            "gender": "Female", "age_group": "18-30", "area": "Rural", "state": "Bihar"}


def test_sample_is_fixed_by_seed_and_skips_digits_and_tag_only_references():
    rows = [src(i) for i in range(100)] + [src(100, "साल 1998 में"), src(101, "<unintelligible>")]
    a, b = IV.sample(rows, 20, 428), IV.sample(rows, 20, 428)
    assert a == b and len(a) == 20
    assert IV.sample(rows, 20, 7) != a
    every = IV.sample(rows, 1000, 428)
    assert len(every) == 100 and all(r["path"] not in ("100_chunk_1.flac", "101_chunk_1.flac") for r in every)


def test_manifest_row_groups_by_speaker_and_keeps_the_scenario():
    m = IV.manifest_row(src(3), "audio/x.wav", 2.345)
    assert m["clip_id"] == "iv-hi-3_chunk_1" and m["group"] == "S3" and m["scenario"] == "Read"
    assert m["audio_seconds"] == 2.35 and m["locale"] == ["hi-IN"]


def test_scores_the_whole_sample_and_each_scenario():
    picked = [{"clip_id": f"c{i}", "group": f"S{i % 5}", "reference": "नमस्ते भारत के लोग", "audio_seconds": 1.0,
               "scenario": "Read" if i < 10 else "Conversation"} for i in range(30)]
    ours = {f"c{i}": hi_session("नमस्ते भारत के लोग" if i < 10 else "नमस्ते भारत लोग") for i in range(30)}
    apple = [row(i, "apple-dictation", "नमस्ते भारत लोग") for i in range(30)]
    res = IV.score(picked, ours, apple, [])
    assert res["speakers"] == 5 and res["bootstrap_unit"] == "speaker"
    assert res["by_scenario"]["Read"]["ours_live"]["wer"] == 0
    assert res["by_scenario"]["Conversation"]["ours_live"]["wer"] == pytest.approx(0.25)
    assert res["all"]["ours_live"]["wer"] == pytest.approx(20 / 120)
    assert res["by_scenario"]["Read"]["clips"] == 10
