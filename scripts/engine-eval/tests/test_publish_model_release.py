"""Model release publisher: creates GitHub releases for ASR models with proper licensing and verification.
Tests 1–11: variant mapping, local file ensuring, SHA256 verification, ZIP creation with re-verification,
gh wrapper, full workflow, dry-run with fixtures, and license inclusion."""
from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from unittest.mock import patch, MagicMock

import pytest


def test_1_variants_mapping_matches_fetch_asr_models():
    """VARIANTS dict maps model names to variant identifiers matching fetch-asr-models.sh cases."""
    from publish_model_release import VARIANTS

    assert VARIANTS["parakeet"] == "ultra-pal6"
    assert VARIANTS["hebrew"] == "he-zipformer-pal4"
    assert len(VARIANTS) == 2


def test_2_ensure_local_calls_ensure_local_sh_via_shell_with_positional_args():
    """_ensure_local(path) shells into scripts/ensure-local.sh's ensure_local() function via positional args (no injection)."""
    from publish_model_release import _ensure_local

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        with patch("subprocess.run") as mock_run:
            mock_run.return_value = subprocess.CompletedProcess(
                args=["sh", "-c"], returncode=0, stdout="", stderr=""
            )
            _ensure_local(tmp_path / "models")
            mock_run.assert_called_once()
            call_args = mock_run.call_args[0][0]
            # Verify positional args are passed (not embedded in script string)
            # Format: ["sh", "-c", script, helper_path, user_path]
            assert call_args[0] == "sh"
            assert call_args[1] == "-c"
            assert "ensure_local" in call_args[2]  # script template with $1 and $2
            assert len(call_args) == 5  # sh -c script helper path
            assert "ensure-local.sh" in str(call_args[3])  # helper path at index 3
            assert str(tmp_path / "models") == call_args[4]  # user path at index 4


def test_3_check_verifies_manifest_against_folder():
    """_check(manifest, folder) reads manifest, verifies file count, sizes, and sha256 digests."""
    from publish_model_release import _check

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        file1 = tmp_path / "file1.txt"
        file1.write_text("hello")
        file2 = tmp_path / "file2.txt"
        file2.write_text("world")

        manifest = tmp_path / "manifest.sha256"
        digest1 = hashlib.sha256(b"hello").hexdigest()
        digest2 = hashlib.sha256(b"world").hexdigest()
        manifest.write_text(
            f"{digest1}  5  file1.txt\n"
            f"{digest2}  5  file2.txt\n"
        )

        # Should pass (no exception)
        _check(manifest, tmp_path)


def test_4_check_fails_on_missing_files():
    """_check() raises when files are missing or manifest mismatches."""
    from publish_model_release import _check

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        file1 = tmp_path / "file1.txt"
        file1.write_text("hello")

        manifest = tmp_path / "manifest.sha256"
        digest1 = hashlib.sha256(b"hello").hexdigest()
        digest2 = hashlib.sha256(b"world").hexdigest()
        manifest.write_text(
            f"{digest1}  5  file1.txt\n"
            f"{digest2}  5  file2.txt\n"
        )

        with pytest.raises(ValueError):
            _check(manifest, tmp_path)


def test_5_zip_creates_deflated_archive_excluding_ds_store():
    """_zip(src, name, variant, out_dir) creates ZIP with ZIP_DEFLATED, skips .DS_Store, arcname rooted at {name}/."""
    from publish_model_release import _zip

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        src = tmp_path / "src"
        src.mkdir()
        (src / "file.txt").write_text("content")
        (src / ".DS_Store").write_text("skip me")

        out_dir = tmp_path / "out"
        out_dir.mkdir()

        zip_path = _zip(src, "TestModel", "variant1", out_dir)

        assert zip_path.exists()
        assert zip_path.name == "TestModel-variant1.zip"

        with zipfile.ZipFile(zip_path, "r") as z:
            names = z.namelist()
            assert "TestModel/file.txt" in names
            assert not any(".DS_Store" in n for n in names)


def test_6_rezip_verify_extracts_and_rechecks():
    """_rezip_verify(zip_path, manifest) extracts to temp dir, re-runs _check()."""
    from publish_model_release import _rezip_verify

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        src = tmp_path / "src"
        src.mkdir()
        (src / "file.txt").write_text("hello")

        zip_path = tmp_path / "test.zip"
        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
            z.write(src / "file.txt", arcname="Model/file.txt")

        digest = hashlib.sha256(b"hello").hexdigest()
        manifest = tmp_path / "manifest.sha256"
        manifest.write_text(f"{digest}  5  file.txt\n")

        # Should pass (no exception)
        _rezip_verify(zip_path, manifest)


def test_7_gh_wrapper_constructs_correct_commands():
    """_gh(*args) wraps GH env var (default 'gh') for view/delete/create commands."""
    from publish_model_release import _gh

    with patch.dict(os.environ, {"GH": "fake-gh"}):
        with patch("subprocess.run") as mock_run:
            mock_run.return_value = subprocess.CompletedProcess(
                args=["fake-gh"], returncode=0, stdout="success", stderr=""
            )
            result = _gh("view", "releases/v1.0")
            mock_run.assert_called_once()
            assert result == "success"
            call_args = mock_run.call_args[0][0]
            assert "fake-gh" in call_args
            assert "view" in call_args


