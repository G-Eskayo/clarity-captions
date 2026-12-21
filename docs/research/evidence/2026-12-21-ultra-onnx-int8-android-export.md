# Ultra ONNX int8 export for Android: 6-bit encoder + sherpa-onnx + onnxruntime quantization

- **Source:** ADR 0032 (Seal's own engine beats Apple on every language and task); ticket #330 (Android path
  currently uses Parakeet v3, which ties or loses on Swedish, Slovak, Danish; Ultra wins those). NeMo-transducer
  export recipe from [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) pinned commit
  `c82c3fa1b1c8c6a42d5fc30ab866a66b4f6c2d1c` (2024-10, stable), Apache-2.0 license. ONNX Runtime dynamic
  quantization recipe from #319 (icefall zipformer int8 on Android): `quantize_dynamic(op_types_to_quantize=["MatMul"],
  weight_type=QuantType.QInt8)` matching k2-fsa's published int8 exports.
- **What we took:**
  1. **Export tool:** sherpa-onnx handles the NeMo-transducer I/O contract (encoder, decoder, joiner components
     with correct input/output shapes and names) correctly and is Apache-2.0 licensed.
  2. **Encoder quantization:** 6-bit data-free k-means (shipped calibrated_ultra recipe, #272) before export,
     reusing existing `kmeans_sklearn` and `palettizable` logic, so encoder size matches Core ML builds.
  3. **Quantization method:** onnxruntime dynamic quantization of MatMul weights to QInt8 (the recipe in #319 for
     icefall zipformer, proven on Android), producing encoder/joiner at int8, decoder at fp32 (as #319 does).
  4. **Tokens:** Parakeet Ultra vocabulary (`parakeet_vocab.json`) exported to `tokens.txt` for sherpa-onnx.
- **Confidence:** Strong for the export and quantization recipes (both pinned to published, working releases and
  proven recipes); Ours for the measurement of the encoder size and Real-Time Factor on M4.
- **Drives:** #330 (Android platform-parity ticket), #328 (ADR 0032 decision rule: Seal wins on every language);
  the Android build can now use the same Ultra weights as iOS, so the tied languages (Swedish, Slovak, Danish) can be
  re-scored and routing updated.
- **Public use:** Citable (tool choices are documented; ADR 0032 is the rationale; our own measurement of RTF and
  size).
