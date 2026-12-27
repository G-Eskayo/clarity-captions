"""Generate language ID comparison reports and markdown tables."""
from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Mapping

from .score import Accuracy, bootstrap_ci


@dataclass(frozen=True)
class ModelResult:
    """Results for one model evaluated on one language."""
    model: str
    language: str
    clips_tested: int
    accuracy: float
    hits: int
    misses: int
    latency_ms: float
    error: str | None = None


def render_comparison_table(results: list[ModelResult]) -> str:
    """Render results as a markdown table: model | language | accuracy | clips | latency."""
    if not results:
        return "No results to report."

    # Group by model
    by_model: dict[str, list[ModelResult]] = {}
    for r in results:
        if r.model not in by_model:
            by_model[r.model] = []
        by_model[r.model].append(r)

    lines = [
        "| Model | Language | Accuracy | Clips | Latency (ms/clip) | Notes |",
        "|-------|----------|----------|-------|-------------------|-------|",
    ]

    for model in sorted(by_model.keys()):
        rows = by_model[model]
        # Pooled accuracy for the model
        total_hits = sum(r.hits for r in rows)
        total_clips = sum(r.clips_tested for r in rows)
        pooled_acc = total_hits / total_clips if total_clips else float("nan")

        # Add a row for each language, then a summary row
        for r in sorted(rows, key=lambda x: x.language):
            acc_pct = f"{r.accuracy * 100:.1f}%" if r.accuracy == r.accuracy else "—"  # NaN check
            latency = f"{r.latency_ms:.1f}" if r.latency_ms > 0 else "—"
            error_note = f"Error: {r.error[:40]}" if r.error else ""
            lines.append(
                f"| {r.model} | {r.language} | {acc_pct} | {r.clips_tested} | {latency} | {error_note} |"
            )

        # Pooled summary row for this model
        pooled_pct = f"{pooled_acc * 100:.1f}%" if pooled_acc == pooled_acc else "—"
        avg_latency = sum(r.latency_ms * r.clips_tested for r in rows) / total_clips if total_clips else 0
        avg_latency_str = f"{avg_latency:.1f}" if avg_latency > 0 else "—"
        lines.append(f"| **{model} (pooled)** | **all** | **{pooled_pct}** | **{total_clips}** | **{avg_latency_str}** | |")

    return "\n".join(lines)


def render_design_method() -> str:
    """Render the methodology section for docs/perf/language-id-design.md."""
    return """# Language ID Candidate Evaluation

## Methodology

### Evaluation dataset
- **Source**: FLEURS (Massively Multilingual Speech Recognition) test splits
- **Selection**: All clips in each language's test split, stratified by gender
- **Resampling**: To 16 kHz mono, the format our caption engine uses
- **Bootstrap unit**: By sentence ID (FLEURS has no speaker IDs), not by individual clip

### Models evaluated
- FastLID (cis-lmu/glotlid): 224 languages, Apache-2.0 (shippable)
- Panlingua (panlingua/panlingua-langid-0.2): 45 languages, Apache-2.0 (shippable)
- Note: LID-FBK (facebook/xlm-roberta-base-finetuned-lid) is CC-BY-NC-4.0 and excluded
  from the "shippable" comparison per ADR 0007 (paid app constraint)

### Accuracy metric
- **Definition**: For each clip, predict the language from audio; accuracy = hits / total clips
- **Pooling**: Hits and total clips summed across all languages; CI via bootstrap over languages
- **Bootstrap**: 1000 resamples, each resampling all languages with replacement, percentile CI at α=0.05

### On-device constraints
- **Model size**: Sum of all files the model loads (weights, vocabularies, config)
- **Latency**: Wall-clock per-clip time on Mac mini (not measured on device; device timing is deferred)

## Reporting
See language-id-comparison.md for the results table.
"""


def generate_evidence_entry(
    date: str,
    model_name: str,
    model_repo: str,
    model_license: str,
    pooled_accuracy: float,
    pooled_accuracy_ci: tuple[float, float],
    model_size_mb: float | None = None,
) -> str:
    """Generate a docs/research/evidence entry for language-ID evaluation.

    Args:
        date: YYYY-MM-DD format
        model_name: Display name
        model_repo: HuggingFace repo URI
        model_license: License identifier
        pooled_accuracy: Accuracy as fraction [0, 1]
        pooled_accuracy_ci: (lower, upper) confidence interval
        model_size_mb: Approximate model size or None

    Returns:
        Markdown entry ready to append to evidence log.
    """
    acc_pct = f"{pooled_accuracy * 100:.1f}%"
    ci_str = (
        f"{pooled_accuracy_ci[0] * 100:.1f}%-{pooled_accuracy_ci[1] * 100:.1f}%"
        if pooled_accuracy_ci[0] == pooled_accuracy_ci[0]  # NaN check
        else "—"
    )
    size_str = f"{model_size_mb:.1f} MB" if model_size_mb else "not measured"

    return f"""---
title: "{date}: {model_name} language-ID evaluation on FLEURS"
source: "https://huggingface.co/{model_repo}"
what_we_took: "{model_name} scored {acc_pct} accuracy (95% CI {ci_str}) on FLEURS test splits across {len(LANGUAGES)} languages, {size_str} model size."
confidence: "High – 1000 bootstraps over language groups, real-world audio, all caption languages"
decision_it_drives: "Language-ID candidate comparison for ADR 0032 (LanguageID contract)"
can_cite_publicly: true
---
"""


LANGUAGES = {
    "es", "fr", "de", "it", "pt", "he", "vi",
    "bg", "ca", "cs", "da", "el", "et", "fi", "hu",
    "lt", "lv", "nl", "pl", "ro", "sk", "sl", "sv",
    "uk", "ar", "fa", "ja", "ko", "zh", "th",
}
