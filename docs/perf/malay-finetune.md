# Malay and Luganda fine-tunes on Kaggle's free GPU, and the CTC training path (#453)

**Status: done for Malay. The fine-tune makes clearly fewer mistakes than stock Scicom, and fewer spelling mistakes
than Apple, but on whole words it is still only level with Apple.** It took about 40 minutes of Kaggle's free T4.

## Result

FLEURS ms_my test, the same 622 clips the #427 screen used, scored on the shipped path (sherpa-onnx, the int8
build) through the same normaliser. 95% intervals from 1,000 bootstrap resamples of sentences; differences are
paired on the same clips, in points, and below 0 means the fine-tune is ahead.

| Model | Word errors (WER) | Letter errors (CER) |
|---|---|---|
| **Scicom fine-tuned on FLEURS (this ticket)** | **13.1%** (11.8–14.3) | **3.8%** (3.4–4.2) |
| Scicom as published | 14.1% (12.8–15.5) | 4.2% (3.7–4.7) |
| Apple ms-MY dictation | 13.7% (12.5–15.1) | 5.5% (4.9–6.2) |

| Paired difference | Words | Letters |
|---|---|---|
| fine-tune minus Scicom | **−1.1** (−1.5 to −0.7): better | **−0.4** (−0.6 to −0.2): better |
| fine-tune minus Apple | −0.7 (−1.6 to +0.3): **level** | **−1.7** (−2.1 to −1.3): better |

So ADR 0032's bar (beat Apple on the shipped path) is met on letters but not on words: the word interval still
crosses zero. The fine-tune is a strict improvement on what #427 would ship, and costs nothing in size (same graph,
42 MB). Full tables: [`malay-finetune-results.md`](malay-finetune-results.md), numbers in `malay-finetune.json`.

Checks that the result is the training and not the packaging:

- **The int8 round trip is lossless.** Stock Scicom dequantized by `dequant.py` and requantized by `--requantize`
  scores exactly what the published int8 scores, clip for clip (paired difference 0.0, interval 0.0 to 0.0).
- **The epoch was chosen on dev, never test.** Dev WER by epoch (stock = epoch 0): 15.6, 15.0, 15.0, 14.5, 14.9,
  14.7, **14.2** (epoch 6, kept), 14.3, 14.3.

### Runs

| Kaggle job | What | T4 time |
|---|---|---|
| `ms-ft-smoke` | 120 clips, one epoch: CUDA, dequantize, train, export on Kaggle | about 2 min |
| `ms-ft` | 2,636 train clips (9.4 h), 8 epochs, learning rate 3e-5 | about 35 min |
| `ms-ft-hi` | the same with learning rate 1e-4, 10 epochs, to see if a stronger push helps | about 45 min |

The stronger push did not help: its best dev WER was 14.4% (epoch 10) against 14.2%, and it got worse before it got
better, so `ms-ft` is the one scored (chosen on dev; `ms-ft-hi` was never scored on test).

### What might close the word gap

Dev stopped improving after about six epochs at either learning rate, so more passes over the same 9 hours are
unlikely to close it. Two options, neither started:

1. More Malay speech with human transcripts. The open sets the screen found are under share-alike or gated terms,
   which waits on the owner, the same as the African data question.
2. Ship it as it is: it beats stock Scicom on both measures, beats Apple on letters, and ties on words.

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
| `gpu_pool/jobs/ms-ft`, `ms-ft-smoke`, `ms-ft-hi` | The Kaggle jobs (through `gpu_pool bundle`, #319). |
| `gpu_pool/kaggle.py` | An output pull gets an hour, and a CLI timeout is a Kaggle error on that job's row instead of stopping the sweep. The Luganda smoke's 6 GB output had stopped every sweep. |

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

## Luganda: the same path on Omnilingual (CC BY data only)

**Result: not worth shipping.** A Luganda-only fine-tune of Omnilingual CTC 300M v2 on FLEURS lg train (CC BY 4.0;
nothing share-alike) helps on FLEURS-style read speech, does nothing on everyday Luganda speech, and costs Swahili
4 points, because the one shared model serves every language. Apple has no Luganda on device (#421), so the bar is
stock Omnilingual. The CTC path itself works on it: waveform model, int8 undone and redone, trained on a T4.

Scored on the shipped path (sherpa-onnx, int8 with unsigned weights, as sherpa-onnx builds it), paired on the same
clips, in points; below 0 means the fine-tune is ahead.

| Test set | Stock v2, WER / CER | Fine-tune, WER / CER | Difference, WER | Difference, CER |
|---|---|---|---|---|
| WAXAL Luganda, everyday speech (held out, 300 clips, intervals by speaker) | 48.8% / 9.8% | 48.6% / 9.4% | −0.2 (−1.6 to +1.1): level | −0.4 (−1.7 to +0.4): level |
| FLEURS lg test, read speech (300 clips) | 50.3% / 9.3% | 48.4% / 8.8% | **−1.9** (−3.2 to −0.5): better | **−0.5** (−0.7 to −0.3): better |
| FLEURS sw test, Swahili (300 clips) | 19.8% / 4.5% | 24.1% / 5.5% | **+4.3** (+3.3 to +5.3): worse | **+1.0** (+0.7 to +1.3): worse |

- Dev chose epoch 2 of 4 by letter errors (7.49% stock → 7.12%; word errors 50.1% → 47.6%). Learning rate 1e-5,
  2,072 train clips of at most 25 s (10.9 h before that cap), each clip run alone because the export has no padding mask.
- No FLEURS lg train or dev sentence matched one of the 339 FLEURS lg test or 638 WAXAL lug test sentences
  (`vi_finetune/heldout-lg.json`).
- To ship a Luganda gain it would have to be its own ~350 MB pack, and on everyday speech there is no gain to ship.
  The data that might give one (WAXAL `lug_asr` train, Makerere) is CC BY-SA, which waits on the owner.
- Kaggle: `lg-ft-smoke` (57 clips, one epoch, about 3 min) and `lg-ft` (4 epochs, about 2.5 h).
  Tables: [`luganda-finetune-waxal-lg.md`](luganda-finetune-waxal-lg.md),
  [`luganda-finetune-fleurs-lg.md`](luganda-finetune-fleurs-lg.md), [`luganda-finetune-fleurs-sw.md`](luganda-finetune-fleurs-sw.md).

## Licences

| What | Licence | Use |
|---|---|---|
| Scicom `Tiny-Malaysian-STT-CTC` at `c190b4a` (`model.int8.onnx`, v6) | Apache-2.0 | base weights |
| FLEURS ms_my train and dev (`google/fleurs` at `70bb2e8`) | CC BY 4.0 | training, epoch choice |
| FLEURS ms_my test | CC BY 4.0 | scoring only |
| Omnilingual CTC 300M v2, sherpa-onnx fp32 export @ `18ae6735` | Apache-2.0 | Luganda base |
| FLEURS lg_ug train and dev; lg and sw test | CC BY 4.0 | Luganda training, epoch choice; scoring |
| WAXAL Luganda (`lug_asr`) test | CC BY-SA 4.0 | scoring only, never trained on |

Shipping the fine-tune needs Scicom's Apache-2.0 notice with a note that the weights were changed, and the FLEURS
credit.
