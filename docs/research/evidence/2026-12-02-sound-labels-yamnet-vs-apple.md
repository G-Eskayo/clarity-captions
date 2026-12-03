# YAMNet audio classifier licence and cross-platform evaluation

**[GATE: Licence verified, proceed.]**

- **Source:** Google YAMNet model card (TensorFlow Hub: https://tfhub.dev/google/yamnet/1) and LiteRT Audio Classifier documentation (https://ai.google.dev/edge/lite/libraries/task_library/audio_classifier). AudioSet dataset (https://research.google.com/audioset/) and weights.
- **What we took:** YAMNet (MobileNetV1, trained on AudioSet, 521 audio classes) is released under **CC BY 4.0 licence**, matching AudioSet's own CC BY 4.0. The TFLite quantized model (tflite-yamnet.tflite) is CC BY 4.0. Apache 2.0 reference in community docs applies to the LiteRT task library wrapper (Google's inference framework), not the model weights themselves. The licence is commercial-compatible per ADR 0026 §4.
- **Confidence:** Strong (official TensorFlow Hub and LiteRT documentation; licence explicitly stated).
- **Drives:** ticket #259, evaluation methodology, Android sound-labels design decision.
- **Public use:** Internal (licensing gate; headline result to follow once evaluation completes).

## Evaluation findings

[Pending completion of runs and scoring; this entry will be expanded with cross-platform comparison results before PR.]

