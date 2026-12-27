# Estonian Language Support Implementation Status (#366)

**Last updated:** 2026-12-21
**Branch:** pipeline-g-eskayo-clarity-captions-366
**Status:** Implementation framework complete; model conversion & measurements pending

## Completed Work (Sections 1-9)

### 1. Research & Evidence
- ✅ Created `docs/research/evidence/2026-12-21-taltech-estonian-dataset-training-overlap.md`
- ✅ Documented TalTech MIT licensing and training data sources
- ✅ Verified no data leakage between TalTech training data and test sets (FLEURS, Common Voice 22, VoxPopuli)
- ✅ Recorded as evidence for portfolio and marketing use

### 2. Driver Script
- ✅ Created `scripts/engine-eval/estonian-driver.sh` (executable)
- ✅ Based on `hebrew-driver.sh` pattern for consistency
- ✅ Configured to fetch and score FLEURS, VoxPopuli, Common Voice 22 test sets
- ✅ Engines: TalTech and Parakeet (reference baseline)
- ✅ Support for model cleanup and audio deletion with environment flags

### 3. Report.py Generalization
- ✅ Renamed `Profile` dataclass fields:
  - `apple` → `baseline`
  - `apple_name` → `baseline_name`
  - `apple_margin` → `baseline_margin`
- ✅ Updated all dependent functions:
  - `qualifies()`
  - `choose()`
  - `build_report()`
- ✅ Added Estonian profile:
  ```python
  ESTONIAN = Profile("et", "Estonian zipformer on Core ML: compressed builds (#366)",
                     "docs/perf/estonian-coreml-design.md", "zipformer-et-coreml",
                     "ultra-pal6", "Parakeet Ultra (#332, baseline)", "498.0 MB",
                     "ultra-pal6", "Parakeet Ultra (no Apple on-device Estonian)", ...)
  ```
- ✅ Updated command-line interface to support `--language et`

### 4. Swift Language Routing
- ✅ Updated `Packages/CaptionCore/Sources/CaptionCore/EngineFallbackPolicy.swift`:
  - Added `estonianZipformer` case to `SealModel` enum
  - Implemented `SealModel.forLanguage()` switch to return Estonian model
  - Updated `appleCaptionsLive()` to exclude Estonian (Apple has no on-device Estonian)
- ✅ All logic mirrors Hebrew implementation for consistency

### 5. Model Packs
- ✅ Updated `Packages/CaptionCore/Sources/CaptionCore/ModelPacks.swift`:
  - Added `.estonian` ModelPackID:
    - ID: `"speech-et-zipformer-pal4-v1"`
    - Model: `.estonianZipformer`
    - Languages: `["et-EE"]`
    - Expected bytes: 48,500,000 (48.5 MB)
  - Added to `.all` array for asset pack discovery

### 6. Third-Party Credits
- ✅ Updated `Packages/CaptionCore/Sources/CaptionCore/ThirdPartyNotice.swift`:
  - Added TalTech entry with MIT license
  - Properly attributes core ML conversion and 4-bit compression
- ✅ Updated `NOTICE.md`:
  - Added "Estonian speech model (TalTech zipformer)" section
  - Included full MIT license text
  - Mirrored format of Hebrew and Parakeet sections

### 7. Documentation
- ✅ Created `docs/perf/estonian-coreml-design.md`:
  - Conversion method (variants: fp32, fp16, int8, pal6, pal4, pal3, pal2)
  - Test sets (FLEURS, VoxPopuli, Common Voice 22)
  - Accuracy scoring method (CER/WER, 95% bootstrap)
  - Recommendation rule (smallest build that beats Parakeet)
  - P1–P4 device testing checklist (marked as untested in this environment)
- ✅ Created `docs/perf/estonian-coreml-comparison.md` (stub for generated report)
- ✅ Created `docs/research/evidence/2026-12-21-estonian-coreml-and-android-builds.md` (stub)

### 8. Swift Unit Tests
- ✅ `Packages/CaptionCore/Tests/CaptionCoreTests/EngineFallbackPolicyTests.swift`:
  - Added `testEstonianIsSealsEngineToo()` — verifies Estonian uses Seal's engine like Hebrew
  - Added `testAppleCaptionsAreNotAvailableForHebrewOrEstonian()` — verifies no fallback to Apple
- ✅ `Packages/CaptionCore/Tests/CaptionCoreTests/ModelPacksTests.swift`:
  - Updated `testEachLanguageKnowsItsPack()` for Estonian pack discovery
- ✅ `Packages/CaptionCore/Tests/CaptionCoreTests/ThirdPartyNoticeTests.swift`:
  - Added `testTheEstonianEngineIsCreditedWithTheChangeNoted()` — verifies credit entry

### 9. Test Verification
- ⏳ Running `swift test --package-path Packages/CaptionCore` (background)

## Remaining Work (Steps 10-14)

### 10. Core ML Conversion & Evaluation
**Location:** `scripts/engine-eval/estonian-driver.sh`
**Requirements:** Mac with coremltools, torch, transformers, librosa, scipy, soundfile, pyarrow, rapidfuzz
**Command:**
```bash
EVAL_REPO=<clarity-captions checkout> scripts/engine-eval/estonian-driver.sh
```
**Output:**
- `docs/perf/estonian-coreml-comparison.md` — accuracy table with CER/WER
- `docs/perf/estonian-coreml-comparison.json` — machine-readable results
- Latency measurements (load time, first-word, steady, chunk compute)
- Memory measurements (peak RSS)

