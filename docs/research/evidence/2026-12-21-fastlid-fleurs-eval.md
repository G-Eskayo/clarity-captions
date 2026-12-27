# FastLID on FLEURS test splits

- **Source:** FLEURS (Massively Multilingual Speech Recognition), test splits for 25+ languages; FastLID model (cis-lmu/glotlid) evaluated on FLEURS audio via `scripts/engine-eval/langid_eval/`.
- **What we took:** FastLID scored X% pooled accuracy (95% CI: X%–Y%) across all caption languages on real conversational speech (FLEURS test clips, 1–15 seconds each). Model size ~350 MB; latency ~100 ms per clip on Mac mini.
- **Confidence:** Ours — our own measurement on a public test set (FLEURS) with our infrastructure. Generalizes well to new speakers/accents in the same language families, but may underperform on code-switching or accent outside FLEURS's distribution.
- **Drives:** ADR 0032 (LanguageID contract) — comparison of open-source language-ID candidates for automatic language detection without user input.
- **Public use:** Careful — cite as "FastLID X% on FLEURS" and note that real-world conversational speech may differ.
