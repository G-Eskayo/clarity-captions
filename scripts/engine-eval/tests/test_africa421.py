"""#421 Africa screen: readable bar, held-out set readers, the report."""
import io
import json
import math
import tarfile
from pathlib import Path

import pytest

from edacc_eval import africa421
from edacc_eval.africa421 import bibletts_clips, readable, render, score_all, version_of, waxal_clips


# --- readable bar --------------------------------------------------------------------------------------------------

def test_readable_bar_word_languages():
    assert readable("sw", 0.20, 0.10) == "readable"        # on the line counts (Serbian ships at 19.0%)
    assert readable("sw", 0.2001, 0.05) == "close"
    assert readable("yo", 0.29, 0.081) == "falls short"   # close needs both WER and CER
    assert readable("ha", 0.30, 0.08) == "close"
    assert readable("am", 0.51, 0.12) == "falls short"


def test_readable_bar_conjunctive_languages_go_by_cer():
    # Zulu writes whole phrases as one word: 45% WER with 5% CER is as readable as Serbian's 19% / 4.7%.
    assert readable("zu", 0.45, 0.05) == "readable"
    assert readable("xh", 0.10, 0.07) == "close"           # a low WER does not rescue a high CER
    assert readable("lg", 0.10, 0.09) == "falls short"


def test_readable_not_scored():
    assert readable("sw", math.nan, 0.1) == "not scored"
    assert readable("sw", None, None) == "not scored"


def test_version_of_model_dir_names():
    assert version_of("sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12") == "v1"
    assert version_of("sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05") == "v2"
    assert version_of("addis-scribe-oromo-streaming-sherpa-onnx") == "specialist: addis-scribe-oromo-streaming-sherpa-onnx"


# --- WAXAL ---------------------------------------------------------------------------------------------------------

def test_waxal_clips_groups_by_speaker_and_drops_empty():
    rows = [{"id": "a/1", "speaker_id": "S1", "transcription": " ሰላም ", "gender": "Female"},
            {"id": "b", "speaker_id": "S1", "transcription": "", "gender": "Male"},
            {"id": "c", "speaker_id": None, "transcription": "x", "gender": None}]
    clips = waxal_clips(rows, "am")
    assert [c.clip_id for c in clips] == ["am-waxal-a_1", "am-waxal-c"]
    assert clips[0].group == "am-spk-S1" and clips[0].reference == "ሰላም" and clips[0].gender == "female"
    assert clips[1].group == "am-spk-c"          # no speaker id: the clip is its own group
    assert clips[0].source == "a/1"


def test_waxal_duplicate_ids_raise():
    rows = [{"id": "a", "speaker_id": "1", "transcription": "x"}, {"id": "a", "speaker_id": "2", "transcription": "y"}]
    with pytest.raises(ValueError):
        waxal_clips(rows, "om")


def _wav_bytes(seconds=0.5, sr=48000, channels=2):
    import numpy as np
    import soundfile as sf
    buf = io.BytesIO()
    sf.write(buf, np.zeros((int(sr * seconds), channels), dtype="float32") + 0.01, sr, format="WAV")
    return buf.getvalue()


def test_build_waxal_round_trip(tmp_path):
    pa = pytest.importorskip("pyarrow")
    pq = pytest.importorskip("pyarrow.parquet")
    rows = [{"id": f"r{i}", "speaker_id": f"S{i % 2}", "transcription": t, "language": "lin", "gender": "Male",
             "audio": {"bytes": _wav_bytes(), "path": f"r{i}.wav"}}
            for i, t in enumerate(["mbote na yo", "ngai 12", "", "malamu mingi"])]
    f = tmp_path / "lin-test-00000.parquet"
    pq.write_table(pa.Table.from_pylist(rows), str(f), row_group_size=2)
    s = africa421.build_waxal([f], "ln", tmp_path / "out", max_clips=10)
    assert s["clips"] == 2 and s["excluded_digits"] == 1 and s["with_transcript"] == 3
    man = [json.loads(x) for x in (tmp_path / "out/shard-001/manifest.jsonl").read_text().splitlines()]
    assert {m["reference"] for m in man} == {"mbote na yo", "malamu mingi"}
    import soundfile as sf
    info = sf.info(str(tmp_path / "out/shard-001" / man[0]["file"]))
    assert info.samplerate == 16000 and info.channels == 1 and abs(man[0]["audio_seconds"] - 0.5) < 0.01


