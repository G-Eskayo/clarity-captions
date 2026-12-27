# Japanese, Korean, Mandarin and Cantonese on our own engines (#385)

2026-12-22, unattended on the M4 Mac mini. Part of #317, #259 and #345. Android can't launch without these four
(owner, PR #382), and 1.1 ships on both the same day, so this sets the date for the iPhone and the Mac too.

The method is the one Greek (#331) and Vietnamese (#319) used: licence first, then score against Apple on the same
clips with the same scorer, then pick and pack. Generated scores are in
[`cjk-fleurs-results.md`](cjk-fleurs-results.md) (do not edit by hand), with
[`cjk-fleurs-results.json`](cjk-fleurs-results.json) beside it.

## 1. Licences, recorded before any model ran

A paid app ($4.99) ships these models converted and quantised, which makes each one a derivative. So any of these
rules a model out: non-commercial, research-only, a revenue cap, or no derivatives. Every licence below comes from the
model's own card front matter and LICENSE file, read on 2026-12-22. Where a card says where its sherpa-onnx export
came from, that is recorded too: the sherpa-onnx docs and scripts at `5e66ba3d`. The raw texts are kept on the cold
drive in `/Volumes/MARVIN-Cold/cache/seal-engines/cjk385/licences/`.

**Verdict key:**

- **OK:** the model's own licence allows a paid app to ship it.
- **Owner:** the model's licence is fine, but its training data or provenance raises a question that only the owner
  can settle.
- **NO:** ruled out. Never run.

### Many languages in one model

| Model (sherpa-onnx build) | Source @ commit | Licence, as stated | Covers | FLEURS in training | Verdict |
|---|---|---|---|---|---|
| SenseVoice-Small (`sense-voice-…-int8-2024-07-17`) | `FunAudioLLM/SenseVoiceSmall` @ `b89267fa`; sherpa exported ModelScope `iic/SenseVoiceSmall` | HF: `license: other`, linked to FunASR `MODEL_LICENSE` v1.1. ModelScope says Apache-2.0. The two disagree. | ja ko zh yue | not disclosed | **Owner** (see below) |
| SenseVoice Cantonese fine-tune (`…-2025-09-09`) | `ASLP-lab/WSYue-ASR` @ `4a74a914` | apache-2.0 on the card. It is a fine-tune of SenseVoiceSmall, so FunASR's terms carry over ("including finetuned models"). Trained on WenetSpeech-Yue, which is **CC BY-NC 4.0**. | yue | not disclosed | **NO**, not run |
| Fun-ASR-Nano encoder + CTC (`sense-voice-funasr-nano-int8-2025-12-17`) | `FunAudioLLM/Fun-ASR-Nano-2512` @ `c22c3c3c`, `csukuangfj/funasr-nano-with-ctc` @ `0ddd4e8d` | apache-2.0 | ja zh (+ dialects) | not disclosed | OK |
| Qwen3-ASR 0.6B (`qwen3-asr-0.6B-int8-2026-03-25`) | `Qwen/Qwen3-ASR-0.6B` @ `5eb14417` (the exact revision sherpa converted is unverified) | apache-2.0 | ja ko zh yue | not disclosed | OK |
| Cohere Transcribe 2.0 nano (`cohere-transcribe-2.0-nano-int8`) | `CohereLabs/cohere-transcribe-2.0-nano` @ `d99838e2`, not gated | apache-2.0: "This model is governed by an Apache 2.0 license." | ja ko zh (no Cantonese) | not disclosed | OK |
| Cohere Transcribe 03-2026 (`cohere-transcribe-14-lang`) | `CohereLabs/cohere-transcribe-03-2026`, **gated** | apache-2.0 in the metadata; the card is behind the gate | | unknown | skipped (gated), **for Gil** |
| Whisper small, large-v3-turbo | `openai/whisper-*`; GitHub LICENSE | MIT | ja ko zh; yue on turbo only | not disclosed | OK |
| Paraformer trilingual (`paraformer-trilingual-zh-cantonese-en`) | ModelScope `dengcunqin/speech_seaco_paraformer_large_…-zh-cantonese-en…` @ `a6322107`, from iic SeACo-Paraformer | Apache License 2.0 (upstream the same) | zh yue | not disclosed | OK |
| PengChengStarling streaming zipformer (`streaming-zipformer-ar_en_id_ja_ru_th_vi_zh-2025-02-10`) | `stdo/PengChengStarling` @ `3afca1d0` | apache-2.0 (the GitHub repo has no LICENSE file) | ja zh | not disclosed | OK |
| Dolphin base, small | `DataoceanAI/dolphin-*` @ `4f498c42` / `1df1f4f8` | apache-2.0: "code and model weights are released under the Apache 2.0 License" | ja ko zh yue | no (paper §3.1.2; trained on WenetSpeech and KsponSpeech among others) | OK |
| Omnilingual ASR 300M v2 | `facebook/omniASR-CTC-300M` @ `8e35f0cc` | apache-2.0 | ja ko zh yue | **yes** (v1 paper §3.3.1: "FLEURS") | OK, score flattered |
| Nemotron 3.5 streaming 0.6B | `nvidia/nemotron-3.5-asr-streaming-0.6b` @ `ea30d66d` | OpenMDW-1.1 | ja ko zh (no Cantonese) | **yes** (card `datasets: fleurs`) | OK, score flattered |
| Moonshine tiny-ja/ko, base-ja/zh | moonshine-ai `LICENSE` @ `d8d8fa29` | Moonshine Community License: "free access … for … annual revenue of less than US $1,000,000", registration, "Powered by Moonshine AI" | ja ko zh | | **NO**, not run |

### One language per model

| Language | Model (sherpa-onnx build) | Source @ commit | Licence | Training data and its terms | FLEURS | Verdict |
|---|---|---|---|---|---|---|
| ja | ReazonSpeech k2 v2 (`zipformer-ja-reazonspeech-2024-08-01`) | `reazon-research/reazonspeech-k2-v2` @ `291488c8` | apache-2.0 | ReazonSpeech v2.0, 35k h: "CDLA-Sharing-1.0（ただし利用目的は著作権法３０条の４に定める情報解析に限る）" (use limited to information analysis under Art. 30-4) | no | **Owner** (data) |
| ja | Parakeet TDT-CTC 0.6B ja (`nemo-parakeet-tdt_ctc-0.6b-ja-35000-int8`) | `nvidia/parakeet-tdt_ctc-0.6b-ja` @ `44edb27e` | CC BY 4.0 | ReazonSpeech v2.0 | no | **Owner** (data) |
| ja | Haas-ja v1.0 (`nemo-haas-ja-v1.0-int8`) | `third-intelligence/Haas-ja-v1.0` @ `7287c522` | Apache-2.0 | ~46k h: ReazonSpeech, Common Voice (CC0), YODAS, internal. FLEURS: "none of it… was used for training" | no | **Owner** (data) |
| ja | ReazonSpeech k2 ja-en (2025-01-17) | its original repo no longer resolves | unverified | | | skipped |
| ja, ko | Vosk small ja / ko | alphacephei | Apache 2.0 | not disclosed | | OK, **not run**: Kaldi graph + i-vector model, no sherpa-onnx runtime |
| ko | k2 zipformer Korean (`zipformer-korean-2024-06-24`) | `johnBamma/icefall-asr-ksponspeech-zipformer-2024-06-24` @ `a3f2863b` | apache-2.0 | KsponSpeech (AI Hub): commercial R&D allowed, NIA credit required, and "국외에 소재하는 법인, 단체 또는 개인이 … 별도로 합의가 필요합니다" (anyone outside Korea needs a separate agreement) | no | **Owner** (data) |
| zh | X-ASR zipformer transducer zh-en (`x-asr-zipformer-transducer-zh-en-int8-2026-06-03`) | github `Gilgamesh-J/X-ASR` @ `838297cd` | Apache-2.0 (LICENSE file) | "approximately 1 million hours of open-source and collected speech data", not listed | not disclosed | OK |
| zh, yue | FireRedASR2 CTC (`fire-red-asr2-ctc-zh_en-int8-2026-02-25`) | `FireRedTeam/FireRedASR2-AED` @ `2304afed` | apache-2.0 | not disclosed; the README thanks WenetSpeech-Yue (CC BY-NC) | not disclosed | **Owner** (data) |
| zh | zipformer CTC small (`zipformer-ctc-small-zh-int8-2025-07-16`) | `csukuangfj/…` @ `220fccc0` | apache-2.0 | not stated: who trained it, and on what | unknown | **Owner** (provenance) |
| zh | streaming zipformer zh (2025-06-30), WenetSpeech zipformer, multi-zh-hans | yuekai (gated) / pkufool / zrjin | apache-2.0 or none | mostly WenetSpeech, KeSpeech, CC BY-NC-ND sets | | **NO / leaning NO**, not run |
| zh | TeleSpeech CTC | `Tele-AI/TeleSpeech-ASR1.0` | commercial use needs a written application; "自然人不得申请TeleSpeech 模型的商用许可" (individuals may not apply) | | | **NO**, not run |
| yue | k2 zipformer Cantonese (2024-03-13) | MDCC recipe; no licence on the card | none | MDCC: "Research only … any commercial use of the data is forbidden" | | **NO**, not run |
| yue | WenetSpeech-Yue u2pp conformer | `ASLP-lab/WSYue-ASR` @ `4a74a914` | apache-2.0 | WenetSpeech-Yue: CC BY-NC 4.0 | | **NO (leaning)**, not run |

### SenseVoice's licence, quoted

FunASR Model Open Source License Agreement, Version 1.1 (`modelscope/FunASR` `MODEL_LICENSE`, last changed
`58830eca`, 2024-11-20):

- Scope: "[FunASR Software] refers to FunASR open-source model weights and their derivatives, including finetuned
  models".
- Grant: "2.1 … You are free to use, copy, modify, and share [FunASR Software] under the terms of this agreement."
- Attribution: "2.2 … you must attribute the source and author information and retain relevant model names".
- **The clause that matters:** "3 … [FunASR Software] is provided for reference and learning purposes only, and
  Alibaba Group assumes no responsibility for any direct or indirect losses …" (Chinese: "仅作为参考和学习使用").
- Non-disparagement: "4.2 … shall not engage in unjustified denigration … it will be considered an automatic
  forfeiture of all licenses under this agreement."
- Changes: "6 … The revised agreement … will take effect automatically. Continuing to use … indicates your
  acceptance of the revised agreement."
- Governing law: "[Country/Region]". The placeholder was never filled in.
- The word "commercial" never appears.

**Reading (not legal advice):** nothing in it forbids a paid app. But "for reference and learning purposes only" can
be read as a limit on purpose, and Alibaba can change the terms without notice and they bind automatically. That is
weaker than any other licence here. SenseVoice was scored so the owner can see what declining it would cost; it is
not recommended unless the owner accepts that risk.

## 2. Scores against Apple (Ours, measured 2026-12-22)

**What was measured:**

- **Clips:** FLEURS test (google/fleurs @ `70bb2e8`, CC BY 4.0). The configs are `ja_jp`, `ko_kr`, `cmn_hans_cn` and
  `yue_hant_hk`. Each language gets 300 digit-free clips, chosen by sha1(clip_id); Korean has only 296 without digits.
- **Apple:** `SpeechTranscriber`, the engine the iPhone uses for these four. It ran with the app's own options
  (`fastResults`) through `engine-eval --engines apple`, on macOS 26.7.4, over whole files.
- **Apple locales:** Cantonese was tried in `yue-CN` and `zh-HK` and the better one is the bar. That was `zh-HK`.
  Mandarin locales are refused for Cantonese in code (`cjk.score_language`), so Cantonese is never scored against
  them.
- **Open models:** published int8 ONNX files, run through sherpa-onnx 1.13.8 as a runtime with no upstream model code.
  Haas-ja needs sherpa-onnx 2.0.4. Language hints went to the models that take one: Cantonese got `yue`, never `zh`.
  The runs were whole files on the M4 CPU, 4 threads.
- **Scorer (`edacc_eval/cjk.py`, 30 tests in `tests/test_cjk.py`):** both sides get the same treatment. NFKC, then
  casefold. Mandarin and Cantonese go to Simplified with OpenCC `t2s`, and 两 counts as 二. Hypothesis digits are read
  in each language's numerals: 二千零二十三, 二千二十三, 이천이십삼; a Chinese year before 年 is read digit by digit;
  decimals and percentages are handled too. Then all punctuation, symbols and spaces are removed. Japanese gets no
  script folding.
- **CER and intervals:** CER is the edit distance over characters. The 95% intervals come from 1,000 bootstrap
  resamples of FLEURS sentences. **Gap** is a paired bootstrap of ours minus Apple on the same clips. The rule
  (ADR 0032): if the whole interval is below 0, the model wins.

Full table: [`cjk-fleurs-results.md`](cjk-fleurs-results.md). The best licence-usable rows:

| Language | Apple CER | Best model, CER (95% CI) | Gap, points (95% CI) | Size (int8 ONNX) | Licence | Verdict |
|---|---:|---|---|---:|---|---|
| Japanese | 6.4% | **Haas-ja v1.0** 4.0% (3.2–5.1) | −2.3 (−3.0 to −1.7) | 659 MB | Apache-2.0; ReazonSpeech data (Owner) | **ours** |
| | | Parakeet-ja CTC 5.7% (4.3–7.3) | −0.6 (−2.1 to +1.0) | 656 MB | CC BY 4.0; ReazonSpeech data | tie |
| | | ReazonSpeech k2 v2 7.2% (5.3–9.2) | +0.8 (−0.9 to +2.8) | 160 MB | Apache-2.0; ReazonSpeech data | tie |
| | | SenseVoice 6.6% (5.6–7.7) | +0.2 (−0.3 to +0.7) | 239 MB | FunASR (Owner) | tie |
| Korean | **4.7%** | Qwen3-ASR 0.6B 5.5% (4.4–6.7) | +0.8 (+0.3 to +1.3) | 987 MB | Apache-2.0 | **Apple** |
| | | SenseVoice 6.4% | +1.7 (+1.3 to +2.1) | 239 MB | FunASR (Owner) | Apple |
| | | k2 zipformer Korean 56.4% (empty on 135 of 296 clips) | +51.7 | 76 MB | Apache-2.0; KsponSpeech | Apple |
| Mandarin | 6.8% | Qwen3-ASR 0.6B 4.0% (3.0–5.3) | −2.7 (−3.4 to −2.1) | 987 MB | Apache-2.0 | **ours** |
| | | **X-ASR zh-en** 5.0% (3.9–6.3) | −1.8 (−2.4 to −1.2) | 175 MB | Apache-2.0 | **ours** |
| | | X-ASR zh-en streaming 480 ms 5.4% (4.3–6.7) | −1.3 (−1.9 to −0.8) | 169 MB | Apache-2.0 | ours |
| | | Paraformer trilingual 5.2% | −1.5 (−2.0 to −1.0) | 245 MB | Apache-2.0 | ours |
| Cantonese | 8.5% (`zh-HK`) | **Qwen3-ASR 0.6B** 6.5% (5.6–7.4) | −1.9 (−2.8 to −1.1) | 987 MB | Apache-2.0 | **ours** |
| | | SenseVoice 6.7% (5.7–7.9) | −1.8 (−2.5 to −1.1) | 239 MB | FunASR (Owner) | ours |
| | | FireRedASR2 CTC 8.0% | −0.5 (−1.2 to +0.3) | 776 MB | Apache-2.0; NC data thanked (Owner) | tie |

**Reading it:**

- **Japanese:** one model wins clearly, Haas-ja, but it is large (659 MB at int8). Its card says FLEURS was not in its
  training data. Its prediction network is Kimi Delta Attention, not an LSTM, so a Core ML build means a new translator
  op set. Every Japanese option except Vosk trained on ReazonSpeech, whose corpus terms limit use to "information
  analysis" under Japan's Copyright Act Art. 30-4. That is one decision covering all of them.
- **Korean:** Apple wins against every model a paid app may use. This needs a beat-Apple ticket (a fine-tune, or a
  model we haven't found), never "keep Apple".
  - The only Korean specialist with a clean licence, k2's KsponSpeech zipformer, writes nothing on 135 clips, mostly
    the longer ones. On the clips where it does write something it scores 18.7% against Apple's 5.3%.
- **Mandarin:** five models beat Apple. X-ASR is the smallest clean one, and it stays ahead after our own Core ML
  conversion (below).
- **Cantonese:** only two models beat Apple:
  - Qwen3-ASR, Apache-2.0 but 987 MB and 12x real time on the M4 CPU;
  - SenseVoice, whose licence is the owner's call.

  Every Cantonese specialist is out on licence: the MDCC zipformer, WenetSpeech-Yue and the SenseVoice Cantonese
  fine-tune.
- **One shared model?** None is as good everywhere:
  - Qwen3-ASR wins Mandarin and Cantonese but loses Japanese (+4.1) and Korean (+0.8). Its int8 port also collapses
    on 3 Japanese clips (outputs such as "system").
  - SenseVoice (239 MB) wins Mandarin and Cantonese, ties Japanese and loses Korean.
- **FLEURS in training:** only Omnilingual and Nemotron say they trained on it, and both lose anyway. Every winner
  either says it did not (Haas-ja) or doesn't say (X-ASR, Qwen3-ASR).
- **Not a fair test of Whisper:** Whisper's sherpa-onnx int8 build drops characters inside Chinese words ("最佳影片"
  came out as "最影片"). That looks like a byte-level token problem in the runtime, not hearing. Whisper is too large
  for a phone anyway; this was not investigated.
- **Read speech only.** FLEURS sentences are read aloud. The Cantonese references are standard written Chinese, not
  colloquial Cantonese, so a model that writes 佢/係 is charged for it, and so is Apple. A conversational set is still
  owed (below).

## 3. Mandarin through our own Core ML conversion (X-ASR)

The fp32 export (`sherpa-onnx-x-asr-zipformer-transducer-zh-en-2026-06-03`, same model and licence) went through
the #319 translator (`zipformer_coreml.convert`, 30 s offline window). The compression is exactly #319's: k-means
palettisation, one table per 16 output channels, with the front end left out. No new op was needed. Conversion
peaked at 3.2 GB RSS on the Mini and took 9.7 min; swap did not grow. Scored with `zipformer_coreml.run` on the same
300 clips (`.cpuAndGPU`):

| Build | Size | CER (95% CI) | Gap vs Apple (95% CI) | Speed |
|---|---:|---|---|---:|
| sherpa-onnx int8 (the Android build) | 175 MB | 5.0% (3.9–6.3) | −1.8 (−2.4 to −1.2) | 88x |
| Core ML fp16 | 322 MB | 5.0% (3.9–6.3) | −1.8 (−2.4 to −1.2) | 85x |
| **Core ML 6-bit (pal6)** | **141 MB** | 5.0% (3.9–6.2) | −1.8 (−2.4 to −1.2) | 127x |
| Core ML 4-bit (pal4) | 103 MB | 5.3% (4.2–6.6) | −1.5 (−2.1 to −0.9) | 133x |
| Apple SpeechTranscriber zh-CN | – | 6.8% (5.6–8.2) | – | 79x |

- **6-bit costs nothing** against the Android build.
- **4-bit still wins clearly**: its whole interval is below zero.
- **Pack built, not wired in:** `speech-zh-xasr-pal6-v1` (compiled `.mlmodelc` ×3 + tokens, 141 MB, `pack.json`) is on
  the cold drive. Its file list is [`scripts/models/zh-xasr-pal6.sha256`](../../scripts/models/zh-xasr-pal6.sha256).
  It isn't in the app's pack list, and nothing is uploaded.
- **The app can't run it yet.** The app's zipformer host runs streaming encoders (Hebrew), and this build is offline,
  with one `x_lens`-masked window, as Vietnamese's is. There are two ways forward:
  - an offline-window zipformer host in CaptionCore, which Vietnamese needs too;
  - the streaming X-ASR. It also beats Apple (5.4%, −1.3), but `zipformer_coreml.decode` assumes the Hebrew export's
    1.28 s chunk, so the converter would need its chunk size made a parameter.

## Decisions for the owner

1. **SenseVoice's licence** (FunASR v1.1): accept it or not. Accepting it buys a 239 MB model that wins Cantonese and
   Mandarin and ties Japanese. Declining leaves Cantonese on Qwen3-ASR (987 MB).
2. **Japanese training data** (ReazonSpeech, Art. 30-4): is a model trained on it shippable? This covers Haas-ja, the
   only clear Japanese win, and every Japanese tie.
3. **Mandarin: X-ASR 6-bit (141 MB)** is the recommendation. 4-bit (103 MB) if size matters more than 0.3 points.
4. **Cantonese:** Qwen3-ASR (clean licence, about 1 GB, slow) or SenseVoice (decision 1).
5. **Korean:** nothing beats Apple. A beat-Apple ticket is needed. There are two routes:
   - a fine-tune: KsponSpeech's terms need a separate agreement for users outside Korea;
   - Vosk-ko: needs a Kaldi runtime.

## What's left

- **A second test set.** Common Voice (ja, ko, zh-CN, zh-HK/yue) is gated on Hugging Face (accepting terms), so it
  was skipped for Gil. Other sets (AISHELL-1, Zeroth-Korean) are on OpenSLR, which is not a primary source this run
  was allowed to download from. Conversational speech is still unmeasured in all four languages.
- **Core ML builds** for the Japanese and Cantonese picks, once the owner decides 1, 2 and 4. Qwen3-ASR (an LLM
  decoder) and Haas-ja (Kimi Delta Attention) both need new translator work; SenseVoice (a CTC encoder) is the
  lightest of the three.
- **Phone speed with #341**, an iPhone run, and the app's live path (system-replay). Everything here is engine-only,
  whole files, on the Mac.
- **Not measured:**
  - Cohere Transcribe 2.0 nano: its decoder fails in sherpa-onnx 1.13.8 and 2.0.4 ("in_n_layer_self_k_cache … Got: 0
    Expected: 128").
  - Cohere 03-2026: gated.
  - Vosk ja/ko: no runtime.
  - ReazonSpeech ja-en: licence unverifiable.
  - Moonshine, TeleSpeech, the MDCC and WenetSpeech models: licence NO.
- **Open licence questions:**
  - the exact Qwen3-ASR revision sherpa converted;
  - who trained `zipformer-ctc-small-zh`;
  - whether Whisper or Omnilingual v2 saw FLEURS.

## Run it again

```sh
EVAL_REPO=$PWD CJK_ENGINE_EVAL=<engine-eval built from Packages/EngineEval> scripts/engine-eval/cjk-driver.sh
```

`engine-eval`'s SpeechTranscriber path now releases its oldest Speech locale reservations before installing a new
one. The dictation path already did this (#318); without it, the sixth locale fails with "Too many allocated locales,
5 maximum." `cjk_sizes.py` writes the sizes and the licence/FLEURS notes that the report reads.

## Complexity

- **Normaliser:** O(characters).
- **Numerals:** O(digits).
- **CER:** O(R × H) characters per clip.
- **Bootstrap:** O(1,000 × sentences) per row.
- **Disk:** about 14 GB on the cold drive, models and FLEURS. Nothing large is committed.
