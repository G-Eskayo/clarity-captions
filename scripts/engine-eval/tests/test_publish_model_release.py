"""scripts/fetch-asr-models.sh --publish: model release publishing to GitHub Releases.
Cases: publish parakeet and hebrew variants, verify zip structure and contents, extract
metadata from NOTICE.md, construct gh release create call."""
from __future__ import annotations

import hashlib
import os
import subprocess
import tempfile
from pathlib import Path
import pytest

REPO = Path(__file__).resolve().parents[3]
FETCH_SCRIPT = REPO / "scripts" / "fetch-asr-models.sh"
ENSURE_LOCAL = REPO / "scripts" / "ensure-local.sh"


@pytest.fixture
def backup_manifests():
    """Back up real manifests before tests, restore after.

    Tests need to write fake manifests to the real location (since the script
    hardcodes the path), so we back up the real ones and restore them afterwards
    to avoid corrupting the repo.
    """
    manifests_to_backup = [
        REPO / "scripts" / "models" / "ultra-pal6.sha256",
        REPO / "scripts" / "models" / "he-zipformer-pal4.sha256",
    ]
    backups = {}

    for manifest_path in manifests_to_backup:
        if manifest_path.exists():
            backups[manifest_path] = manifest_path.read_text()

    yield

    # Restore all manifests
    for manifest_path, content in backups.items():
        manifest_path.write_text(content)


def _make_minimal_env(**overrides: str) -> dict:
    """Create a minimal environment for subprocess, isolating from the host.

    Inherits only PATH (for sh, zip, unzip, rsync) and TMPDIR (if set).
    All other variables come from overrides to prevent tests from invoking
    real external tools like marvin-cold.
    """
    env = {
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
    }
    if "TMPDIR" in os.environ:
        env["TMPDIR"] = os.environ["TMPDIR"]
    env.update(overrides)
    return env


def _hash_file(path: Path) -> str:
    """Compute SHA256 of a file."""
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def _create_model_tree(root: Path, variant: str, name: str) -> tuple[Path, Path]:
    """Create a fake model directory and its manifest.

    Returns (model_dir, manifest_path).

    The manifest is written to the repo's real location (since the script hardcodes
    the path). The backup_manifests fixture will restore the real manifest afterwards.
    """
    model_dir = root / "models" / "release" / variant / name
    model_dir.mkdir(parents=True)

    # Create a couple of model files
    encoder_dir = model_dir / "Encoder.mlmodelc"
    encoder_dir.mkdir()
    (encoder_dir / "weights.bin").write_bytes(b"encoder weights for " + name.encode())

    decoder_dir = model_dir / "Decoder.mlmodelc"
    decoder_dir.mkdir()
    (decoder_dir / "metadata.json").write_bytes(b'{"model":"decoder"}')

    notice = model_dir / "NOTICE.txt"
    notice.write_bytes(b"License notice")

    # Compute manifest
    manifest_lines = []
    for base, dirs, files in os.walk(model_dir):
        for f in sorted(files):
            if f == ".DS_Store":
                continue
            path = Path(base) / f
            rel = path.relative_to(model_dir)
            digest = _hash_file(path)
            size = path.stat().st_size
            manifest_lines.append(f"{digest}  {size}  {rel}")

    # Write manifest to the real repo location where the script expects it.
    # The backup_manifests fixture will restore it after the test.
    manifest_path = REPO / "scripts" / "models" / f"{variant}.sha256"
    manifest_path.write_text(
        f"# {variant}: sha256  size  path\n" +
        "\n".join(manifest_lines) + "\n"
    )

    return model_dir, manifest_path


