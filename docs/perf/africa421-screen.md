# Africa screen: Omnilingual 300M, language by language (#421)

2026-12-27, unattended on the M4 Mac mini. Part of #421 (the Africa pack, 1.1) and #323. Generated numbers:
[`africa421-results.md`](africa421-results.md) (do not edit by hand; JSON beside it). Evidence entry:
`2026-12-27-africa421-omnilingual-screen`.

## In plain words

- **Apple has none of these 13 languages on device**, so Omnilingual is the only engine and there is nothing to beat.
  The question is only: are the captions readable?
- **"Readable" here means no worse than Serbian**, the weakest language the app already ships (19.0% of words wrong on
  FLEURS). One word in five wrong, on clear read speech.
- **Only Swahili is readable today** (19.8% with v2, on the line). **Zulu is close** (6.3% of letters wrong; Zulu
  writes long words, so letters are the fair measure). **The other 11 fall short**: roughly a third to a half of
  words wrong.
- **Most mistakes are spelling, not hearing.** Letter error rates are 4.5% to 18%; a CTC model with no dictionary
  gets one letter wrong and loses the word. In Yoruba, Igbo and Wolof, tone marks and under-dots are a big share.
- **Use v2 for the one pack, with a small Amharic spacing rule.** v2 is better or tied in every language on FLEURS
  except Amharic, and v2's Amharic loss is only spacing: it writes "of", "in", "from" and "for" (የ በ ከ ለ) as separate
  words. Joining them back makes v2 equal to v1 on FLEURS and 5 points better on WAXAL's everyday speech.
- **FLEURS is not a clean test for this model** (Meta trained on it). On WAXAL's everyday speech, which the model
  didn't see, Amharic, Oromo, Luganda and Lingala score 42% to 50% wrong words with v2. On BibleTTS, one studio voice
  reading the Bible, Hausa and Yoruba read well (12% and 18%), but Meta's models have long trained on Bible
  readings, so that is the easy case, not the everyday one.
- **Oromo has a much better specialist**: Addis Scribe Oromo, 21.7% on WAXAL against Omnilingual's 41.3%. It is 667 MB
  for one language and was trained on WAXAL's own training split, so its WAXAL number is in-domain.
- **Fine-tuning on Kaggle looks workable** from the published fp32 ONNX with our own interpreter, about 3 to 6 free
  T4 hours a language. Plan below; nothing has been submitted.

## The bar: what "readable" means

Seal already ships Serbian on its own engine at **19.0% WER, 4.7% CER** (Parakeet `ultra-pal6`, FLEURS sr_rs, 300
clips, whole files; [`serbian-asr-comparison.md`](serbian-asr-comparison.md)), 21.8% through the live app path
([`shipped-path-languages.md`](shipped-path-languages.md)). It is the weakest caption language the app offers, so the
bar is **no worse than Serbian**:

- **Readable:** WER at most 20%. For **Zulu, Xhosa and Luganda**, whose spelling joins a whole phrase into one word
  (conjunctive orthography), WER overstates the damage, so the bar is **CER at most 6%** instead.
- **Close:** WER at most 30% and CER at most 8% (CER at most 8% for the three): what a dictionary or a short fine-tune
  usually closes.
- **Falls short:** anything else.

The verdict is read off FLEURS (the only set every language has), then checked against the held-out set where one
exists. A language should only be called readable if the held-out set agrees.

## Results (Omnilingual 300M CTC int8, whole files, Mac mini)

300 clips a language unless noted. 95% intervals in [`africa421-results.md`](africa421-results.md).
**WER / CER**, best version in bold.

