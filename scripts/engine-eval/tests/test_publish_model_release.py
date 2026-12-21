"""publish_model_release.py run for real, in a copy of the scripts, with a fake cold store and a fake gh: nothing is
published unless every check passed, and the checkout's own manifests are never touched."""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path
from types import SimpleNamespace

import pytest

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "scripts/engine-eval"))
import publish_model_release as publisher  # noqa: E402

FILES = {"Encoder.mlmodelc/weights/weight.bin": b"encoder" * 100, "NOTICE.txt": b"CC BY 4.0"}

FAKE_GH = """#!{python}
import json, os, shutil, sys
here = os.path.dirname(os.path.abspath(__file__))
open(here + "/gh.log", "a").write(json.dumps(sys.argv[1:]) + "\\n")
if sys.argv[2] == "view":
    mode = open(here + "/view").read()
    if mode == "exists": sys.exit(0)
    sys.stderr.write("release not found" if mode == "none" else "could not connect"); sys.exit(1)
if sys.argv[2] == "create":
    shutil.copy(sys.argv[4], here + "/uploaded.zip")
    if os.path.exists(here + "/create-fails"): sys.stderr.write("upload failed"); sys.exit(1)
"""


@pytest.fixture
def bench(tmp_path):
    root, home, bin_ = tmp_path / "repo", tmp_path / "home dir", tmp_path / "bin"
    (root / "scripts/engine-eval").mkdir(parents=True)
    (root / "scripts/models").mkdir()
    bin_.mkdir()
    shutil.copy(REPO / "scripts/ensure-local.sh", root / "scripts")
    shutil.copy(REPO / "scripts/engine-eval/publish_model_release.py", root / "scripts/engine-eval")
    model, parked = home / "edacc-eval/models/release/he-zipformer-pal4/HebrewZipformer", tmp_path / "parked"
    for rel, data in FILES.items():
        (parked / rel).parent.mkdir(parents=True, exist_ok=True)
        (parked / rel).write_bytes(data)
    (root / "scripts/models/he-zipformer-pal4.sha256").write_text("# made by a test\n" + "".join(
        f"{hashlib.sha256(d).hexdigest()}  {len(d)}  {r}\n" for r, d in FILES.items()))
    cold = bin_ / "marvin-cold"     # only works when it is asked for the right folder, so a wrong argument fails
    cold.write_text(f'#!/bin/sh\n[ "$1" = ensure ] && [ "$2" = "{model}" ] || exit 9\n'
                    f'[ -e "{bin_}/asleep" ] && {{ echo "cold store is asleep" >&2; exit 3; }}\n'
                    f'mkdir -p "$(dirname "$2")"; cp -R "{parked}" "$2"\n')
    (bin_ / "gh").write_text(FAKE_GH.format(python=sys.executable))
    (bin_ / "view").write_text("none")
    for f in (cold, bin_ / "gh"):
        f.chmod(0o755)

    def run(*args):
        return subprocess.run([sys.executable, str(root / "scripts/engine-eval/publish_model_release.py"), *args],
                              capture_output=True, text=True,
                              env={**os.environ, "HOME": str(home), "GH": str(bin_ / "gh"),
                                   "SEAL_COLD_ENSURE": str(cold), "SEAL_MODEL_PATH": "edacc-eval/models/release"})

    def calls():
        log = bin_ / "gh.log"
        return [json.loads(x) for x in log.read_text().splitlines()] if log.exists() else []

    return SimpleNamespace(run=run, calls=calls, bin=bin_, parked=parked, root=root)


def _stopped(r, text):
    assert r.returncode == 1
    assert r.stderr.startswith("Error: ") and text in r.stderr and "Traceback" not in r.stderr


def test_a_parked_model_comes_back_and_is_published_once(bench):
    r = bench.run("hebrew")
    assert r.returncode == 0, r.stderr
    view, create = bench.calls()
    assert view[:3] == ["release", "view", "models-he-zipformer-pal4"]
    assert create[:3] == ["release", "create", "models-he-zipformer-pal4"]
    assert Path(create[3]).name == "HebrewZipformer-he-zipformer-pal4.zip"      # the name fetch-asr-models.sh downloads
    assert "--prerelease" in create
    notes = create[create.index("--notes") + 1]
    for credit in ("CC BY 4.0", "Yakov Kolani", "ivrit.ai", "icefall", "Changes:",
                   hashlib.sha256((bench.bin / "uploaded.zip").read_bytes()).hexdigest()):
        assert credit in notes
    with zipfile.ZipFile(bench.bin / "uploaded.zip") as z:
        assert {n: z.read(n) for n in z.namelist()} == {f"HebrewZipformer/{k}": v for k, v in FILES.items()}


def test_dry_run_checks_everything_and_never_calls_gh(bench):
    r = bench.run("hebrew", "--dry-run")
    assert r.returncode == 0 and "zip: 2 files match" in r.stdout
    assert bench.calls() == []


def test_cold_store_asleep_publishes_nothing(bench):
    (bench.bin / "asleep").touch()
    _stopped(bench.run("hebrew"), "couldn't bring")
    assert bench.calls() == []


@pytest.mark.parametrize("damage,said", [
    (lambda p: (p / "NOTICE.txt").write_bytes(b"CC BY 4.1"), "checksum mismatch NOTICE.txt"),
    (lambda p: (p / "NOTICE.txt").write_bytes(b"short"), "size mismatch NOTICE.txt"),
    (lambda p: (p / "NOTICE.txt").unlink(), "missing NOTICE.txt"),
    (lambda p: (p / "extra.bin").write_bytes(b"x"), "unexpected extra.bin"),
])
def test_a_wrong_copy_publishes_nothing(bench, damage, said):
    damage(bench.parked)
    _stopped(bench.run("hebrew"), said)
    assert bench.calls() == []


@pytest.mark.parametrize("text", ["", "# only a comment\n", "abc notanumber file.bin\n"])
def test_a_broken_manifest_publishes_nothing(bench, text):
    (bench.root / "scripts/models/he-zipformer-pal4.sha256").write_text(text)
    assert bench.run("hebrew").returncode == 1
    assert bench.calls() == []


def test_an_existing_release_is_never_touched(bench):
    (bench.bin / "view").write_text("exists")
    _stopped(bench.run("hebrew"), "already published")
    assert [c[1] for c in bench.calls()] == ["view"]


def test_being_offline_is_not_taken_for_no_release(bench):
    (bench.bin / "view").write_text("offline")
    _stopped(bench.run("hebrew"), "could not connect")
    assert [c[1] for c in bench.calls()] == ["view"]


def test_a_failed_upload_is_reported_and_nothing_is_deleted(bench):
    (bench.bin / "create-fails").touch()
    _stopped(bench.run("hebrew"), "upload failed")
    assert [c[1] for c in bench.calls()] == ["view", "create"]


def test_a_damaged_zip_fails_the_second_check(tmp_path):
    manifest = tmp_path / "m.sha256"
    manifest.write_text(f"{hashlib.sha256(b'good').hexdigest()}  4  a.bin\n")
    with zipfile.ZipFile(tmp_path / "z.zip", "w") as z:
        z.writestr("M/a.bin", b"evil")
    with pytest.raises(publisher.PublishError, match="checksum mismatch a.bin"):
        publisher.check_zip(manifest, "M", tmp_path / "z.zip")


def test_names_match_the_fetch_script():
    fetch = (REPO / "scripts/fetch-asr-models.sh").read_text()
    for key, m in publisher.MODELS.items():
        assert f'{key}) VARIANT="{m["variant"]}"; NAME="{m["name"]}"' in fetch
