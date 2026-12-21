# Nine hours of Vietnamese fine-tuning beats the stock model on new speakers too, but only ties Apple there

- **Source:** our own measurement, `docs/perf/vietnamese-finetune-results.md` (#319): 857 FLEURS vi_vn test clips and 760
  VIVOS test clips (19 speakers), the #319 normaliser, paired 95% bootstrap over sentences (FLEURS) or speakers (VIVOS),
  M4 Mac mini, 2026-12-20. Apple is `DictationTranscriber` vi-VN on macOS 26.7.3 (FLEURS) and 26.7.4 (VIVOS).
- **What we took:** fine-tuning VietASR (Apache-2.0) on FLEURS train, 39.7 MB at 4 bits. Word error rate on FLEURS 5.6%
  against stock 8.2% and Apple 9.4%; on VIVOS 5.9% against stock 6.6% and Apple 6.2%. Minus stock on VIVOS −0.8 (−1.2 to
  −0.3); minus Apple on VIVOS −0.3 (−1.1 to +0.3), a tie. gipformer is still ahead on VIVOS at 4.6%. A gain measured
  only on the training domain overstated the real one about threefold.
- **Confidence:** Strong that it beats stock on read speech. Moderate on VIVOS rankings: 19 speakers, and the base models
  may have trained on it. Untested on conversation.
- **Drives:** which weights Seal's Vietnamese pack uses, and testing every later fine-tune outside its training domain.
- **Public use:** Citable as our own measurement. Don't claim it beats Apple in Vietnamese without naming FLEURS.
