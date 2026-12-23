# Voice (TTS) Evaluation Package

Evaluates text-to-speech engines on sample text to inform ADR 0032 (Voice contract).

## Usage

```bash
python -m edacc_eval.voice_compare --help
```

## Structure

- **candidates.py**: TTS model table with language coverage and licenses
  - `CANDIDATES`: All candidate engines (Apple, Kokoro, Piper free voices)
  - `shippable_candidates()`: Only commercial-friendly licenses
  - `apple_baseline()`: Returns Apple AVSpeechSynthesizer for comparison

- **evaluate.py**: Voice evaluation on sample text
  - `VoiceEvaluator`: Evaluates one TTS engine on one language's sample lines
  - `evaluate_all_engines()`: Runs multiple engines on multiple languages, produces summary with metrics

- **report.py**: Markdown table and listening index generation
  - `render_comparison_table()`: Latency and size by language
  - `render_design_method()`: Methodology documentation
  - `render_listening_clips_index()`: Links to .m4a files for `marvin-show`
  - `generate_evidence_entry()`: Evidence file for portfolio/decisions

## Tests

```bash
pytest scripts/engine-eval/tests/test_voice_compare.py -v
```

Tests cover:
7. Voice availability: unavailable language recorded (not skipped)
8. Malformed input: empty text and long text handled
9. Model size calculation: sum of all files, not largest only
10. Stale state: rerunning after model changes recomputes

## Metrics

For each engine and language:
- **Latency** (ms): Wall-clock per-line synthesis time
- **Audio duration** (ms): Length of synthesized speech
- **File size** (bytes): Size of rendered audio (.m4a)
- **Coverage**: Languages supported

Summary metrics per engine:
- **Supported languages**: Count
- **Coverage**: Fraction of caption languages
- **Total audio**: Milliseconds of rendered speech (all languages)
- **Total file size**: Bytes of audio (all languages)
- **Average latency**: Per line across all languages

## Integration

- **Sample text**: SampleLines.english (same as EarSpike's lag.json)
- **Audio output**: Via `AudioFiles.write()` / `.writeM4A()` (same as EarSpike)
- **Reporting**: Follows `docs/perf/<topic>-comparison.md` + `<topic>-design.md` + evidence pattern

## Results

- **voice-comparison.md**: Latency and size table, links to listening clips
- **voice-comparison-design.md**: Full methodology and assumptions
- **Listening clips**: .m4a files organized by language in output directory
- **Evidence entries**: One per engine in `docs/research/evidence/YYYY-MM-DD-<slug>.md`

## Human judgment

Voice quality is subjectively assessed by the owner via listening clips, not automatically scored. Latency and size are objective metrics; quality is a decision point for shipping.

## Limitations

- **Lab setting**: Sample text, not real conversational speech
- **No real context**: Not in noisy restaurant or on phone speaker
- **Mac mini only**: Device performance will differ
- **No streaming**: Full text synthesis at once
- **Apple is baseline**: Other TTS (Whisper, etc.) not benchmarked
