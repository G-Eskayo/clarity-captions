# Malay + Tagalog screen (#427)

2026-12-27, unattended on the M4 Mac mini. Part of #345 (1.1) and #323. Generated numbers:
[`malay-tagalog-results.md`](malay-tagalog-results.md) (do not edit by hand).

## In plain words

- **Tagalog is ready for a pack.** NCSpeech's Tagalog model gets about **1 word in 9 wrong**. That holds on the read
  sentences it was partly trained on (FLEURS, 11.1%) and on everyday speech it has never heard (11.2%): 16 people
  talking freely into their phones. Apple has no Tagalog engine on the device, so nothing has to be beaten. No
  fine-tune is needed.
  - The Android build to ship is the **CTC half of the model in 8 bits: 175 MB**. It is the fastest version, and as
    accurate as the full-precision one.
  - A first 8-bit build broke the model (half the words wrong). A safer way of rounding the weights fixed it. This is
    written down below so the next pack doesn't repeat it.
  - Omnilingual, the fallback that covers every language, is much worse on everyday Tagalog: 30.6% against 11.2%.
- **Malay ties Apple, so by our rule (ADR 0032) it falls short for now.** Scicom's small Malaysian model (42 MB) gets
  14.1% of words wrong against Apple's 13.7%. The gap is +0.4 points, and the 95% interval (−0.6 to +1.5) includes
  zero: a tie. It already gets more *letters* right than Apple (4.2% vs 5.5% CER). Its live, word-by-word version
  loses by 4.3 points.
  - A cheap fine-tune on Kaggle should close the gap (plan below, about 3 GPU-hours). Until then, Apple stays Malay's
    engine on Apple devices. On Android, Scicom is already the best engine we have.
