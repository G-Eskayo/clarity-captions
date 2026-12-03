# Sound Labels: YAMNet vs Apple SoundAnalysis — Measurement Results

**Status:** Framework complete; awaiting measurement results.

This report will contain classifier comparison results once audio clips are acquired and the evaluation pipeline (`scripts/engine-eval/box-sound-labels.sh` → `box-sound-labels-score.sh`) has run.

## Setup (Framework)

- **Confidence threshold:** 0.65 (from ADR 0016) — applied identically to both classifiers
- **Classifiers:**
  - **Apple:** `SNClassifySoundRequest(.version1)` (macOS and iOS only)
  - **YAMNet:** TensorFlow Lite audio classifier (trained on AudioSet, 521 classes; works on Android and iOS)
- **Test set:** Clips from FSD50K (CC BY 4.0 or CC0 licenses only, excluding non-commercial)
  - 25 clips total: 5 Seal labels × 5 clips each
  - Mix of in-distribution (AudioSet, ~60%) and out-of-distribution (~40%) for robustness measurement
- **False-alarm set:** ≥1 hour of plain conversation (non-speech) from CHiME-6

## Hit Rate per Label (Framework)

When measurements complete, this table will show:

| Label | Apple Hit Rate | Apple Hits | Apple Misses | YAMNet Hit Rate | YAMNet Hits | YAMNet Misses | YAMNet Can Produce |
|-------|---|---|---|---|---|---|---|
| laughter | (measured) | — | — | (measured) | — | — | ✓ |
| applause | (measured) | — | — | (measured) | — | — | ✓ |
| doorbell | (measured) | — | — | (measured) | — | — | ✓ |
| phone_ringing | (measured) | — | — | (measured) | — | — | ✓ |
| knock | (measured) | — | — | (measured) | — | — | ✓ |

Scores: hits / (hits + misses), with 95% Wilson confidence intervals. Higher is better.

## False Alarm Rate (Framework)

When measurements complete, false alarm rates (detections on non-speech audio):

| Classifier | Total False Alarms | Test Duration | Per Hour |
|---|---|---|---|
| Apple | (measured) | ≥1 h | (measured) |
| YAMNet | (measured) | ≥1 h | (measured) |

## AudioSet Mapping

YAMNet trained on AudioSet. The following AudioSet classes map to Seal labels:

| Seal Label | AudioSet MID | YAMNet Class(es) |
|---|---|---|
| laughter | /m/01j3sz | Laughter |
| applause | /m/028ght | Applause, Clapping |
| doorbell | /m/03wwcy | Doorbell |
| phone_ringing | /m/07pp8cl | Telephone bell ringing |
| knock | /m/07r4wb8 | Knock |

## To Complete This Evaluation

1. **Acquire clips** matching `scripts/engine-eval/sound_eval/manifest.py` structure
   - FSD50K clips (CC BY 4.0 or CC0, no NC restrictions)
   
2. **Prepare false-alarm set** (≥1 hour of plain conversational speech from CHiME-6)
   - Use `scripts/engine-eval/chime6-cut.py` to extract windows

3. **Run classifiers**
   - Execute `scripts/engine-eval/box-sound-labels.sh` to invoke both classifiers

4. **Score and report**
   - Run `scripts/engine-eval/box-sound-labels-score.sh` to generate final results
   - Results populate this report and feed into decision for #161

## Conclusion (Pending Measurement)

Android engine choice for sound labels depends on measured accuracy trade-off. Preliminary design expects:
- **For Android:** YAMNet is the only option (Apple's SNClassifySoundRequest doesn't exist on Android)
- **For parity:** iOS continues using Apple's SNClassifySoundRequest (unchanged from ADR 0016)
- **Decision framework:** See ADR 0016 and ADR 0010 (platform-agnostic core with platform-specific engines)