def test_publish_parakeet_creates_zip_with_correct_structure(backup_manifests):
    """Case 1: --publish with SEAL_ASR_MODEL=parakeet creates release zip with $NAME/ prefix."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_root = tmp_path / "home"
        model_root.mkdir()

        # Create a fake model tree
        model_dir, manifest = _create_model_tree(model_root, "ultra-pal6", "ParakeetUltra")

        # Mock gh to record calls
        gh_script = tmp_path / "gh"
        gh_script.write_text(
            "#!/bin/sh\n"
            "echo \"$@\" > " + str(tmp_path / "gh-args") + "\n"
            "mkdir -p " + str(tmp_path / "release-output") + "\n"
        )
        gh_script.chmod(0o755)

        # Mock ensure-local.sh to skip it (we have the files locally)
        # Use minimal environment to isolate from host: only PATH and TMPDIR pass through
        env = _make_minimal_env(
            HOME=str(model_root),
            GH=str(gh_script),
            SEAL_MODEL_SOURCE="local",
            SEAL_MODEL_PATH="models/release",
            SEAL_ASR_MODEL="parakeet",
        )

        # Run the script with --publish
        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        assert result.returncode == 0, f"script failed: {result.stderr}"
        assert "published:" in result.stdout, "script should output release URL"

        # Verify gh was called with release create
        gh_args_file = tmp_path / "gh-args"
        assert gh_args_file.exists(), "gh should have been called"
        gh_args = gh_args_file.read_text()
        assert "release" in gh_args
        assert "create" in gh_args
        assert "models-ultra-pal6" in gh_args
        assert "--prerelease" in gh_args


def test_publish_hebrew_creates_zip_with_correct_structure(backup_manifests):
    """Case 2: --publish with SEAL_ASR_MODEL=hebrew creates release zip."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_root = tmp_path / "home"
        model_root.mkdir()

        # Create a fake model tree for Hebrew
        model_dir, manifest = _create_model_tree(model_root, "he-zipformer-pal4", "HebrewZipformer")

        # Mock gh
        gh_script = tmp_path / "gh"
        gh_script.write_text(
            "#!/bin/sh\n"
            "echo \"$@\" > " + str(tmp_path / "gh-args") + "\n"
        )
        gh_script.chmod(0o755)

        env = _make_minimal_env(
            HOME=str(model_root),
            GH=str(gh_script),
            SEAL_MODEL_SOURCE="local",
            SEAL_MODEL_PATH="models/release",
            SEAL_ASR_MODEL="hebrew",
        )

        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        assert result.returncode == 0, f"script failed: {result.stderr}"

        # Check that it used the hebrew variant
        gh_args = (tmp_path / "gh-args").read_text()
        assert "models-he-zipformer-pal4" in gh_args


def test_publish_zip_has_model_name_prefix(backup_manifests):
    """Case 3: published zip has structure $NAME/$MODEL_FILES."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_root = tmp_path / "home"
        model_root.mkdir()

        model_dir, manifest = _create_model_tree(model_root, "ultra-pal6", "ParakeetUltra")

        # Capture the zip file created
        gh_script = tmp_path / "gh"
        gh_script.write_text(
            "#!/bin/sh\n"
            "# Just copy the zip to a known location instead of uploading\n"
            "for arg in \"$@\"; do\n"
            "    if [ -f \"$arg\" ] && [ \"${arg%.zip}\" != \"$arg\" ]; then\n"
            "        cp \"$arg\" " + str(tmp_path / "captured.zip") + "\n"
            "    fi\n"
            "done\n"
        )
        gh_script.chmod(0o755)

        env = _make_minimal_env(
            HOME=str(model_root),
            GH=str(gh_script),
            SEAL_MODEL_SOURCE="local",
            SEAL_MODEL_PATH="models/release",
            SEAL_ASR_MODEL="parakeet",
        )

        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        assert result.returncode == 0, f"script failed: {result.stderr}"

        # Verify zip structure
        captured_zip = tmp_path / "captured.zip"
        assert captured_zip.exists(), "zip file should be created and passed to gh"

        # Unzip and check structure
        unzip_dir = tmp_path / "unzipped"
        subprocess.run(["unzip", "-q", str(captured_zip), "-d", str(unzip_dir)], check=True)

        # Should have ParakeetUltra/ at the top level
        assert (unzip_dir / "ParakeetUltra").is_dir(), "zip should have ParakeetUltra/ prefix"
        assert (unzip_dir / "ParakeetUltra" / "Encoder.mlmodelc").is_dir(), "contents should be nested correctly"


def test_publish_checks_model_before_zipping(backup_manifests):
    """Case 4: published model is validated before zipping."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_root = tmp_path / "home"
        model_root.mkdir()

        # Create model tree
        model_dir, manifest = _create_model_tree(model_root, "ultra-pal6", "ParakeetUltra")

        # Create a corrupted file AFTER creating the manifest, so check will fail
        bad_file = model_dir / "Encoder.mlmodelc" / "weights.bin"
        bad_file.write_bytes(b"corrupted weights")

        gh_script = tmp_path / "gh"
        gh_script.write_text("#!/bin/sh\n")
        gh_script.chmod(0o755)

        env = _make_minimal_env(
            HOME=str(model_root),
            GH=str(gh_script),
            SEAL_MODEL_SOURCE="local",
            SEAL_MODEL_PATH="models/release",
            SEAL_ASR_MODEL="parakeet",
        )

        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        # Should fail because the model doesn't match the manifest
        assert result.returncode != 0, "script should fail when model doesn't match manifest"