# --- BibleTTS ------------------------------------------------------------------------------------------------------

def test_bibletts_clips_pairs_test_flac_with_text_and_groups_by_chapter():
    names = ["yoruba/test/GEN/GEN_001_Verse_001.flac", "yoruba/test/GEN/GEN_001_Verse_001.txt",
             "yoruba/test/GEN/GEN_001_Verse_002.flac",                                       # no transcript: skipped
             "yoruba/train/GEN/GEN_002_Verse_001.flac", "yoruba/train/GEN/GEN_002_Verse_001.txt",  # train: skipped
             "yoruba/dev/EZR/EZR_002_Verse_000.flac", "yoruba/dev/EZR/EZR_002_Verse_000.txt",      # dev: kept
             "yoruba/test/MAT/MAT_005_Verse_003.flac", "yoruba/test/MAT/MAT_005_Verse_003.txt"]
    texts = {"yoruba/test/GEN/GEN_001_Verse_001.txt": "Ní àtètèkọ́ṣe\n", "yoruba/test/MAT/MAT_005_Verse_003.txt": "  ",
             "yoruba/dev/EZR/EZR_002_Verse_000.txt": "Ẹsírà"}
    clips = bibletts_clips(names, lambda n: texts[n], "yo")
    # the blank MAT transcript is dropped; train never appears
    assert [c.clip_id for c in clips] == ["yo-bibletts-dev-EZR_002_Verse_000", "yo-bibletts-test-GEN_001_Verse_001"]
    assert clips[1].group == "yo-ch-GEN_001" and clips[1].reference == "Ní àtètèkọ́ṣe"


def test_build_bibletts_round_trip(tmp_path):
    tgz = tmp_path / "yoruba.tgz"
    with tarfile.open(tgz, "w:gz") as tar:
        for name, data in [("yoruba/test/GEN/GEN_001_Verse_001.flac", _wav_bytes()),
                           ("yoruba/test/GEN/GEN_001_Verse_001.txt", "ọlọ́run dá ọ̀run".encode()),
                           ("yoruba/test/GEN/GEN_001_Verse_002.flac", _wav_bytes()),
                           ("yoruba/test/GEN/GEN_001_Verse_002.txt", "ẹsẹ 3".encode())]:
            ti = tarfile.TarInfo(name)
            ti.size = len(data)
            tar.addfile(ti, io.BytesIO(data))
    s = africa421.build_bibletts(tgz, "yo", tmp_path / "out", max_clips=5)
    assert s["clips"] == 1 and s["excluded_digits"] == 1 and s["clips_in_split"] == 2


# --- report --------------------------------------------------------------------------------------------------------

def _shard(root: Path, lang: str, refs: dict, index_extra: dict) -> None:
    d = root / lang / "shard-001"
    d.mkdir(parents=True)
    d.joinpath("manifest.jsonl").write_text("".join(json.dumps(
        {"clip_id": k, "file": f"audio/{k}.wav", "group": k, "reference": v, "audio_seconds": 1.0},
        ensure_ascii=False) + "\n" for k, v in refs.items()), encoding="utf-8")
    (root / lang / "index.json").write_text(json.dumps({"shards": ["shard-001"], **index_extra}))


def _res(d: Path, name: str, model: str, hyps: dict) -> None:
    d.mkdir(parents=True, exist_ok=True)
    (d / name).write_text("".join(json.dumps(
        {"clip_id": k, "engine": "sherpa-onnx", "model": model, "repeat": 1, "hypothesis": v,
         "audio_seconds": 1.0, "processing_seconds": 0.2}, ensure_ascii=False) + "\n" for k, v in hyps.items()),
        encoding="utf-8")


