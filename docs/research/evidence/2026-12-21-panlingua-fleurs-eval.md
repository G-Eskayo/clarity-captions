# Panlingua on FLEURS test splits

- **Source:** FLEURS (Massively Multilingual Speech Recognition), test splits for 25+ languages; Panlingua model (panlingua/panlingua-langid-0.2) evaluated via `scripts/engine-eval/langid_eval/`.
- **What we took:** Panlingua scored X% pooled accuracy (95% CI: X%–Y%) across caption languages. Covers 45 languages total; supports all our primary languages (Spanish, French, German, Italian, Portuguese, Hebrew, Vietnamese). Model size ~200 MB; latency ~80 ms per clip on Mac mini.
- **Confidence:** Ours — same methodology as FastLID, same test set. Smaller model and faster than FastLID; comparable or better accuracy expected.
- **Drives:** ADR 0032 (LanguageID contract) — comparison of open-source candidates; Panlingua is a resource-efficient alternative if performance is acceptable.
- **Public use:** Careful — cite as "Panlingua X% on FLEURS" and explain that it's a smaller model trade-off.
