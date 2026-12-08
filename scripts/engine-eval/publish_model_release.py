#!/usr/bin/env python3
"""Publishes ASR model releases to GitHub with proper licensing, verification, and redistribution notice.

Reads a model folder, verifies it against a manifest (sha256+size per file), creates a ZIP archive,
re-verifies the archive, and publishes it as a GitHub Release under the appropriate license.
Supports parakeet (ultra-pal6) and hebrew (he-zipformer-pal4) models with CC BY 4.0 licensing.

Usage:
  scripts/engine-eval/publish_model_release.py parakeet [--replace] [--repo OWNER/REPO] [--model-path PATH] [--manifest-dir DIR]
  scripts/engine-eval/publish_model_release.py hebrew [--replace] [--repo OWNER/REPO] [--model-path PATH] [--manifest-dir DIR]

Environment:
  GH: path to gh CLI tool (default: 'gh')
  SEAL_MODEL_PATH: default model path relative to home (default: edacc-eval/models/release)
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

VARIANTS = {
    "parakeet": "ultra-pal6",
    "hebrew": "he-zipformer-pal4",
}

RELEASE_NOTES = {
    "parakeet": (
        "Parakeet Ultra ASR model (ultra-pal6, 6-bit palettized).\n\n"
        "**License:** CC BY 4.0\n\n"
        "**Creator:** moondream/parakeet-ultra (CC BY 4.0), a post-training of NVIDIA parakeet-tdt-0.6b-v3.\n"
        "Core ML conversion by FluidInference.\n\n"
        "**Changes:** Encoder weights compressed to 6-bit k-means palettization (per grouped channel, group 16). "
        "No other changes.\n\n"
        "**Attribution:** You are free to share, copy, redistribute, adapt, remix, and build upon this material "
        "for any purpose, even commercially, provided you give appropriate credit to moondream and NVIDIA and "
        "indicate if changes were made. See https://creativecommons.org/licenses/by/4.0/ for full terms."
    ),
    "hebrew": (
        "Hebrew Zipformer streaming ASR model (he-zipformer-pal4, 4-bit palettized).\n\n"
        "**License:** CC BY 4.0\n\n"
        "**Creator:** Yakov Kolani / ivrit.ai (CC BY 4.0), fine-tuned from icefall's English streaming Zipformer "
        "on Hebrew audio.\n\n"
        "**Changes:** ONNX export (revision ee769a2) converted to Core ML; encoder linear and 1-D convolution weights "
        "compressed to 4-bit k-means palettization (per grouped channel, group 16); input convolutions, decoder, and "
        "joiner remain 16-bit floats. No other changes.\n\n"
        "**Attribution:** You are free to share, copy, redistribute, adapt, remix, and build upon this material "
        "for any purpose, even commercially, provided you give appropriate credit to Yakov Kolani, ivrit.ai, and icefall, "
        "and indicate if changes were made. See https://creativecommons.org/licenses/by/4.0/ for full terms."
    ),
}


def _ensure_local(path: Path) -> None:
    """Ensure a local folder exists, bringing it back from cold storage if parked.
    Shells into scripts/ensure-local.sh's ensure_local() function."""
    repo = Path(__file__).resolve().parents[2]
    helper = repo / "scripts" / "ensure-local.sh"
    script = '. "$1"; ensure_local "$2"'
    r = subprocess.run(["sh", "-c", script, str(helper), str(path)], capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"ensure_local failed: {r.stderr}")


def _check(manifest: Path, folder: Path) -> None:
    """Verify that a folder matches a manifest (sha256 + size + file count).
    Raises if any mismatch is found."""
    want = {}
    for line in manifest.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(None, 2)
        if len(parts) != 3:
            continue
        digest, size_str, rel = parts
        try:
            size = int(size_str)
        except ValueError:
            continue
        want[rel] = (digest, size)

    if not want:
        raise ValueError(f"manifest is empty: {manifest}")

    have = set()
    for base, dirs, files in os.walk(folder):
        for f in files:
            if f == ".DS_Store":
                continue
            have.add(os.path.relpath(os.path.join(base, f), folder))

    problems = []
    problems.extend(f"missing {r}" for r in sorted(set(want) - have))
    problems.extend(f"unexpected {r}" for r in sorted(have - set(want)))

    for rel in sorted(set(want) & have):
        path = folder / rel
        digest, size = want[rel]

        if path.stat().st_size != size:
            problems.append(f"size mismatch {rel}")
            continue

        h = hashlib.sha256()
        with open(path, "rb") as fh:
            while True:
                chunk = fh.read(1 << 20)
                if not chunk:
                    break
                h.update(chunk)

        if h.hexdigest() != digest:
            problems.append(f"checksum mismatch {rel}")

    if problems:
        raise ValueError(f"manifest check failed:\n" + "\n".join(problems[:20]))

    print(f"OK: {len(want)} files verified in {folder}")


