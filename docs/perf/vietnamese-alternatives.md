# Vietnamese: licence-clean alternatives to gipformer (#319)

gipformer 1.5, the model [`vietnamese-coreml-design.md`](vietnamese-coreml-design.md) built Seal's Vietnamese pack
from, moved from MIT to CC BY-NC 4.0 on 2026-12-17 (evidence
`2026-12-18-gipformer-licence-switched-to-non-commercial`). PR #334 built from the last MIT revision. This tests the
alternatives so Vietnamese doesn't rest on that licence question. Same 857 FLEURS vi_vn clips, same normaliser, same
translator and compression, same Apple run; results in
[`vietnamese-alternatives-results.md`](vietnamese-alternatives-results.md) (generated) and
[`vietnamese-alternatives.json`](vietnamese-alternatives.json).

## Licences (checked 2026-12-19)

| Model | Where it comes from | Licence, quoted | Shippable in a paid app |
|---|---|---|---|
| **viet-asr** 85.8M, int8 only | [`dangvansam/viet-asr`](https://huggingface.co/dangvansam/viet-asr) at `fe418359` (mirror `coflar-ai/viet-asr` `49150f8a`, same files); SDK [github.com/dangvansam/viet-asr](https://github.com/dangvansam/viet-asr) | Card metadata `license: apache-2.0`; card text "Apache 2.0 for the SDK code and the viet-asr model" and "License: Apache-2.0 (SDK and model)". GitHub's `LICENSE` is the Apache 2.0 header with "(Full Apache 2.0 license text to be inserted at release time.)", so GitHub shows "Other". | Yes. Training data is not disclosed. Only the model is used: not the SDK's TEN-VAD backend, which is "Apache-2.0 with additional conditions" (a no-compete clause). |
| **VietASR** 68M (zzasdf), packaged by sherpa-onnx as `sherpa-onnx-zipformer-vi-2025-04-20` | [`zzasdf/viet_iter3_pseudo_label`](https://huggingface.co/zzasdf/viet_iter3_pseudo_label) at `e827965a`; training code [github.com/zzasdf/VietASR](https://github.com/zzasdf/VietASR) | Card metadata `license: apache-2.0` (the whole card), since the upload (`850df64f`, 2025-04-20). Code repo: "licensed under the Apache License 2.0" (GitHub: Apache-2.0). sherpa-onnx's README: "Models in this directory are from https://huggingface.co/zzasdf/viet_iter3_pseudo_label which are trained on about 70k hours of data." | Yes. 70,000 h of pseudo-labelled audio, sources not listed. |
| **Zipformer-30M-6000h** (hynt), packaged as `sherpa-onnx-zipformer-vi-30M-int8-2026-02-09` | [`hynt/Zipformer-30M-RNNT-6000h`](https://huggingface.co/hynt/Zipformer-30M-RNNT-6000h) at `ad6f873b` | sherpa-onnx's README: "Model files are from https://huggingface.co/hynt/Zipformer-30M-RNNT-6000h". That card: `license: cc-by-nc-nd-4.0`, also at `24ed3024` (2026-02-01, before sherpa-onnx packaged it). The sherpa-onnx release (Apache-2.0 code) adds no licence of its own. | **No**: non-commercial, and no derivatives (a Core ML or 4-bit build is one). Its card lists **FLEURS among its training sets**, so its FLEURS score is not a fair test either. Scored for reference only. |
| gipformer 1.5 68M (PR #334) | `g-group-ai-lab/gipformer1.5-68M-rnnt` | MIT at `dd9227dc`, CC BY-NC 4.0 from `c9afce3d` (2026-12-17) | The owner's call (PR #334) |

gipformer and VietASR share the same 2,000-token SentencePiece vocabulary (`tokens.txt` byte for byte, md5
`759677eb`), so gipformer looks like a fine-tune of VietASR; the weights differ.

## What was new to convert

- **viet-asr publishes only int8** (onnxruntime dynamic quantization: `DynamicQuantizeLinear` → `MatMulInteger` →
  `Cast` → `Mul` by the two scales, and a `DequantizeLinear` after the decoder's embedding `Gather`). Our translator
  reads fp32 graphs, so `zipformer_coreml/dequantize.py` folds each back to `MatMul(x, (Wq − Wzp) × W_scale)` as
  data, and the embedding to a `Gather` from the dequantized table. The weights are exactly the int8 export's;
  activations are no longer rounded to 8 bits. Anything quantized in another shape is refused, not guessed. Nodes
  left unread are pruned, counting the outer names an `If` branch reads (missing those made onnxruntime refuse the
  first rewrite). The folded export is scored through sherpa-onnx as viet-asr's "fp32" row, the reference the Core
  ML builds must match. Tests: `tests/test_zipformer_dequantize.py`.
- **Three ops** the gipformer export didn't have: `Greater` and `Identity` (viet-asr), `ReduceMax` (VietASR).
  Tests: `test_ops_the_vietnamese_alternatives_add_match_numpy` in `tests/test_zipformer_coreml.py`.
- viet-asr has an 8,192-token cased vocabulary with punctuation and digits; it writes "50 triệu" where the others
  write "NĂM MƯƠI TRIỆU". The #319 normaliser already casefolds, strips punctuation and reads digits out, on the
  reference and every hypothesis alike, so no change was needed.

Builds: Core ML fp16 and 4-bit (k-means, one table per 16 output channels, front end excluded from palettization),
`skip_model_load=True` when converting, scored with `.cpuAndGPU`. Exactly PR #334's `convert.py`; nothing changed in
compression.

## Where it ran

The 30M conversion peaked at 1.25 GB and ran on the Mini. The two 68–86M models peak over 2 GB, so they converted on
the box (`mac-mini-2012`, Linux, coremltools 9.0: `~/seal-vi-alt-319`, a code copy and nohup, as `~/seal-greek-331`).
Everything was scored on the Mini (M4, macOS 26.7.3), one model at a time, from the cold drive
(`/Volumes/MARVIN-Cold/cache/seal-engines/vi/alt/<model>/`).

## Run it again

```sh
EVAL_REPO=$PWD scripts/engine-eval/vietnamese-alternatives-driver.sh   # VI_ALT_MODELS, VI_STAGES, VI_VARIANTS
```

Models are fetched by hand into `$VI_WORK/models` (the folder names in the driver): viet-asr from Hugging Face at
`fe418359` then `python -m zipformer_coreml.dequantize <part>.int8.onnx <part>.onnx` per part; the two sherpa-onnx
tarballs from the `asr-models` release, with `<part>.onnx` links and a `config.json` of `{"feature_dim": 80}`.
vietnamese-driver.sh's results (gipformer, Apple) must be in `$VI_WORK/results`.

## Complexity

`dequantize` is O(nodes + weights): one pass to fold, a prune that repeats until nothing more is dropped (O(nodes ×
depth of dead chains), a handful of passes here). The paired bootstrap in `vi_alternatives.py` is O(1,000 × sentence
groups) per row.
