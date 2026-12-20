# ONNX Runtime + sherpa-onnx add about 16 MB to an iOS app, linked and stripped

- **Source:** our own measurement, 2026-12-19, on the M4 Mac mini (Xcode, iPhoneOS 26.5 SDK). The sherpa-onnx
  release [v1.12.35 `sherpa-onnx-v1.12.35-ios-no-tts.tar.bz2`](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v1.12.35)
  (the last release with an iOS build; it carries ONNX Runtime 1.17.1 with the Core ML execution provider). A
  minimal arm64 C program that creates a streaming recognizer, an offline recognizer and an offline speaker
  diarization pipeline, linked against `sherpa-onnx.a` and `onnxruntime.a` with `-Os -Wl,-dead_strip`, `-lc++`,
  Foundation and CoreML, then `strip -x`. An empty program is 33 KB the same way.
- **What we took:** 16.1 MB on disk linked and stripped (the static libraries are 78.4 MB, but that is not what an
  app pays); 5.8 MB after `zip -9`, the download estimate `docs/perf/install-size-2026-10-29.md` uses. About +61% on
  today's 26.4 MB of non-model app. A minimal ONNX Runtime build with only our operators would be smaller: not built.
- **Confidence:** Strong for this build and this release; Moderate for a real app (Swift wrappers, a newer ONNX
  Runtime and App Store encryption shift it a little).
- **Drives:** ADR 0033 (Core ML only on Apple devices; the iPhone app doesn't carry ONNX Runtime unless a model can't
  convert), `docs/design/cross-device-backend.md` §6.1.
- **Public use:** Citable (our own measurement, method above).
