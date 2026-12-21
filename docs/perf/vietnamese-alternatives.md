# Vietnamese: licence-clean alternatives to gipformer (#319)

## Decision (owner, 2026-12-19)

Seal's Vietnamese pack will use VietASR 4-bit (Apache-2.0, 39.7 MB). gipformer's build and its manifest `scripts/models/vi-gipformer-pal4.sha256` (from PR #334) are superseded and must not ship. The actual VietASR pack + manifest still needs building from the cold-drive artifacts as part of #319's remaining "pack built" criterion, not part of ticket #353.

---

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
| gipformer 1.5 68M (PR #334) | `g-group-ai-lab/gipformer1.5-68M-rnnt` | MIT at `dd9227dc` only, CC BY-NC 4.0 from `c9afce3d` (2026-12-17) | No. Switched to non-commercial after the MIT-licensed build was measured. |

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

## Results

All 857 clips, every row ([`vietnamese-alternatives-results.md`](vietnamese-alternatives-results.md)). Smallest
shippable build of each, against Apple's 5.4% CER / 9.4% WER:

| Model | Licence | Build | Size | CER | WER | CER minus Apple | WER minus Apple |
|---|---|---|---|---|---|---|---|
| gipformer (PR #334) | MIT at `dd9227dc` only | Core ML 4-bit | 39.7 MB | 3.8% (3.4–4.3) | 6.4% (5.7–7.1) | −1.6 (−2.0 to −1.3) | −3.0 (−3.6 to −2.5) |
| **VietASR (zzasdf)** | Apache-2.0 | Core ML 4-bit | 39.7 MB | 5.5% (4.9–6.2) | 8.2% (7.3–9.1) | +0.1 (−0.5 to +0.6) | −1.2 (−1.9 to −0.6) |
| viet-asr | Apache-2.0 | Core ML 4-bit | 52.4 MB | 13.5% (12.5–14.7) | 15.8% (14.7–17.0) | +8.1 (+7.2 to +8.9) | +6.4 (+5.4 to +7.3) |
| Zipformer-30M (hynt) | CC BY-NC-ND 4.0 | Core ML 4-bit | 17.7 MB | 3.8% (3.4–4.3) | 6.8% (6.1–7.6) | −1.6 (−2.0 to −1.2) | −2.6 (−3.2 to −2.1) |

- **No licence-clean model beats Apple on both measures.** VietASR ties Apple on characters (the paired interval
  spans zero) and beats it on words by 1.2 points (interval clear of zero). That is the "beats Apple" of ADR 0032
  on WER only. Its 4-bit build matches its fp32 export (intervals overlap), so the conversion costs nothing.
- **viet-asr loses to Apple by a wide margin** on FLEURS. It drops stretches of speech, mostly proper names and
  foreign words ("Đại học Princeton" → "đại học"). Not our pipeline: the published int8 through sherpa-onnx scores
  the same as our builds; on the first 120 clips, cutting audio at the quietest point into ≤ 8 s or ≤ 4 s pieces
  (its SDK runs a VAD first) gave 13.3% and 13.7% CER against 13.4% whole, and the 4-path beam search its
  benchmark used gave 13.0%. It is tuned for its own written-form, call-centre-style sets.
- **The 30M model is as accurate as gipformer at under half the size**, but it is non-commercial and no-derivatives,
  and it trained on FLEURS, so this score likely flatters it.
- **VietASR is gipformer's base.** Same 2,000-token vocabulary and the same architecture (identical build sizes:
  39.7 MB at 4 bits); gipformer's gain over it (−1.7 CER points) is fine-tuning. A fine-tune of the Apache VietASR
  checkpoint on commercially licensed Vietnamese data is the licence-clean way to gipformer's accuracy.

**Speed is not comparable across days.** The new rows were scored while other jobs shared the Mini (VietASR, the
same graph as gipformer, measured 121 ms per 30 s window today against gipformer's 62 ms yesterday). Every build is
still well over 50× faster than real time.

## Where it ran

The 30M conversion peaked at 1.25 GB and ran on the Mini. The two 68–86M models were expected to pass 2 GB, so they
converted on the box (`mac-mini-2012`, Linux, coremltools 9.0: `~/seal-vi-alt-319`, a code copy and nohup, as
`~/seal-greek-331`); measured there, they peaked at 1.18 GB (viet-asr) and 1.20 GB (VietASR).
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
