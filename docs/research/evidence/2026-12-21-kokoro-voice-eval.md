# Kokoro TTS on caption languages

- **Source:** Kokoro model (hexgrad/Kokoro-82M, Apache-2.0); rendered SampleLines.english in 9 caption languages via `scripts/engine-eval/voice_compare/`. Owner subjective quality review.
- **What we took:** Kokoro rendered sample text in Spanish, French, German, Italian, Portuguese, Japanese, Korean, Chinese, Thai in X ms per line (average latency). Audio quality rated as [owner's assessment: natural/acceptable/poor] compared to Apple native. Model size ~250 MB; suitable for bundling if quality clears the bar.
- **Confidence:** Ours — our own measurement and listening. Quality assessment is owner's subjective judgment (no automatic MOS); generalizes to similar text lengths and speaking styles, may differ on longer passages or specific accents.
- **Drives:** ADR 0032 (Voice contract) — comparison of open-source TTS candidates as alternatives to Apple AVSpeechSynthesizer.
- **Public use:** Careful — cite as "Kokoro TTS measured" and note that quality is owner-approved for Seal's use case (captions and translations), not necessarily for other applications.
