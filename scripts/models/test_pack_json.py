"""pack_json.py (#337, #437): the Android packs' pack.json says builds.onnx, the Apple packs' builds.coreml."""
import json
import subprocess
import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import pack_json  # noqa: E402

ROWS = "# c\n" + "a" * 64 + "  5  b.onnx\n" + "b" * 64 + "  3  a.txt\n"


def test_onnx_runtime_is_the_only_build_and_repeats_files():
    files = pack_json.read_sha256_list(ROWS)
    doc = pack_json.pack_json(files, pack_id="x-v1", languages=["en"], engine="parakeet", min_app_build=1,
                              credit="c", runtime="onnx")
    assert doc["builds"] == {"onnx": files}
    assert [f["path"] for f in doc["files"]] == ["a.txt", "b.onnx"]
    assert doc["sizeOnDisk"] == 8


def test_default_stays_coreml():
    files = pack_json.read_sha256_list(ROWS)
    doc = pack_json.pack_json(files, pack_id="x-v1", languages=["en"], engine="parakeet", min_app_build=1, credit="c")
    assert list(doc["builds"]) == ["coreml"]


@pytest.mark.parametrize("bad", ["../x", "/abs", "a/../../b"])
def test_paths_that_leave_the_pack_are_refused(bad):
    with pytest.raises(ValueError):
        pack_json.read_sha256_list("a" * 64 + f"  1  {bad}\n")


def test_the_committed_android_pack_json_matches_its_list():
    out = subprocess.run([sys.executable, "-I", str(HERE / "pack_json.py"), "parakeet-v3-int8-onnx",
                          "--id", "speech_parakeet_v3_int8_v1", "--engine", "parakeet", "--min-app-build", "1",
                          "--runtime", "onnx", *sum((["--language", l] for l in ANDROID_LANGUAGES), []),
                          "--credit", CREDIT], check=True, capture_output=True, text=True).stdout
    committed = (HERE / "packs" / "speech_parakeet_v3_int8_v1.pack.json").read_text(encoding="utf-8")
    assert json.loads(out) == json.loads(committed)


# Parakeet v3's 25 languages (docs/research/languages-batch/models-multilingual.md).
ANDROID_LANGUAGES = ["bg", "cs", "da", "de", "el", "en", "es", "et", "fi", "fr", "hr", "hu", "it", "lt", "lv", "mt",
                     "nl", "pl", "pt", "ro", "ru", "sk", "sl", "sv", "uk"]
CREDIT = ("NVIDIA Parakeet TDT 0.6B v3 (CC BY 4.0), int8 ONNX export by k2-fsa sherpa-onnx "
          "(csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8@47ae16f)")
