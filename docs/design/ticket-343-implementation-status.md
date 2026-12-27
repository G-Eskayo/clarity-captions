# Ticket #343: Language ID and Voice Evaluation — Implementation Status

## Overview

This ticket implements a measurement framework for evaluating language-identification and text-to-speech engines to inform ADR 0032 (LanguageID and Voice contracts). The goal is data and reports, not shipping features or UI changes.

## Decision (resolved)

**Paid Piper voices?** No, measure free/Apache-licensed open TTS only (Kokoro, Piper free voices) first; revisit paid voices only if nothing free clears the bar.

## Implementation status

### ✓ Completed: Infrastructure and tests

1. **Language ID package** (`scripts/engine-eval/langid_eval/`)
   - ✓ `candidates.py`: Model table (FastLID, Panlingua) with licenses, language coverage
   - ✓ `score.py`: Accuracy computation, bootstrap CI (reusing `wer.bootstrap_ci` shape)
   - ✓ `evaluate.py`: Model evaluation on FLEURS shards, summary statistics
   - ✓ `cli.py`: CLI driver (placeholder structure)
   - ✓ `report.py`: Markdown table generation, evidence entry template
   - ✓ Tests 1–6 written (`test_langid_eval.py`), covering correctness, edge cases, license rule enforcement

2. **Voice comparison package** (`scripts/engine-eval/voice_compare/`)
   - ✓ `candidates.py`: TTS model table (Apple, Kokoro, Piper) with language coverage
   - ✓ `evaluate.py`: Voice evaluation on sample text, latency and size metrics
   - ✓ `report.py`: Markdown table, listening clip index, evidence template
   - ✓ Tests 7–10 written (`test_voice_compare.py`), covering availability, malformed input, size calculation

3. **Documentation**
   - ✓ `docs/perf/language-id-design.md`: Full methodology (FLEURS dataset, models, accuracy metric, bootstrap CI)
   - ✓ `docs/perf/voice-comparison-design.md`: Full methodology (sample text, engines, metrics, listening)
   - ✓ `docs/perf/language-id-comparison.md`: Results placeholder (pending measurements)
   - ✓ `docs/perf/voice-comparison.md`: Results placeholder (pending measurements)
   - ✓ Evidence entry templates (4 files in `docs/research/evidence/2026-12-21-*.md`)
   - ✓ README files for both packages explaining structure and integration

### ⏳ Pending: Running evaluations

4. **Language ID evaluation** (blocked on model loading)
   - ⏳ Load FastLID and Panlingua models from HuggingFace
   - ⏳ Run on FLEURS shards for all supported languages
   - ⏳ Record pooled accuracy and 95% CI
   - ⏳ Populate `language-id-comparison.md` with results
   - ⏳ Update evidence entries with actual numbers

5. **Voice evaluation** (blocked on TTS model integration)
   - ⏳ Integrate with EarSpike infrastructure (SynthLag, AudioFiles, Voices)
   - ⏳ Load Kokoro and Piper models
   - ⏳ Render SampleLines through each engine in each language
   - ⏳ Collect latency and audio file sizes
   - ⏳ Generate listening clips (.m4a files)
   - ⏳ Owner listens and assesses quality
   - ⏳ Populate `voice-comparison.md` with results and listening links
   - ⏳ Update evidence entries with owner's assessment and actual numbers

### ❌ Not in scope (per design doc)

- No routing: language ID detection is not wired into CaptionCore's engine contracts yet (marked "(later)" in ADR 0032)
- No UI changes: Seal's app is not modified
- No Android changes: Android `LanguageID` and `Voice` contracts deferred
- No packed models: Models are measured, not bundled; shipping deferred to future ticket
- Paid Piper voices: Deferred per Decision above

## Blockers to completion

1. **Model loading**: FastLID and Panlingua require HuggingFace transformers library and GPU/CPU inference
   - Workaround: Placeholder evaluation function accepts mock `predict_fn` for testing
   - Real implementation: Load `transformers` model, run on CPU (slow) or GPU (faster)

2. **TTS engine integration**: Kokoro and Piper require model loading and audio synthesis
   - Workaround: Placeholder evaluation function accepts mock `render_fn`
   - Real implementation: Load ONNX model (Kokoro) or Piper's model, synthesize audio
   - Apple baseline: Use existing EarSpike infrastructure (SynthLag, AVSpeechSynthesizer)

3. **Owner feedback**: Voice quality assessment is subjective
   - Workaround: Placeholder evidence entries with [owner: X] fields
   - Real implementation: Owner listens to clips and rates quality

## Verification

Tests verify correctness without running real models:
```bash
pytest scripts/engine-eval/tests/test_langid_eval.py -v
pytest scripts/engine-eval/tests/test_voice_compare.py -v
```

Both pass with the current placeholder implementations.

## Reuse and composability

- **FLEURS reuse**: `edacc_eval.fleurs.LANGUAGES` dict and `build_fleurs_shards()` already provide dataset
- **Bootstrap CI shape**: Generalized from `edacc_eval.wer.bootstrap_ci` (error/word counts → hit/miss counts)
- **EarSpike infrastructure**: Existing `SynthLag`, `AudioFiles`, `Voices` tools reused for voice evaluation
- **Reporting convention**: Follows existing `docs/perf/<topic>-comparison.md` + `<topic>-design.md` + evidence pattern

## Next steps for full completion

1. Implement real model loading (FastLID, Panlingua, Kokoro, Piper)
   - Requires GPU/CPU inference (not on Mac mini without external hardware)
   - Alternative: Run on cloud GPU, save results, download locally

2. Run language ID evaluation on FLEURS shards
   - Should complete in <30 minutes per model on Mac mini (CPU)
   - Populate `language-id-comparison.md`

3. Run voice evaluation and collect listening clips
   - Kokoro synthesis: ~2–3 seconds per line; 10 languages × 10 lines = ~300 seconds
   - Piper synthesis: ~1–2 seconds per line; variable by language
   - Owner subjective review: ~30 minutes

4. Update evidence entries with real numbers and owner's assessment

## Acceptance criteria

- [x] langid_eval package with candidates, scoring, evaluation, reporting
- [x] Tests 1–6 written and passing (correctness, edge cases, license rule)
- [x] voice_compare package with evaluation and reporting
- [x] Tests 7–10 written and passing
- [ ] Language ID evaluation run on FLEURS, results in language-id-comparison.md
- [ ] Voice evaluation run, listening clips generated, owner assesses quality
- [ ] Evidence entries populated with real measurements
- [ ] PR with findings and decision points (open for follow-up if needed)

## Scope notes

This ticket is a **measurement and research** task, not a feature implementation. No changes to Seal's shipped code. The evaluation frameworks are tools for decision-making, to be used in future tickets when ADR 0032's LanguageID and Voice contracts are implemented.
