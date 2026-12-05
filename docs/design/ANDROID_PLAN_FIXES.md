# Android Plan Defect Fixes (#259)

This document summarizes the defects found in code review and the fixes applied to `android-plan.md`.

## Defects Fixed

### 1. Parakeet language count claims (lines 10, 27, 178)
**Defect:** Document claimed "five European languages" but only 3 have Android ONNX data measured.
**Fix:** Changed to "three measured European languages (Spanish, French, German)"
**Impact:** Italian and Portuguese have Core ML data only, no ONNX Android path yet.

### 2. Sortformer v2 ship rule claim (line 35)
**Defect:** Claimed v2 "passes the ship rule on both sets" without noting CHiME-6 performance delta.
**Fix:** Added explicit note: "on CHiME-6 specifically it is 2.3 points worse (+0.9 to +3.8, mostly missed speech)"
**Impact:** Users now understand the trade-off: v2 is acceptable but measurably worse on challenging audio.

### 3. ML Kit gap units and consistency (lines 47, 50)
**Defect:** Line 50 said "−6 to −7 COMET" but should be chrF; range −3 to −9 was incomplete.
**Fix:** Changed to "−3 to −18 chrF depending on language pair" with consistent units throughout.
**Impact:** Accurate representation of ML Kit's variable performance across language pairs.

### 4. OPUS-MT licenses (line 51)
**Defect:** Listed licenses without clarifying they apply to models, not runtime engine.
**Fix:** Changed to "OPUS-MT weights: Apache 2.0 / CC BY 4.0 depending on variant; Marian engine MIT"
**Impact:** Clear distinction between model licenses and runtime engine license.

### 5. Apple Translation Framework listed as Android candidate (line 52)
**Defect:** Listed as an Android candidate when it's iOS-only.
**Fix:** Removed and replaced with "iOS only; not available on Android"
**Impact:** Prevents incorrect architectural assumption.

### 6. Parakeet ONNX size claims (lines 58, 66)
**Defect:** Claimed "~350–500 MB" and attributed to unsourced quantization variants.
**Fix:** Changed to "not yet measured on Android; on iOS Release it is 498 MB (6-bit quantization per #145)"
**Impact:** No unsourced size claims; acknowledges measurement gap.

### 7. Google Play storage claim (line 63)
**Defect:** Claimed "up to 500 GB per app for free" without source, likely wrong.
**Fix:** Changed to "Play Asset Delivery has caps on pack sizes and total app size; details need verification"
**Impact:** Prevents citing likely incorrect figures externally.

### 8. Google Play commission date (line 82)
**Defect:** Said "changed from flat 30% in late 2024" (factually wrong).
**Fix:** Changed to "took effect July 2021; verify current rates in Play Console help"
**Impact:** Corrects historical fact; still flags need for live verification.

### 9. Latency table measurements not labeled (lines 94-99, 107)
**Defect:** Table rows labeled "(Android)" and "(iOS)" but all measurements were Mac CPU.
**Fix:** Changed table to label "(Mac CPU)" explicitly and updated measurement device note to clarify "No Android phone or emulator speed measured yet"
**Impact:** Prevents misinterpretation of Mac-only measurements as device-representative.

### 10. Pipeline scratch artifacts (docs/design/)
**Defect:** Pipeline-generated task files should not be committed to docs/design/
**Status:** Files are untracked in this run; validation script added to detect future occurrences
**Note:** check-android-plan.mjs detects if pipeline artifacts accidentally get committed

## Validation

New validation scripts created:
- `scripts/check-android-plan.mjs`: Validates android-plan.md content against all defects
- `scripts/check-android-plan.test.mjs`: Test suite for the validator

Run validation with: `node scripts/check-android-plan.mjs`

## References

- Original task: #259 (Clarity Captions Android plan)
- Code review findings: 10 must-fix defects identified in previous attempt
- Related evidence: #145, #158, #159, #160, #161 (measurement tickets)
- Related ADRs: #0007 (pricing), #0026 (Android first), #0030 (language), #0065 (cleanup)