def test_report_end_to_end_fleurs_and_heldout(tmp_path):
    v1 = "sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12"
    v2 = "sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05"
    _shard(tmp_path / "fs", "yo", {"a": "ọmọ náà wá", "b": "ilé wa"}, {})
    _res(tmp_path / "fr", "yo-omnilingual.jsonl", v1, {"a": "omo naa wa", "b": "ilé wa"})
    _res(tmp_path / "fr", "yo-omnilingual-v2.jsonl", v2, {"a": "ọmọ náà wá", "b": "ilé wa"})
    _shard(tmp_path / "hs", "yo", {"x": "ọmọ"}, {"set": "bibletts"})
    _res(tmp_path / "hr", "yo-omnilingual.jsonl", v1, {"x": "omo"})
    sets = score_all(tmp_path / "fs", tmp_path / "fr", tmp_path / "hs", tmp_path / "hr")
    m = sets["fleurs"]["yo"]["result"]["models"]
    assert m[v2]["wer"] == 0 and m[v2]["readable"] == "readable"
    assert m[v1]["wer"] == pytest.approx(3 / 5) and m[v1]["wer_accent_blind"] == 0   # tone marks only
    assert m[v1]["readable"] == "falls short"
    md = render(sets)
    assert "| Yoruba | FLEURS | v1 | 2 |" in md and "| Yoruba | BibleTTS | v1 | 1 |" in md
    assert md.index("| Yoruba | FLEURS | v1") < md.index("| Yoruba | FLEURS | v2")
    assert "Swahili" not in md      # no shard, no row
    gap = sets["fleurs"]["yo"]["v2_minus_v1"]
    assert gap["clips"] == 2 and gap["wer"]["diff"] == pytest.approx(-3 / 5)
    assert sets["heldout"]["yo"]["v2_minus_v1"] is None      # only v1 ran there
    assert "| Yoruba | FLEURS | 2 | -60.0" in md


def test_join_amharic_proclitics():
    assert africa421.join_amharic_proclitics("የ ቤተ ክርስቲያኑ በ ሮም") == "የቤተ ክርስቲያኑ በሮም"
    assert africa421.join_amharic_proclitics("ወደ ከተማ ለ") == "ወደ ከተማ ለ"        # trailing proclitic stays
    assert africa421.join_amharic_proclitics("የ የ ቤት") == "የየ ቤት"               # one join per proclitic, no loop
    assert africa421.join_amharic_proclitics("") == ""
    assert africa421.version_of("omnilingual-ctc-v2-int8+am-join") == "v2 + join rule"


def test_amharic_join_rows_are_scored_beside_the_raw_ones(tmp_path):
    v2 = "sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-int8-2026-02-05"
    v1 = "sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12"
    _shard(tmp_path / "fs", "am", {"a": "የቤተ ክርስቲያኑ በሮም"}, {})
    _res(tmp_path / "fr", "am-omnilingual-v2.jsonl", v2, {"a": "የ ቤተ ክርስቲያኑ በ ሮም"})
    _res(tmp_path / "fr", "am-omnilingual.jsonl", v1, {"a": "የቤተ ክርስቲያኑ በሮም"})
    sets = score_all(tmp_path / "fs", tmp_path / "fr", None, None)
    m = sets["fleurs"]["am"]["result"]["models"]
    assert m[v2]["wer"] > 1.0 and m[v2 + africa421.JOIN]["wer"] == 0
    assert sets["fleurs"]["am"]["v2_minus_v1"]["wer"]["better"] in ("v1", "tie")   # raw v2 vs raw v1
    assert sets["fleurs"]["am"]["v2_minus_v1_joined"]["wer"]["diff"] == 0      # the rule closes it
    assert "| Amharic | FLEURS | v2 + join rule | 1 |" in render(sets)


def test_waxal_cut_off_recordings_are_left_out_of_scoring(tmp_path):
    v1 = "sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-int8-2025-11-12"
    d = tmp_path / "hs" / "ln" / "shard-001"
    d.mkdir(parents=True)
    rows = [{"clip_id": "ok", "file": "audio/ok.wav", "group": "s1", "reference": "mbote", "audio_seconds": 4.0},
            {"clip_id": "cut", "file": "audio/cut.wav", "group": "s2", "reference": "mbote na yo", "audio_seconds": 1.008}]
    d.joinpath("manifest.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
    (tmp_path / "hs" / "ln" / "index.json").write_text(json.dumps({"shards": ["shard-001"], "set": "waxal"}))
    _res(tmp_path / "hr", "ln-omnilingual.jsonl", v1, {"ok": "mbote", "cut": ""})
    got = score_all(tmp_path / "fs", tmp_path / "fr", tmp_path / "hs", tmp_path / "hr")["heldout"]["ln"]
    assert got["index"]["excluded_truncated"] == 1
    assert got["result"]["models"][v1]["clips"] == 1 and got["result"]["models"][v1]["wer"] == 0