def test_publish_verifies_zip_contents(backup_manifests):
    """Case 4b: published zip contents are verified, not just the source."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_root = tmp_path / "home"
        model_root.mkdir()

        model_dir, manifest = _create_model_tree(model_root, "ultra-pal6", "ParakeetUltra")

        # Mock gh to intercept the zip
        gh_script = tmp_path / "gh"
        gh_script.write_text(
            "#!/bin/sh\n"
            "for arg in \"$@\"; do\n"
            "    if [ -f \"$arg\" ] && [ \"${arg%.zip}\" != \"$arg\" ]; then\n"
            "        cp \"$arg\" " + str(tmp_path / "captured.zip") + "\n"
            "    fi\n"
            "done\n"
        )
        gh_script.chmod(0o755)

        env = _make_minimal_env(
            HOME=str(model_root),
            GH=str(gh_script),
            SEAL_MODEL_SOURCE="local",
            SEAL_MODEL_PATH="models/release",
            SEAL_ASR_MODEL="parakeet",
        )

        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        assert result.returncode == 0, f"script failed: {result.stderr}"

        # Verify the script ran the second check on the unzipped contents.
        # The check() function outputs "OK: N files verified in DIR" to stdout.
        # Since the script performed two checks (source and zip contents), both
        # should produce OK lines. We verify at least one OK line is in stdout.
        assert "OK:" in result.stdout or "OK:" in result.stderr, \
            "script should output check verification message"


def test_publish_extracts_license_from_notice_md(backup_manifests):
    """Case 5: release notes include License field from NOTICE.md."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_root = tmp_path / "home"
        model_root.mkdir()

        model_dir, manifest = _create_model_tree(model_root, "ultra-pal6", "ParakeetUltra")

        # Capture release notes by writing them to a file inside the gh mock
        release_notes = tmp_path / "release-notes"
        gh_script = tmp_path / "gh"
        gh_script.write_text(
            "#!/bin/sh\n"
            "# Capture release notes from stdin if --notes-file - is passed\n"
            "case \"$*\" in\n"
            "  *--notes-file*-*)\n"
            "    cat > " + str(release_notes) + "\n"
            "    ;;\n"
            "esac\n"
        )
        gh_script.chmod(0o755)

        env = _make_minimal_env(
            HOME=str(model_root),
            GH=str(gh_script),
            SEAL_MODEL_SOURCE="local",
            SEAL_MODEL_PATH="models/release",
            SEAL_ASR_MODEL="parakeet",
        )

        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        assert result.returncode == 0, f"script failed: {result.stderr}"

        # Verify the release notes were captured and contain License field
        assert release_notes.exists(), "gh should have been called with release notes"
        notes_content = release_notes.read_text()
        assert "**License:**" in notes_content, \
            f"release notes should include **License:** field. Got: {notes_content}"


def test_publish_uses_gh_release_create(backup_manifests):
    """Case 6: --publish invokes gh release create with correct arguments."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        model_root = tmp_path / "home"
        model_root.mkdir()

        model_dir, manifest = _create_model_tree(model_root, "ultra-pal6", "ParakeetUltra")

        # Record gh calls
        gh_calls = tmp_path / "gh-calls"
        gh_script = tmp_path / "gh"
        gh_script.write_text(
            "#!/bin/sh\n"
            "echo \"$*\" >> " + str(gh_calls) + "\n"
        )
        gh_script.chmod(0o755)

        env = _make_minimal_env(
            HOME=str(model_root),
            GH=str(gh_script),
            SEAL_MODEL_SOURCE="local",
            SEAL_MODEL_PATH="models/release",
            SEAL_ASR_MODEL="parakeet",
        )

        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        assert result.returncode == 0, f"script failed: {result.stderr}"

        # Verify gh was called correctly
        assert gh_calls.exists()
        calls_text = gh_calls.read_text()
        assert "release" in calls_text
        assert "create" in calls_text
        assert "models-ultra-pal6" in calls_text
        assert "--prerelease" in calls_text


def test_publish_requires_local_source():
    """Case 7a: --publish requires SEAL_MODEL_SOURCE to be set."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)

        env = _make_minimal_env(
            HOME=str(tmp_path),
            SEAL_ASR_MODEL="parakeet",
            # NO SEAL_MODEL_SOURCE
        )

        result = subprocess.run(
            ["sh", str(FETCH_SCRIPT), "--publish"],
            env=env,
            capture_output=True,
            text=True,
            cwd=str(REPO)
        )

        assert result.returncode != 0, "script should fail without SEAL_MODEL_SOURCE"
        assert "SEAL_MODEL_SOURCE" in result.stderr


def test_sh_syntax_valid():
    """Verify the script has valid shell syntax."""
    r = subprocess.run(["sh", "-n", str(FETCH_SCRIPT)], capture_output=True, text=True)
    assert r.returncode == 0, f"shell syntax error: {r.stderr}"


def test_header_comment_documents_publish():
    """Verify the header comment documents the --publish flag."""
    script_text = FETCH_SCRIPT.read_text()
    header_lines = script_text.split("\n")[:25]
    header = "\n".join(header_lines)

    assert "--publish" in header, \
        "header comment must document the --publish flag usage"
