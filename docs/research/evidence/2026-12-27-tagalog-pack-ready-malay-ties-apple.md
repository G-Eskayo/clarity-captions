# Tagalog: NCSpeech holds 11% WER on held-out spontaneous speech; Malay: Scicom ties Apple

- **Sources:**
  - Our own measurement, [`docs/perf/malay-tagalog-results.md`](../../perf/malay-tagalog-results.md) (#427; method
    and reading in [`malay-tagalog-screen.md`](../../perf/malay-tagalog-screen.md)). M4 Mac mini, macOS 26.7.3.
  - The ONNX path: onnx-asr 0.13.0 and sherpa-onnx 1.13.8 on ONNX Runtime 1.32.0, CPU, 4 threads. Apple's
    `DictationTranscriber` ms-MY.
  - Test sets:
    - FLEURS test (`google/fleurs@70bb2e8`, CC BY 4.0), every digit-free clip: Malay 622, Tagalog 792.
    - Held-out Tagalog: Silencio Philippines Pack sample (`SilencioNetwork/tagalog-filipino-speech@9fd981c`, CC
      BY-NC 4.0, scoring only). 90 unscripted phone recordings from 16 speakers, cut at pauses into 1,135 segments.
      Published 2026-08-07, after NCSpeech's weights (2025-10-23).
  - Model cards and licences: NCSpeech `stt_tl_fastconformer_hybrid_large` (CC BY 4.0) and its OpenVoiceOS ONNX
    export; Scicom Tiny-Malaysian-STT-CTC (Apache-2.0).
- **What we took:**
  - **Tagalog:** NCSpeech's CTC head, int8 per-channel (175 MB), scores 11.1% WER on FLEURS and 11.2% on the held-out
    spontaneous speech. FLEURS is in its training data, but that doesn't flatter it. Omnilingual 300M scores 30.6%
    on the held-out set. Apple has no Tagalog engine on device.
  - **int8:** a plain per-tensor unsigned dynamic quantize breaks the NCSpeech transducer (50% WER); per-channel
    signed int8 keeps it (+1 point). A MatMul-only quantize leaves the convolutions in fp32, so the int8 build is
    175 to 190 MB, not the ≈120 MB guessed in wave 4.
  - **Malay:** Scicom v6 (42 MB) scores 14.1% against Apple's 13.7%. The paired gap is +0.4 points (95% CI −0.6 to
    +1.5): a tie. Its CER is lower than Apple's (4.2% vs 5.5%). Its streaming export loses by 4.3 points.
    Omnilingual loses by about 12.
- **Confidence:** Ours. Engine-only (not the app's live pipeline). The Tagalog held-out set is small (16 speakers,
  mostly men from Manila). Malay is read speech only: its held-out set (Revolab) is gated.
- **Drives:** a Tagalog pack for 1.1 (#345); a Malay beat-Apple fine-tune on Kaggle (ADR 0032 decision 3); the int8
  recipe for FastConformer packs.
- **Public use:** Careful. Cite as "on FLEURS read speech and a 16-speaker spontaneous sample", aggregate numbers
  only. Credit NCSpeech (CC BY) wherever the Tagalog model ships.
