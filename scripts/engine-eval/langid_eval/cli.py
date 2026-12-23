"""Command-line interface for language ID evaluation."""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path
from typing import Optional

from .candidates import CANDIDATES, shippable_candidates
from .score import Accuracy, bootstrap_ci, pool_accuracy


def evaluate_model_on_shards(
    model_name: str,
    shards_dir: Path,
    language: str,
    predict_fn,
) -> dict:
    """Run a language ID model on FLEURS shards for one language.

    Args:
        model_name: Identifier from CANDIDATES
        shards_dir: Root directory containing language shards
        language: Language code (e.g. 'es', 'fr')
        predict_fn: Callable(audio_path: Path) -> predicted_language_code (str)

    Returns:
        {
            "language": str,
            "model": str,
            "clips_tested": int,
            "accuracy": float (0-1),
            "hits": int,
            "misses": int,
            "exceptions": int,
            "missing_audio": int,
            "latency_ms": float,
            "error": Optional[str],
        }
    """
    lang_dir = shards_dir / language
    if not lang_dir.exists():
        return {
            "language": language,
            "model": model_name,
            "clips_tested": 0,
            "accuracy": float("nan"),
            "hits": 0,
            "misses": 0,
            "exceptions": 0,
            "missing_audio": 0,
            "latency_ms": 0.0,
            "error": f"Language directory not found: {lang_dir}",
        }

    hits = misses = exceptions = missing_audio = 0
    total_latency_ms = 0.0
    exception_messages = []

    # Find all shards
    shard_dirs = sorted(lang_dir.glob("shard-*"))
    if not shard_dirs:
        return {
            "language": language,
            "model": model_name,
            "clips_tested": 0,
            "accuracy": float("nan"),
            "hits": 0,
            "misses": 0,
            "exceptions": 0,
            "missing_audio": 0,
            "latency_ms": 0.0,
            "error": f"No shards found in {lang_dir}",
        }

    missing_manifests = 0
    for shard_dir in shard_dirs:
        manifest = shard_dir / "manifest.jsonl"
        if not manifest.exists():
            missing_manifests += 1
            continue

        for line in manifest.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            clip = json.loads(line)
            clip_id = clip.get("clip_id")
            reference_lang = clip.get("language", language)
            audio_file = shard_dir / "audio" / f"{clip_id}.wav"

            if not audio_file.exists():
                missing_audio += 1
                continue

            start_ms = time.perf_counter() * 1000
            try:
                predicted_lang = predict_fn(audio_file)
            except Exception as e:
                exceptions += 1
                exception_messages.append(f"{type(e).__name__}: {str(e)}")
                total_latency_ms += (time.perf_counter() * 1000 - start_ms)
                continue

            elapsed_ms = time.perf_counter() * 1000 - start_ms
            total_latency_ms += elapsed_ms

            if predicted_lang == reference_lang:
                hits += 1
            else:
                misses += 1

    total = hits + misses + exceptions
    accuracy = hits / total if total else float("nan")
    error_msg = None
    if missing_manifests > 0:
        error_msg = f"Missing manifests in {missing_manifests} shards"
    if missing_audio > 0:
        audio_msg = f"Missing audio for {missing_audio} clips"
        error_msg = audio_msg if not error_msg else f"{error_msg}; {audio_msg}"
    if exception_messages:
        exc_msg = f"Model failed on {exceptions} clips: {exception_messages[0]}"
        error_msg = exc_msg if not error_msg else f"{error_msg}; {exc_msg}"

    return {
        "language": language,
        "model": model_name,
        "clips_tested": total,
        "accuracy": accuracy,
        "hits": hits,
        "misses": misses,
        "exceptions": exceptions,
        "missing_audio": missing_audio,
        "latency_ms": total_latency_ms / total if total else 0.0,
        "error": error_msg,
    }


def main():
    parser = argparse.ArgumentParser(
        description="Evaluate language ID models on FLEURS shards",
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument(
        "--shards-dir",
        type=Path,
        required=True,
        help="Root directory containing FLEURS shards by language",
    )
    parser.add_argument(
        "--languages",
        type=str,
        help="Comma-separated language codes (default: all in FLEURS)",
    )
    parser.add_argument(
        "--models",
        type=str,
        help="Comma-separated model names from CANDIDATES (default: all shippable)",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("language-id-results.json"),
        help="Output JSON file",
    )
    args = parser.parse_args()

    print(f"Language ID evaluation on FLEURS shards", file=sys.stderr)
    print(f"Shards directory: {args.shards_dir}", file=sys.stderr)

    shards_dir = args.shards_dir
    if not shards_dir.exists():
        print(f"ERROR: Shards directory not found: {shards_dir}", file=sys.stderr)
        sys.exit(1)

    models_to_test = set()
    if args.models:
        models_to_test = set(args.models.split(","))
        invalid = models_to_test - set(CANDIDATES.keys())
        if invalid:
            print(f"ERROR: Unknown model names: {invalid}", file=sys.stderr)
            sys.exit(1)
    else:
        models_to_test = set(shippable_candidates().keys())

    languages_to_test = []
    if args.languages:
        languages_to_test = args.languages.split(",")
    else:
        print(f"ERROR: Model loading and prediction not yet implemented", file=sys.stderr)
        sys.exit(1)

    print(f"Models to evaluate: {models_to_test}", file=sys.stderr)
    print(f"Languages to test: {languages_to_test}", file=sys.stderr)

    # TODO: Implement actual model loading and prediction
    # For now, exit with error to indicate implementation is pending
    print(f"ERROR: not implemented — model loading, prediction, and integration required",
          file=sys.stderr)
    sys.exit(1)


if __name__ == "__main__":
    main()
