# Vietnamese: our fine-tune of the Apache-licensed VietASR (#319)

The owner chose VietASR 4-bit (Apache-2.0) for Seal's Vietnamese pack on PR #350, giving up some of gipformer's
accuracy to avoid its licence question, and approved a fine-tune to win that accuracy back. This is that fine-tune,
scored on two test sets. Every build and interval is in
[`vietnamese-finetune-results.md`](vietnamese-finetune-results.md) (generated) and
[`vietnamese-finetune.json`](vietnamese-finetune.json).

## Results

Word error rate of the iPhone build (Core ML 4-bit, 39.7 MB), with paired 95% intervals in percentage points
(negative = fewer errors):

| | FLEURS vi test (857 clips) | VIVOS test (760 clips, 19 speakers) |
|---|---|---|
| **Fine-tune** | **5.6%** | **5.9%** |
| VietASR, stock | 8.2% | 6.6% |
| Apple DictationTranscriber | 9.4% | 6.2% |
| gipformer (MIT revision only) | 6.4% | 4.6% |
| Fine-tune minus stock | −2.6 (−3.1 to −2.1) | −0.8 (−1.2 to −0.3) |
| Fine-tune minus Apple | −3.8 (−4.4 to −3.3) | −0.3 (−1.1 to +0.3) |
| Fine-tune minus gipformer | −0.8 (−1.1 to −0.5) | +1.2 (+0.8 to +1.7) |

- **The fine-tune beats stock VietASR on both sets**, on words and characters, in the iPhone and Android builds.
  Size, engine and decoder stay the same, so it can replace stock in the pack.
- **Most of the FLEURS gain is specific to FLEURS.** On VIVOS the gain is under a third as large (iPhone build).
- **Against Apple it wins clearly on FLEURS and ties on VIVOS.** The VIVOS intervals include zero on words and on
  characters. ADR 0032's "beats Apple" holds on FLEURS only.
- **It does not reach gipformer everywhere.** It is ahead on FLEURS and behind on VIVOS.
- **Compression costs little.** The iPhone 4-bit and Android int8 builds differ by about 0.1 points or less on both sets.
  The fine-tune's full-precision export was not scored on either test set.

### Limits

- Both sets are clean read speech. Neither shows how it does in conversation, noise or with several speakers.
- VIVOS has 19 speakers, so its intervals are wide. The corpus describes itself as Southern Vietnamese voices.
- VIVOS has been public since 2016, and we haven't been able to establish whether gipformer or VietASR trained on it.
  If so, that would flatter gipformer, stock VietASR and, through its base, the fine-tune.
- Apple ran on macOS 26.7.3 for FLEURS and 26.7.4 for VIVOS.

## How it was trained

- **Base:** VietASR 68M (`zzasdf/viet_iter3_pseudo_label`, Apache-2.0) from its published ONNX export, run by our own
  ONNX-as-PyTorch interpreter (`vi_finetune/onnx_torch.py`) with our transducer loss (`rnnt.py`). No upstream model
  code runs, and the export goes back into the same ONNX files.
- **Data:** FLEURS vi train only (CC BY 4.0): 2,994 clips, 9.1 hours. No FLEURS test sentence is in train or dev,
  checked by sentence id and by text.
- **Run:** AdamW, learning rate 3e-5, six epochs on the owner's laptop (Apple GPU), pausing while it was in use:
  16:40 on 2026-12-19 to 06:05 the next day, pauses included.
- **Choice of epoch:** lowest word error rate on FLEURS dev (361 clips): 7.31% before training, then 5.35, 5.27, 5.18,
  5.17, **5.05** (epoch 5) and 5.07. Neither test set was used to choose. Most of the gain came in the first epoch.

## Builds

| | iPhone | Android |
|---|---|---|
| Format | Core ML 4-bit, `convert.py` unchanged from PR #334 | ONNX: int8 encoder and joiner, fp32 decoder |
| Size | 39.7 MB | 77.1 MB |

`zipformer_coreml/int8.py` makes the Android build. Its recipe was proven on the stock model first: it reproduces
all 580 quantized encoder weights and both joiner weights of the published int8 files exactly.

**Speed**, timed back to back on a quiet Mini (M4, median per 30 s window, six clips): fine-tune 67 ms, stock 64 ms,
gipformer 62 ms. All are over 180× faster than real time. Not measured on an iPhone or an Android phone.

## Licences

- **Fine-tuned weights:** derived from Apache-2.0 weights and CC BY 4.0 data. Shipping them needs the VietASR and FLEURS
  credits and a note that we changed the weights.
- **VIVOS (AILAB, VNUHCM):** CC BY-NC-SA 4.0. Used to score only, never to train. No audio or transcript is in this
  repo, only error rates.

## Next steps

1. More commercially licensed Vietnamese training data that isn't FLEURS: that is where the gap to gipformer is.
2. A conversational test set with a known origin, so "beats Apple" can be judged on what Seal is used for.

## Run it again

```sh
scripts/engine-eval/vi-finetune-laptop.sh                                  # train; resumable
python -m vi_finetune.train --model <onnx dir> --work <run> --export <out>  # then copy to $VI_WORK/models/vietasr-ft-e5
python -m zipformer_coreml.int8 <that dir>                                 # Android build; needs onnxruntime
EVAL_REPO=$PWD VI_ALT_MODELS=ft-e5 VI_VARIANTS=pal4 scripts/engine-eval/vietnamese-alternatives-driver.sh
EVAL_REPO=$PWD scripts/engine-eval/vietnamese-vivos-driver.sh
python -m vi_finetune.report --work "$VI_WORK" --tag e5 --out docs/perf/vietnamese-finetune-results.md \
  --json-out docs/perf/vietnamese-finetune.json
```

The checkpoint, its log and both builds are on the Mini's cold drive under
`/Volumes/MARVIN-Cold/build-cache/vi-ft-score/` and `/Volumes/MARVIN-Cold/cache/seal-engines/vi/alt/ft-e5/`.

## Complexity

The report is O(result rows + words² + chars² per clip), plus O(1,000 × groups) per paired interval. The int8 build is
O(weights).