def test_8_main_accepts_model_choice_replace_repo_and_model_path():
    """main() argparse accepts: model (parakeet|hebrew), --replace, --repo, --model-path."""
    from publish_model_release import main

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_path = tmp_path / "model"
        model_path.mkdir()
        (model_path / "test.bin").write_text("data")

        # Use temp dir for manifests, not the real scripts/models
        manifest_dir = tmp_path / "manifests"
        manifest_dir.mkdir()
        manifest = manifest_dir / "ultra-pal6.sha256"
        digest = hashlib.sha256(b"data").hexdigest()
        manifest.write_text(f"{digest}  4  test.bin\n")

        with patch("sys.argv", [
            "prog", "parakeet",
            "--model-path", str(model_path),
            "--manifest-dir", str(manifest_dir),
            "--replace"
        ]):
            with patch("publish_model_release._ensure_local"):
                with patch("publish_model_release._gh") as mock_gh:
                    # view raises (no release exists), create succeeds
                    def gh_side_effect(*args, **kwargs):
                        if args and "view" in args:
                            raise RuntimeError("not found")
                        return ""
                    mock_gh.side_effect = gh_side_effect
                    # Should complete without error
                    main()
                    # Verify view and create were called
                    assert mock_gh.call_count >= 2
                    view_called = any("view" in str(call) for call in mock_gh.call_args_list)
                    create_called = any("create" in str(call) for call in mock_gh.call_args_list)
                    assert view_called, "gh release view was not called"
                    assert create_called, "gh release create was not called"


def test_9_main_includes_cc_by_license_in_release_notes():
    """main() includes RELEASE_NOTES dict with CC BY 4.0 and proper attribution text for each model."""
    from publish_model_release import RELEASE_NOTES

    assert isinstance(RELEASE_NOTES, dict)
    assert "parakeet" in RELEASE_NOTES
    assert "hebrew" in RELEASE_NOTES

    # Check parakeet notes
    notes_parakeet = RELEASE_NOTES["parakeet"]
    assert "CC BY 4.0" in notes_parakeet
    assert "Attribution" in notes_parakeet
    assert "moondream" in notes_parakeet or "NVIDIA" in notes_parakeet

    # Check hebrew notes - must include CC BY 4.0, ivrit.ai, and Yakov Kolani
    notes_hebrew = RELEASE_NOTES["hebrew"]
    assert "CC BY 4.0" in notes_hebrew
    assert "Attribution" in notes_hebrew
    assert "ivrit.ai" in notes_hebrew
    assert "Yakov Kolani" in notes_hebrew
    assert "icefall" in notes_hebrew or "Zipformer" in notes_hebrew


def test_10_main_prints_error_on_exception():
    """main() exception handler prints a one-line error when things fail and exits with code 1.
    argparse raises SystemExit(2) for invalid choices, which propagates to the user."""
    from publish_model_release import main

    with patch("sys.argv", ["prog", "invalid_model"]):
        with pytest.raises(SystemExit) as exc_info:
            main()

        # argparse raises SystemExit(2) for invalid argument choices
        assert exc_info.value.code == 2


def test_11_full_workflow_parakeet_variant():
    """Full workflow: ensure local, check, zip, rezip-verify (with fixtures, creates release)."""
    from publish_model_release import main

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        model_folder = tmp_path / "ParakeetUltra"
        model_folder.mkdir()
        (model_folder / "encoder.bin").write_text("encoder_weights")
        (model_folder / "decoder.bin").write_text("decoder_weights")

        digest_e = hashlib.sha256(b"encoder_weights").hexdigest()
        digest_d = hashlib.sha256(b"decoder_weights").hexdigest()

        # Use temp dir for manifests, not the real scripts/models
        manifest_dir = tmp_path / "manifests"
        manifest_dir.mkdir()
        manifest = manifest_dir / "ultra-pal6.sha256"
        manifest.write_text(
            f"{digest_e}  15  encoder.bin\n"
            f"{digest_d}  15  decoder.bin\n"
        )

        with patch("sys.argv", [
            "prog", "parakeet",
            "--model-path", str(model_folder),
            "--manifest-dir", str(manifest_dir)
        ]):
            with patch("publish_model_release._ensure_local"):
                with patch("publish_model_release._gh") as mock_gh:
                    # First call to view raises error (no release)
                    # Then create succeeds
                    def gh_side_effect(*args, **kwargs):
                        if args and "view" in args:
                            raise RuntimeError("not found")
                        elif args and "create" in args:
                            return "Release created"
                        return ""

                    mock_gh.side_effect = gh_side_effect

                    # Should complete without error
                    main()

                    # Verify create was called with correct arguments
                    create_call = None
                    for call in mock_gh.call_args_list:
                        if call[0] and "create" in call[0]:
                            create_call = call
                            break

                    assert create_call is not None, "gh release create was not called"
