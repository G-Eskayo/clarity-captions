# Sound labels: YAMNet vs Apple evaluation

Cross-platform audio classifier comparison for Seal Speak sound labels (#259).

## Setup

```bash
python scripts/engine-eval/sound_labels/build.py
```

Downloads ~100 Freesound clips (CC0 / CC BY licensed, one per label per source, URL + licence recorded) plus EdAcc conversational audio (pre-downloaded, licence checked at E9: CC BY-SA).

Clips are cached at `~/Library/Caches/seal-sound-labels/set/` and never committed.

## Run

```bash
bash scripts/engine-eval/sound_labels/run.sh
```

Builds manifest, runs both engines, scores results:

- Apple runner: `Packages/EngineEval` → `engine-eval sounds` subcommand
- YAMNet runner: `scripts/engine-eval/sound_labels/yamnet.py` via LiteRT task library
- Scorer: `scripts/engine-eval/sound_labels/score.py`

Outputs:
- `docs/perf/sound-labels-yamnet-vs-apple.md` (human-readable report)
- Raw JSON results in the same directory

## Methodology

**Clip sourcing:** Freesound (CC0 / CC BY only; AudioSet excluded). ≥10 clips per label (laughter, applause, doorbell, phone ringing, knock).

**False alarms:** EdAcc conversational audio (1+ hour). Laughter rule: a `laughter` event is a hit if its window falls within ±2 s of a real `<laugh>` tag; otherwise false alarm. Other labels firing = false alarms.

**Windowing:** per-clip scoring (did the label clear threshold anywhere in the clip). Apple's internal window is undocumented; YAMNet's is fixed 0.96 s / 0.48 s hop. Each engine reports its actual window in results.

**Threshold:** 0.65 (same as `SoundLabelDetector` in production).

## Tests

```bash
swift test --package-path Packages/EngineEval
python -m pytest scripts/engine-eval/tests/test_sound_labels.py
```

16 test cases covering clip sourcing validation, scoring edge cases, engine failures, and manifest integrity.
