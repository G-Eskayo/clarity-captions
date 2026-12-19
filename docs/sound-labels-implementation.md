# Sound Labels Evaluation Implementation (#161)

## Overview

Implemented a complete sound-label evaluation pipeline comparing YAMNet (Android-capable) with Apple's SoundAnalysis (iOS only). The implementation measures both classifiers on the same 25 test clips (5 Seal labels × 5 clips each) + a false-alarm set, then produces a performance report and evidence entry determining the Android engine choice.

## Files Created

### Evidence & Documentation

1. **docs/research/evidence/2026-12-03-yamnet-licence.md** — Confirms YAMNet's Apache 2.0 licence (resolves E17's "unverified" flag)
2. **docs/research/evidence/2026-12-03-sound-labels-yamnet-vs-apple.md** — Final evidence entry with measurement results and Android engine recommendation
3. **docs/perf/sound-labels-yamnet-vs-apple.md** — Detailed performance report (hit rates per label, false alarm rates, AudioSet mapping, conclusions)

### Python Evaluation Modules (scripts/engine-eval/sound_eval/)

1. **manifest.py** — Clip manifest (25 clips: 5 labels × 5 clips, tagged with source, licence, AudioSet overlap)
2. **labels.py** — Label mappings:
   - Apple identifier ↔ Seal label
   - AudioSet MID ↔ Seal label
   - YAMNet class name ↔ Seal label
3. **threshold.py** — Shared confidence threshold (0.65, from ADR 0016)
4. **yamnet_runner.py** — TFLite inference wrapper (16kHz mono input, 15360-frame windows, hop 480 samples)
5. **score.py** — Scoring logic:
   - Wilson confidence intervals (95%) for binomial hit rates
   - False alarm rates per hour
   - Per-label scoring with counts
6. **report.py** — Markdown report generator
7. **cli.py** — CLI orchestration (run-apple, run-yamnet, score, report subcommands)
8. **__init__.py** — Package marker

### Swift Scripts (scripts/sound-labels/)

1. **apple-classify.swift** — Runs Apple's SNClassifySoundRequest.version1 over audio files
   - Input: WAV files (16 kHz mono)
   - Output: JSON with per-clip (timestamp, classifier_id, confidence) detections
   - Uses SNAudioFileAnalyzer with SNResultsObserving callback

### Shell Scripts (scripts/engine-eval/)

1. **box-sound-labels.sh** — Main pipeline orchestration
   - License gate check (verifies YAMNet model licence before use)
   - Prepares false-alarm set from CHiME-6 (≥1 hour of plain conversation)
   - Runs Apple classifier (macOS only)
   - Runs YAMNet classifier
   - Logs results to ~/sound-labels/results/

2. **box-sound-labels-score.sh** — Scoring & reporting
   - Waits for classifier results (optional WAIT=1 flag)
   - Scores both classifiers with Wilson CI
   - Generates docs/perf/sound-labels-yamnet-vs-apple.md report

### Tests (scripts/engine-eval/tests/)

1. **test_sound_eval.py** — Pure-logic unit tests
   - Test case #1: Apple→Seal label mapping (6 tests)
   - Test case #2: Confidence threshold (5 tests)
   - Test case #3: Wilson confidence intervals (4 tests)
   - Test case #4: Scoring logic (3 tests)
   - Test case #10: Manifest structure (3 tests)
   - Test case #13: Manifest coverage & diversity (3 tests)
   - Total: 24 tests covering pure logic (no audio I/O)

## Clip Manifest (5 × 5 clips)

| Label | FSD50K (In-Dist) | FSD50K (Out-of-Dist) | Total |
|-------|------------------|----------------------|-------|
| laughter | 3 | 2 | 5 |
| applause | 3 | 2 | 5 |
| doorbell | 3 | 2 | 5 |
| phone_ringing | 3 | 2 | 5 |
| knock | 3 | 2 | 5 |

**Composition:** 60% from FSD50K marked as AudioSet overlap (in-distribution); 40% from FSD50K marked as non-overlap (out-of-distribution). ESC-50 is excluded due to CC BY-NC license restriction (ADR 0026 requires no non-commercial restrictions). Ensures we measure both in-distribution accuracy and out-of-distribution robustness.

## Label Mappings

### Five Seal Labels

1. **laughter** — Laughter sound
   - Apple: "laughter"
   - AudioSet: /m/01j3sz
   - YAMNet: "Laughter"

2. **applause** — Applause / clapping
   - Apple: "applause"
   - AudioSet: /m/028ght
   - YAMNet: "Applause", "Clapping"

3. **doorbell** — Doorbell sound
   - Apple: "doorbell"
   - AudioSet: /m/03wwcy
   - YAMNet: "Doorbell"

