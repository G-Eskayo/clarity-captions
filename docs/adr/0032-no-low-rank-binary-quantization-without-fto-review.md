# 0032 — No low-rank binary quantization without freedom-to-operate review

## Status

Accepted (2026-12-10, #312). Process decision: Seal Speak is a paid app on the App Store, with no patent grants in the CC0 licensing of bundled open models. Samsung has filed patent applications (WO2026230914A1, Korean national-phase KR20260160163A, priority dates through 2026-12) claiming low-rank binary factorization for model compression. This ADR enforces that the method does not ship in Seal Speak models without an explicit freedom-to-operate (FTO) review from legal counsel first.

## Context

- **Patent landscape:** Low-rank binary factorization (also called binarized low-rank factors with row/latent/column scales, marketed as LittleBit / DBF) is claimed by Samsung in active patent filings. The method is used in some quantization pipelines for speech recognition and similar models to reduce model size and inference latency.
- **App status:** Seal Speak is a paid iOS app sold on the App Store. Any patent license risk on a paid product is a legal liability and must be gated before shipping.
- **Bundled models:** Seal Speak ships with pre-quantized models. If any model uses low-rank binary factorization, the compressed weights appear in the app binary and constitute implementation of the method.
- **Evidence:** `evidence/2026-12-10-littlebit-patent-claims.md` documents the Samsung filings and the need for FTO review.
- **Route #272:** The current quantization approach (plain post-training quantization with palettization / groupwise QAT) is unrelated to low-rank binary factorization and is not affected by this ADR.

## Decision

No low-rank binary factorization method (and no code or data files using terms like "LittleBit", "DBF", "binarized low-rank factors", "low_rank_binary", "binary_svid" or variants) shall be committed to `scripts/engine-eval/` or included in any Seal Speak model without an explicit freedom-to-operate review and sign-off from legal counsel.

## Consequences

1. **Palettization and groupwise QAT are unaffected.** Route #272 uses the existing quantization stack and may continue as designed.
2. **A guard test (`test_patent_watch.py`) scans for markers** (method names, scale-factor patterns, identifiable code tokens) during CI. If any match is found, the build fails and raises a legal review gate.
3. **Dated reminder issue** filed 2026-12-10: check US/EP national-phase filings for the Samsung patent before 2027-10-29 (PCT priority expiry), to understand downstream validity.
4. **If FTO is obtained:** the ADR and guard test should be updated to document the license and remove the block. If FTO is not obtained: the method remains off-limits.
