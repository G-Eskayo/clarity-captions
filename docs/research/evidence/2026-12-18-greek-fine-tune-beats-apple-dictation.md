# A Greek fine-tune of Seal's Parakeet beats Apple's dictation engine on Greek; the final-sigma fix alone does not

- **Source:** our own measurement, [`docs/perf/greek-vs-apple.md`](../../perf/greek-vs-apple.md) (#331; method in
  [`greek-vs-apple-design.md`](../../perf/greek-vs-apple-design.md)), on #318's 300 FLEURS `el_gr` test clips against
  Apple's on-device `DictationTranscriber el-GR`, M4 Mac mini. Model:
  [`myned-ai/parakeet-tdt-0.6b-v3-greek`](https://huggingface.co/myned-ai/parakeet-tdt-0.6b-v3-greek) at `c314e68`,
  CC BY 4.0, its published ONNX export converted to Core ML by our own translator.
- **What we took:** writing the missing final sigma back (`GreekFinalSigma` in the app's Parakeet text path) takes the
  shipped Ultra from 31.1% to 20.7% WER, still 8.0 points behind Apple's 12.8%. The fine-tune scores 10.7% (fp32
  ONNX) and 10.7% (our Core ML fp16), 2.0 to 2.1 points ahead of Apple with the paired 95% interval clear of zero; see
  the report: our 4-bit build (11.8%) only ties Apple. **Our 6-bit build (10.8%) keeps the win** (2.0 points, 0.8 to 3.4
  ahead) and is the one in the app (2026-12-21). **Live, through the app's own path, it ties Apple** (12.9% vs 11.8%,
  60 clips) once #285's committer is in, and loses without it (17.6%).
- **Confidence:** Ours. Read speech only; engine-only, whole files; 300 clips (about 200 sentences). The fine-tune was
  trained on FLEURS Greek train (a different set of sentences); speaker overlap not checked.
- **Drives:** making the fine-tune Seal's Greek pack (Core ML decoder/joint, vocabulary, packing like Hebrew), keeping
  the sigma rule in the text path, ADR 0032 (#317).
- **Public use:** Careful: cite as "on read speech (FLEURS)", aggregate numbers only, credit myned-ai (CC BY 4.0).
