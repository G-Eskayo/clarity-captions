# The Apache-2.0 Vietnamese models tie or lose to Apple on characters; VietASR beats it on words

- **Source:** our own measurement, `docs/perf/vietnamese-alternatives-results.md` (#319): 857 FLEURS vi_vn clips, the
  #319 normaliser, paired 95% bootstrap over sentence groups against Apple's `DictationTranscriber` vi-VN on macOS
  26.7.3, M4 Mac mini, 2026-12-19.
- **What we took:** VietASR (zzasdf, Apache-2.0) Core ML 4-bit, 39.7 MB: 5.5% CER / 8.2% WER, Apple 5.4% / 9.4%;
  CER minus Apple +0.1 (−0.5 to +0.6), WER minus Apple −1.2 (−1.9 to −0.6). viet-asr (Apache-2.0): 13.5% / 15.8%,
  far behind Apple. gipformer (MIT revision only) 3.8% / 6.4% and hynt's CC BY-NC-ND 30M 3.8% / 6.8% are the only
  ones clearly ahead. FLEURS is read speech, not conversation.
- **Confidence:** Strong for FLEURS; untested on conversation.
- **Drives:** the Vietnamese model Decision on the #319 alternatives PR.
- **Public use:** Citable as our own measurement.
