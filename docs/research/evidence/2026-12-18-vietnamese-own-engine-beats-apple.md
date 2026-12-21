# Seal's own Vietnamese engine, 4-bit and 40 MB, beats Apple's dictation engine on read speech

- **Source:** our measurement, #319: [`docs/perf/vietnamese-coreml-comparison.md`](../../perf/vietnamese-coreml-comparison.md),
  method in [`docs/perf/vietnamese-coreml-design.md`](../../perf/vietnamese-coreml-design.md). FLEURS vi_vn test
  (857 clips, 3.0 h), M4 Mac mini, macOS 26.7.3.
- **What we took:** gipformer 1.5 (68M) converted by our own ONNX → Core ML translator and palettized to 4 bits
  (39.7 MB) makes 3.8% CER / 6.4% WER, within the interval of the published ONNX export in fp32 (3.5% / 6.2%).
  Apple's `DictationTranscriber` vi-VN makes 5.4% / 9.4%; the intervals are apart. The int8 ONNX build that Android
  would run scores 3.6% / 6.3%. FLEURS is read speech; no clean conversational Vietnamese test set exists.
- **Confidence:** Ours.
- **Drives:** #319 (the Vietnamese pack), ADR 0032's rule (own engine beats Apple's in every language), #317.
- **Public use:** Careful (read speech only; the model's licence question is open, see evidence
  `2026-12-18-gipformer-licence-switched-to-non-commercial`).

## Amendment (2026-12-19)

Seal's Vietnamese pack will use VietASR (Apache-2.0, 39.7 MB) instead of gipformer. gipformer's measurement in this entry stands as historical record, but the pack choice is superseded by PR #350's owner decision: VietASR is licence-clean (Apache-2.0); gipformer relicensed to CC BY-NC 4.0 (non-commercial) on 2026-12-17; `docs/perf/vietnamese-alternatives.md` documents the technical comparison. VietASR 4-bit (39.7 MB, 5.5% CER / 8.2% WER) ties Apple on CER and beats it on WER by 1.2 points; gipformer's build and manifest `scripts/models/vi-gipformer-pal4.sha256` (from PR #334) are superseded and must not ship.
