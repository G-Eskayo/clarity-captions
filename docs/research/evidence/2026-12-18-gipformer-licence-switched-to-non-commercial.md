# gipformer, the Vietnamese model, switched from MIT to CC BY-NC 4.0 the day before we built it

- **Source:** the model's Hugging Face history, https://huggingface.co/g-group-ai-lab/gipformer1.5-68M-rnnt/commits/main
  (checked 2026-12-18). Revision `dd9227dc` (2026-09-17) has `license: mit` in its card and "released under the MIT
  License"; revision `c9afce3d` (2026-12-17, "Switch license to CC BY-NC 4.0") changes the card to CC BY-NC 4.0.
  The weights themselves (`encoder.onnx` and the rest) were not changed by that commit.
- **What we took:** #319 was planned on "gipformer, MIT" (`docs/research/languages-batch.md`,
  `languages-batch/models-per-language.md`). That is no longer true of the current revision. The #319 work downloads
  and measures revision `dd9227dc` only, the last one published under MIT. Whether Seal Speak, a paid app, may ship
  weights obtained under the earlier MIT grant now that the authors have moved to non-commercial is a licence
  question for the owner, not something the measurement settles. An MIT grant is generally read as not revocable for
  copies already received, but we have no legal advice on this case.
- **Confidence:** Strong for the facts (both revisions are public); the shipping question is open.
- **Drives:** the Decision on PR for #319 (ship from the MIT revision, ask G-Group AI Lab, or switch Vietnamese to
  another model); the licence rows in `docs/perf/vietnamese-coreml-design.md`.
- **Public use:** Internal.
