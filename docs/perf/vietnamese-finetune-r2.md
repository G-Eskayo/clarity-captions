# Vietnamese fine-tune, round 2: more data, on Kaggle's free GPU (#319)

**Round 2 beats Apple on both test sets.** On VIVOS, where round 1 only tied Apple, the iPhone build now makes 1.1
points fewer word errors than Apple (5.1% vs 6.2%), and the interval is clear of zero. On FLEURS it holds round 1's
lead (5.8% vs Apple's 9.4%). Same model size, same engine, same decoder: it can replace round 1 in the pack.

Every build and interval: [`vietnamese-finetune-r2-results.md`](vietnamese-finetune-r2-results.md) (generated) and
[`vietnamese-finetune-r2.json`](vietnamese-finetune-r2.json).

## Results

Word error rate of the iPhone build (Core ML 4-bit, 39.7 MB), paired 95% intervals in percentage points (negative =
fewer errors):

| | FLEURS vi test (857 clips) | VIVOS test (760 clips, 19 speakers) |
|---|---|---|
| **Round 2** | **5.8%** | **5.1%** |
| Round 1 (e5) | 5.6% | 5.9% |
| VietASR, stock | 8.2% | 6.6% |
| Apple DictationTranscriber | 9.4% | 6.2% |
| gipformer (MIT revision only) | 6.4% | 4.6% |
| Round 2 minus Apple | −3.6 (−4.2 to −3.1) | **−1.1 (−1.8 to −0.5)** |
| Round 2 minus round 1 | +0.2 (−0.0 to +0.5) | −0.8 (−1.1 to −0.4) |
| Round 2 minus stock | −2.4 (−2.8 to −2.0) | −1.5 (−2.1 to −1.0) |
| Round 2 minus gipformer | −0.6 (−1.0 to −0.2) | +0.5 (−0.1 to +1.0) |

- **ADR 0032's "beats Apple" now holds on both test sets**, on words and on characters (VIVOS CER 2.6% vs 3.2%,
  −0.7, −1.1 to −0.3), in the iPhone and the Android builds.
- **The new data moved VIVOS, not FLEURS.** Round 2 is 0.8 points better than round 1 on VIVOS and level with it on
  FLEURS (the interval touches zero). That is the gain round 1 was missing: speech that isn't FLEURS.
- **gipformer no longer clearly leads on VIVOS:** +0.5 points, interval −0.1 to +1.0 (a tie). Round 2 stays ahead
  of it on FLEURS.
- **Compression still costs little:** Android int8 4.9% and iPhone 4-bit 5.1% on VIVOS; 5.7% and 5.8% on FLEURS.

### Limits

- Both test sets are still clean read speech, and so is FOSD. Neither shows conversation, noise or several speakers.
- VIVOS has 19 speakers, so its intervals are wide. Whether VietASR or gipformer saw VIVOS in training is still unknown.
- Apple's numbers are round 1's (macOS 26.7.3 for FLEURS, 26.7.4 for VIVOS); the clips are the same.

## Builds and next steps

| | iPhone | Android |
|---|---|---|
| Format | Core ML 4-bit (`zipformer_coreml.convert`, unchanged) | ONNX: int8 encoder and joiner, fp32 decoder (`zipformer_coreml.int8`) |
| Size | 39.7 MB | 77 MB |

The export, both builds and the training log are on the Mini's cold drive:
`/Volumes/MARVIN-Cold/cache/seal-engines/vi/models/vietasr-ft-r2/`, `.../vi/alt/ft-r2/builds/` and
`.../gpu-pool/jobs/vi-ft-r2/v1/`.

1. **Done: the 8-epoch run (`vi-ft-r2-e8`, 3.0 GPU-hours, best dev at epoch 8: FLEURS 4.67%, FOSD 6.45%)** is
   in [`vietnamese-finetune-r2e8-results.md`](vietnamese-finetune-r2e8-results.md). iPhone build: FLEURS 5.6%
   (minus Apple −3.9, −4.5 to −3.4), VIVOS 5.2% (minus Apple −1.0, −1.8 to −0.4). Android: 5.5% and 4.9%.
   It matches the 4-epoch run on VIVOS and is slightly better on FLEURS. Either one beats Apple on both sets.
   Recommendation: ship the 8-epoch run.
