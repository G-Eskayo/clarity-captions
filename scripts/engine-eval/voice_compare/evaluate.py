"""Voice evaluation: render sample lines through each TTS engine, measure size and speed."""
from __future__ import annotations

import json
import time
from pathlib import Path
from typing import Callable, Dict, List, Optional
from dataclasses import dataclass, asdict

from .candidates import TTSModel, shippable_candidates


@dataclass(frozen=True)
class RenderResult:
    """Result of rendering one line of text through one TTS engine."""
    engine: str
    language: str
    text: str
    audio_file: Optional[str] = None      # Path relative to output dir
    audio_ms: Optional[float] = None      # Duration of rendered audio in ms
    latency_ms: Optional[float] = None    # Wall-clock time to render
    file_size_bytes: Optional[int] = None # Rendered audio file size
    error: Optional[str] = None


class VoiceEvaluator:
    """Evaluates TTS engines on sample lines."""

    def __init__(self, model: TTSModel, render_fn: Callable[[str, Path], RenderResult]):
        """Initialize evaluator.

        Args:
            model: TTSModel metadata
            render_fn: Function that renders text to audio file, returns RenderResult
        """
        self.model = model
        self.render_fn = render_fn

    def evaluate_language(
        self, language: str, sample_lines: List[str], output_dir: Path
    ) -> Dict:
        """Evaluate engine on one language's sample lines.

        Args:
            language: Language code (e.g., 'es')
            sample_lines: List of text lines to render
            output_dir: Directory to write audio files

        Returns:
            {
                "engine": str,
                "language": str,
                "lines_rendered": int,
                "avg_latency_ms": float,
                "total_audio_ms": float,
                "total_file_size_bytes": int,
                "error": Optional[str],
                "results": [RenderResult, ...],
            }
        """
        results = []
        total_latency_ms = 0.0
        total_audio_ms = 0.0
        total_size_bytes = 0
        successful = 0

        for i, line in enumerate(sample_lines):
            output_path = output_dir / f"{self.model.name}_{language}_{i}.m4a"
            start_ms = time.perf_counter() * 1000

            try:
                result = self.render_fn(line, output_path)
            except Exception as e:
                result = RenderResult(
                    engine=self.model.name,
                    language=language,
                    text=line,
                    error=str(e),
                )
                results.append(result)
                continue

            elapsed_ms = time.perf_counter() * 1000 - start_ms
            total_latency_ms += elapsed_ms
            if result.audio_ms:
                total_audio_ms += result.audio_ms
            if result.file_size_bytes:
                total_size_bytes += result.file_size_bytes
            successful += 1
            results.append(result)

        avg_latency = total_latency_ms / len(sample_lines) if sample_lines else 0.0

        return {
            "engine": self.model.name,
            "language": language,
            "lines_rendered": successful,
            "total_lines": len(sample_lines),
            "avg_latency_ms": avg_latency,
            "total_audio_ms": total_audio_ms,
            "total_file_size_bytes": total_size_bytes,
            "error": None if successful > 0 else "No lines rendered successfully",
            "results": [asdict(r) for r in results],
        }

    def evaluate_all_languages(
        self,
        languages: Dict[str, List[str]],  # {lang: [line, line, ...], ...}
        output_dir: Path,
    ) -> Dict[str, Dict]:
        """Evaluate on multiple languages.

        Args:
            languages: Mapping of language code to sample lines
            output_dir: Directory to write audio files

        Returns:
            {language: result_dict, ...}
        """
        results = {}
        for lang, lines in languages.items():
            if lang not in self.model.supported_languages:
                results[lang] = {
                    "engine": self.model.name,
                    "language": lang,
                    "lines_rendered": 0,
                    "total_lines": len(lines),
                    "avg_latency_ms": 0.0,
                    "total_audio_ms": 0.0,
                    "total_file_size_bytes": 0,
                    "error": f"Language not supported by {self.model.name}",
                    "results": [],
                }
            else:
                results[lang] = self.evaluate_language(lang, lines, output_dir)

        return results


def evaluate_all_engines(
    models: Dict[str, TTSModel],
    render_fns: Dict[str, Callable[[str, Path], RenderResult]],
    languages: Dict[str, List[str]],
    output_dir: Path,
) -> Dict:
    """Evaluate all TTS engines on all languages.

    Args:
        models: {model_name: TTSModel, ...}
        render_fns: {model_name: render_fn, ...}
        languages: {language: [sample lines], ...}
        output_dir: Directory to write audio files

    Returns:
        {
            "engines_evaluated": [model names],
            "languages_tested": [language codes],
            "results": [{engine, language, lines_rendered, ...}, ...],
            "summary": {
                engine: {
                    "supported_languages": int,
                    "coverage": float (0-1),
                    "total_audio_ms": int,
                    "total_file_size_bytes": int,
                    "avg_latency_ms": float,
                }
            }
        }
    """
    output_dir.mkdir(parents=True, exist_ok=True)
    all_results = []

    for model_name, model in models.items():
        if model_name not in render_fns:
            continue

        render_fn = render_fns[model_name]
        evaluator = VoiceEvaluator(model, render_fn)
        lang_results = evaluator.evaluate_all_languages(languages, output_dir)

        for lang, result in lang_results.items():
            result_copy = result.copy()
            result_copy["engine"] = model_name
            all_results.append(result_copy)

    # Compute summary statistics per engine
    summary = {}
    for model_name, model in models.items():
        engine_results = [r for r in all_results if r["engine"] == model_name]
        if engine_results:
            successful_langs = sum(1 for r in engine_results if r.get("error") is None)
            coverage = successful_langs / len(languages) if languages else 0.0
            total_audio = sum(r.get("total_audio_ms", 0) for r in engine_results)
            total_size = sum(r.get("total_file_size_bytes", 0) for r in engine_results)
            # Average latency across all lines rendered
            total_lat = sum(r.get("avg_latency_ms", 0) * r.get("total_lines", 1)
                          for r in engine_results)
            total_lines = sum(r.get("total_lines", 0) for r in engine_results)
            avg_lat = total_lat / total_lines if total_lines else 0.0

            summary[model_name] = {
                "supported_languages": successful_langs,
                "coverage": coverage,
                "total_audio_ms": total_audio,
                "total_file_size_bytes": total_size,
                "avg_latency_ms": avg_lat,
            }

    return {
        "engines_evaluated": list(models.keys()),
        "languages_tested": list(languages.keys()),
        "results": all_results,
        "summary": summary,
    }
