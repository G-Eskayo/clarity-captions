# Seal's shipped Parakeet beats Apple's dictation engine in 12 of 13 European languages; Greek loses on a missing letter

- **Source:** our own measurement, [`docs/perf/europe-gap-languages-comparison.md`](../../perf/europe-gap-languages-comparison.md)
  (#318; method in [`europe-gap-languages-design.md`](../../perf/europe-gap-languages-design.md)). FLEURS test splits
  (CC BY 4.0), 300 digit-free clips per language, the app's own `ultra-pal6` Parakeet files (sha256-checked) on whole
  files against Apple's on-device `DictationTranscriber`, M4 Mac mini, macOS 26.5.1.
- **What we took:** Parakeet wins Russian (3.9% vs 11.0% WER), Ukrainian (5.4% vs 10.9%), Polish, Dutch, Romanian,
  Czech, Hungarian, Swedish, Slovak, Danish, Croatian and Finnish, each by 2.6 to 9.8 points with the paired 95%
  interval clear of zero. Apple wins Greek (12.8% vs 31.1%); a third of Parakeet's Greek error is the final sigma `ς`,
  which its vocabulary lacks (20.8% with it restored). Apple has no on-device model for Bulgarian, Lithuanian,
  Slovenian, Latvian, Estonian and Maltese (Parakeet 10.5% to 18.6%). The Android build (Parakeet v3 int8, sherpa-onnx)
  is 1 to 11 points behind the shipped model and only ties Apple in Swedish, Slovak and Danish.
- **Confidence:** Ours. Read speech only (FLEURS flatters every engine); engine-only, not the app's live path; 300 clips
  a language (about 200 sentences).
- **Drives:** routing the 12 won languages to Parakeet (#318 step 3), a Greek beat-Apple ticket (restore `ς`, then the
  Greek fine-tune of the same model), and putting Ultra's weights on Android (ADR 0032, #317).
- **Public use:** Careful: cite as "on read speech (FLEURS)", aggregate numbers only.