2. Build the Vietnamese pack from the chosen fine-tune (with the VietASR, FLEURS and FPT credits and the "weights
   changed" note), then the iPhone checks.
3. A conversational test set with a known origin (YODAS Vietnamese manual subtitles are the candidate).

## Why a second round

Round 1 ([`vietnamese-finetune.md`](vietnamese-finetune.md)) trained VietASR (Apache-2.0) on FLEURS vi train alone.
It beat Apple on FLEURS (word error rate 5.6% vs 9.4%) but only tied on VIVOS (5.9% vs 6.2%, interval includes zero),
and stayed behind gipformer on VIVOS (4.6%). Most of its gain was specific to FLEURS. Round 1's own next step was
"more commercially licensed Vietnamese training data that isn't FLEURS". The owner approved spending Seal's free
Kaggle GPU hours on it (2026-12-27).

## What changes from round 1

| | Round 1 | Round 2 |
|---|---|---|
| Base | VietASR 68M (`zzasdf/viet_iter3_pseudo_label` at `e827965a`, Apache-2.0), stock | the same stock weights, not round 1's |
| Training data | FLEURS vi train, 9.1 h | FLEURS vi train + **FOSD** (about 30 h of read Vietnamese, FPT Corporation) |
| Choosing the epoch | FLEURS dev word error rate | the mean of FLEURS dev and a fixed FOSD dev slice (1 clip in 25, by a hash of its file name) |
| Hardware | the owner's laptop (Apple GPU), 6 epochs | Kaggle T4, 4 epochs, checkpoint every 20 min, resumed by `gpu_pool` when cut |
| Loss | our transducer loss | torchaudio's RNN-T loss on CUDA (ours is the fallback; tests check they agree) |
| Model code, features, targets, decoder | `vi_finetune` | unchanged |

## Never training on a test set

- FLEURS test is never downloaded by the job: only FLEURS train and dev.
- Any FOSD clip whose normalised text matches a FLEURS test or VIVOS test sentence is dropped. The job carries only
  truncated SHA-1 hashes of those sentences (`scripts/engine-eval/vi_finetune/heldout-vi.json`), never the text; the
  VIVOS audio and transcripts never leave the Mini. (The runs used these hashes written in hex; the file now holds
  the same 64-bit numbers in decimal, because the repo's patent guard reads hex strings as a marker, #453.)
- The result is scored on the Mini, on the same two test sets and builds as round 1: FLEURS vi test (857 clips) and
  VIVOS test (760 clips, 19 speakers), against Apple, stock VietASR, round 1 and gipformer.

## Licences

| What | Licence | Use |
|---|---|---|
| VietASR 68M weights | Apache-2.0 | base; the fine-tune must credit it and say the weights were changed |
| FLEURS vi_vn train/dev (`google/fleurs` at `70bb2e8`) | CC BY 4.0 | training, credit needed |
| FOSD: FPT Open Speech Dataset, 2018 (Mendeley Data DOI 10.17632/k9sxg2twv4.4), read from the unofficial mirror `doof-ferb/fpt_fosd` at `e6ff9504` | FPT Public License ("for any purpose, even commercially"; keep the copyright and permission notice and say what was changed); CC BY 4.0 on the Mendeley record | training, credit and notice needed |
| VIVOS (AILAB, VNUHCM) | CC BY-NC-SA 4.0 | scoring only, never training |

Considered and left out: VLSP 2020 VinAI 100 h, InfoRe 25 h and LSVSC (third-party mirrors tag them CC BY 4.0, but
we found no licence from the original publishers); Bud500, viVoice, PhoAudiobook, VietMed, Speech-MASSIVE and
MMS-ulab (non-commercial or gated); GigaSpeech 2 (Apache-2.0 tag, but gated behind a terms form: the owner would
have to accept it); Common Voice (gated behind Mozilla's sign-up). YODAS (`espnet/yodas`, Vietnamese manual
subtitles, CC BY 3.0 videos) is the next candidate: real, unscripted speech, but its subtitle timing is noisy and each
video needs its own credit.

## Smoke run on Kaggle, 2026-12-27

`vi-ft-r2-smoke` (150 FLEURS and 600 FOSD clips, 12 steps, then export) ran on a Tesla T4 with torch 2.11.0+cu130:
downloads and hash checks, feature preparation, a dev pass, training with torchaudio's loss, checkpoint and export
all worked. It waited about 1 h 50 min in Kaggle's GPU queue and then used 0.04 GPU-hours. Training ran at about
0.45 s per batch of about 50 s of audio (over 100 times faster than real time) with 3 GB of GPU memory, so the full
run (about 39 h of audio, 4 epochs) should need about 2 to 3 GPU-hours, most of it data preparation and dev passes.
Four FOSD clips of the first 600 matched a held-out test sentence and were dropped.

## The run, 2026-12-27

`vi-ft-r2` version 1 ran on a Kaggle T4 from 10:58 to 12:33 UTC (after about 1 h 50 min in the queue), 5,728 steps,
no skipped batches. Kaggle counted 1.6 GPU-hours for it and the smoke run together.

- **Data:** FLEURS train 2,994 clips (9.1 h) and FOSD 24,781 clips (28.9 h) for training; dev 361 FLEURS clips and
  1,021 FOSD clips. 113 FOSD clips matched a held-out test sentence and were dropped, 2 were over 30 s.
- **Word error rate on dev, by epoch** (greedy, the scorer's normaliser; the epoch is chosen on the mean of the two):

| Epoch | FLEURS dev | FOSD dev |
|---|---|---|
| 0 (stock VietASR) | 7.31% | 10.47% |
| 1 | 5.19% | 7.68% |
| 2 | 5.08% | 7.06% |
| 3 | 4.82% | 6.91% |
| **4 (kept)** | **4.79%** | **6.79%** |

Round 1's best FLEURS dev was 5.05% (epoch 5 of 6). Both dev sets were still improving at epoch 4, so a second run
with 8 epochs (`vi-ft-r2-e8`, same data and code) was submitted; it is scored the same way when it finishes.

## How it runs

```sh
cd scripts/engine-eval
python -m gpu_pool submit gpu_pool/jobs/vi-ft-r2-smoke   # 1 h end-to-end check: a few hundred clips, then export
python -m gpu_pool submit gpu_pool/jobs/vi-ft-r2         # the run
python -m gpu_pool status
```

The job (`gpu_pool/jobs/vi-ft-r2/job.py`) downloads everything from pinned public sources and checks each file's
SHA-256, prepares features with the round-1 code, trains, and exports the best epoch into the three ONNX files.
`gpu_pool bundle` packs the repo code the job lists in `bundle.json` into its one script (no private dataset, no
secrets); run it before `submit` (`python -m gpu_pool bundle gpu_pool/jobs/vi-ft-r2`).
