# Estonian has an open streaming model that halves Parakeet's errors; Latvian and Lithuanian have open training speech

- **Source:** Hugging Face model cards read 2026-12-19:
  [TalTechNLP/streaming-zipformer.et-en](https://huggingface.co/TalTechNLP/streaming-zipformer.et-en) `7edbacc1`,
  [AiLab-IMCS-UL/whisper-large-v3-lv-late-cv19](https://huggingface.co/AiLab-IMCS-UL/whisper-large-v3-lv-late-cv19),
  [sachmatkris/agirdi](https://huggingface.co/sachmatkris/agirdi),
  [yuriyvnv/parakeet-tdt-0.6b-slovenian](https://huggingface.co/yuriyvnv/parakeet-tdt-0.6b-slovenian),
  [BuzzASR/maltese](https://huggingface.co/BuzzASR/maltese),
  [nvidia/canary-1b-v2](https://huggingface.co/nvidia/canary-1b-v2); and our own run of the TalTech model
  (`docs/perf/apple-less-languages.md`).
- **What we took:** TalTech's small model (71 MB int8, MIT) scores 7.7% on our FLEURS clips against Parakeet's 14.1%. Canary 1B
  v2 (CC BY 4.0) reports FLEURS 9.3 bg, 9.7 lv, 12.4 lt, 12.6 et, 13.3 sl, 18.3 mt. LIEPA-3 is CC BY 4.0 according to
  the agirdi card.
- **Confidence:** Strong for the Estonian scores (measured). Moderate for the other cards' scores (self-reported, other
  normalizers). Weak for corpus licences, which we have only second-hand: read them at the source before training.
- **Drives:** the fix order in `docs/perf/apple-less-languages.md` and ticket #366.
- **Public use:** Citable for the models' licences and their own scores; our Estonian comparison is internal until the
  Core ML build is measured.