| Language | FLEURS v1 | FLEURS v2 | Held-out set | Held-out v1 | Held-out v2 | Verdict (v2) |
|---|---|---|---|---|---|---|
| Swahili | 21.1 / 4.8 | **19.8 / 4.5** | – | – | – | **readable** (on the line: 18.3–21.4) |
| Zulu | 41.0 / 7.8 | **34.2 / 6.3** | – | – | – | **close** (CER bar) |
| Hausa | 31.9 / 7.5 | **30.1 / 7.0** | BibleTTS | **10.4 / 2.5** | 12.3 / 2.9 | falls short on FLEURS, just outside close; readable on Bible reading |
| Afrikaans (202) | 27.0 / 9.0 | 26.8 / 8.9 | – | – | – | falls short (CER) |
| Amharic | 35.8 / 9.0 | 48.5 / 10.1 | WAXAL | 55.4 / 19.8 | **49.8 / 17.6** | falls short |
| Amharic + join rule | 33.4 / 8.7 | **33.6 / 8.3** | WAXAL | 55.2 / 19.8 | **49.8 / 17.6** | falls short |
| Somali | 47.2 / 14.6 | **45.6 / 14.0** | – | – | – | falls short |
| Xhosa | 54.1 / 10.7 | **45.8 / 9.1** | – | – | – | falls short |
| Wolof | 46.5 / 13.9 | 45.8 / 13.6 | – | – | – | falls short |
| Igbo | 57.6 / 17.0 | **48.4 / 14.1** | – | – | – | falls short |
| Yoruba | 58.8 / 19.0 | **56.1 / 18.1** | BibleTTS (90) | **15.2 / 4.2** | 17.8 / 5.0 | falls short on FLEURS; readable on Bible reading |
| Oromo (FLEURS 40) | 80.2 / 21.7 | **77.2 / 20.5** | WAXAL | 57.1 / 13.7 | **41.3 / 9.3** | falls short |
| Luganda | – | – | WAXAL | 54.0 / 10.8 | **48.8 / 9.8** | falls short |
| Lingala (WAXAL 280) | – | – | WAXAL | 47.2 / 17.9 | 45.8 / 17.9 | falls short |

**Accent-blind WER** (tone marks and under-dots ignored), FLEURS v2: Yoruba 31.3%, Igbo 44.1%, Wolof 42.3%; the rest
change by under 1 point. Half of Yoruba's word errors are tone marks.

**Oromo specialist,** Addis Scribe Oromo (Nemotron 3.5 streaming fine-tune, sherpa-onnx int8, OpenMDW-1.1):
**WAXAL 21.7% / 5.8%** (19.5–24.2), FLEURS 59.3% / 17.3% (40 clips). Against Omnilingual v2: about 20 points better on
both. Its own card reports 21.1% on WAXAL, which matches.

Speed: 4x to 17x faster than real time on 4 to 6 Mac mini CPU threads, every language.

### Reading it

- **FLEURS and the held-out sets disagree, in both directions.** Amharic and Oromo do *better* on FLEURS than on
  WAXAL's everyday speech for v1, while v2 wins WAXAL clearly (Oromo by 15.8 points). Hausa and Yoruba do far better on
  BibleTTS than on FLEURS. One studio voice reading scripture is easy, and Meta's MMS line trained on Bible
  recordings; v1's lead there (about 2 points) fits a model that has heard those books before (**S**). Treat BibleTTS
  as the ceiling, WAXAL as the everyday case, FLEURS in between.
- **Oromo's FLEURS split is tiny (40 clips, 35 sentences)** and both models do badly on it (77% to 80%); WAXAL (300
  clips, 23 speakers) is the better guide for Oromo.
