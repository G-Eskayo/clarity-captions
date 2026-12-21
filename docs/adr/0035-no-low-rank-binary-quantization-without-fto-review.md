# 0035 — No low-rank binary quantization without a freedom-to-operate review

## Status

Accepted (2026-12-10, #312). Numbered 0035 because 0032 is the languages rule (#317). Process decision, not legal advice.

## Context

- Seal Speak is a paid app. Samsung has pending patent applications on compressing a model's weights into two thin
  binarized (+1/-1) factors with row, column and latent scales, the method its researchers published as LittleBit:
  WO2026230914A1 and KR20260160163A, priority 2025-04-29. What we read and what we couldn't is in
  `docs/research/evidence/2026-12-10-littlebit-patent-claims.md`.
- Samsung's code is CC BY-NC 4.0, which rules out a paid app and says it licenses no patent rights. Writing our own
  version from the paper avoids the copyright, not a patent.

## Decision

No model in Seal Speak uses low-rank binary factorization (LittleBit, DBF and similar: binarized low-rank factors with
row, column or latent scales) without a freedom-to-operate review by a patent attorney first.

## Consequences

- Palettization and plain groupwise QAT, which #272 and #311 use, have no low-rank binary factors and carry on as planned.
- `scripts/engine-eval/tests/test_patent_watch.py` fails when the method's names, or sign-binarized factors with row and
  column scales, appear in `scripts/engine-eval/`. It is a reminder, not proof: code that avoids those names gets past it.
- A dated ticket checks the US and European filings before 2027-10-29 (30 months after the priority date).
- If a review clears the method, amend this ADR and the test together.
