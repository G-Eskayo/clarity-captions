# Seal's shipped Parakeet captions Serbian as Croatian at 19% WER, better than Apple's Croatian; a Serbian fine-tune halves it

- **Source:** our own measurement, [`docs/perf/serbian-asr-comparison.md`](../../perf/serbian-asr-comparison.md)
  (#204; method in [`serbian-asr-design.md`](../../perf/serbian-asr-design.md)). FLEURS sr_rs test split (CC BY 4.0),
  300 digit-free clips, scored script-independently (both sides transliterated to Latin), M4 Mac mini, whole files.
  Model cards and licences on Hugging Face, read 2026-12-19: `Sagicc/whisper-large-v3-sr-onnx` (MIT),
  `csukuangfj/sherpa-onnx-whisper-turbo`, `Sporer/sherpa-onnx-stt-hr-fastconformer-hybrid-large-pc-int8` (CC BY 4.0),
  `OpenVoiceOS-Model-Exports/wav2vec2-xls-r-juznevesti-sr-onnx` (licence unspecified), `nvidia/nemotron-3.5-asr-
  streaming-0.6b` (OpenMDW 1.1, no Serbian), `classla/ParlaSpeech-RS` (CC BY 4.0).
- **What we took:** the shipped `ultra-pal6` Parakeet, with no Serbian of its own, scores 19.0% WER / 4.7% CER on
  Serbian, 4.7 points better than Apple's on-device Croatian dictation (23.6%) and level with NVIDIA's Croatian-only
  FastConformer (19.6%). A tenth of its errors are Croatian spellings of the yat (`mjesto` for `mesto`), and it drifts
  into Slovenian on some clips. Whisper large-v3-turbo scores 15.7%; Sagicc's Serbian fine-tune of Whisper large-v3
  9.1% (100 clips; trained on FLEURS sr train, so in-domain). Both are 1 to 1.5 GB and not streaming. ParlaSpeech-RS,
  277,764 segments of the Serbian parliament, is CC BY 4.0.
- **Confidence:** Ours. Read speech only; engine-only, not the app's live path; the Whisper fine-tune row is 100 clips
  and in-domain.
- **Drives:** Serbian v1 on the shipped Parakeet plus `SerbianScript` (Latin or Cyrillic); a Parakeet fine-tune on
  ParlaSpeech-RS + FLEURS sr train as the Serbian language pack (#204 step 2, #221).
- **Public use:** Careful: "on read speech (FLEURS)", aggregate numbers only.