- **Lingala's WAXAL interval is wide** (38.9% to 53.9%): 20 of the 300 clips are 1-second recordings cut off by the
  collection app (WAXAL's own audit names this), and are left out of the score. A few long clips with unusual
  transcripts carry much of the rest.
- **Zulu and Xhosa:** v2 is 7 to 8 points better than v1. Zulu's CER (6.3%) is a hair over the readable bar.

## v1 or v2 (Decision `africa-version`)

**v2, with the Amharic join rule.** Paired over the same clips, v2 minus v1 (95% CI), WER points:

- **v2 better:** Swahili −1.3, Hausa −1.8, Yoruba −2.7, Somali −1.6, Igbo −9.2, Zulu −6.8, Xhosa −8.3, Oromo −3.0 (FLEURS)
  and −15.8 (WAXAL), Luganda −5.2, Amharic −5.6 (WAXAL).
- **Tie:** Wolof −0.8, Afrikaans −0.2, Lingala −1.4 (intervals cross 0).
- **v1 better:** Amharic on FLEURS (+12.7) without the join rule (+0.2, a tie, with it); Hausa and Yoruba on BibleTTS
  (+1.9, +2.6).

The rule (`africa421.join_amharic_proclitics`) joins a standalone የ, በ, ከ or ለ to the next word. It changes spacing
only, never a letter; the references write them as separate words only 2 times in 1,597 words (FLEURS, first 100 clips) and 5 in 8,124 (WAXAL). In the app it would be a
display rule like Greek's final sigma (`GreekFinalSigma`), applied to Amharic captions only. It is scored here on the
hypothesis side only and reported beside the raw output.

## Fine-tune plan (Kaggle T4) for the languages that fall short
Nothing here has been built or submitted. It is the brief for a `gpu_pool` job per language
(`scripts/engine-eval/gpu_pool/jobs/<name>/`, docs/perf/gpu-pool.md).

### Which languages, in what order

| Order | Language | Now (v2, FLEURS / held-out) | Target | Training data (commercially usable) | Held-out check | T4 hours (S) |
|---:|---|---|---|---|---|---:|
| 1 | **Yoruba** | 56.1% / BibleTTS 17.8% | ≤ 30% FLEURS (tone marks are half the gap) | FLEURS yo train (CC BY 4.0, ≈ 3 h, probably already seen) + BibleTTS yo train (CC BY-SA 4.0, ≈ 25-30 h from the 5.9 GB archive, **S**) + OpenSLR 86 (CC BY-SA 4.0) | FLEURS test (300). BibleTTS stops being held out once its train split is used (same single speaker) | 4-6 |
| 2 | **Amharic** | 33.6% with the join rule / WAXAL 49.8% | ≤ 25% FLEURS, ≤ 35% WAXAL | WAXAL `amh_asr` train (CC BY-SA 4.0, speaker-disjoint from its test) + FLEURS am train | FLEURS test + WAXAL test (300, 23 speakers) | 4-6 |
| 3 | **Hausa** | 30.1% / BibleTTS 12.3% | ≤ 20% FLEURS | FLEURS ha train + BibleTTS ha train (CC BY-SA 4.0, ≈ 80 h, one speaker; sample 20-30 h) | FLEURS test | 3-5 |
| 4 | Igbo, Somali, Xhosa, Wolof | 45-48% | ≤ 30% | FLEURS train only, unless Common Voice is opened (owner step) | FLEURS test | 3 each |
| – | Oromo | 77.2% / WAXAL 41.3% | – | – | – | **Don't fine-tune first: Addis Scribe Oromo is already 21.7% on WAXAL** (its own pack, 667 MB), or fine-tune Omnilingual on WAXAL `orm_asr` train if one pack must cover it |
| – | Swahili, Zulu | 19.8% / CER 6.3% | – | – | – | Not first: try a word list in decoding (cheap) before any training |

Before any training run for a language, try the cheap fix: a word-level language model or lexicon in CTC decoding,
since most errors are one wrong letter. Whether sherpa-onnx's offline CTC path takes a word LM for this model type is
**U** (not checked); if it doesn't, it is a decoder change on our side.

### Base weights: which file, which licence

| Candidate | What it is | Licence | Use it? |
|---|---|---|---|
| **sherpa-onnx fp32 v2 export**, `csukuangfj2/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-v2-2026-02-05`, `model.onnx` 1.31 GB (rev `18ae6735`) | The exact graph our int8 pack comes from, before quantisation | Apache-2.0 (Meta's, LICENSE in the repo) | **Yes, the recommended route** |
| sherpa-onnx fp32 v1 export, `csukuangfj/sherpa-onnx-omnilingual-asr-1600-languages-300M-ctc-2025-11-12`, 1.30 GB (rev `98ab94b2`) | Same, v1 | Apache-2.0 | For Amharic only, if the owner keeps v1 there (see below) |
| Meta's fairseq2 checkpoints, `dl.fbaipublicfiles.com/mms/omniASR-CTC-300M-v2.pt` (1.30 GB), card `omniASR_CTC_300M_v2`; recipe `workflows/recipes/wav2vec2/asr/configs/ctc-finetune.yaml` | The original weights and Meta's own training recipe | Apache-2.0 (code and weights) | Not unattended: it needs Meta's `omnilingual-asr` + fairseq2 code, and the export back to ONNX needs it again (sherpa's `export-onnx.py` imports `ASRInferencePipeline`). Same rule that stopped NeMo and icefall here before |
| HF transformers ports, e.g. `uctnlp/omniASR-CTC-300M-v2-Zulu-All-v2` (`Wav2Vec2ForCTC`, safetensors, parity checked to 1e-4) | Proof that the v2 300M is a plain wav2vec2 CTC | Apache-2.0 | Only the Zulu one is published, and it is already Zulu-tuned. No generic port found |

**Why the ONNX route works here.** sherpa's int8 file is `quantize_dynamic(model.onnx, op_types_to_quantize=["MatMul"],
weight_type=QUInt8)` of the fp32 export (k2-fsa `scripts/omnilingual-asr/export-onnx.py`, read 2026-12-27, **E**). So the fp32
graph is the int8 graph's 146 `MatMulInteger` + 98 `DynamicQuantizeLinear` turned back into `MatMul`, and the rest is
already counted (opset 14): Conv, MatMul, Add, Mul, Sub, Div, Pow, Sqrt, ReduceMean, Erf, Softmax, Mod, Reshape,
Transpose, Slice, Shape, Concat, Cast, Unsqueeze, Constant. Our interpreter (`vi_finetune/onnx_torch.py`, built for the
#319 zipformer) already has all of them but **Erf and Mod**, two one-line additions. The int8 file itself is no use for
training: its weights are uint8 with a scale, and gradients would have to flow through `DynamicQuantizeLinear`.

What the job does:

1. Load `model.onnx` (fp32 v2) with `OnnxModule(trainable=True)`; freeze the 7-layer conv feature encoder (the 8 `Conv`
   initialisers at the front; the usual wav2vec2 fine-tune choice), train the 24 transformer layers and the CTC head.
2. Input exactly as sherpa feeds it: 16 kHz mono, then per-utterance zero mean / unit variance with eps 1e-5
   (`offline-omnilingual-asr-ctc-model.cc`, `NormalizeFeatures`). Anything else trains a model the app never runs.
3. Labels: the vocabulary is **characters** (10,288 symbols in v2's `tokens.txt`, 9,812 in v1's; 4 is the space). Every
   character of the FLEURS references for yo, ha, am and sw is already in both vocabularies, NFC and NFD (checked
   2026-12-27), so no new output rows are needed. Text is NFC, lower-case, punctuation stripped, as the model writes.
4. Loss `torch.nn.functional.ctc_loss` (blank = id 0, `<s>`, as sherpa's greedy decoder treats it; verify on one clip
   that greedy decoding the interpreter's logits gives sherpa's text before training starts). One utterance per step,
   because the export has no padding mask, with gradient accumulation of 8; AdamW, lr 1e-5 to 5e-5, warm-up 500 steps,
   fp16 autocast on the T4. Meta's own low-resource suggestion is lr 1e-5, 5,000 steps, accumulation 4.
5. Augmentation the export can't do itself: speed perturbation 0.9/1.0/1.1 and additive noise on the waveform; the
   graph has no dropout, so stop on FLEURS dev.
6. Checkpoint every 20 min through `gpu_pool/checkpoint.py`; the job is resumable across Kaggle's 12 h cut.
7. `write_onnx` the best dev step into a copy of `model.onnx`, then the same `quantize_dynamic` call as sherpa's
   script gives `model.int8.onnx` (the Android pack, same runtime code). For iOS, our own ONNX→Core ML translator,
   4-bit palettised, as for the zipformers; exclude the conv front end from palettisation (the Hebrew lesson:
   4-bit front ends went silent).
8. Score the int8 file with `wave4-run` on the same FLEURS test and held-out shards as this screen, paired against
   the stock pack; a fine-tune that loses on the held-out set is not shipped even if FLEURS improves.

**One pack, many languages.** A fine-tune on one language can make the others worse (the one-file pack serves all
13). Either train on a mixture (the target language at about 50% of steps, the rest drawn from the other pack
languages' FLEURS train) and re-score every language, or ship per-language fine-tunes as separate packs. The first
keeps one file; the screen's re-score is the gate either way.

### Training data per language, with licences

FLEURS train is CC BY 4.0 but almost certainly already in Omnilingual's training data (the paper names FLEURS among its
sources, §3.3.1), so it adds little new. The useful additions:

| Language | Data | Hours (about) | Licence | Gated? | Notes |
|---|---|---:|---|---|---|
| Yoruba | BibleTTS `yoruba` train split (OpenSLR 129) | ≈ 25-30 (S) | CC BY-SA 4.0 | No | One studio speaker, Bible text: teaches tone marks, not voices. Mix with FLEURS train |
| Yoruba | Lagos-NWU Yoruba (SADiLaR) | 2.75 | CC BY 2.5 ZA | **Click-through** (owner) | 33 speakers |
| Yoruba | OpenSLR 86 (Google crowd-sourced Yoruba) | ≈ 4 (S) | CC BY-SA 4.0 | No | Multi-speaker read |
| Hausa | BibleTTS `hausa` train split | ≈ 80 (S) | CC BY-SA 4.0 | No | One speaker |
| Hausa, Yoruba, Igbo | NaijaVoices | ≈ 1,800 | **CC BY-NC-SA 4.0** | Yes | **Never for training** (non-commercial); Omnilingual already trained on it |
| Amharic | WAXAL `amh_asr` train (google/WaxalNLP v2.0) | large (≈ 100k+ clips) | CC BY-SA 4.0 | No | Natural speech. Its test split is our held-out set: train only on `train` |
| Amharic, Swahili, Wolof | ALFFA (OpenSLR 25) | ≈ 20 (am) | MIT | No | Already in Omnilingual's training data (paper §3.3.1) |
| Oromo | WAXAL `orm_asr` train | large | CC BY-SA 4.0 | No | |
| Lingala, Luganda | WAXAL `lin_asr`, `lug_asr` train | large | CC BY-SA 4.0 | No | |
| All | Common Voice | varies | CC0 | **Yes** (Mozilla Data Collective account + terms) | Owner step; Omnilingual trained on CV 22 |

**Share-alike.** CC BY-SA on training data: the usual reading is that model weights are not an adaptation of the
dataset, but that is a legal call (**S**), the same one PR #352 flagged for Thai. The owner decides before a BY-SA-trained
pack ships.

### Held-out sets (never trained on)

- FLEURS test, the 300 clips of this screen per language (and the rest of the digit-free split).
- WAXAL test (am, om, ln, lg) and BibleTTS test (yo, ha), the shards scored here. WAXAL `train` and `test` are
  speaker-disjoint for Amharic and Oromo (WAXAL card); for Lingala and Luganda use the `*_asr_v2` speaker-disjoint
  splits when training.

### Expected GPU time (T4, per language)

Estimate, **S** until the first run: 300M parameters, about 90 GFLOP of training per second of audio
(3 x forward); the interpreter's Python dispatch and batch-of-one keep a T4 near 2 TFLOP/s effective, so about 0.05 s of
GPU per second of audio, about **0.5 GPU-hours per 10 h of audio per epoch**. A 20-30 h mixture for 3-5 epochs plus
dev decoding: **3-6 T4-hours per language**, inside one 12 h session. The free quota is 30 GPU-hours a week (refresh
2027-01-02; 0 used per `gpu-pool/status.json` on 2026-12-27), so Yoruba, Amharic and Hausa fit in one week with room for
a retry. First run a 10-minute timed slice (`--minutes 10`, as `vi_finetune.train` does) to replace this estimate with
a measured one.

## Method

- **Engine:** Omnilingual ASR 300M CTC, the sherpa-onnx int8 builds, v1 (`…-300M-ctc-int8-2025-11-12`, pinned
  `6abf1ece`) and v2 (`…-300M-ctc-v2-int8-2026-02-05`, k2-fsa release). The same files the Android pack would ship.
  sherpa-onnx 1.13.8, greedy CTC, no language model, 4 threads on the M4 Mac mini, whole files. Not the app's live
  path: live costs Parakeet 1.4 to 3 points on top (shipped-path-languages.md), and the same is likely here (**S**).
- **FLEURS:** google/fleurs `70bb2e8` test split (CC BY 4.0). References with a digit are left out; then the first 300
  by sha1(clip id), the #318 rule, so the 100 clips #323 scored are the first 100 of these 300 and their results were
  reused. Oromo's test split has only 41 clips (40 digit-free), so Oromo is all 40. 95% intervals: 1,000 bootstrap
  resamples of FLEURS sentences.
- **Held-out sets, not FLEURS:**
  - **WAXAL** (google/WaxalNLP, pinned `v2.0` = `735f3682`, ungated), ASR test split, 300 clips by the same rule:
    Amharic, Oromo, Lingala (Digital Umuganda, CC BY-SA 4.0) and Luganda (Makerere, CC BY-SA 4.0). Natural speech:
    people describing pictures on their own phones. The interval resamples speakers (23 in the Amharic and Oromo
    samples, so their intervals lean on few people).
  - **BibleTTS** (OpenSLR 129, CC BY-SA 4.0, ungated): one studio voice reading Bible verses, 48 kHz, resampled to
    16 kHz. Yoruba's test split is only 40 verses, so its dev split is scored with it (90 digit-free verses in all;
    neither split is trained on). Interval by chapter.
- **Scoring:** #323's normaliser (`wave4.normalize_wave4`: NFKC, case-folded, punctuation to spaces, Amharic homophone
  letters folded). WER and CER pooled over clips. **Accent-blind WER** strips combining marks after NFD (Latin
  scripts only), so it shows how much of an error rate is tone marks and under-dots. **v2 minus v1** is paired over the
  same clips and the same resamples.
- **Amharic join rule:** the one-letter prepositions የ, በ, ከ, ለ joined to the next word, applied to the
  hypothesis only (`africa421.join_amharic_proclitics`). Reported beside the raw output, never instead of it.

## Data and licences

| What | Licence | Gated? | Used for | In Omnilingual's training data? |
|---|---|---|---|---|
| Omnilingual 300M CTC weights and the sherpa-onnx int8/fp32 exports | Apache-2.0 | No | the engine | – |
| FLEURS (google/fleurs `70bb2e8`) | CC BY 4.0 | No | scoring | **Yes**: named in the paper's training sources (§3.3.1); no statement that the test split was held out (**C**) |
| WAXAL ASR (google/WaxalNLP `v2.0`) am, om, ln, lg | CC BY-SA 4.0 | No | scoring (held out) | Not named; released Feb 2026, after the model. But am/om/ln come from Digital Umuganda's AfriVoice, which the paper cites among partner data (**C**) |
| BibleTTS (OpenSLR 129) yo, ha | CC BY-SA 4.0 | No | scoring (held out) | Not named. Meta's earlier MMS models trained on Bible readings, so the domain, maybe the text, may be familiar (**S**) |
| Common Voice | CC0 | **Yes** (Mozilla Data Collective account + terms) | not used | Yes (CV 22) |
| NaijaVoices (ha, ig, yo) | CC BY-NC-SA 4.0 | **Yes** | not used; scoring only if ever | Yes |
| NCHLT (af, zu, xh), Lagos-NWU Yoruba (SADiLaR) | CC BY 3.0 / CC BY 2.5 ZA | **Click-through terms** | not used | Not named (**U**) |
| ALFFA (am, sw, wo), OpenSLR 25 | MIT | No | not used (not held out) | Yes |

No audio and no transcript is in the repo: only error rates.

## Limits

- **FLEURS is probably not held out** for this model, so FLEURS numbers are likely flattered. WAXAL and BibleTTS are
  the check, and they disagree with FLEURS in both directions (below).
- **Read speech in quiet rooms** (FLEURS, BibleTTS) is the easy case. WAXAL is closer to real use but small: 23
  speakers each for Amharic and Oromo.
- **One BibleTTS voice:** Yoruba's held-out number is one man reading scripture, 90 verses.
- **Whole files on a Mac, not the live caption path on a phone.**
- **No Apple comparison:** Apple has no on-device model for any of these 13 languages on macOS 26.7.3 (checked in a test
  against `apple-speech-locales-macos-26.7.3.json`).
- **Not scored:** Kinyarwanda (not in FLEURS or WAXAL; Common Voice is gated), and the specialists (below).

## Specialists

| Model | Language | Licence | Scored? | Why or why not |
|---|---|---|---|---|
| **Addis Scribe Oromo** (`wasi-master/addis-scribe-oromo-streaming-sherpa-onnx` `593fd728`, from `addisai/addis-scribe-oromo-streaming` `75d604df`; a Nemotron 3.5 streaming fine-tune) | Oromo | OpenMDW-1.1 (accepted, PR #240) | **Yes**: WAXAL 21.7%, FLEURS 59.3% (40 clips) | Trained on WAXAL's training split, so WAXAL is in-domain for it. 667 MB int8 for one language. Streaming, the Android runtime we already use |
| `clixahealth/hohe-asr-amharic-onnx` (from `snapwre/hohe-asr-amharic`, a w2v-BERT 2.0 CTC) | Amharic | CC BY 4.0 | No | 877 MB int8, more than the whole 13-language Omnilingual pack (350 MB), and it needs a SeamlessM4T fbank front end we don't have in the eval harness. Worth scoring only if the Amharic fine-tune fails |
| `uctnlp/omniASR-CTC-300M-v2-Zulu-All-v2` | Zulu | Apache-2.0 | No | No ONNX: HF `Wav2Vec2ForCTC` safetensors only. Same architecture and vocabulary as Omnilingual v2, so its weights could in principle be written into the fp32 v2 ONNX graph, but its training data is not named ("all isiZulu ASR training data in our mix"). Zulu is already close on the stock model |
| NVIDIA `stt_rw_conformer_transducer_large` ONNX | Kinyarwanda | CC BY 4.0 | No | Kinyarwanda is in neither FLEURS nor WAXAL; the only test set is Common Voice, which is gated |
| Olaverse tone-restoration model (named in a third-party comment on #422) | Yoruba | not checked | No | Listed as a candidate only |

## What the owner has to do

- **Decide `africa-version`** (on the PR).
- **Common Voice** (Mozilla Data Collective account + terms) if Kinyarwanda should be scored, or Igbo, Somali, Xhosa
  and Wolof should get training data beyond FLEURS. Not opened here.
- **Click-through datasets** not opened here: NCHLT (SADiLaR; Afrikaans, Zulu, Xhosa) and Lagos-NWU Yoruba (SADiLaR).
- **Share-alike:** decide whether CC BY-SA training data (WAXAL, BibleTTS, OpenSLR 86) is acceptable for a shipped
  model's weights before a fine-tune trained on it ships.
