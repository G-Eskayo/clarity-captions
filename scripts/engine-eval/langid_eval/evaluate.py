"""Language ID model evaluation runner: load model, test on FLEURS shards, collect metrics."""
from __future__ import annotations

import json
import time
from pathlib import Path
from typing import Callable, Optional, Dict, List

from .candidates import LanguageIDModel, shippable_candidates
from .score import Accuracy, bootstrap_ci, pool_accuracy


class ModelEvaluator:
    """Evaluates a language ID model on FLEURS shards."""

    def __init__(self, model: LanguageIDModel, predict_fn: Callable[[Path], str]):
        """Initialize evaluator.

        Args:
            model: LanguageIDModel metadata
            predict_fn: Function that takes audio Path and returns predicted language code
        """
        self.model = model
        self.predict_fn = predict_fn

    def evaluate_language(self, language: str, shard_dirs: List[Path]) -> Dict:
        """Evaluate model on one language across all its shards.

        Args:
            language: Language code (e.g., 'es')
            shard_dirs: Paths to shard directories containing manifest.jsonl + audio/

        Returns:
            {
                "language": str,
                "clips_tested": int,
                "accuracy": float,
                "hits": int,
                "misses": int,
                "avg_latency_ms": float,
                "error": Optional[str],
            }
        """
        hits = misses = 0
        total_latency_ms = 0.0
        clips_tested = 0

        for shard_dir in shard_dirs:
            manifest = shard_dir / "manifest.jsonl"
            if not manifest.exists():
                continue

            for line in manifest.read_text(encoding="utf-8").splitlines():
                if not line.strip():
                    continue

                try:
                    clip = json.loads(line)
                except json.JSONDecodeError:
                    continue

                clip_id = clip.get("clip_id")
                reference_lang = clip.get("language", language)
                audio_file = shard_dir / "audio" / f"{clip_id}.wav"

                if not audio_file.exists():
                    continue

                # Measure prediction latency
                start_ms = time.perf_counter() * 1000
                try:
                    predicted_lang = self.predict_fn(audio_file)
                except Exception:
                    # Prediction error counts as a miss
                    misses += 1
                    total_latency_ms += (time.perf_counter() * 1000 - start_ms)
                    clips_tested += 1
                    continue

                elapsed_ms = time.perf_counter() * 1000 - start_ms
                total_latency_ms += elapsed_ms
                clips_tested += 1

                # Check if prediction matches reference
                if predicted_lang == reference_lang:
                    hits += 1
                else:
                    misses += 1

        total = hits + misses
        accuracy = hits / total if total else float("nan")
        avg_latency = total_latency_ms / total if total else 0.0

        return {
            "language": language,
            "clips_tested": total,
            "accuracy": accuracy,
            "hits": hits,
            "misses": misses,
            "avg_latency_ms": avg_latency,
            "error": None,
        }

    def evaluate_all_languages(
        self, shards_root: Path, languages: List[str]
    ) -> Dict[str, Dict]:
        """Evaluate on multiple languages.

        Args:
            shards_root: Root directory containing language subdirectories
            languages: List of language codes to evaluate

        Returns:
            {language: result_dict, ...}
        """
        results = {}
        for lang in languages:
            lang_dir = shards_root / lang
            if not lang_dir.exists():
                results[lang] = {
                    "language": lang,
                    "clips_tested": 0,
                    "accuracy": float("nan"),
                    "hits": 0,
                    "misses": 0,
                    "avg_latency_ms": 0.0,
                    "error": f"Directory not found: {lang_dir}",
                }
                continue

            shard_dirs = sorted(lang_dir.glob("shard-*"))
            if not shard_dirs:
                results[lang] = {
                    "language": lang,
                    "clips_tested": 0,
                    "accuracy": float("nan"),
                    "hits": 0,
                    "misses": 0,
                    "avg_latency_ms": 0.0,
                    "error": f"No shards found in {lang_dir}",
                }
                continue

            results[lang] = self.evaluate_language(lang, shard_dirs)

        return results


def evaluate_all_models(
    models: Dict[str, LanguageIDModel],
    predict_fns: Dict[str, Callable[[Path], str]],
    shards_root: Path,
    languages: List[str],
) -> Dict:
    """Evaluate all models on all languages.

    Args:
        models: {model_name: LanguageIDModel, ...}
        predict_fns: {model_name: predict_fn, ...}
        shards_root: Root directory of FLEURS shards
        languages: Language codes to evaluate

    Returns:
        {
            "models_evaluated": [model names],
            "languages_tested": [language codes],
            "results": [{model, language, clips_tested, accuracy, hits, misses, latency_ms, error}, ...],
            "summary": {
                model_name: {
                    "pooled_accuracy": float,
                    "pooled_accuracy_ci": [lower, upper],
                    "total_clips": int,
                    "total_errors": int,
                }
            }
        }
    """
    all_results = []

    for model_name, model in models.items():
        if model_name not in predict_fns:
            continue

        predict_fn = predict_fns[model_name]
        evaluator = ModelEvaluator(model, predict_fn)
        lang_results = evaluator.evaluate_all_languages(shards_root, languages)

        for lang, result in lang_results.items():
            all_results.append(
                {
                    "model": model_name,
                    "language": lang,
                    "clips_tested": result["clips_tested"],
                    "accuracy": result["accuracy"],
                    "hits": result["hits"],
                    "misses": result["misses"],
                    "latency_ms": result["avg_latency_ms"],
                    "error": result.get("error"),
                }
            )

    # Compute summary statistics per model
    summary = {}
    for model_name in models.keys():
        model_results = [r for r in all_results if r["model"] == model_name]
        if model_results:
            # Build Accuracy objects for bootstrap
            lang_accs = {
                r["language"]: Accuracy(hits=r["hits"], misses=r["misses"])
                for r in model_results
                if r["error"] is None
            }
            pooled_acc = pool_accuracy(lang_accs.values())
            lo, hi = bootstrap_ci(lang_accs, n_boot=1000)
            total_clips = sum(r["clips_tested"] for r in model_results)
            total_errors = sum(1 for r in model_results if r["error"])

            summary[model_name] = {
                "pooled_accuracy": pooled_acc,
                "pooled_accuracy_ci": [lo, hi],
                "total_clips": total_clips,
                "total_errors": total_errors,
            }

    return {
        "models_evaluated": list(models.keys()),
        "languages_tested": languages,
        "results": all_results,
        "summary": summary,
    }
