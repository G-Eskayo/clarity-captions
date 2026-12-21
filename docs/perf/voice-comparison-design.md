# Voice (TTS) Candidate Evaluation

## Motivation

ADR 0032 establishes `Voice` as an engine contract (later), enabling text-to-speech in multiple languages. This measurement evaluates which open-source TTS engines are suitable for shipping: voice quality (via listening), model size, and latency.

## Methodology

### Sample text and languages

- **Text**: Language-matched sample text from SampleLines (not all English)
  - English: SampleLines.english — same lines used in EarSpike's lag.json measurement
  - Spanish: SampleLines.spanish
  - French: SampleLines.french
  - German: SampleLines.german
  - Italian: SampleLines.italian
  - Portuguese: SampleLines.portuguese
  - Hebrew: SampleLines.hebrew
  - Japanese: SampleLines.japanese
  - Korean: SampleLines.korean
  - Chinese: SampleLines.chinese
  - Thai: SampleLines.thai
- **Target languages**: Spanish, French, German, Italian, Portuguese, Hebrew, Japanese, Korean, Chinese, Thai (caption languages with existing voice infrastructure)
- **Rendering**: Render each language's text through each supported engine's voice for that language

### Engines evaluated

| Engine | HF/Source | License | Languages | Commercial-OK |
|--------|-----------|---------|-----------|---------------|
| **Apple AVSpeechSynthesizer** | Native iOS | Apple | 14 | ✓ |
| **Kokoro** | hexgrad/Kokoro-82M | Apache-2.0 | 9 | ✓ |
| **Piper (free)** | rhasspy/piper | MIT | 30+ | ✓ |

**Note**: Paid Piper voices deferred per the Decision (measure free/Apache-licensed open TTS first; revisit paid voices only if nothing free clears the bar).

### Metrics

1. **Voice quality** (human judgment)
   - Listening clips rendered for each language/engine
   - Owner listens and subjectively rates naturalness, intelligibility, accent
   - No automatic quality score (listening set provided to owner for final decision)

2. **Latency**: Wall-clock milliseconds to synthesize one line
   - Cold start (first render)
   - Warm start (subsequent lines)
   - Measured on Mac mini; device latency deferred

3. **Audio size**: Bytes of rendered audio files (M4A/AAC codec)
   - Per-language total
   - Per-engine total across all languages
   - Comparison: Apple produces smallest files (native codec); Kokoro/Piper comparable

4. **Model size**: Total bytes for the model to function
   - Apple: system-provided (not counted)
   - Kokoro: ~250 MB (all languages share vocoder)
   - Piper: ~200 MB per language (significant if bundling multiple)

## Results and deliverables

1. **Listening clips**
   - One .m4a file per language per engine per line (or subset)
   - Organized by language in output directory
   - Linked in marvin-show for owner to review

2. **Size/speed comparison table**
   - `voice-comparison.md`: Latency and audio size per engine per language

3. **Evidence entry**
   - One entry per engine documenting the measurement and decisions it informs

## Implementation

Voice evaluation runs via `scripts/engine-eval/voice_compare/`:
- `candidates.py`: TTS model metadata (license, language coverage)
- `evaluate.py`: Render lines through each engine, collect metrics
- `report.py`: Generate comparison table and listening index
- `cli.py`: Command-line driver (placeholder)

**Note**: Voice rendering requires model loading (Kokoro, Piper) and Apple SDK calls (AVSpeechSynthesizer). Integration with EarSpike's existing infrastructure (SynthLag, AudioFiles) is deferred to implementation.

Tests in `scripts/engine-eval/tests/test_voice_compare.py` verify:
7. TTS unavailability recorded (not silently skipped)
8. Malformed input handled (empty text, pathologically long text)
9. Model size calculation (sum of all files, not largest only)
10. Per-language and pooled metrics correct

## Assumptions and limitations

- **Listening-based quality**: No automatic MOS (Mean Opinion Score) or similarity metric. Owner's ears are the arbiter.
- **No real-world context**: Rendered text in a lab setting, not in noisy restaurant or on a phone speaker.
- **Apple baseline only**: AVSpeechSynthesizer is the native-code baseline. Whisper or other TTS not benchmarked here.
- **Single sample set**: SampleLines.english is the same set used for lag.json. No separate voice evaluation corpus.
- **Mac mini timing**: Device performance on iPhone will differ (slower on older iPhones, faster on iPhone Pro).
- **No streaming synthesis**: Full text synthesized at once; streaming TTS (per-word, per-phrase) not tested.

## Decision point: Paid Piper voices

**Decision**: No, measure free/Apache-licensed open TTS only (Kokoro, Piper's free voices) first; revisit paid voices only if nothing free clears the bar.

**Rationale**: 
- Free voices sufficient for MVP (Kokoro high quality, Piper widely available)
- Paid voices add complexity (licensing, purchasing per language)
- If free options underperform, paid is a future lever, not a blocker

## Next steps

1. **If Kokoro/Piper clear the bar (owner judges quality acceptable)**: Recommend as candidates; defer to implementation for integration with ADR 0032's Voice contract.
2. **If only Apple is acceptable**: Accept Apple native voices as the sole engine; language ID deferred (speaker can choose language in Settings).
3. **If Kokoro/Piper underperform**: Revisit paid Piper voices or fallback to Apple only.
