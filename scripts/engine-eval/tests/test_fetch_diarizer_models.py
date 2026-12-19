"""scripts/fetch-diarizer-models.sh (#271): the app's speaker model is our scored 6-bit Sortformer (pal6), fetched from
this repo's GitHub Release and checked file by file against a pinned manifest. k-means palettization isn't repeatable,
so only the exact scored files may ship: the manifest must reproduce the scored build's tree digest."""
from __future__ import annotations

import hashlib
import os
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / "scripts" / "fetch-diarizer-models.sh"
MANIFEST = REPO / "scripts" / "models" / "sortformer-pal6.sha256"
SCORED_TREE = "08452c19fb78b1070dbca09d0831dda2c8565ba2d9392e68a937f0a456d2f0eb"   # speaker-scoreboard.md, step 2
SCORED_HEAD = "29c69b1a438fd3eef8d8a994bbb6312558626b58d30ae00a31c3c7bdf74cf9a1"


def _rows():
    rows = {}
    for line in MANIFEST.read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            digest, size, rel = line.split(None, 2)
            rows[rel] = (digest, int(size))
    return rows


def test_the_manifest_is_the_scored_pal6_build_and_nothing_else():
    rows = _rows()
    assert rows["model1/weights/1-weight.bin"][0] == SCORED_HEAD
    # sortformer_mil.cli.tree_sha over the same files: sorted relative path, then the file's raw sha256.
    h = hashlib.sha256()
    for rel in sorted(rows):
        h.update(rel.encode())
        h.update(bytes.fromhex(rows[rel][0]))
    assert h.hexdigest() == SCORED_TREE


def test_it_fetches_our_release_not_the_upstream_fp16():
    text = SCRIPT.read_text()
    assert "huggingface.co" not in text
    r = subprocess.run(["sh", "-c", f'grep -c "SEAL_ASR_MODEL=sortformer" "{SCRIPT}"'], capture_output=True, text=True)
    assert r.stdout.strip() != "0", "one fetcher (fetch-asr-models.sh) does the download and the checks"
    asr = (REPO / "scripts" / "fetch-asr-models.sh").read_text()
    assert 'sortformer) VARIANT="sortformer-pal6"; NAME="Sortformer_v2.1.mlmodelc"' in asr


def test_a_copy_that_does_not_match_the_manifest_never_replaces_the_app_folder(tmp_path):
    src = tmp_path / "bench" / "sortformer-pal6" / "Sortformer_v2.1.mlmodelc"
    (src / "model1" / "weights").mkdir(parents=True)
    (src / "model1" / "weights" / "1-weight.bin").write_bytes(b"not the scored weights")
    dest = tmp_path / "app" / "Sortformer_v2.1.mlmodelc"
    dest.mkdir(parents=True)
    (dest / "keep").write_text("old copy")
    r = subprocess.run(["sh", str(SCRIPT)], capture_output=True, text=True,
                       env={**os.environ, "HOME": str(tmp_path), "SEAL_COLD_ENSURE": str(tmp_path / "none"),
                            "SEAL_MODEL_SOURCE": "local", "SEAL_MODEL_PATH": "bench",
                            "SEAL_MODEL_DEST": str(dest)})
    assert r.returncode != 0
    assert "checksum mismatch" in r.stderr or "missing" in r.stderr
    assert (dest / "keep").read_text() == "old copy"
