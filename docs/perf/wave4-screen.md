# Wave 4 screen: Asia and Africa (#323)

2026-12-19, unattended on the M4 Mac mini. Part of #317. The ticket named Hindi, Indonesian, Turkish and Thai, plus
Swahili, Amharic, Hausa and Yoruba. The owner asked on 2026-12-19, "are we doing more African languages? What about
Asian?", so the screen covers **15 Asian** and **12 African** languages.

**Rule (ADR 0032, PR #328):** Seal's own engine has to beat Apple's in every language. It must also run on Android,
so every candidate here has an ONNX or sherpa-onnx build. A language where Apple wins gets a beat-Apple ticket, never
"keep Apple".

**What's here:**

- What Apple offers on this Mac, read from its APIs today.
- The best open model per language, with a commercial-use licence check.
- Our own FLEURS scores for the ticket's 8 languages: 100 clips each, every candidate, and Apple's dictation engine
  where it has one.
- A shortlist for the owner to decide on.

Generated scores: [`wave4-fleurs-results.md`](wave4-fleurs-results.md) (do not edit by hand).

**Tiers** (the research skill's): **E** Established, **C** Contested, **S** Speculative, **U** Unknown. Every
accuracy figure not marked **Ours** is the model author's own. Different cards normalise differently, so compare them
across rows only roughly.

**Licence key:**

- **ok:** Apache-2.0, MIT, CC BY 4.0, CC0, OpenMDW-1.1 (OpenMDW was accepted by the owner, PR #240).
- **SA:** CC BY-SA. Usable, but share-alike needs a call.
- **NO:** non-commercial, a revenue cap, research-only or AGPL.

## The answer in brief

- **Apple covers 9 of the 27 languages on device, and none of the 12 African ones.**
  - Japanese, Korean, Mandarin and Cantonese are on `SpeechTranscriber`.
  - Hindi, Indonesian, Turkish, Thai and Malay are on `DictationTranscriber` only.
  - macOS 26.7.3 (this Mac); 27 probably moves Hindi to `SpeechTranscriber`.
- **Open models cover all 27 with a licence a paid app can use.**
  - Omnilingual 300M (Apache-2.0) alone covers every one of them.
  - 16 of the 27 also have a specialist model with an ONNX build: 6 Indic IndicConformers, Malay, Tagalog, Thai
    (share-alike), Japanese, Korean, Mandarin, Amharic, Kinyarwanda, Oromo and Zulu.
  - No clean specialist exists for Turkish, Indonesian (no ONNX export yet), Cantonese, or 8 of the 12 African
    languages.
- **Measured (Ours, FLEURS read speech, 100 clips each)**, in the 4 languages where Apple has an engine:
  - **Hindi is a clear win:** IndicConformer-hi, 120M, 138 MB int8, MIT. 9.2% WER against Apple's 27.7%.
  - **Indonesian, Turkish and Thai are Apple wins today**, by 7 to 13 points.
    - Indonesian's loss is mostly spelling: Omnilingual's CER beats Apple's (3.9% vs 5.0%), but it has no language
      model, so one wrong letter costs a whole word.
    - Turkish's best open model, Nemotron 3.5 (680 MB), is 3.9 points behind.
    - Thai: Apple's CER is half the best open model's.
- **Africa (Apple has nothing):** Omnilingual 300M scores Swahili 20.8% WER (CER 4.6%), Hausa 29.4%, Amharic 37.5%,
  Yoruba 55.2% (30.9% with tone marks ignored).
  - It is usable as the only on-device engine, with the read-speech caveat; Yoruba is the weakest.
  - Neither Dolphin model covers any African language. Measured on the Asian four, Dolphin never beats Apple.
- **One multilingual model vs packs (#322):** the measurements favour **packs where a specialist exists** (Hindi:
  9.2% for IndicConformer against 31.3% for Omnilingual). Omnilingual is the floor for everything else.

## Measured: FLEURS, 100 clips a language (Ours)

Full table with 95% intervals, CER and speed: [`wave4-fleurs-results.md`](wave4-fleurs-results.md).

**Headline** is WER, except Thai's, which is CER. **Gap** = ours minus Apple, paired over the same clips, with a 95%
interval.

| Language | Apple (`DictationTranscriber`) | Best open model | Its size (int8) | Gap to Apple, points (95% CI) | Verdict | Omnilingual 300M v1 / v2 | Dolphin base / small |
|---|---:|---|---|---|---|---:|---:|
| Hindi | 27.7% | IndicConformer-hi **9.2%** | 138 MB | −18.5 (−21.2 to −15.8) | **ours** | 32.9 / 31.3 | 35.7 / 37.9 |
| Indonesian | **7.9%** | Dolphin-small 15.3% | 250 MB | +7.4 (+4.6 to +11.0) | **Apple** | 21.4 / 20.1 | 25.1 / 15.3 |
| Turkish | **13.3%** | Nemotron 3.5 streaming 17.2% | 680 MB | +3.9 (+1.1 to +6.5) | **Apple** | 26.6 / 26.3 | 97.7 / 98.4 (no Turkish) |
| Thai (CER) | **5.5%** | Dolphin-small 11.0% | 250 MB | +5.4 (+3.3 to +7.7) | **Apple** | 11.4 / 12.9 | 12.9 / 11.0 |
| Swahili | none | Omnilingual v2 20.8% | 350 MB | – | ours (only engine) | 21.9 / 20.8 | not covered |
| Hausa | none | Omnilingual v2 29.4% | 350 MB | – | ours (only engine) | 31.5 / 29.4 | not covered |
| Amharic | none | Omnilingual v1 37.5% | 350 MB | – | ours (only engine) | 37.5 / 51.0 | not covered |
| Yoruba | none | Omnilingual v2 55.2% | 350 MB | – | ours (only engine) | 58.7 / 55.2 | not covered |

**Also scored:**

- **Hindi:** Nemotron 3.5 streaming, 11.1% (ours, −16.6); Vaani FastConformer, 22.3% (ours, −5.4, but about 440M).
- **Nemotron on Indonesian and Thai:** 99% and 137% CER. It doesn't support them.

**Reading it:**

- **IndicConformer-hi's 9.2% may be helped by its training data** (AI4Bharat's corpora, not FLEURS as far as the card
  says, **S**). The IndicVoices conversational test is the check before shipping.
- **Apple's Hindi is weak** (27.7% WER, 15.5% CER): many word-boundary and English-loanword errors.
- **Omnilingual makes spelling errors, not hearing errors.** Its CER is low everywhere (3.9% to 10.7%, Yoruba 17.5%)
  while its WER is high. A CTC model with no language model gets one letter of a word wrong and loses the word.
  A word-level language model or lexicon in decoding (sherpa-onnx supports one for CTC) is the cheapest thing to try
  before a new model. **S** until measured.
- **Omnilingual v2 beats v1 in 6 of 8 languages** by 0.3 to 2 points. It loses Amharic badly (51.0% vs 37.5%) and
  Thai (12.9% vs 11.4% CER). One pack means one version, so Amharic would need v1 or a fine-tune.
- **Speed** (Mac mini CPU, shared): IndicConformer 47x real time, Omnilingual 3–11x, Nemotron 3x. Every model runs
  faster than real time.


## Apple on this Mac

Read today with [`scripts/speech-locales/probe.swift`](../../scripts/speech-locales/probe.swift):
[`apple-speech-locales-macos-26.7.3.json`](../research/apple-speech-locales-macos-26.7.3.json). **E.**

- **This Mac runs macOS 26.7.3, not 27.** The lists match 26.5.1's exactly: `SpeechTranscriber` 30 locales,
  `DictationTranscriber` 54. 27's `SpeechTranscriber` probably adds Hindi
  ([`languages-batch.md`](../research/languages-batch.md) §2, **S**). The probe on the owner's macOS 27 laptop would
  settle it.
- **Of the 27 languages, Apple has an on-device engine for 9, all in Asia:**
  - `SpeechTranscriber`: Japanese, Korean, Mandarin, Cantonese.
  - `DictationTranscriber` only: Hindi, Indonesian, Turkish, Thai, Malay.
- **Apple has nothing on device for the other 18:** 6 Asian languages (Tagalog/Filipino, Tamil, Telugu, Marathi,
  Gujarati, Punjabi) and all 12 African ones. On those Seal's model is the only on-device engine, on iPhone as well as
  Android.

## Asia

**Apple** shows its best on-device engine: **ST** = `SpeechTranscriber`, **Dict.** = `DictationTranscriber`.
**Speakers** are total / first-language (L1), in millions (Ethnologue 2026 via Wikipedia).

| Language | Speakers | Apple | Best open candidate (ONNX / sherpa-onnx build) | Licence | Size (int8) | Published accuracy | Ours, FLEURS (100 clips) |
|---|---|---|---|---|---|---|---|
| Mandarin | 1,183 / 988 | ST | **X-ASR-zh-en**, streaming zipformer, `sherpa-onnx-x-asr-480ms-streaming-zipformer-transducer-zh-en-int8-2026-06-05`. SenseVoice-Small (234M) is more accurate but has a custom licence | X-ASR: ok (Apache). SenseVoice: FunASR Model Licence ("reference and learning purposes only", a non-disparagement clause): **C, legal read needed** | 134 MB; SenseVoice 166 MB | SenseVoice AISHELL-1 CER 2.96 (E). Dolphin FLEURS 4.6 | – |
| Hindi | 611 / 347 | Dict. (ST probably on 27, S) | **IndicConformer-hi**, 120M CTC, `OpenVoiceOS-Model-Exports/ai4bharat-indicconformer-hi-onnx` | ok (MIT; the upstream repo is gated) | 138 MB | IndicASR (its 130M predecessor) IndicVoices 15.0 WER (proxy, E); Nemotron 3.5 FLEURS 6.8–8.1 | IndicConformer-hi **9.2%** WER vs Apple 27.7%: **ours wins** (−18.5 points, CI −21.2 to −15.8). Nemotron 11.1, Vaani 22.3, Omnilingual v2 31.3 (tie), Dolphin 35.7 |
| Indonesian | 255 / 78 | Dict. | **PixelML `sea-asr-id`**, 112M, streaming. No ONNX export found (U). Measured stand-in: Omnilingual / Dolphin | ok (Apache) | ≈65 MB at 4-bit (S, scaled) | FLEURS 9.0 WER (E) | Apple **7.9%**. Ours: Dolphin-small 15.3, Omnilingual v2 20.1 (its CER, 3.9%, beats Apple's 5.0%). **Apple wins** |
| Punjabi | ≈157 L1 (C) | none | **IndicConformer-pa**, `…-indicconformer-pa-onnx` | ok (MIT, gated) | ≈138 MB | IndicASR 12.9 WER (proxy) | – |
| Japanese | 126 / 124 | ST | **ReazonSpeech k2 v2** zipformer, 159M, `sherpa-onnx-zipformer-ja-reazonspeech-2024-08-01`. Small: Vosk small-ja (39 MB) | ok (Apache; corpus CDLA-Sharing + Japanese Art. 30-4, C) | U | Vosk small CSJ CER 9.5; SenseVoice CV 12.0; Cohere nano FLEURS CER 4.2 (456M) | – |
| Marathi | 99 / 83 | none | **IndicConformer-mr** | ok (MIT, gated) | ≈138 MB | IndicASR 18.2 | – |
| Telugu | 96 / 83 | none | **IndicConformer-te** | ok (MIT, gated) | ≈138 MB | IndicASR 26.8 | – |
| Turkish | 94 / 86 | Dict. | **No small clean model** (E absence). Nemotron 3.5 streaming 0.6B, `sherpa-onnx-nemotron-3.5-asr-streaming-0.6b-560ms-int8-2026-06-11`; Omnilingual 300M | ok (OpenMDW) / ok (Apache) | 680 MB / 350 MB | Nemotron FLEURS 11.2–12.3 (E). `mihuai` 66M: revenue cap, **NO** | Apple **13.3%**. Ours: Nemotron 17.2 (+3.9, CI +1.1 to +6.5), Omnilingual v2 26.3; Dolphin 98 (it has no Turkish). **Apple wins** |
| Malay | ≈90 L1 (+180 L2) | Dict. | **Scicom Tiny-Malaysian-STT-CTC**, 37M zipformer2 CTC, sherpa-format `model.int8.onnx` | ok (Apache; training data U) | 42 MB | Malaysian benchmark 14.6 WER (E). Dolphin FLEURS 12.9. **#427 (Ours): 14.1% FLEURS, ties Apple's 13.7%** ([malay-tagalog-screen.md](malay-tagalog-screen.md)) | – |
| Tagalog/Filipino | 87 / 33 | none | **NCSpeech `stt_tl_fastconformer_hybrid_large`**, 115M, `OpenVoiceOS-Model-Exports/stt-tl-fastconformer-hybrid-large-onnx` (fp32 only) | ok (CC BY) | 456 MB fp32, ≈120 MB int8 (S); measured 175 MB int8 CTC (#427) | FLEURS 9.3 WER, but FLEURS is in its training data (C). **#427 (Ours): 11.1% FLEURS, 11.2% on held-out spontaneous speech** ([malay-tagalog-screen.md](malay-tagalog-screen.md)) | – |
| Cantonese | 86 / 85 | ST | SenseVoice-Small (licence C). WSYue u2pp: trained on WenetSpeech-Yue (CC BY-NC) | C / **NO (C)** | 166 / 117 MB | SenseVoice CV yue CER 7.1 | – |
| Tamil | 86 / 79 | none | **IndicConformer-ta** | ok (MIT, gated) | ≈138 MB | IndicASR 31.2 | – |
| Korean | 82 / 82 | ST | k2-fsa streaming zipformer 79M, `sherpa-onnx-streaming-zipformer-korean-2024-06-16`; Cohere Transcribe 2.0 nano (456M) | ok (Apache; KsponSpeech terms C) / ok | U / 516 MB | Kspon CER 9.9–11.1; Cohere nano FLEURS CER 2.7 | – |
| Thai | 71 / 27 | Dict. | **Typhoon ASR Edge**, 33M, `pythainlp/pythaiasr-typhoon-asr-edge-onnx`. Typhoon streaming 115M (CC BY) has no ONNX | **SA** (Edge weights CC BY-SA) / ok | 38 MB | Edge GigaSpeech2-typhoon CER 7.6, LOTUSDIS 30.4 (E). Dolphin FLEURS 11.3 | CER: Apple **5.5%**. Ours: Dolphin-small 11.0, Omnilingual v1 11.4. **Apple wins** |
| Gujarati | 62 / 58 | none | **IndicConformer-gu**; Vosk small-gu (100 MB, Apache) | ok | ≈138 MB | IndicASR 21.4; Vosk 20.5 | – |

## Africa

Apple has no on-device engine for any of these 12 languages (E, probe above).

| Language | Speakers | Best open candidate (ONNX / sherpa-onnx build) | Licence | Size (int8) | Published accuracy | Ours, FLEURS (100 clips) |
|---|---|---|---|---|---|---|
| Swahili | ≈95 (C) / 4–5 | **Omnilingual 300M** (nothing small and good exists, E). Nemotron Swahili fine-tune 600M: `.nemo` only | ok (Apache) / ok (OpenMDW) | 350 MB | Fine-tune FLEURS ≈30 WER; Omnilingual 7B (the ceiling, not the phone model) CER 2.8 | Omnilingual v2 **20.8%** WER, CER 4.6% |
| Hausa | 94 / 58 | **Omnilingual 300M**. Nemotron Hausa fine-tune 600M (33.5 WER, own test). CLEAR-Global w2v-bert: trained on NaijaVoices (NC) | ok / ok / **NO (C)** | 350 MB | – | Omnilingual v2 **29.4%** WER, CER 7.1% |
| Amharic | 78 / 39 | **`hohe-asr-amharic`** 606M, `clixahealth/hohe-asr-amharic-onnx`; Omnilingual 300M | ok (CC BY) / ok | ≈600 MB (S) / 350 MB | hohe FLEURS 17.9 WER (E) | Omnilingual v1 **37.5%** WER, CER 9.3% (v2 is worse: 51.0%) |
| Yoruba | 53 / 48 | **Omnilingual 300M** (no clean specialist) | ok | 350 MB | 7B ceiling CER 9.0 | Omnilingual v2 **55.2%** WER, CER 17.5%; 30.9% with tone marks ignored |
| Oromo | 45.5 L1 | **Addis Scribe Oromo**, 600M, streaming, community sherpa build `wasi-master/addis-scribe-oromo-streaming-sherpa-onnx` | ok (OpenMDW) | 658 MB encoder | WAXAL 21.1 WER / 6.8 CER (E) | – |
| Igbo | ≈34 L1 | **Omnilingual 300M**; whisper-small Igbo (242M, data U) | ok | 350 MB | 7B ceiling CER 9.1 | – |
| Somali | 24 L1 | **Omnilingual 300M**; whisper-small Somali (242M, WER U) | ok | 350 MB | 7B ceiling CER 6.1 | – |
| Kinyarwanda | ≈15 L1 | **NVIDIA `stt_rw_conformer_transducer_large`**, 120M, `OpenVoiceOS-Model-Exports/nvidia-rw-conformer-transducer-large-onnx` | ok (CC BY) | 142 MB | Common Voice 9 test WER 16.2 (E) | – |
| Zulu | 13.6 L1 | **`uctnlp/omniASR-CTC-300M-v2-Zulu-All-v2`**, a Zulu fine-tune of Omnilingual 300M (so the same export path, S) | ok (Apache) | ≈350 MB | Validation WER 17.8 only; 7B ceiling CER 17.9 (weak) | – |
| Xhosa | 8 L1 (+11 L2) | **Omnilingual 300M** | ok | 350 MB | 7B ceiling CER 4.9 | – |
| Wolof | 8.2 L1 / 18 | **Omnilingual 300M**; whisper-small Wolof ONNX `Yvkwa/wolof-asr-onnx` (MIT, WER U) | ok | 350 MB | 7B ceiling CER 11.1 | – |
| Afrikaans | 7.2 L1 (+10.3 L2) | **Omnilingual 300M** (no small specialist, E) | ok | 350 MB | 7B ceiling CER 4.7 | – |

**Not usable (licence):** MMS-1b-all (NC); misterkissi's Zulu/Xhosa XLS-R ONNX (CC BY-NC-SA); Wolof-HuBERT (AGPL);
`IbrahimDayax/xls-r-1b-somali` (NC); `mihuai/turkish-stt` (revenue cap); Moonshine ja/ko/zh (community licence with
a revenue cap); Vosk Tagalog (NC); WSYue (NC training data, C).

## One model or many (cross-ref #322)

- **Omnilingual 300M CTC covers all 27 languages** (Apache-2.0; every language code confirmed in Meta's table, E).
  - It is a single 350 MB int8 file (v1; the v2 pack, `…-300M-ctc-v2-int8-2026-02-05`, is the same size).
  - One pack would give Seal an engine for all 18 languages Apple has nothing for.
  - The cost is accuracy: see the measured table. Meta publishes per-language accuracy only for the 7B model, so the
    300M figures here are the first we have (**Ours**).
- **Dolphin** covers every Asian language here except Turkish, and no African one (DataoceanAI's language list, E).
  - Apache-2.0 for code and weights. 104 MB (base) or 250 MB (small) at int8.
  - Its own Indic scores are weak (35–39 WER).
- **IndicConformer** has one 120M model per Indic language (Hindi, Punjabi, Marathi, Telugu, Tamil, Gujarati), and
  there is also a 600M multilingual model. Six packs of about 138 MB, or one bigger one: exactly the #322 question.
- **Nemotron 3.5 streaming 0.6B** (OpenMDW) covers Turkish, Hindi, Japanese, Korean and Mandarin, but at about 680 MB
  int8 it is twice Omnilingual's size.

## Shortlist (for the owner's Decision on the PR)

Ordered by speakers × feasibility.

- **Speakers:** total, from the tables above.
- **Feasibility:** a clean model with an ONNX build, measured or at least published accuracy, a converter we already
  have (#329 handles NeMo FastConformer CTC), and size.

| # | Pack | Languages | Speakers (total) | Why now | Main risk |
|---|---|---|---:|---|---|
| 1 | **Hindi**: IndicConformer-hi, 120M CTC, 138 MB int8 (≈70 MB at 4-bit, S) | hi | 611M | **Measured win**: 9.2% vs Apple 27.7%. MIT. ONNX for Android exists; CTC FastConformer, the #329 converter's family | Conversation (IndicVoices) not yet scored; Apple's 27 `SpeechTranscriber` Hindi not yet measured |
| 2 | **The other Indic five**: IndicConformer pa, mr, te, ta, gu | 5 | ≈500M | Same family, converter and test set as Hindi. Apple has none of them. OVOS ONNX builds for each | No FLEURS numbers of ours yet; published proxies 12.9 (pa) to 31.2 (ta) |
| 3 | **One Africa pack**: Omnilingual 300M CTC, 350 MB int8 | sw, ha, am, yo + ig, zu, xh, so, om, af, rw, wo (rw, om, zu, am also have specialists to try later) | ≈500M | Apple has nothing on device. One file for 12 languages (#322). Apache-2.0 | Weak in places (Yoruba 55%, Amharic 37.5%); 350 MB; v1 vs v2 split on Amharic |
| 4 | **Beat Apple: Indonesian** (Omnilingual + an Indonesian word LM, then `sea-asr-id` if it gets an ONNX export) | id | 255M | Omnilingual's CER already beats Apple's (3.9% vs 5.0%) | The LM gain is S until measured; `sea-asr-id` has no ONNX, and exporting it would need upstream NeMo code (not allowed) |
| 5 | **Beat Apple: Turkish** (Nemotron 3.5 streaming, OpenMDW, 17.2% vs 13.3%) | tr | 94M | Closest open model; streaming; also covers hi, ja, ko, zh | 680 MB int8; still 3.9 points behind; needs a fine-tune or a smaller model |
| 6 | **Beat Apple: Thai** (Typhoon ASR Edge, 33M, 38 MB) | th | 71M | Tiny; published CER 7.6 on GigaSpeech2-typhoon; the ticket's LOTUSDIS conversation set is ready | Weights CC BY-SA (share-alike); FLEURS not yet scored |
| 7 | **East Asia screen** (ReazonSpeech ja, k2 Korean zipformer, X-ASR zh; SenseVoice if its licence clears) | ja, ko, zh, yue | ≈1.48B | Biggest reach | Apple's main engine is strongest here; SenseVoice licence C; Cantonese has no clean model |
| 8 | **Malay + Tagalog** (Scicom 37M, 42 MB; NCSpeech 115M) | ms, tl | ≈350M | Small, clean, ONNX | Malay's training data U; NCSpeech trained on FLEURS (its FLEURS score is flattered) |

The questions are in the PR's Decisions section: `hindi`, `indic`, `africa`, `next-beat-apple`, `share-alike`.

## Method

- **Data:** FLEURS test splits (`google/fleurs`, CC BY 4.0, commit `70bb2e8`, the one #158 and #318 pinned), fetched
  to the cold drive (`/Volumes/MARVIN-Cold/cache/seal-engines/wave4/`), never committed.
- **Clips:** 100 per language, chosen the #318 way: references containing a digit are left out, then the first 100
  by `sha1(clip_id)`. The split sizes and how many clips were left out are in the generated report.
- **Read speech only.** FLEURS flatters every engine. The ranking is the useful part.
- **Engines.** All open models run as model files only, through runtimes (sherpa-onnx 1.13.8, onnx-asr 0.13.0); no
  upstream NeMo, PyTorch or fairseq2 code was run. CPU, 4 threads. Speed is on a Mac mini shared with three other
  engine runs, so treat it as a lower bound.
  - **Omnilingual 300M CTC**, v1 (`2025-11-12`) and v2 (`2026-02-05`) int8: sherpa-onnx, no language hint (the CTC
    model has none).
  - **Dolphin base / small CTC** int8: sherpa-onnx, CTC branch only. Asian languages only: Dolphin lists no African
    language.
  - **IndicConformer-hi** (CTC) and **Vaani FastConformer Hindi** (TDT, about 440M) int8: onnx-asr, OpenVoiceOS
    exports.
  - **Nemotron 3.5 streaming 0.6B** (560 ms chunks) int8: sherpa-onnx online, language auto-detected, whole clip
    plus 1.5 s of silence.
  - **Apple:** `DictationTranscriber`, on-device asset, the #318 harness (`engine-eval run --engines
    apple-dictation`).
- **Scoring** (`edacc_eval/wave4.py`, tested in `tests/test_wave4.py`). The same normaliser runs on the reference and
  every engine:
  - NFKC and casefold.
  - Every punctuation, symbol and separator becomes a space. Letters, **combining marks** and numbers stay. #318's
    normaliser would have split every Hindi and Thai word at its vowel signs.
  - Hindi chandrabindu = anusvara, and the nukta is dropped: both spellings are in print.
  - Amharic homophone letters are folded (ሐ ኀ ኸ → ሀ, ሠ → ሰ, ዐ → አ, ፀ → ጸ).
  - Hypothesis digits are read as words where num2words has the language.
  - **Thai's headline is CER with spaces removed.** Thai writes no spaces between words, and FLEURS' Thai spacing is
    phrase-level.
- **Statistics:** 95% intervals from 1,000 bootstrap resamples of FLEURS sentences. The gap to Apple is paired on the
  clips both engines finished (#318's `paired_difference`).
- **Machine:** the M4 Mac mini (16 GB, macOS 26.7.3). One model in memory at a time, in sequence
  (`scripts/engine-eval/wave4-driver.sh`), with the #318 swap guard between models. Audio from files only, never a
  microphone. Not run under `nice`. No conversion was needed (every candidate already has an ONNX build), so nothing
  went to the box.

```bash
W=/Volumes/MARVIN-Cold/cache/seal-engines/wave4
cd scripts/engine-eval && $W/venv/bin/python -m pytest tests/test_wave4.py
PYTHONPATH=scripts/engine-eval $W/venv/bin/python -m edacc_eval.cli fleurs-shards --corpus $W/corpus --out $W/shards \
  --languages hi,id,tr,th,sw,am,ha,yo --max-clips 100
EVAL_REPO=$PWD scripts/engine-eval/wave4-driver.sh   # W4_STAGES / W4_LANGS pick models and languages
```

## Not in this run

- **Conversational sets:** LOTUSDIS (Thai meetings, CC BY-SA, the ticket asked for it) and IndicVoices (Hindi, gated).
  FLEURS first, to pick candidates; the chosen packs' own tickets score conversation.
- **Candidates without a ready ONNX build or too new to run here:**
  - `sea-asr-id` (Indonesian, the best published figure).
  - Typhoon Edge (Thai: share-alike, a call first).
  - `hohe-asr-amharic` (606M).
  - Core ML conversions. The #329 converter handles the FastConformer CTC family, so IndicConformer-hi is the first
    candidate for it once chosen.
- **The 19 languages outside the ticket's 8** are desk-screened only (the tables above). Their FLEURS runs follow the
  owner's shortlist.

## Complexity

- **Clip choice:** O(k log k) per language.
- **Runs:** O(clips × models).
- **Scoring:** O(result lines × clip length²) for the alignments, plus O(1,000 × sentences) per bootstrap.
- **Disk:** about 3.5 GB of FLEURS tarballs and 0.1 GB of WAVs, plus about 2.6 GB of models, all on the cold drive.
