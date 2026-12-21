"""VIVOS test set as a shard set (#319): the out-of-domain Vietnamese test, grouped by speaker."""
import json

import numpy as np
import pytest
import soundfile as sf

from edacc_eval.shards import read_manifest
from edacc_eval.vivos import build_vivos_shards, read_prompts


def corpus(tmp_path, prompts, genders="VIVOSDEV01 m\nVIVOSDEV02 f\n", waves=None, sr=16000):
    test = tmp_path / "vivos" / "test"
    test.mkdir(parents=True)
    (test / "prompts.txt").write_text(prompts, encoding="utf-8")
    (test / "genders.txt").write_text(genders, encoding="utf-8")
    for clip in (waves if waves is not None else [l.split()[0] for l in prompts.splitlines() if l.strip()]):
        d = test / "waves" / clip.split("_")[0]
        d.mkdir(parents=True, exist_ok=True)
        sf.write(d / f"{clip}.wav", np.full(sr, 0.1, dtype="float32"), sr, subtype="PCM_16")
    return tmp_path / "vivos"


PROMPTS = "VIVOSDEV01_R002 TIẾNG VIỆT\nVIVOSDEV01_R003 HAI\nVIVOSDEV02_R106 TRỞ NÊN THỤ ĐỘNG\n"


def test_every_clip_lands_once_with_its_speaker_as_the_bootstrap_group(tmp_path):
    out = tmp_path / "out"
    s = build_vivos_shards(corpus(tmp_path, PROMPTS), out)
    rows = [r for name in s["shards"] for r in read_manifest(out / name, check_audio=True)]
    assert {r["clip_id"]: r["group"] for r in rows} == {
        "vivos-VIVOSDEV01_R002": "VIVOSDEV01", "vivos-VIVOSDEV01_R003": "VIVOSDEV01",
        "vivos-VIVOSDEV02_R106": "VIVOSDEV02"}
    assert len(rows) == 3 and s["clips"] == 3 and s["speakers"] == 2
    r = next(r for r in rows if r["clip_id"].endswith("R106"))
    assert (r["reference"], r["gender"], r["audio_seconds"], r["locale"]) == ("TRỞ NÊN THỤ ĐỘNG", "female", 1.0, ["vi-VN"])
    assert json.loads((out / "index.json").read_text())["shards"] == s["shards"]


def test_audio_at_another_rate_is_written_at_16k(tmp_path):
    out = tmp_path / "out"
    s = build_vivos_shards(corpus(tmp_path, PROMPTS, sr=8000), out)
    r = read_manifest(out / s["shards"][0])[0]
    info = sf.info(out / s["shards"][0] / r["file"])
    assert (info.samplerate, info.channels, info.frames) == (16000, 1, 16000) and r["audio_seconds"] == 1.0


def test_a_prompt_without_audio_stops_the_build_and_leaves_no_index(tmp_path):
    out = tmp_path / "out"
    with pytest.raises(FileNotFoundError, match="VIVOSDEV02_R106"):
        build_vivos_shards(corpus(tmp_path, PROMPTS, waves=["VIVOSDEV01_R002", "VIVOSDEV01_R003"]), out)
    assert not (out / "index.json").exists()


def test_audio_without_a_prompt_stops_the_build(tmp_path):
    with pytest.raises(ValueError, match="R999"):
        build_vivos_shards(corpus(tmp_path, PROMPTS, waves=[l.split()[0] for l in PROMPTS.splitlines()]
                                  + ["VIVOSDEV01_R999"]), tmp_path / "out")


@pytest.mark.parametrize("bad", ["VIVOSDEV01_R002\n", "VIVOSDEV01_R002 A\nVIVOSDEV01_R002 B\n", "../x_R1 A\n"])
def test_a_missing_text_a_duplicate_or_an_odd_id_is_refused(tmp_path, bad):
    p = tmp_path / "prompts.txt"
    p.write_text(bad, encoding="utf-8")
    with pytest.raises(ValueError):
        read_prompts(p)


def test_a_speaker_without_a_gender_is_refused(tmp_path):
    with pytest.raises(ValueError, match="VIVOSDEV02"):
        build_vivos_shards(corpus(tmp_path, PROMPTS, genders="VIVOSDEV01 m\n"), tmp_path / "out")