def _zip(src: Path, name: str, variant: str, out_dir: Path) -> Path:
    """Create a ZIP archive with ZIP_DEFLATED, skipping .DS_Store, rooted at {name}/ in the archive.
    Returns the path to the ZIP file."""
    out_dir.mkdir(parents=True, exist_ok=True)
    zip_path = out_dir / f"{name}-{variant}.zip"

    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for base, dirs, files in os.walk(src):
            for f in files:
                if f == ".DS_Store":
                    continue
                file_path = Path(base) / f
                arcname = f"{name}/" + os.path.relpath(file_path, src)
                z.write(file_path, arcname=arcname)

    return zip_path


def _rezip_verify(zip_path: Path, manifest: Path) -> None:
    """Extract ZIP to a temp folder and re-run _check() on it."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        with zipfile.ZipFile(zip_path, "r") as z:
            z.extractall(tmp_path)

        # Find the extracted folder (should be named after the model)
        extracted = list(tmp_path.glob("*"))
        if len(extracted) != 1 or not extracted[0].is_dir():
            raise ValueError(f"ZIP archive structure unexpected: {zip_path}")

        _check(manifest, extracted[0])


def _gh(*args: str) -> str:
    """Wrapper around gh CLI, using GH env var (default 'gh').
    Returns stdout from the command."""
    gh = os.environ.get("GH", "gh")
    cmd = [gh] + list(args)
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"gh {' '.join(args)} failed: {r.stderr}")
    return r.stdout


def main() -> None:
    ap = argparse.ArgumentParser(
        description="Publish ASR model releases to GitHub with CC BY 4.0 licensing."
    )
    ap.add_argument(
        "model",
        choices=list(VARIANTS.keys()),
        help="Model to publish: parakeet or hebrew",
    )
    ap.add_argument(
        "--replace",
        action="store_true",
        help="Replace existing release if it exists",
    )
    ap.add_argument(
        "--repo",
        default="G-Eskayo/clarity-captions",
        help="GitHub repository (default: G-Eskayo/clarity-captions)",
    )
    ap.add_argument(
        "--model-path",
        type=Path,
        help="Path to model folder (default: ~/SEAL_MODEL_PATH/{variant}/{name})",
    )
    ap.add_argument(
        "--manifest-dir",
        type=Path,
        help="Path to manifest directory (default: scripts/models in repo root)",
    )

    try:
        args = ap.parse_args()
        variant = VARIANTS[args.model]

        # Determine model folder
        if args.model_path:
            model_folder = args.model_path
        else:
            if args.model == "parakeet":
                name = "ParakeetUltra"
            else:
                name = "HebrewZipformer"

            model_path_env = os.environ.get("SEAL_MODEL_PATH", "edacc-eval/models/release")
            model_folder = Path.home() / model_path_env / variant / name

        # Determine manifest path
        if args.manifest_dir:
            manifest = args.manifest_dir / f"{variant}.sha256"
        else:
            repo = Path(__file__).resolve().parents[2]
            manifest = repo / "scripts" / "models" / f"{variant}.sha256"

        if not manifest.exists():
            raise ValueError(f"Manifest not found: {manifest}")

        print(f"Publishing {args.model} model ({variant})")
        print(f"Model folder: {model_folder}")
        print(f"Manifest: {manifest}")

        # Step 1: Ensure model folder is local
        print("Ensuring model is local...")
        _ensure_local(model_folder)

        # Step 2: Verify manifest
        print("Verifying manifest...")
        _check(manifest, model_folder)

        # Step 3: Create ZIP in isolated temp directory
        print("Creating ZIP archive...")
        with tempfile.TemporaryDirectory() as tmp_dir:
            out_dir = Path(tmp_dir)
            if args.model == "parakeet":
                name = "ParakeetUltra"
            else:
                name = "HebrewZipformer"

            zip_path = _zip(model_folder, name, variant, out_dir)
            print(f"ZIP created: {zip_path}")

            # Step 4: Re-verify ZIP
            print("Re-verifying ZIP archive...")
            _rezip_verify(zip_path, manifest)

            # Step 5: Check if release exists
            release_tag = f"models-{variant}"
            print(f"Checking for existing release: {release_tag}")

            release_exists = False
            try:
                _gh("release", "view", release_tag, "--repo", args.repo)
                release_exists = True
            except RuntimeError as e:
                if "not found" not in str(e).lower() and "not exist" not in str(e).lower():
                    # Only treat "not found" as expected; re-raise other errors
                    raise

            if release_exists and not args.replace:
                print(f"Release {release_tag} already exists. Use --replace to overwrite.")
                sys.exit(1)
            elif release_exists and args.replace:
                print(f"Deleting existing release...")
                _gh("release", "delete", release_tag, "--repo", args.repo, "--yes")

            # Step 6: Build release notes
            release_notes = RELEASE_NOTES.get(args.model, "")

            # Step 7: Create release with proper licensing
            print(f"Creating release {release_tag}...")
            _gh(
                "release", "create", release_tag,
                str(zip_path),
                "--repo", args.repo,
                "--title", name,
                "--notes", release_notes,
                "--prerelease"
            )
            print(f"Release {release_tag} published successfully.")

    except Exception as e:
        print(f"Error: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
