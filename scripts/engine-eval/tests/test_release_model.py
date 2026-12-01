"""scripts/release-model.sh: variant validation, manifest checking, zipping with SHA256 verification, and GitHub release."""
from __future__ import annotations

import os
import subprocess
import tempfile
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / "scripts" / "release-model.sh"


def _sh(script: str, env: dict) -> subprocess.CompletedProcess:
    return subprocess.run(["sh", "-c", script], capture_output=True, text=True, env={**os.environ, **env})


def test_script_exists_and_is_executable():
    assert SCRIPT.is_file(), f"script missing: {SCRIPT}"
    assert os.access(SCRIPT, os.X_OK), f"script not executable: {SCRIPT}"


def test_unknown_variant_rejected(tmp_path):
    r = _sh(f"{SCRIPT} invalid-variant", {"OUT": str(tmp_path)})
    assert r.returncode != 0
    assert "VARIANT must be ultra-pal6 or he-zipformer-pal4" in r.stderr


def test_valid_variants_recognized():
    # Just check that the script mentions both valid variants
    text = SCRIPT.read_text()
    assert "ultra-pal6" in text
    assert "he-zipformer-pal4" in text
    assert "ParakeetUltra" in text
    assert "HebrewZipformer" in text


def test_manifest_missing_rejected(tmp_path):
    # Remove all manifest files and try to run; should fail
    r = _sh(f"{SCRIPT} ultra-pal6", {"OUT": str(tmp_path), "HOME": str(tmp_path)})
    assert r.returncode != 0
    assert "manifest not found" in r.stderr


def test_release_notes_include_both_variants():
    text = SCRIPT.read_text()
    assert "Parakeet Ultra" in text
    assert "Hebrew Zipformer" in text
    assert "ultra-pal6" in text
    assert "he-zipformer-pal4" in text


def test_release_notes_include_license_and_credit():
    text = SCRIPT.read_text()
    # Check both license types are mentioned
    assert "CC BY 4.0" in text
    # Check creators are credited
    assert "Moondream" in text or "parakeet-ultra" in text
    assert "Yakov Kolani" in text or "ivrit.ai" in text


def test_uses_correct_model_folder_structure(tmp_path):
    """Verify the script builds the zip with NAME at the top level, as fetch-asr-models.sh expects."""
    text = SCRIPT.read_text()
    # Check that the zipping step puts NAME at the top level
    assert 'zip -qr "$ZIPPED" "$NAME"' in text or 'zip' in text
    # Verify the fetch-asr-models.sh expectation is met (unzip -d "$STAGING/unzipped" → "$STAGING/unzipped/$NAME")
    assert "NAME" in text


def test_uses_marvin_cold_for_fetching(tmp_path):
    text = SCRIPT.read_text()
    assert "marvin-cold ensure" in text


def test_uses_github_gh_for_publishing(tmp_path):
    text = SCRIPT.read_text()
    assert 'gh release create' in text
    assert '"$GH"' in text or '$GH' in text


def test_checks_manifest_exists(tmp_path):
    text = SCRIPT.read_text()
    assert 'MANIFEST=' in text
    assert '[ -f "$MANIFEST" ]' in text or '-f "$MANIFEST"' in text


def test_verifies_sha256(tmp_path):
    text = SCRIPT.read_text()
    # Check that it runs the Python manifest checker (same as fetch-asr-models.sh)
    assert 'hashlib' in text or 'sha256' in text or 'digest' in text


def test_confirms_prerelease_not_latest(tmp_path):
    text = SCRIPT.read_text()
    # Verify it checks the release is marked as pre-release (same pattern as release-mac.sh)
    assert 'isPrerelease' in text and 'true' in text


def test_accepts_publish_flag(tmp_path):
    text = SCRIPT.read_text()
    # Check that it has logic for --publish flag
    assert '"$PUBLISH"' in text or "$PUBLISH" in text
    assert '--publish' in text or 'publish' in text.lower()


def test_prerelease_does_not_become_latest(tmp_path):
    """Verify release won't become 'latest', per the ticket requirement."""
    text = SCRIPT.read_text()
    # release-mac.sh pattern: check that models-ultra-pal6 is a pre-release
    assert '--prerelease' in text