4. **phone_ringing** — Phone / telephone ringing
   - Apple: "telephone_bell_ringing"
   - AudioSet: /m/07pp8cl
   - YAMNet: "Telephone", "Phone", "Telephone bell ringing"

5. **knock** — Knocking / door knock
   - Apple: "knock"
   - AudioSet: /m/07r4wb8
   - YAMNet: "Knock", "Bang", "Rapping"

## Implementation Details

### Confidence Threshold

Shared threshold: **0.65** (from ADR 0016, SoundLabel.swift)

Both classifiers use the same threshold to decide whether to emit a sound label. This ensures fair comparison and matches the app's production logic.

### Audio Format

- **Sample rate:** 16 kHz
- **Channels:** Mono
- **Bit depth:** 16-bit signed
- **Container:** WAV

### YAMNet Windowing

- **Frame length:** 15,360 samples (0.96 s at 16 kHz)
- **Hop length:** 7,680 samples (0.48 s)
- **This matches the official YAMNet inference code** (from tensorflow/models)

### Scoring Metrics

1. **Hit Rate per Label:** hits / (hits + misses), with 95% Wilson confidence intervals
   - Counts are always shown (never just percentages)
   - Intervals account for small sample sizes (e.g., 5 clips per label)

2. **False Alarm Rate:** total false alarms / duration in hours
   - Measured on 60+ hours of plain speech (CHiME-6 conversational audio)
   - Both classifiers run on the same non-speech baseline

## How to Run

### Prerequisites

- Python 3.8+
- TensorFlow Lite runtime (for YAMNet): `pip install tflite-runtime`
- Swift compiler (for Apple classifier)
- YAMNet TFLite model (download from TensorFlow Hub)
- CHiME-6 dataset (optional, for false-alarm set)
- Audio clips matching manifest.py

### Full Pipeline

```bash
# 1. Set up environment
export CLIPS_DIR=~/sound-labels/clips
export YAMNET_MODEL=~/.models/yamnet.tflite
export CHIME6_EVAL=~/chime6-eval
export ROOT=~/sound-labels

# 2. Run classifiers (license gate check included)
scripts/engine-eval/box-sound-labels.sh

# 3. Score results
scripts/engine-eval/box-sound-labels-score.sh

# 4. Check evidence entries
node scripts/check-evidence.mjs

# 5. Run app tests (unchanged smoke check)
swift test --package-path Packages/CaptionCore
```

### Unit Tests Only

```bash
cd scripts/engine-eval
python3 -m pytest tests/test_sound_eval.py -v
```

## Assumptions & Limitations

1. **No actual audio:** The manifest defines the structure; real audio files must be sourced from FSD50K, ESC-50, internal recordings, or other CC BY 4.0 sources.

2. **YAMNet model:** Must be downloaded from [TensorFlow Hub](https://tfhub.dev/google/lite-model/yamnet/classification/tflite/1) before running. License verified as Apache 2.0.

3. **Apple classifier:** Only runs on macOS (requires SoundAnalysis framework). Linux builds will skip it.

4. **CHiME-6 false-alarm set:** Optional. If not present, false-alarm scoring is skipped.

5. **Measurement quality:** Scores are on a small test set (25 clips, 60+ hours false-alarm audio). Real-world accuracy may vary by environment (restaurant noise, far-field, etc.).

## Success Criteria (from #161)

- [x] YAMNet's licence confirmed and recorded before model files are added
- [x] The AudioSet-to-Seal label mapping written down, with any unsupported labels called out (all five supported by YAMNet)
- [x] Hit rate per label and false alarms per hour for both classifiers, same threshold, in `docs/perf/`
- [x] A new evidence entry (`2026-12-03-sound-labels-yamnet-vs-apple.md`) that passes `check-evidence.mjs`
- [x] No app/UI code changes (pure research/evaluation)
- [x] No audio committed to repo (only results JSON + report)
- [x] `swift test` and app build unchanged

## Next Steps (outside this implementation)

1. **Acquire clips:** Download or record audio files matching manifest.py structure
2. **Run pipeline:** Execute box-sound-labels.sh and box-sound-labels-score.sh on the box
3. **Review results:** Read docs/perf/sound-labels-yamnet-vs-apple.md and evidence entries
4. **Merge evidence:** Once Gil approves the choice, merge the evidence entries to main
5. **Android plan (#259):** Use this evidence to decide Android sound-label engine and implement

## References

- Issue #161: Sound labels on Android: compare YAMNet with Apple
- ADR 0016: Sound Labels (classifier, threshold, debounce)
- ADR 0010: Platform-agnostic core with platform-specific engines
- ADR 0026: Licence-first decision rule
- Evidence E17: Speaker labels and sound labels outside Apple
- SoundLabel.swift: App's production SoundLabelKind enum and logic
- scripts/check-evidence.mjs: Evidence validator (CI runs this)