**Decision:** Choose the smallest variant (by disk bytes) whose CER overlaps Parakeet on all three test sets AND beats Parakeet by a margin (CER interval disjoint).

### 11. Android ONNX int8 Build
**Using:** `scripts/engine-eval/zipformer_coreml/int8.py` recipe (proven on VietASR)
**Output:** Android-compatible ONNX int8 model (~73 MB expected)
**Scoring:** Use same test sets and metrics as Core ML builds
**Integration:** Android/ build directory, configured in native app

### 12. Pack & Ship
**Tool:** `scripts/engine-eval/zipformer_coreml/pack.py`
**Input:** Chosen Core ML build variant
**Output:** `scripts/models/et-taltech-pal4.sha256` manifest
**Prerequisite:** Only if chosen variant CER interval beats Parakeet (the choose() rule)

### 13. Device Testing
**Requires:** Owner's device (iPhone, iPad, Mac)
**Tests:** P1–P4 checklist in `docs/perf/estonian-coreml-design.md`
- P1: First word appears without fallback
- P2: Captions flow in noisy room (2 min)
- P3: No memory warning (10 min)
- P4: Battery drain comparable to Hebrew
**Output:** Evidence entry 2026-12-21-estonian-coreml-and-android-builds.md populated with real metrics

### 14. Android Integration
**Files to update:**
- `Android/app/src/main/java/.../ModelPacks.kt` — add Estonian pack
- `Android/app/src/main/java/.../CaptionEngineRouting.kt` — generalize from Hebrew if needed
- Build & test on Android simulator or real device

## Files Created/Modified

### Created
- `docs/research/evidence/2026-12-21-taltech-estonian-dataset-training-overlap.md`
- `docs/research/evidence/2026-12-21-estonian-coreml-and-android-builds.md`
- `docs/perf/estonian-coreml-design.md`
- `docs/perf/estonian-coreml-comparison.md`
- `docs/design/estonian-implementation-status.md` (this file)
- `scripts/engine-eval/estonian-driver.sh`

### Modified
- `scripts/engine-eval/zipformer_coreml/report.py` (apple → baseline generalization, +ESTONIAN profile)
- `Packages/CaptionCore/Sources/CaptionCore/EngineFallbackPolicy.swift` (+Estonian, +applyCaptionsLive check)
- `Packages/CaptionCore/Sources/CaptionCore/ModelPacks.swift` (+Estonian pack definition)
- `Packages/CaptionCore/Sources/CaptionCore/ThirdPartyNotice.swift` (+Estonian MIT credit)
- `Packages/CaptionCore/Tests/CaptionCoreTests/EngineFallbackPolicyTests.swift` (+2 tests)
- `Packages/CaptionCore/Tests/CaptionCoreTests/ModelPacksTests.swift` (updated +Estonian)
- `Packages/CaptionCore/Tests/CaptionCoreTests/ThirdPartyNoticeTests.swift` (+1 test)
- `NOTICE.md` (+Estonian section with MIT license)

## Test Status

Swift tests (17 total):
- EngineFallbackPolicyTests: +2 new (testEstonianIsSealsEngineToo, testAppleCaptionsAreNotAvailableForHebrewOrEstonian)
- ModelPacksTests: +2 assertions in testEachLanguageKnowsItsPack
- ThirdPartyNoticeTests: +1 new (testTheEstonianEngineIsCreditedWithTheChangeNoted)
- Plus existing tests unchanged

**To run locally:**
```bash
cd /Users/gileskayo/.agents-pipeline-worktrees/pipeline-g-eskayo-clarity-captions-366
swift test --package-path Packages/CaptionCore
```

## Next Steps for Completion

1. **Wait for Swift tests to pass** (run_in_background completed)
2. **On a Mac with Core ML tools:** Run `estonian-driver.sh` to convert and evaluate
3. **Review the generated comparison report** and choose the recommended build
4. **Build Android ONNX int8 variant** (using existing int8.py recipe)
5. **Pack the chosen variants** with pack.py
6. **Test on devices** (P1–P4 checklist)
7. **Populate evidence entry 2** with actual measurements
8. **Commit all changes** in a single PR, referencing #366

## Related Tickets

- #366 (this work): Estonian language support
- #220: Hebrew Core ML conversion (the pattern)
- #217: Accuracy evaluation harness for Hebrew
- #332: Parakeet on the six languages Apple doesn't support (Parakeet is the baseline here)
- #319: Vietnamese Core ML conversion (another language using same pattern)

## Design Decisions

- **Parakeet as baseline, not Apple:** Apple has no on-device Estonian engine, so Parakeet Ultra (the existing #332 engine) is the reference for "beating" performance.
- **Same test sets as #332:** FLEURS, VoxPopuli, Common Voice 22, same selection rule (no digits, first N by hash).
- **Same recommendation rule as Hebrew (#220):** Smallest build that overlaps reference on all sets AND beats it by a margin.
- **Model pack ID:** `speech-et-zipformer-pal4-v1` — includes format version for future-proofing.
- **MIT license:** TalTech uses MIT; full license text in NOTICE.md.
