# Mandarin on Seal's engine beats Apple's on the live path

- **Source:** our own measurement, `docs/perf/mandarin-live-vs-apple.md` (#417): 300 FLEURS Mandarin clips through
  the whole app pipeline (`scripts/system-replay`), X-ASR zipformer 6-bit vs Apple SpeechAnalyzer zh-CN.
- **What we took:** 5.2% vs 6.8% character errors, ours minus Apple -1.6 points (95% CI -2.2 to -1.0), so Mandarin
  (Simplified, mainland) captions on Seal's engine when its pack is on the device, Apple's otherwise.
- **Confidence:** Strong for read speech (paired bootstrap on 300 clips); untested on conversation and accents.
- **Drives:** `CaptionEngineRouting.mandarinOnSeal`, #417.
- **Public use:** Can be cited as "fewer errors than Apple's built-in Mandarin captions in our test on read speech".
