# Malay fine-tune on Kaggle's free GPU, and the CTC training path (#453)

**Status: running.** Results go here when the Kaggle run has finished and been scored on the Mini.

## Why

The Malay screen (#427, [`malay-tagalog-screen.md`](malay-tagalog-screen.md)) found the best open Malay model,
Scicom's Tiny-Malaysian-STT-CTC v6, level with Apple's ms-MY dictation on FLEURS: 14.1% against 13.7%, paired
difference +0.4 points (−0.6 to +1.5). ADR 0032 asks our own engine to beat Apple, not tie it. Scicom is small
(37M parameters, 42 MB in 8 bits) and was trained mostly on transcripts written by a Whisper model, not on FLEURS, so
a short fine-tune on FLEURS' human transcripts is the cheap thing to try first.

Our fine-tune code (#319) only trained transducers. Scicom and Omnilingual (the African screen, #421) are CTC
models, so this ticket adds a CTC path to `scripts/engine-eval/vi_finetune` first.

## What was added

| Piece | What it does |
|---|---|
| `vi_finetune/dequant.py` | Scicom is published only as dynamic int8. This turns each `DynamicQuantizeLinear → MatMulInteger → Cast → Mul` chain back into one fp32 `MatMul` whose weights are exactly `(q − zero point) × scale`, the numbers the int8 model computes with. Any other quantized shape is refused. `--requantize` makes the int8 Android build of a fine-tune the same way Scicom's was made (MatMul only, signed 8-bit weights, per tensor). |
| `vi_finetune/onnx_torch.py` | New ops for the interpreter: `Pad` (constant, reflect, edge), `LogSoftmax`, `Slice` with negative steps (Scicom), `Erf` and `Mod` (Omnilingual). Each is checked against onnxruntime. Every op in both models is now covered. |
| `vi_finetune/ctc.py` | The CTC model (`CtcModel`), its loss (torch's `ctc_loss`, per utterance, averaged), greedy decoding, the tokenizer, FLEURS preparation and the held-out sentence hashes. |
| `vi_finetune/ms_report.py`, `ms-ft-score.sh` | Scores a fine-tune exactly as #427 scored Scicom, paired against Apple and against stock Scicom. |
| `gpu_pool/jobs/ms-ft`, `ms-ft-smoke` | The Kaggle job (through `gpu_pool bundle`, #319). |

### Checks on the real model, before any training

- **The interpreter computes what onnxruntime computes.** On 8 FLEURS ms test clips (looked at, never trained on),
  our interpreter's output on the dequantized Scicom graph differs from onnxruntime's by at most 0.00017 in log
  probability, and the decoded text is identical on all 8.
- **Our features are sherpa-onnx's.** onnxruntime on the original int8 file, fed our fbank, writes the same text
  sherpa-onnx wrote in the #427 screen on 7 of 8 clips; the eighth differs by one letter, from 8-bit rounding of
  the activations.
- **The tokenizer spells words the way Scicom does.** Scicom ships `tokens.txt` but no sentencepiece model. Its
  pieces are listed in BPE merge order, so the tokenizer redoes BPE: merge the adjacent pair with the lowest id until
  none is left. On 60 clips, this gives Scicom's own spelling for 1,134 of the 1,141 words it wrote (the
  fewest-pieces spelling, tried first, matched 1,012).

## Never trained on the test set

- Only FLEURS ms_my **train** is trained on; **dev** chooses the epoch; **test** is never read by the job
  (`prepare_fleurs` refuses it).
- FLEURS splits by sentence, so no test sentence should be in train. To make sure, the job drops any clip whose
  sentence matches one of the 337 FLEURS ms test sentences. It carries only 64-bit SHA-1 hashes (in decimal) of those
  sentences (`vi_finetune/heldout-ms.json`), with case, punctuation and spacing removed first. No train or dev
  clip matched.
- Clips with a letter Scicom's vocabulary can't spell (ł, ö, ñ, ç: 25 of 2,667 train, 4 of 324 dev) are left out.
  Curly quotes become straight ones; other punctuation it lacks, such as brackets, is dropped from the target.

## Licences

| What | Licence | Use |
|---|---|---|
| Scicom `Tiny-Malaysian-STT-CTC` at `c190b4a` (`model.int8.onnx`, v6) | Apache-2.0 | base weights |
| FLEURS ms_my train and dev (`google/fleurs` at `70bb2e8`) | CC BY 4.0 | training, epoch choice |
| FLEURS ms_my test | CC BY 4.0 | scoring only |

Shipping the fine-tune needs Scicom's Apache-2.0 notice with a note that the weights were changed, and the FLEURS
credit.
