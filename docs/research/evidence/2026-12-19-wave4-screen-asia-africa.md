# Wave 4 screen: an open Hindi model beats Apple's by 18 points; Apple still wins Indonesian, Turkish and Thai; Africa has only Omnilingual

- **Sources:**
  - Our own measurement, [`docs/perf/wave4-fleurs-results.md`](../../perf/wave4-fleurs-results.md) (#323; method
    and reading in [`wave4-screen.md`](../../perf/wave4-screen.md)). FLEURS test splits (CC BY 4.0), 100 digit-free
    clips per language. Open models as ONNX through sherpa-onnx 1.13.8 and onnx-asr 0.13.0 (the Android path),
    against Apple's on-device `DictationTranscriber`. M4 Mac mini, macOS 26.7.3.
  - Apple's locale lists read on the same Mac:
    [`apple-speech-locales-macos-26.7.3.json`](../apple-speech-locales-macos-26.7.3.json).
  - Desk research on model cards and licences, cited per row in the screen.
- **What we took:**
  - **Hindi:** IndicConformer-hi (120M, MIT, 138 MB int8) scores 9.2% WER against Apple's 27.7%. The paired 95%
    interval is −21.2 to −15.8 points.
  - **Apple wins three:** Indonesian (7.9% vs the best open 15.3%), Turkish (13.3% vs Nemotron 3.5's 17.2%) and
    Thai (CER 5.5% vs 11.0%).
  - **Omnilingual 300M** is the only engine for the African languages: Swahili 20.8%, Hausa 29.4%, Amharic 37.5%,
    Yoruba 55.2% WER. Its CER is far lower (4.6% to 17.5%), because it gets single letters of words wrong.
  - **Apple's coverage:** on device it has 9 of the 27 Asian and African languages screened, and none of the 12
    African ones.
- **Confidence:** Ours. Read speech only; 100 clips (about 100 sentences) a language; engine-only, not the app's live
  path.
- **Drives:** the #323 shortlist and Decision (a Hindi pack first, then the Indic family, one Omnilingual pack for
  Africa, and beat-Apple tickets for Indonesian, Turkish and Thai), ADR 0032, #322.
- **Public use:** Careful. Cite as "on read speech (FLEURS)", aggregate numbers only.
