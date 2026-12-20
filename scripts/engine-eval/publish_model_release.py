#!/usr/bin/env python3
"""Publishes a speech model as a GitHub Release, so the cold store is never its only copy (#298).

Brings the model back from the cold store if it was parked, checks every file against scripts/models/<variant>.sha256,
zips it, unzips that zip and checks it again, then creates the pre-release `models-<variant>` that
scripts/fetch-asr-models.sh downloads from. Any failure stops before anything is published.

There is no way to replace a release here, on purpose: `gh release upload --clobber` and delete-then-create both drop
the published copy before the new one is up. A changed model is a new build, so it gets a new variant name.

  scripts/engine-eval/publish_model_release.py hebrew --dry-run   # everything except publishing
  scripts/engine-eval/publish_model_release.py hebrew

Environment: GH (the gh command, default `gh`), SEAL_MODEL_PATH (models folder under ~, default
edacc-eval/models/release), SEAL_COLD_ENSURE (see scripts/ensure-local.sh).
"""
from __future__ import annotations

import argparse
import hashlib
import os
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
GITHUB_REPO = "G-Eskayo/clarity-captions"

# key -> variant, folder name (both as in scripts/fetch-asr-models.sh), release title, notes (credit as in NOTICE.md).
MODELS = {
    "hebrew": {
        "variant": "he-zipformer-pal4",
        "name": "HebrewZipformer",
        "title": "Model: Hebrew zipformer 4-bit (build input)",
        "notes": """\
Build input for Seal Speak, not an app release. `SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh` downloads this zip \
and checks every file against `scripts/models/he-zipformer-pal4.sha256`. Issue #298, ADR 0025.

**Hebrew streaming zipformer, 4-bit encoder** (`he-zipformer-pal4`), Core ML.

**Credit (CC BY 4.0):**
- Model: zipformer2-66m-streaming-he by Yakov Kolani ([thewh1teagle/zipformer2-66m-streaming-he]\
(https://huggingface.co/thewh1teagle/zipformer2-66m-streaming-he)), published by ivrit.ai \
([ivrit-ai/zipformer2-66m-streaming-he](https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he)), fine-tuned from \
icefall's English streaming Zipformer on ivrit.ai Hebrew audio
- License: [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)
- **Changes:** the ONNX export (revision `ee769a2`) was converted to Core ML, and the encoder's linear and 1-D \
convolution weights were compressed to 4 bits (k-means palettization, per grouped channel, group 16); the input \
convolutions, decoder and joiner are 16-bit floats. Nothing else was changed.
""",
    },
}


class PublishError(RuntimeError):
    pass


def ensure_local(folder: Path) -> None:
    r = subprocess.run(["sh", "-c", '. "$1"; ensure_local "$2"', "sh", str(REPO_ROOT / "scripts/ensure-local.sh"),
                        str(folder)], capture_output=True, text=True)
    if r.returncode != 0:
        raise PublishError(f"couldn't bring {folder} back from the cold store: {r.stderr.strip() or r.returncode}")


def _files(folder: Path) -> dict[str, Path]:
    return {str(p.relative_to(folder)): p for p in sorted(folder.rglob("*")) if p.is_file() and p.name != ".DS_Store"}


def check(manifest: Path, folder: Path) -> int:
    """The folder holds exactly the manifest's files, sizes and hashes. Returns how many."""
    want = {}
    for line in manifest.read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            try:
                digest, size, rel = line.split(None, 2)
                want[rel] = (digest, int(size))
            except ValueError:
                raise PublishError(f"bad line in {manifest.name}: {line!r}") from None
    if not want:
        raise PublishError(f"manifest is empty: {manifest}")
    have = _files(folder)
    problems = [f"missing {r}" for r in sorted(want.keys() - have.keys())]
    problems += [f"unexpected {r}" for r in sorted(have.keys() - want.keys())]
    for rel in sorted(want.keys() & have.keys()):
        digest, size = want[rel]
        if have[rel].stat().st_size != size:
            problems.append(f"size mismatch {rel}")
            continue
        h = hashlib.sha256()
        with open(have[rel], "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
        if h.hexdigest() != digest:
            problems.append(f"checksum mismatch {rel}")
    if problems:
        raise PublishError(f"{folder} doesn't match {manifest.name}: " + "; ".join(problems[:20]))
    return len(want)


def make_zip(folder: Path, name: str, zip_path: Path) -> None:
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for rel, path in _files(folder).items():
            z.write(path, arcname=f"{name}/{rel}")


def check_zip(manifest: Path, name: str, zip_path: Path) -> int:
    with tempfile.TemporaryDirectory() as tmp:
        with zipfile.ZipFile(zip_path) as z:
            z.extractall(tmp)
        return check(manifest, Path(tmp) / name)


def gh(*args: str) -> subprocess.CompletedProcess:
    return subprocess.run([os.environ.get("GH", "gh"), *args], capture_output=True, text=True)


def publish(model: str, *, dry_run: bool = False) -> None:
    m = MODELS[model]
    variant, name, tag = m["variant"], m["name"], f"models-{m['variant']}"
    manifest = REPO_ROOT / "scripts/models" / f"{variant}.sha256"
    folder = Path.home() / os.environ.get("SEAL_MODEL_PATH", "edacc-eval/models/release") / variant / name
    ensure_local(folder)
    print(f"source: {check(manifest, folder)} files match {manifest.name}")
    with tempfile.TemporaryDirectory() as tmp:
        zip_path = Path(tmp) / f"{name}-{variant}.zip"
        make_zip(folder, name, zip_path)
        print(f"zip: {check_zip(manifest, name, zip_path)} files match, {zip_path.stat().st_size / 1e6:.1f} MB")
        if dry_run:
            print(f"dry run: {tag} not published")
            return
        seen = gh("release", "view", tag, "--repo", GITHUB_REPO)
        if seen.returncode == 0:
            raise PublishError(f"{tag} is already published; a changed model needs a new variant name")
        if "not found" not in seen.stderr.lower():   # offline or signed out is not the same as "no release"
            raise PublishError(f"couldn't check for {tag}: {seen.stderr.strip()}")
        digest = hashlib.sha256(zip_path.read_bytes()).hexdigest()
        made = gh("release", "create", tag, str(zip_path), "--repo", GITHUB_REPO, "--title", m["title"],
                  "--notes", f"{m['notes']}\nzip sha256: `{digest}`\n", "--prerelease")
        if made.returncode != 0:
            raise PublishError(f"gh release create failed: {made.stderr.strip()}")
    print(f"published {tag}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("model", choices=sorted(MODELS))
    ap.add_argument("--dry-run", action="store_true", help="check and zip, publish nothing")
    a = ap.parse_args(argv)
    try:
        publish(a.model, dry_run=a.dry_run)
    except (PublishError, OSError, zipfile.BadZipFile) as e:
        print(f"Error: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
