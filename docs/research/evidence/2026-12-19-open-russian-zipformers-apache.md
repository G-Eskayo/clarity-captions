# Small open Russian zipformers exist under Apache-2.0, in the shape our converter handles

- **Source:** Hugging Face model cards and file lists, read 2026-12-19 (nothing downloaded or run):
  [alphacep/vosk-model-ru](https://huggingface.co/alphacep/vosk-model-ru) `df6a54a4`,
  [alphacep/vosk-model-small-ru](https://huggingface.co/alphacep/vosk-model-small-ru) `4d68c401`,
  [alphacep/vosk-model-small-streaming-ru](https://huggingface.co/alphacep/vosk-model-small-streaming-ru) `e18123ee`,
  [ai-sage/GigaAM-v3](https://huggingface.co/ai-sage/GigaAM-v3) `ec1dc1f0`.
- **What we took:** the three Vosk models are Zipformer2, `license: apache-2.0`. Encoder sizes fp32 / int8: big
  261.1 / 70.9 MB, small 90.3 / 25.1 MB, small streaming 91.0 / 26.2 MB. The cards report Common Voice ru WER of 6.1%,
  9.8% and 11.3%. GigaAM-v3 (220–240M parameters) is `license: mit`.
- **Confidence:** Strong for licence tags and sizes. Weak for accuracy: the cards' own scores, on a different test set
  and normaliser from ours, so they can't be compared with Parakeet's 3.9% on FLEURS. The Vosk cards don't name their
  training data ("Russian data"), which must be looked into before shipping.
- **Drives:** `docs/design/cross-device-backend.md` §8.5 (score these before training anything).
- **Public use:** Citable for licence and size; not for a comparison with Parakeet.
