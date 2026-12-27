# Mandarin on the live path: Seal's X-ASR vs Apple (#417)

Measured 2026-12-23 on the Mac mini with `scripts/system-replay` (the whole app pipeline at real-time pace: resampler,
recognizer, speaker labels, caption lines), on the same 300 FLEURS `cmn_hans_cn` test clips #385 scored engine-only.
Numbers: [`mandarin-live-vs-apple.json`](mandarin-live-vs-apple.json). Scoring: #385's CJK normaliser (`edacc_eval/cjk.py`:
NFKC, Traditional → Simplified, numerals, punctuation and spaces removed), character error rate (CER), paired bootstrap
95% intervals (seed 385).

| Engine, live path | CER (95% CI) |
|---|---|
| Seal's X-ASR zipformer, Core ML 6-bit (`speech-zh-xasr-pal6-v1`) | **5.2%** (4.1%–6.5%) |
| Apple SpeechAnalyzer zh-CN | 6.8% (5.6%–8.2%) |

- **Ours minus Apple: -1.6 points (95% CI -2.2 to -1.0).** Ours wins, so `CaptionEngineRouting.mandarinOnSeal` is on.
  `MandarinRoutingTests` reads this file: if a later run's interval goes above zero, the test fails until routing
  goes back to Apple.
- The live path costs ours 0.27 points against the same model on whole files (4.96% → 5.23%, CI +0.09 to +0.49),
  from cutting audio into windows.
- 300 clips, 210 distinct sentences, 10,383 reference characters; no fallbacks in either arm.
- Replayed before the two caption-line fixes in this PR (English word split, late last character); both change only
  spaces and line breaks, which the scoring removes, so the numbers stand.

6-bit, not 4-bit: #385 found the 6-bit build the more accurate (5.0% vs 6.8% Apple engine-only); the 4-bit choice is
still Gil's.
