# Published ONNX exports of NeMo FastConformers, and the first Arabic Core ML conversion

- **Sources:** Hugging Face model repos (checked 2026-12-18):
  [OpenVoiceOS-Model-Exports/stt_ar_fastconformer_hybrid_large_pc_v1.0_onnx](https://huggingface.co/OpenVoiceOS-Model-Exports/stt_ar_fastconformer_hybrid_large_pc_v1.0_onnx)
  (commit 41ddc50c38, CC BY 4.0, CTC head, `model.onnx` 458 MB fp32, made with NeMo's `model.export()` and checked
  against the `.nemo` checkpoint by its publisher), the `_pcd_` (diacritised) twin, the sherpa-onnx transducer export
  [LukeJacob2023/sherpa-onnx-stt_ar_fastconformer_hybrid_large_pc](https://huggingface.co/LukeJacob2023/sherpa-onnx-stt_ar_fastconformer_hybrid_large_pc)
  (CC BY 4.0, encoder/decoder/joiner), Persian
  [OpenVoiceOS-Model-Exports/nvidia-fa-fastconformer-hybrid-large-onnx](https://huggingface.co/OpenVoiceOS-Model-Exports/nvidia-fa-fastconformer-hybrid-large-onnx)
  (CC BY 4.0, CTC and TDT/RNNT), and the IndicConformer exports
  [ai4bharat-indicconformer-bn-onnx](https://huggingface.co/OpenVoiceOS-Model-Exports/ai4bharat-indicconformer-bn-onnx) and
  [ai4bharat-indicconformer-ur-onnx](https://huggingface.co/OpenVoiceOS-Model-Exports/ai4bharat-indicconformer-ur-onnx)
  (MIT, CTC). The official sherpa-onnx `asr-models` release has none of these languages. Our own run: Arabic CTC
  export converted with `scripts/engine-eval/fastconformer_coreml`, 30 FLEURS ar_eg test clips.
- **What we took:** the "no ONNX export exists" premise behind #320's hand-off was wrong; every model #320 and #321
  need is published as ONNX, so no NeMo or PyTorch run is needed. Our translator rebuilt the Arabic export in Core
  ML: fp32 gives the same text as ONNX Runtime on 30/30 clips (worst log-prob difference 0.0013), WER 6.8% for both
  under a provisional normaliser (no number words); fp16 211 MB, same text on 26/30, WER 6.4%, 34 ms per 26 s window
  on the Mini. NVIDIA's own card reports FLEURS 8.2% (different normaliser, full set).
- **Confidence:** Ours (30 clips, provisional normaliser); the export provenance is the publisher's word (Weak), but our
  parity check is against that same ONNX, which is what Android would ship.
- **Drives:** #320 back to ready-for-agent; #321 (Persian, Bengali, Urdu) can start from the exports above.
- **Public use:** Careful (small sample; say "first measurement").
