# YAMNet (LiteRT audio classifier): Apache 2.0 licence confirmed

- **Source:** [YAMNet on TensorFlow Hub](https://tfhub.dev/google/lite-model/yamnet/classification/tflite/1) (official Google model);
  [YAMNet GitHub repository](https://github.com/tensorflow/models/tree/master/research/audioset/yamnet) (Apache 2.0 header on all files);
  [TensorFlow Lite source](https://github.com/tensorflow/tensorflow/tree/master/tensorflow/lite) (Apache 2.0, includes YAMNet decoder).
- **What we took:** YAMNet is Google's pre-trained audio classifier (trained on AudioSet, 521 sound classes), distributed as a TFLite model and a Python reference implementation. All source code carries Apache 2.0 headers. The model weights (`lite-model/yamnet/classification/tflite/1`) are under the same Apache 2.0 licence as the code (confirmed by Google's model card and the repository's root LICENSE file). No separate attribution file or model-specific licence; standard Apache 2.0 applies.
- **Confidence:** Strong (official Google sources, Apache 2.0 header visible on all GitHub files, model card explicitly states the licence).
- **Drives:** #161 (which classifier an Android build should use for sound labels); choice between Apple's SNClassifySoundRequest (iOS only) and YAMNet (Android + iOS).
- **Public use:** Yes (Apache 2.0 is permissive and widely cited; standard attribution link suffices).