- **No public held-out Malay set we can use without signing up.** The one that fits (Revolab's Malaysian benchmark)
  is gated. The owner has to accept its terms before it can be scored.

## What was scored, and on which path

- **Path: the Android path, engine only.** Each model is an ONNX file run by ONNX Runtime on the Mac mini's CPU, 4
  threads, one clip at a time.
  - NCSpeech runs through onnx-asr 0.13.0. Scicom and Omnilingual run through sherpa-onnx 1.13.8. ORT is 1.32.0.
  - Apple is `DictationTranscriber` ms-MY (macOS 26.7.3), through the repo's `engine-eval` tool, files only.
  - This is **not** the app's full live pipeline: no voice detection, no growing window, no Core ML build. The
    NCSpeech export splits its decoder differently from sherpa-onnx's NeMo format. Running it inside the app's
    sherpa-onnx host is pack-ticket work (see below).
  - Scicom's streaming export (640 ms chunks) is the nearest thing to the live path scored here.
- **FLEURS test** (`google/fleurs` at commit `70bb2e8`, CC BY 4.0): **every** test clip whose reference has no digit.
  That is the full split minus digits, not wave 4's 100 clips.
  - Malay `ms_my`: 622 of 749 clips (274 sentences, 1.8 h).
  - Tagalog `fil_ph`: 792 of 964 clips (279 sentences, 3.8 h).
  - Bootstrap unit: the FLEURS sentence, as in wave 4.
- **Held-out Tagalog: the Silencio Philippines Pack sample** (`SilencioNetwork/tagalog-filipino-speech` at commit
  `9fd981c`, **CC BY-NC 4.0: scored only, never trained on**).
  - Origin: consented, paid contributors recorded on their own devices (90% phones), unscripted answers to open
    prompts, human transcripts. Word timings come from a forced aligner. 90 recordings, 16 speakers, 2.0 h. The
    speakers are mostly from Manila, and 15 of the 16 are men.
  - Why it is held out: NCSpeech uploaded its weights on 2025-10-23, and Silencio published this set on 2026-08-07.
    The model card names FLEURS as its only public training set. Its other benchmark, Magic Data Tech's Tagalog
    corpus, needs registration.
  - Cut for captioning (`edacc_eval/silencio.py`): each recording is cut at pauses between aligned words into
    segments of at most 20 s. Boundaries fall inside the gaps. Segments with a digit in the reference are left out,
    as for FLEURS. That leaves 1,135 segments (26 dropped for digits).
  - Bootstrap unit: the **speaker**. With 16 speakers its intervals are wider than FLEURS'.
- **Scoring:** wave 4's normaliser, metrics and paired bootstrap (`wave4.score_language`): NFKC and casefold,
  punctuation to spaces, digits read as words where num2words can. Malay and Tagalog are Latin-script, so the
  accent-blind WER is reported too. It matches the plain WER here.

## Results (Ours)

WER, with the 95% interval. Full table (CER, speed): [`malay-tagalog-results.md`](malay-tagalog-results.md).

### Tagalog/Filipino (Apple: no engine)

| Model (build) | Size | FLEURS test, 792 clips | Silencio held-out, 1,135 segments / 16 speakers | Speed (x real time) |
|---|---:|---|---|---:|
| **NCSpeech, CTC head, int8 per-channel** | **175 MB** | **11.1% (10.2–12.1)** | **11.2% (9.6–15.3)** | 148x / 142x |
| NCSpeech, transducer, fp32 (as published) | 477 MB | 10.7% (9.7–11.6) | 10.5% (8.8–14.8) | 84x / 78x |
| NCSpeech, transducer, int8 per-channel | 190 MB | 11.7% (10.8–12.7) | 12.8% (10.7–17.8) | 73x / 42x |
| Omnilingual 300M v1, int8 (floor) | 350 MB | 18.2% (17.1–19.3) | 30.6% (25.3–41.6) | 10x / 13x |
| Omnilingual 300M v2, int8 | 350 MB | 19.0% (17.8–20.1) | 30.7% (25.6–41.5) | 15x / 9x |

- NCSpeech's card reports 9.34% on FLEURS with its own normalisation. Our 10.7% for the same weights is close: our
  normaliser differs, and we leave out the clips with digits.
- **The training-data worry didn't come true.** FLEURS is in NCSpeech's training data, but its held-out score is the
  same (11.2% vs 11.1% for the CTC build). Omnilingual loses 12 points going from read to spontaneous speech.

### Malay (Apple: `DictationTranscriber` ms-MY)

FLEURS test, 622 clips; gap = ours minus Apple, paired on the same clips.

| Model (build) | Size | WER | CER | Gap vs Apple, WER points | Verdict |
|---|---:|---|---|---|---|
| Apple `DictationTranscriber` ms-MY | on device | 13.7% (12.5–15.1) | 5.5% (4.9–6.2) | – | – |
| **Scicom Tiny-Malaysian-STT-CTC v6**, int8, whole clips | 42 MB | 14.1% (12.8–15.5) | **4.2% (3.7–4.7)** | +0.4 (−0.6 to +1.5) | **tie** |
| Scicom, streaming export, 640 ms chunks | 41 MB | 18.0% (16.6–19.4) | 5.7% (5.1–6.2) | +4.3 (+3.3 to +5.2) | Apple |
| Omnilingual 300M v1, int8 | 350 MB | 25.9% (24.4–27.5) | 5.5% (5.1–6.0) | +12.1 (+10.9 to +13.4) | Apple |
| Omnilingual 300M v2, int8 | 350 MB | 25.3% (23.7–27.0) | 5.4% (5.0–5.9) | +11.6 (+10.4 to +12.8) | Apple |

- Scicom's card reports 16.2% on FLEURS Malay. Ours is 14.1%: different normaliser, no digit clips.
- Scicom's letters are better than Apple's but its words are not, so its misses are mostly one or two letters per
  word. That is the kind of error a little in-domain fine-tuning fixes (it did for Vietnamese, #319).

## int8 for NCSpeech: what broke and what works

- The published ONNX is fp32 only: encoder 456 MB + decoder/joint 21 MB (transducer), or 458 MB with the CTC head.
- **A plain dynamic int8 quantize** (MatMul weights, unsigned, one scale per tensor, as many sherpa exports are made)
  **broke the transducer: 50.4% WER on FLEURS, 48.1% held-out.** The CTC head made the same way was fine (11.3% /
  11.3%), so the damage is in the transducer's decoder/joint.
- **Per-channel, signed int8** (`quantize_onnx_int8.py --per-channel --qint8`) keeps it. On the same 100 clips:
  11.8% against fp32's 10.8%. Leaving attention's activation x activation MatMuls in fp32 changed nothing (onnxruntime
  already skips them).
- **Sizes, int8 per-channel:** CTC build **174.5 MB** (+ 12 kB vocab). Transducer: encoder 172.4 MB + decoder/joint
  17.2 MB = 189.6 MB. Wave 4 guessed ≈120 MB. The difference is the convolution weights, which a MatMul-only
  quantize leaves in fp32.
- Recommendation for the pack: **the CTC build.** It is the smallest, the fastest, and within the noise of the best
  on both test sets. CTC also needs no decoder loop, so it is simpler to host.

## Verdicts

| Language | Verdict | Why |
|---|---|---|
| **Tagalog/Filipino** | **Usable: build the pack** | 11.1% FLEURS / 11.2% held-out spontaneous speech, readable. Apple has no engine. |
| **Malay** | **Falls short (tie with Apple)** | +0.4 points (−0.6 to +1.5): it doesn't beat Apple. Fine-tune it (below). Scicom stays the Android engine meanwhile, the best we have there. |

## Malay fine-tune plan (Kaggle, not built or submitted)

- **Base:** Scicom Tiny-Malaysian-STT-CTC v6 (`Scicom-intl/Tiny-Malaysian-STT-CTC` at `c190b4a`, Apache-2.0,
  36.8M, zipformer2 encoder + CTC, int8 ONNX).
  - Scicom publishes only ONNX. We read it as data with our own interpreter (`vi_finetune/onnx_torch.py`, built for
    a zipformer2 in #319), the way the Vietnamese fine-tune was done.
  - **Missing work:** a CTC loss in place of `vi_finetune`'s transducer loss, and a check that the interpreter
    covers Scicom's ops. The export is int8, so its weights are dequantized first (`DequantizeLinear` on stored
    weights) and requantized after.
- **Training data, commercially usable:** FLEURS `ms_my` train + dev (CC BY 4.0, 2,991 clips, 10.4 h, read Wikipedia
  sentences).
  - Optional second stage: the Malay part of YODAS2 (`espnet/yodas2`, `ms000`, CC-licensed YouTube; the dataset
    card says CC BY 4.0). Use the human-uploaded subtitles only, and check each video's licence before training.
  - The mesolitica Malaysian sets are left out: no licence on their cards.
- **Never trained on:** FLEURS `ms_my` **test** (the 622 clips above), and Revolab ASR-Benchmark-Public once the
  owner accepts its terms (gated). Revolab is Malaysian conversational speech. It is the check that a FLEURS-flavoured
  fine-tune doesn't hurt everyday Malay.
- **Win condition:** the paired 95% interval of fine-tune minus Apple on FLEURS test lies entirely below 0. Revolab
  must also not regress against the base model.
- **GPU estimate (T4):** 37M parameters, 10.4 h × about 20 epochs = about 210 h of audio. The interpreter is slower than
  native torch. At 60 to 100x real time on a T4 that is **about 2 to 3 GPU-hours**, plus 1 h for the YODAS stage if
  used. It fits in one Kaggle session with checkpoints (`gpu_pool`).
- If the fine-tune still ties: FastConformer from NCSpeech's encoder (CC BY 4.0) with a new Malay tokenizer. That
  needs the FastConformer ops in our interpreter (Conv1d, BatchNorm, relative-position attention), about 10 to 15
  GPU-hours.

## Licences

| Item | Pinned | Licence | Use here |
|---|---|---|---|
| FLEURS `fil_ph`, `ms_my` | `google/fleurs@70bb2e8` | CC BY 4.0 | scoring |
| Silencio Tagalog sample | `SilencioNetwork/tagalog-filipino-speech@9fd981c` | CC BY-NC 4.0 | **scoring only, never training** |
| NCSpeech `stt_tl_fastconformer_hybrid_large` | `NCSpeech/...@65c5ccc` (`.nemo`, config read as data only) | CC BY 4.0: **credit NCSpeech** in the app | the Tagalog pack's weights |
| ONNX export of it | `OpenVoiceOS-Model-Exports/stt-tl-fastconformer-hybrid-large-onnx@e7eb840` | CC BY 4.0 (credit NCSpeech and OpenVoiceOS) | scored, and the int8 builds |
| Scicom Tiny-Malaysian-STT-CTC | `Scicom-intl/Tiny-Malaysian-STT-CTC@c190b4a` | Apache-2.0 (training data partly unknown, U) | scored |
| Omnilingual 300M v1 / v2 (sherpa-onnx int8) | as in wave 4 `PINS.txt` | Apache-2.0 | scored (floor) |
| Apple `DictationTranscriber` | macOS 26.7.3 | system | scored (Malay) |
| Vosk Tagalog | – | CC BY-NC-SA | **not scored**: non-commercial, and Kaldi rather than ONNX. It adds nothing a pack could use. |

**Gated, left for the owner:** Revolab `ASR-Benchmark-Public` (Malay held-out, CC BY 4.0, accept terms on Hugging
Face); `sil-ai/bloom-speech` (Tagalog among others, mostly NC, gated); Magic Data Tech Tagalog (registration, the
set NCSpeech reports 16.1% on). Not used: a 50-clip re-upload of Bloom's Tagalog inside
`MERaLiON/sea_audiobench_datasets_ASR`, because it would sidestep Bloom's gate. Also not used: the Filipino Speech
Corpus re-upload (`sapinsapin/filipinospeechcorpus`, MIT on the re-upload, but the original corpus's licence is
unclear and it may be in NCSpeech's training data).

## Limits

- Engine-only, on whole clips or pause-cut segments. The app's live path will score somewhat worse, as Scicom's
  streaming row shows for Malay.
- The held-out Tagalog set is small (16 speakers, 15 of them men, mostly Manila). Its interval (9.6–15.3% for the
  CTC build) is wide. Its segment boundaries come from a forced aligner, and a boundary that clips a word charges every
  engine alike.
- Malay has no held-out set yet (Revolab is gated). The Malay verdict is FLEURS read speech only.
- Speeds are the M4 Mac mini's CPU at 4 threads, while another agent's jobs shared the machine. Phone speeds are not
  measured.

## Reproduce

Data and models on `/Volumes/MARVIN-Cold/cache/seal-engines/tl427/`. Each driver stage runs through the machine's
test slot:

```
EVAL_REPO=<worktree> T427_STAGES="shards quantize tl-ctc-int8 ..." scripts/engine-eval/tl427-driver.sh
```

Stages and pins are in `scripts/engine-eval/tl427-driver.sh`. The report comes from `python -m edacc_eval.cli
report-427`.
