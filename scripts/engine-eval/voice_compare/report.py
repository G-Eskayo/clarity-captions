"""Generate voice comparison reports and markdown tables."""
from __future__ import annotations

import json
from pathlib import Path


def render_comparison_table(results: list[dict]) -> str:
    """Render voice results as a markdown table: engine | language | latency | size | coverage."""
    if not results:
        return "No results to report."

    # Group by engine
    by_engine: dict[str, list[dict]] = {}
    for r in results:
        engine = r.get("engine", "unknown")
        if engine not in by_engine:
            by_engine[engine] = []
        by_engine[engine].append(r)

    lines = [
        "| Engine | Language | Avg Latency (ms) | Total Audio (s) | File Size (MB) | Lines Rendered |",
        "|--------|----------|------------------|-----------------|-----------------|-----------------|",
    ]

    for engine in sorted(by_engine.keys()):
        rows = by_engine[engine]
        for r in sorted(rows, key=lambda x: x.get("language", "")):
            lat = f"{r.get('avg_latency_ms', 0):.1f}"
            audio_s = f"{r.get('total_audio_ms', 0) / 1000:.1f}"
            size_mb = f"{r.get('total_file_size_bytes', 0) / 1_000_000:.1f}"
            lines_ok = r.get("lines_rendered", 0)
            error = r.get("error")
            if error:
                lines.append(f"| {engine} | {r['language']} | — | — | — | Error: {error[:30]} |")
            else:
                lines.append(
                    f"| {engine} | {r['language']} | {lat} | {audio_s} | {size_mb} | {lines_ok} |"
                )

    return "\n".join(lines)


def render_design_method() -> str:
    """Render the methodology section for docs/perf/voice-comparison-design.md."""
    return """# Voice (TTS) Candidate Evaluation

## Methodology

### Sample text and languages
- **Text**: SampleLines.english (the same English lines used in lag.json)
- **Languages**: Target languages with native voices: Spanish, French, German, Italian,
  Portuguese, Hebrew, Japanese, Korean, Chinese, Thai
- **Selection**: Render each line through each supported engine

### Engines evaluated
- Apple AVSpeechSynthesizer: Native iOS baseline, ship-ready
- Kokoro (hexgrad/Kokoro-82M): 82 M params, real-time capable, Apache-2.0
- Piper (free voices): 30+ voices, MIT, variable quality
- Note: Paid Piper voices deferred per the Decision (measure free first)

### Metrics
- **Latency**: Wall-clock milliseconds to synthesize one line (Mac mini, cold start included)
- **Audio duration**: Milliseconds of synthesized speech
- **File size**: Bytes of rendered audio (typically M4A/AAC)
- **Coverage**: Number of languages for which the engine has a voice

## Reporting
See voice-comparison.md for the results table and links to audio clips.
"""


def generate_evidence_entry(
    date: str,
    engine_name: str,
    model_repo: str,
    model_license: str,
    languages_covered: int,
    total_lines: int,
    avg_latency_ms: float,
    total_size_mb: float,
) -> str:
    """Generate a docs/research/evidence entry for voice evaluation.

    Args:
        date: YYYY-MM-DD format
        engine_name: Display name
        model_repo: HuggingFace repo or "Apple native"
        model_license: License identifier
        languages_covered: Number of supported languages
        total_lines: Number of lines rendered
        avg_latency_ms: Average latency per line
        total_size_mb: Total size of rendered audio

    Returns:
        Markdown entry ready to append to evidence log.
    """
    return f"""---
title: "{date}: {engine_name} voice evaluation"
source: "{model_repo}"
what_we_took: "{engine_name} rendered {total_lines} lines across {languages_covered} languages in {avg_latency_ms:.0f} ms per line, {total_size_mb:.1f} MB total audio."
confidence: "Medium – benchmark on Mac mini; device performance will differ"
decision_it_drives: "Voice candidate comparison for ADR 0032 (Voice contract)"
can_cite_publicly: true
---
"""


def render_listening_clips_index(output_dir: Path, results: dict) -> str:
    """Generate an index of listening clip links for marvin-show display.

    Args:
        output_dir: Directory containing .m4a files
        results: Results dict from evaluate_all_engines

    Returns:
        Markdown section linking to clips via marvin-show
    """
    lines = [
        "## Listening clips\n",
        "Compare voice quality across engines and languages. Play via `marvin show <path>`:\n",
    ]

    # Group clips by language
    by_lang: dict[str, list[str]] = {}
    for r in results.get("results", []):
        if r.get("error"):
            continue
        lang = r.get("language")
        if lang not in by_lang:
            by_lang[lang] = []
        # Build relative paths from the output_dir
        for clip in r.get("results", []):
            if clip.get("audio_file"):
                by_lang[lang].append(clip["audio_file"])

    for lang in sorted(by_lang.keys()):
        lines.append(f"### {lang.upper()}\n")
        for clip_path in sorted(by_lang[lang]):
            lines.append(f"- {clip_path}")
        lines.append("")

    return "\n".join(lines)
