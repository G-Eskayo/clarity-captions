# Serbian captions, step 1: which engine (#204)

Apple has nothing for Serbian on device (no SpeechTranscriber, DictationTranscriber, Translation or voice; checked on
macOS 27.0.1), so Seal needs its own engine (ADR 0032: Core ML on Apple, ONNX / sherpa-onnx on Android). Serbian and
Croatian are mutually intelligible, and Serbian Latin and Cyrillic are one deterministic mapping, so the first question
is whether the Croatian Seal already ships is good enough, or whether Serbian needs a model of its own. Results:
[`serbian-asr-comparison.md`](serbian-asr-comparison.md) (generated). Part of #204.

## Data

FLEURS `sr_rs` test split (`google/fleurs`, CC BY 4.0, dataset commit `70bb2e8`, the one #158 and #318 pinned): 700
clips, Serbian as spoken in Serbia (ekavian), read Wikipedia sentences, references in Cyrillic. #318's selection:
references with a digit left out (134), then the first **300 clips by `sha1(clip_id)`** (202 sentences, 0.88 h).
Fetched to `/Volumes/MARVIN-Cold/cache/seal-engines/europe/corpus/sr_rs/`, never committed; only aggregate scores are
published. Read speech only, which flatters every engine.

**Common Voice sr** is not in this run: the Hugging Face `mozilla-foundation/common_voice_*` repos are now empty
(Common Voice moved to the Mozilla Data Collective, which needs an account). The owner can sign in and fetch it later.

## Script-independent scoring

`edacc_eval/serbian.py`, tested in `tests/test_serbian.py`. Reference and hypothesis are both transliterated to Latin
(`to_latin`, exact for Cyrillic), then NFKC + casefold, `<...>` / `[...]` markers dropped, apostrophes and punctuation
become spaces. **WER and CER in Latin** are the headline; the same text taken on to Cyrillic gives the Cyrillic scores
(equal for words by construction, slightly different for characters because љ њ џ are one letter, not two). Also
reported: WER with the hooks folded (`č ć → c`, `š → s`, `ž → z`, `đ → d`), the share of output that came out in
Cyrillic, and the share of word errors that are only the yat reflex (`mjesto` for `mesto`, `vrijeme` for `vreme`):
Croatian writes ije / je where Serbian in Serbia writes e, so a Croatian model is charged for writing Croatian.
95% intervals: bootstrap over sentences, 1,000 resamples. Every engine is scored on the same 300 clips.

## Engines

All run on whole files, one engine in memory at a time, from files only. No NeMo, PyTorch or upstream model code: every
model is a published ONNX export read as data by sherpa-onnx 1.13.8 or ONNX Runtime 1.32 (`edacc_eval/serbian_run.py`,
`edacc_eval/whisper_onnx.py` with our own log-mel front end and byte-level BPE decode, tested in
`tests/test_whisper_onnx.py`).

| Engine | What runs | Licence | Pinned |
|---|---|---|---|
| **Parakeet Ultra, shipped** | `local:ultra-pal6` Core ML (the app's sha256-checked files), no language hint (it hears Serbian as Croatian) | CC BY 4.0 | `scripts/models/ultra-pal6.sha256` |
| Parakeet v3 int8, Android path | sherpa-onnx, CPU 8 threads | CC BY 4.0 | `csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8@47ae16f` |
| Apple Dictation hr-HR | Apple's Croatian on-device model on Serbian audio: the nearest Apple bar (ADR 0032 asks ours to beat Apple's) | system | macOS 26.7.3 |
| NVIDIA FastConformer hr | `stt_hr_fastconformer_hybrid_large_pc` (115M, ParlaSpeech-HR), transducer head, int8 | CC BY 4.0 | `Sporer/sherpa-onnx-stt-hr-fastconformer-hybrid-large-pc-int8@0cb38e6` |
| NVIDIA Nemotron 3.5 streaming | 0.6B cache-aware streaming, 1,120 ms chunks, int8, told `hr` (it has no Serbian) | **OpenMDW 1.1** | `csukuangfj2/sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-1120ms-int8-2026-06-11@cba1c96` |
| Whisper large-v3-turbo | OpenAI's, int8, told `sr` | MIT | `csukuangfj/sherpa-onnx-whisper-turbo@2ca6ff6` |
| Whisper large-v3 sr (Sagicc), **first 100 clips only** | Serbian fine-tune of Whisper large-v3 on Common Voice 13 + FLEURS sr **train**, int8 ONNX, greedy | MIT (base card Apache 2.0) | `Sagicc/whisper-large-v3-sr-onnx@792633a` |
| wav2vec2 XLS-R Južne vesti | CLASSLA's Serbian CTC model (300M, 58 h of a south Serbian news show) | **unspecified**: measured, not shippable until CLASSLA grants one | `OpenVoiceOS-Model-Exports/wav2vec2-xls-r-juznevesti-sr-onnx@780af10` |

Searched and left out: Serbian Whisper fine-tunes with no ONNX export (`Sagicc/whisper-medium-sr-*`,
`DrishtiSharma/whisper-*-serbian`, `classla/whisper-large-v3-mici-princ`), wav2vec2 models with no ONNX export
(`classla/wav2vec2-xls-r-parlaspeech-hr`, `dnikolic/wav2vec2-xlsr-530-serbian-colab`), `iluksic/nemotron-speech-
streaming-hr-0.6b` (`.nemo` only, NVIDIA Open Model License). NVIDIA publishes no Serbian model; its OpenMDW models
(Nemotron 3.5 ASR streaming and Transcribe 30B) list Croatian, not Serbian.

**Whisper large-v3 sr ran on 100 of the 300 clips** (the first 100 in clip-id order, `shards/sr-first100`, the same
audio): 1.55B parameters at about 1x real time on the loaded Mini, and 260 s a clip on the box. The report scores every
engine again on those 100 clips, so its row is still a paired comparison.

## Machine and run

The M4 Mac mini (16 GB), shared with the pipeline: one engine at a time, sequential (`scripts/engine-eval/
serbian-driver.sh`), a swap guard between engines (waits while `vm.swapusage` grows more than 1 GB in 10 minutes;
it never had to). Not run under `nice` by design, but zsh's `BG_NICE` started the background driver at nice 5 and the
machine's load average was 20 to 35 from other work, so the x-real-time column is a lower bound, not a benchmark.

```bash
E=/Volumes/MARVIN-Cold/cache/seal-engines/europe
cd scripts/engine-eval && python -m pytest tests/test_serbian.py tests/test_whisper_onnx.py
# FLEURS sr_rs at 70bb2e8 into $E/corpus/sr_rs/ (test.tsv, audio/test.tar.gz), models: $E/models/sr/fetch.sh
PYTHONPATH=$PWD $E/venv/bin/python -m edacc_eval.cli sr-shards --corpus $E/corpus --out $E/shards/sr
EVAL_REPO=$PWD/../.. ../../scripts/engine-eval/serbian-driver.sh   # all engines, then rewrites the report
```

## Findings (2026-12-19)

Full tables: [`serbian-asr-comparison.md`](serbian-asr-comparison.md). Latin-scored; Cyrillic scores are the same to
0.1 point for words, and 0.2 to 0.4 points higher for characters.

| Model | Licence | Size on disk | WER (95% CI) | CER (95% CI) |
|---|---|---|---|---|
| Whisper large-v3 sr (Sagicc), int8 · *100 clips* | MIT | 1.5 GB | **9.1%** (7.3–10.9) | 2.5% (1.9–3.1) |
| Whisper large-v3-turbo, int8 | MIT | 1.0 GB | 15.7% (14.2–17.3) | 4.4% (3.8–5.2) |
| **Parakeet Ultra, shipped (ultra-pal6)** | CC BY 4.0 | 475 MB (already in the app) | 19.0% (17.3–20.9) | 4.7% (4.2–5.3) |
| NVIDIA FastConformer hr, int8 | CC BY 4.0 | 133 MB | 19.6% (18.2–21.0) | 5.9% (5.4–6.5) |
| Parakeet v3 int8 (Android path) | CC BY 4.0 | 641 MB | 21.4% (19.7–23.4) | 5.6% (5.1–6.3) |
| Apple Dictation hr-HR (Apple's nearest) | system | n/a | 23.6% (22.0–25.5) | 11.1% (10.1–12.4) |
| wav2vec2 XLS-R Južne vesti | unspecified | 1.2 GB | 27.8% (26.3–29.5) | 6.8% (6.2–7.3) |
| Nemotron 3.5 streaming, told hr | OpenMDW 1.1 | 663 MB | 31.4% (29.8–33.2) | 7.5% (6.9–8.0) |

On the same 100 clips: Whisper large-v3 sr 9.1%, Whisper turbo 16.6%, shipped Parakeet 18.0%, Apple hr-HR 23.0%.

- **The Parakeet Seal already ships handles Serbian as Croatian at 19.0% WER, 4.7% CER**, 4.7 points better than
  Apple's Croatian model on the same audio (paired 95% CI 2.6 to 6.6) and 0.6 behind NVIDIA's Croatian-only model
  (a tie). On Croatian itself (#318's 300 hr_hr clips) it scores 12.5%: Serbian costs it 6.5 points.
- **Where those points go.** 10% of Parakeet's word errors are only the yat reflex: it writes Croatian `mjesto`,
  `vrijeme` where Serbia writes `mesto`, `vreme` (14% for the Croatian-only FastConformer). With no language hint it
  also drifts into Slovenian: 21 of 300 clips carry Slovenian-only words (`V toplij klimi`, `imajo`, `večje`). Its characters are nearly
  right (CER 4.7%, level with Whisper turbo's 4.4%): the losses are word forms, not hearing.
- **A Serbian fine-tune halves the error.** Sagicc's Whisper large-v3 fine-tune scores 9.1% against its own base
  family's 16.6% (turbo, same clips) and Parakeet's 18.0%. Part of that is home advantage: it was trained on FLEURS sr
  *train* (other sentences, same recording setup), so read it as the size of the prize, not a fair race. It writes
  Cyrillic, which the script-independent scorer handles.
- **No Whisper is a caption engine as it stands**: 1.0 to 1.5 GB, 30 s windows (not streaming), about 1x real time on
  the Mini's CPU here against Parakeet's 79x. Whisper turbo also answers in Cyrillic on a few clips (2% of its letters)
  and then drops the Serbian-only letters and mixes in Russian (`Таи е` for `Тај је`, `нормальни`, `Американцы`).
- **Nothing Serbian-specific is shippable as is.** CLASSLA's Južne vesti model has no licence, and at 27.8% loses to
  Parakeet anyway (it was trained on spontaneous south Serbian TV, not read speech). NVIDIA has no Serbian model;
  Nemotron 3.5 (OpenMDW) told Croatian is the worst here (31.4%).
- **Script is free.** Latin and Cyrillic score the same; the app can show either from the same model output with
  `SerbianScript` (CaptionCore), exact from Cyrillic, rule-based from Latin (tested both ways, lossy only for the rare
  д+ж, н+ј, л+ј outside the split table).

## Recommendation

**Decided (owner, 2026-12-19, PR #351):** option 1 below, with captions in **Cyrillic** until the user picks Latin in
Settings (`SerbianScript.standard`).

1. **Ship Serbian on the Parakeet Seal already has**, output through `SerbianScript` in the script the user picks
   (Settings, needs the owner's OK on the look). No download, no new model, Android gets the same weights; it beats
   Apple's nearest model. Label it as Croatian-based in the language list until step 2.
2. **Fine-tune Parakeet on Serbian** with the #203 / #220 pipeline (the Hebrew path): ParlaSpeech-RS (CC BY 4.0, no
   share-alike) plus FLEURS sr train, ekavian targets, held-out FLEURS test and JuzneVesti test (regional,
   spontaneous). The Whisper fine-tune says the prize is about half the errors; the yat and Slovenian-drift errors are
   exactly what a fine-tune fixes. Ship it as a Serbian language pack (#221).
3. Don't ship Whisper or a dedicated third-party model for Serbian captions.

**Built (2026-12-21):** option 1. Through the app's own path it scores 21.8% on 60 clips
([`shipped-path-languages.md`](shipped-path-languages.md)); the script choice sits under the caption language in Settings.

## For step 2: accent data that exist

Checked 2026-12-19; licences from the publishers' pages, to re-check before any training run.

**Serbian, regional and spontaneous**

| Set | What | Licence | Use |
|---|---|---|---|
| JuzneVesti-SR (CLASSLA, CLARIN.SI; `5roop/juzne_vesti`) | about 58 h train + 5 h test of *15 minuta*, an interview show from Niš: south Serbian (Prizren-Timok / Torlak-leaning) speech, spontaneous | CC BY-SA 4.0 | the best regional test set; training needs share-alike on the weights |
| ParlaSpeech-RS 1.0 (CLASSLA, `classla/ParlaSpeech-RS`) | National Assembly of Serbia, 277,764 aligned segments (58 GB), speakers from across Serbia with name, gender and birth year; Latin and Cyrillic text | **CC BY 4.0** | the Hebrew plan's parliament trick, already done for Serbian: the fine-tune set (no share-alike) |
| ParlaSpeech-HR, Mići Princ | Croatian parliament; *The Little Prince* in Chakavian dialect | CC BY-SA 4.0 / CC BY-SA | ijekavian and dialect contrast, not Serbian |
| FLEURS sr_rs train / dev | read Belgrade-standard speech, about 10 h | CC BY 4.0 | fine-tune and dev |
| Common Voice sr | read, small (a few hours), CC0 | CC0 | needs a Mozilla Data Collective account now |

No set we found labels speakers by Serbian region (Vojvodina, Šumadija, south, Kosovo, Montenegro or Bosnia ijekavian
Serbian); JuzneVesti is the only one tied to one region. The ijekavian Serbian of Bosnia and Montenegro is covered
indirectly by Croatian data (same reflex).

**English with a Serbian accent** (the owner's first ask, 2026-10-30)

| Set | Serbian L1 speakers | Licence | Use |
|---|---|---|---|
| Speech Accent Archive (George Mason) | yes, a few dozen readings of one paragraph | CC BY-NC-SA 2.0 | test only (non-commercial), too small to train |
| EdAcc (Edinburgh) | **none** (checked our copy: Macedonian and Bulgarian L1, no Serbian, Croatian or Bosnian) | CC BY-SA 4.0 | nearest-neighbour test only (South Slavic L1) |
| L2-ARCTIC | none (Arabic, Mandarin, Hindi, Korean, Spanish, Vietnamese) | CC BY-NC 4.0 | no |
| Common Voice English | self-described accents; some "Serbian" | CC0 | the only trainable source; needs the account above |
| Our own recordings | owner's family, with consent | ours | the real test set step 2 needs |

## For step 3: on-device Serbian ↔ English translation (list only, no build)

ADR 0026 comparison to come. Licences from the model cards (2026-12-19):

| Candidate | Direction | Size | Licence | Note |
|---|---|---|---|---|
| OPUS-MT `Helsinki-NLP/opus-mt-tc-big-sh-en` | BCMS → en | ~230M (Marian big) | CC BY 4.0 | reads Cyrillic and Latin; ONNX export exists (`OpenVoiceOS-Model-Exports/opus-mt-tc-big-sh-en-onnx`) |
| OPUS-MT `Helsinki-NLP/opus-mt-tc-base-en-sh` | en → BCMS | ~75M (Marian base) | CC BY 4.0 | target token picks `srp_Cyrl` / `srp_Latn`, so the script setting can drive it |
| OPUS-MT `opus-mt-en-sla` / `opus-mt-sla-en` | en ↔ Slavic | ~75M | Apache 2.0 | weaker multi-language fallback |
| M2M100 418M | any ↔ any, has sr | 418M | MIT | one model for many pairs; slower |
| MADLAD-400 3B | any ↔ any, has sr | 3B (about 1.5 GB at 4 bit) | Apache 2.0 | strongest open candidate, too big for older phones |
| NLLB-200 | | | CC BY-NC 4.0 | **out**: non-commercial (E16, E20) |

OPUS-MT is the path the app already uses for 1.3 (E20), so the tc-big / tc-base pair is the first thing to score.
