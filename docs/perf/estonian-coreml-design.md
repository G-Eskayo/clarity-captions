# Estonian Core ML conversion: design and test method (#366)

## Background

The TalTech streaming zipformer for Estonian (#366 spike result, `docs/perf/apple-less-languages.md`) needs measurement on the same axes as Hebrew (#220, #217): Core ML build variants, their accuracy on three test sets (FLEURS, Common Voice 22, VoxPopuli), and their memory/latency on the Mac. This doc records the method and what could not be tested in this environment.

## Conversion method

Base: TalTech streaming model at pinned revision `7edbacc1`, the ONNX export.
Conversion: `zipformer_coreml.convert` with variants fp32, fp16, int8, pal6, pal4, pal3, pal2.
Reference baseline: Parakeet Ultra 6-bit (the existing #332 engine for Estonian, since Apple has no on-device Estonian).

## Test sets

Same as #332 (`docs/perf/apple-less-languages.md`):

- **FLEURS et** (read speech): 300 clips, CC BY 4.0
- **VoxPopuli et** (parliament speech): 51 clips with human gold transcripts, CC0
- **Common Voice 22 et** (crowd): 300 clips, CC0

Same normalizer and selection rule (#318: no digits, first N by clip-id hash) as #332.

## Accuracy scoring method

#217 method: Character Error Rate (CER) and Word Error Rate (WER), 95% bootstrap by speaker (or by sentence on FLEURS, which has no speaker IDs). Loose normalization (accents stripped) for WER, strict (preserving form) for CER.

## Recommendation rule

**The smallest build variant whose CER interval on all three test sets:**
1. Overlaps the Parakeet reference's interval (meaning the difference is not statistically significant)
2. Has an upper bound that beats Parakeet's lower bound (the intervals are disjoint, Parakeet is worse)

Same as #220's Hebrew rule (owner, 2026-10-30). The TalTech baseline here is Parakeet, not Apple (Apple has no on-device Estonian).

## What was measured (Mac mini M4, macOS 26.5.1)

Latency and memory:
- Load time (seconds to open the model)
- First-word latency (median and p95, seconds from Start until first word appears)
- Steady latency (median and p95 for the second through tenth word)
- Chunk compute time (1.28-second window; median, p95; faster-than-realtime multiple)
- Peak RSS memory

**None of these were measured in this environment.** The build steps (convert, score) can run on any machine with the eval dependencies; the latency numbers come from #217's harness on each built variant on the Mac. All Core ML loads and latency runs happen locally (no cloud).

## What needs to happen on the owner's device (iPhone, iPad, Mac app)

**P1 — the first word appears without fallback**
- After tapping Start, before saying anything: "listening" state.
- Say a short phrase naturally (5–10 seconds).
- Expected: first word caption in under 2 seconds of your mouth moving, no fallback to Apple.
- Measure: does the word appear? If yes, **pass**. If the app falls back to Apple, record the reason (memory warning, model load failure, thermal).

**P2 — captions keep flowing**
- In a noisy room (a restaurant, street, radio in background), speak normally for two minutes without pausing.
- Expected: captions keep up, no fallback mid-conversation, one line visible at a time (not stacked), all words included.
- Measure: do you see three or more caption lines before the first word of the fourth line appears? If yes, **pass**. If the app falls back to Apple mid-way, record the reason.

**P3 — no memory warning during ten minutes of captions**
- In the same room (or any room you use it in), caption for ten minutes.
- Expected: no memory warning alert, no fallback.
- Measure: did the app stay on Seal's engine the whole time? If yes, **pass**. If you got a memory warning or saw "App unavailable" or fell back to Apple, record the time and reason.

**P4 — battery use in line with Hebrew**
- Same test as P3, but measure battery drain.
- Expected: ballpark the same per-minute drain as Hebrew captioning (the diarizer and display cost the same; only the ASR model differs).
- Measure: before you start, note your battery percentage. After ten minutes, note it again. Compare against Hebrew if you have a recent measurement.

## Related

- #220: Hebrew Core ML conversion (the method this design parallels)
- #217: accuracy evaluation harness for Hebrew
- #332: Parakeet on the six languages Apple doesn't support (the baseline here)
- docs/perf/hebrew-coreml-design.md: the Hebrew design doc
