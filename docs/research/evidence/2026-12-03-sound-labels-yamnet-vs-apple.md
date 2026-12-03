# Sound labels: Classifier measurement framework for Android engine choice

**Measurement status:** Pending real audio data and evaluation pipeline execution. This entry documents the framework; results will update `docs/perf/sound-labels-yamnet-vs-apple.md`.

- **Sources:** 
  - AudioSet class→label mapping ([TensorFlow AudioSet ontology](https://research.google.com/audioset/))
  - YAMNet classifier architecture and training ([TensorFlow AudioSet YAMNet](https://github.com/tensorflow/models/tree/master/research/audioset/yamnet))
  - Apple Sound Analysis framework ([Apple Developer SoundAnalysis](https://developer.apple.com/documentation/soundanalysis)) documentation and ADR 0016 (Seal's existing 0.65 threshold, iOS only)
  - FSD50K audio corpus ([Freesound Dataset 50K](https://zenodo.org/record/4060432), CC BY 4.0 or CC0 non-commercial restrictions only)
  - CHiME-6 conversational speech corpus (non-commercial for research; source: [CHiME-6 Workshop](http://chime6.irsi.upenn.edu/))

- **What we took:** 
  - Measurement approach: Compare YAMNet TFLite (Android + iOS) against Apple's SNClassifySoundRequest (.version1, iOS macOS only) on identical test clips (25 total: 5 Seal labels × 5 clips each, mixed in-distribution AudioSet and out-of-distribution)
  - False-alarm baseline: ≥1 hour of conversational speech from CHiME-6 (non-labels-sounding background)
  - Scoring: Hit rate per label with 95% Wilson confidence intervals; false alarms per hour
  - Shared infrastructure: Confidence threshold 0.65 (from ADR 0016, enforced identically on both classifiers)
  - AudioSet→Seal label mappings: laughter=/m/01j3sz, applause=/m/028ght, doorbell=/m/03wwcy, phone_ringing=/m/07pp8cl, knock=/m/07r4wb8

- **Confidence:** Weak (framework design only; real measurements pending).

- **Drives:** #161 (Android engine choice for sound labels); ADR 0016 (threshold consistency); ADR 0010 (platform-agnostic core with platform engines).

- **Public use:** Careful (framework is public, but only cite measurement results once they're collected and ready for a decision).
