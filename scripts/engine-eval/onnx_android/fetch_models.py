#!/usr/bin/env python3
"""Fetch ONNX models for Android evaluation (#341).

Reuses HuggingFace sources from existing driver scripts. Each pack's models are
fetched once and cached; fp16 variants are generated on demand.

Usage:
    python fetch_models.py --models-dir /path/to/models --packs sortformer parakeet hebrew
"""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Optional

# Model specifications: repo, revision, files for each pack/build
MODELS = {
    "sortformer": {
        "fp32": {
            "repo": "soniqo/sortformer-v2.1-onnx",
            "revision": "main",
            "files": ["model.onnx", "config.json"],
        },
    },
    "parakeet": {
        "fp32": {
            "repo": "csukuangfj/sherpa-onnx-parakeet-tdt-0.6b-v3",
            "revision": "main",
            "files": ["model.onnx", "tokens.txt", "config.json"],
        },
        "int8": {
            "repo": "csukuangfj/sherpa-onnx-parakeet-tdt-0.6b-v3-int8",
            "revision": "main",
            "files": ["model.onnx", "tokens.txt", "config.json"],
        },
    },
    "hebrew": {
        "fp32": {
            "repo": "ivrit-ai/zipformer2-66m-streaming-he",
            "revision": "main",
            "files": [
                "sherpa-onnx/encoder.onnx",
                "sherpa-onnx/decoder.onnx",
                "sherpa-onnx/joiner.onnx",
                "sherpa-onnx/tokens.txt",
            ],
        },
    },
    "vietnamese": {
        "fp32": {
            "repo": "csukuangfj/sherpa-onnx-Vietnamese-VietASR",
            "revision": "main",
            "files": [
                "sherpa-onnx/encoder.onnx",
                "sherpa-onnx/decoder.onnx",
                "sherpa-onnx/joiner.onnx",
                "sherpa-onnx/tokens.txt",
            ],
        },
    },
    "arabic": {
        "fp32": {
            "repo": "csukuangfj/sherpa-onnx-FastConformer-CTC-C",
            "revision": "main",
            "files": ["model.onnx", "tokens.txt"],
        },
    },
    "greek": {
        "fp32": {
            "repo": "myned-ai/parakeet-tdt-0.6b-v3-el",
            "revision": "main",
            "files": ["model.onnx", "tokens.txt", "config.json"],
        },
    },
}


def fetch_from_huggingface(
    repo: str,
    revision: str,
    output_dir: Path,
    files: List[str],
    hf_token: Optional[str] = None,
) -> bool:
    """Fetch files from HuggingFace Hub.

    Returns True if successful, False otherwise.
    """
    output_dir.mkdir(parents=True, exist_ok=True)

    for file in files:
        output_path = output_dir / file
        output_path.parent.mkdir(parents=True, exist_ok=True)

        if output_path.exists() and output_path.stat().st_size > 0:
            print(f"  Skip (cached): {file}")
            continue

        url = f"https://huggingface.co/{repo}/resolve/{revision}/{file}"
        print(f"  Fetching: {file}...", end=" ", flush=True)

        try:
            cmd = ["curl", "-sfL", "--retry", "3", "-o", str(output_path) + ".part"]
            if hf_token:
                cmd.extend(["-H", f"Authorization: Bearer {hf_token}"])
            cmd.append(url)

            result = subprocess.run(cmd, check=False, capture_output=True, text=True)
            if result.returncode == 0:
                Path(str(output_path) + ".part").rename(output_path)
                print(f"OK ({output_path.stat().st_size / 1024 / 1024:.1f} MB)")
            else:
                print(f"FAILED: {result.stderr}")
                return False
        except Exception as e:
            print(f"ERROR: {e}")
            return False

    # Write SOURCE metadata
    source_file = output_dir / "SOURCE"
    source_file.write_text(f"{repo}@{revision}\n")

    return True


def convert_to_fp16(input_path: Path, output_path: Path) -> bool:
    """Convert ONNX model to fp16 using ONNX Runtime.

    Returns True if successful, False otherwise.
    """
    try:
        import onnx
        from onnxruntime.transformers.float16 import convert_float_to_float16

        print(f"  Converting {input_path.name} → {output_path.name}...", end=" ", flush=True)

        model = onnx.load(str(input_path))
        model_fp16 = convert_float_to_float16(model)
        onnx.save(model_fp16, str(output_path))

        print(f"OK ({output_path.stat().st_size / 1024 / 1024:.1f} MB)")
        return True
    except Exception as e:
        print(f"FAILED: {e}")
        return False


def main():
    parser = argparse.ArgumentParser(
        description="Fetch ONNX models for Android evaluation",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Examples:
  python fetch_models.py --models-dir ~/onnx-eval/models --packs sortformer
  python fetch_models.py --models-dir ~/onnx-eval/models --packs parakeet --builds fp32 int8
  python fetch_models.py --models-dir ~/onnx-eval/models --packs all
        """,
    )

    parser.add_argument(
        "--models-dir",
        type=Path,
        required=True,
        help="Output directory for models",
    )
    parser.add_argument(
        "--packs",
        nargs="+",
        default=["sortformer"],
        help="Packs to fetch (or 'all')",
    )
    parser.add_argument(
        "--builds",
        nargs="+",
        default=["fp32"],
        help="Builds to generate (fp32, fp16, int8)",
    )
    parser.add_argument(
        "--hf-token",
        help="HuggingFace API token (for gated models)",
    )

    args = parser.parse_args()

    if args.hf_token is None:
        args.hf_token = os.environ.get("HF_TOKEN")
        if args.hf_token is None:
            token_file = Path.home() / ".cache/huggingface/token"
            if token_file.exists():
                args.hf_token = token_file.read_text().strip()

    packs = ["sortformer", "parakeet", "hebrew", "vietnamese", "arabic", "greek"]
    if "all" not in args.packs:
        packs = args.packs

    models_dir = args.models_dir
    success_count = 0
    fail_count = 0

    for pack in packs:
        if pack not in MODELS:
            print(f"Unknown pack: {pack}")
            fail_count += 1
            continue

        for build in args.builds:
            if build not in MODELS[pack]:
                print(f"Build {build} not available for {pack}")
                continue

            spec = MODELS[pack][build]
            pack_dir = models_dir / f"{pack}-{build}"

            print(f"\nFetching {pack}/{build} → {pack_dir}")

            if fetch_from_huggingface(
                repo=spec["repo"],
                revision=spec["revision"],
                output_dir=pack_dir,
                files=spec["files"],
                hf_token=args.hf_token,
            ):
                success_count += 1

                # Generate fp16 if requested and fp32 source exists
                if build == "fp32" and "fp16" in args.builds:
                    fp32_model = pack_dir / "model.onnx"
                    fp16_dir = models_dir / f"{pack}-fp16"
                    fp16_dir.mkdir(parents=True, exist_ok=True)
                    fp16_model = fp16_dir / "model.onnx"

                    if fp32_model.exists():
                        print(f"Generating fp16 for {pack}...")
                        if convert_to_fp16(fp32_model, fp16_model):
                            success_count += 1
                        else:
                            fail_count += 1
            else:
                fail_count += 1

    print(f"\n{'='*60}")
    print(f"Fetch complete: {success_count} succeeded, {fail_count} failed")
    print(f"Models dir: {models_dir}")

    return 0 if fail_count == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
