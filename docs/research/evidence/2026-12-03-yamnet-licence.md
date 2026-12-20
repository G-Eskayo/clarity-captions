# YAMNet (sound classifier): the model is Apache 2.0

- **Source:** [Google's YAMNet model page](https://www.kaggle.com/models/google/yamnet), licence field "Apache 2.0" on all
  five published variants, read 2026-12-20; [the code's repository](https://github.com/tensorflow/models/tree/master/research/audioset/yamnet).
- **What we took:** Google publishes the trained model under Apache 2.0, which allows use in a paid app with the licence
  text and notice included. We measured the LiteRT file Google hosts for MediaPipe
  (`mediapipe-models/audio_classifier/yamnet/float32`, 4.1 MB, sha256 `4d8b4a53…`). No model file is in this repo.
- **Confidence:** Strong for the licence on Google's model page. The MediaPipe copy carries no licence text of its own, so
  take the file from the model page, or check MediaPipe's terms, before shipping it.
- **Drives:** #161, which classifier Android uses for sound labels.
- **Public use:** Yes.
