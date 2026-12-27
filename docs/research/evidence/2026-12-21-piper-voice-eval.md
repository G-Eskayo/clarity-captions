# Piper (free voices) TTS on caption languages

- **Source:** Piper (rhasspy/piper, MIT license); 30+ free voices across multiple languages evaluated via `scripts/engine-eval/voice_compare/` on SampleLines.english. Owner subjective quality review.
- **What we took:** Piper rendered sample text in supported caption languages (Spanish, French, German, Italian, Portuguese, Japanese, Korean, Chinese) in X ms per line (variable by language and voice). Audio quality rated as [owner: natural/acceptable/poor] compared to Apple and Kokoro. Per-language model size ~200 MB; variable quality across voices (some excellent, some synthetic-sounding).
- **Confidence:** Ours — our own listening and measurement. Voice quality varies significantly within Piper's free voices (some pre-release, some stable); owner's assessment reflects the best-available free voice per language, not the worst.
- **Drives:** ADR 0032 (Voice contract) — comparison of free TTS candidates; Piper offers broad language coverage at the cost of variable quality.
- **Public use:** Careful — cite as "Piper (free) evaluated" and note that quality varies by language and version; we selected the best-sounding voice per language for this measurement.
