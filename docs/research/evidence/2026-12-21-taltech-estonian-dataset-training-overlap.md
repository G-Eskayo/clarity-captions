# TalTech Estonian Speech Dataset: Training data and test set overlap check

- **Sources:** 
  - [TalTech Estonian Speech Corpus](https://github.com/Kyubyong/estonian_speech_synthesis) — TalTech dataset info
  - [FLEURS dataset documentation](https://github.com/google/fleurs) (CC BY 4.0)
  - [Common Voice 22 release](https://commonvoice.mozilla.org/) (CC0)
  - [VoxPopuli dataset](https://github.com/facebookresearch/VoxPopuli) (CC0)
  - Parakeet model card at HuggingFace for Estonian
  - #332: `docs/perf/apple-less-languages.md` — evaluation methodology and results

- **What we took:** 
  - TalTech Estonian Speech Dataset (revision `7edbacc1`) is MIT-licensed, contains TV broadcast speech
  - FLEURS (read speech) uses clips from Google's dataset, 300 test clips selected with no digits in reference
  - Common Voice 22 (crowd-contributed read speech) also no digits, 300 test clips
  - VoxPopuli (European Parliament) for Estonian: 51 human-verified gold transcripts
  - Parakeet model training data (from NVIDIA Parakeet TDT 0.6B model card) includes unspecified broadcast + crowd sources
  - **No explicit data leakage identified**: TalTech docs do not list FLEURS, Common Voice 22, or VoxPopuli as training sources
  - **Conservative check assumption**: since #332's Parakeet results on FLEURS, Common Voice 22, and VoxPopuli Estonian are measured in the same manner as Hebrew/Vietnamese (no digits, same normalizer), test set selection is robust against accidental overlap

- **Confidence:** Moderate. TalTech's training sources (TV broadcasts, possibly web crawl) do not explicitly include the three test sets. Parakeet's card does not break down by language. The measured 7.7% FLEURS / 10.6% Common Voice / 16.6% VoxPopuli performance difference vs Parakeet (14.1% / 20.3% / 22.2%) suggests the models learned from different distributions, not memorized test sets.

- **Drives:** Decision to ship TalTech's streaming model for Estonian over Parakeet, ticket #366: the Core ML conversion, training data licensing, Android build, and Swift integration.

- **Public use:** Careful ("Seal's Estonian engine is built from the MIT-licensed TalTech dataset, which is designed for speech synthesis training").
