"""The ADR 0029 pack writer (#319): pack.json in CaptionCore's LanguagePack shape and the scripts/models manifest."""
import hashlib
import json

import pytest

from zipformer_coreml import pack


def _folder(tmp_path):
    d = tmp_path / "build"
    (d / "Encoder.mlmodelc" / "weights").mkdir(parents=True)
    (d / "Encoder.mlmodelc" / "weights" / "weight.bin").write_bytes(b"x" * 10)
    (d / "Encoder.mlmodelc" / "model.mil").write_text("mil")
    (d / "tokens.txt").write_text("<blk> 0\n")
    return d


def test_pack_json_lists_every_file_sorted_with_size_and_sha256(tmp_path):
    d = _folder(tmp_path)
    p = pack.write_pack(d, pack_id="speech-vi-zipformer-pal4-v1", languages=["vi-VN"], credit="c", min_app_build=12)
    doc = json.loads((d / "pack.json").read_text())
    assert doc == p
    assert list(doc) == ["id", "kind", "languages", "engine", "minAppBuild", "sizeOnDisk", "files", "credit"]
    assert doc["kind"] == "speech" and doc["engine"] == "zipformer" and doc["languages"] == ["vi-VN"]
    assert [f["path"] for f in doc["files"]] == ["Encoder.mlmodelc/model.mil", "Encoder.mlmodelc/weights/weight.bin",
                                                  "tokens.txt"]
    w = doc["files"][1]
    assert w["size"] == 10 and w["sha256"] == hashlib.sha256(b"x" * 10).hexdigest()
    assert doc["sizeOnDisk"] == sum(f["size"] for f in doc["files"])


def test_pack_json_never_lists_itself_and_a_rerun_is_identical(tmp_path):
    d = _folder(tmp_path)
    a = pack.write_pack(d, pack_id="i", languages=["vi-VN"], credit="c", min_app_build=1)
    b = pack.write_pack(d, pack_id="i", languages=["vi-VN"], credit="c", min_app_build=1)
    assert a == b and "pack.json" not in [f["path"] for f in a["files"]]


def test_manifest_lines_match_fetch_asr_models_format(tmp_path):
    d = _folder(tmp_path)
    text = pack.manifest_text(d, "vi-gipformer-pal4")
    lines = text.splitlines()
    assert lines[0].startswith("# vi-gipformer-pal4: sha256  size  path")
    assert lines[1].split("  ") == [hashlib.sha256(b"mil").hexdigest(), "3", "Encoder.mlmodelc/model.mil"]
    assert len(lines) == 4


def test_an_empty_folder_is_refused(tmp_path):
    (tmp_path / "e").mkdir()
    with pytest.raises(ValueError, match="no files"):
        pack.write_pack(tmp_path / "e", pack_id="i", languages=["vi-VN"], credit="c", min_app_build=1)
