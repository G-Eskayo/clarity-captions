# Hindi (#428): Seal's IndicConformer vs Apple, on the app's live path

**Ours wins.** On the shipped path (the app's live caption lines, replayed by `system-replay`), Seal's 4-bit
IndicConformer makes **11.7%** word errors on FLEURS Hindi. Apple's best case, DictationTranscriber hi-IN given each
whole clip, makes **27.1%**. That is 15.4 points fewer [95% CI 13.9 to 16.9]. Apple's live engine (SpeechTranscriber) has
no Hindi at all, so in the app Hindi is ours or nothing, like Hebrew.

## Data

FLEURS `hi_in` test split (google/fleurs, CC BY 4.0): 418 clips, of which the **353 without digits** in the
reference (65 have digits, which neither side can be scored on fairly: ours writes numbers as words, Apple mixes digits
and words). 222 sentences, 8,617 reference words, 1.11 h. Normaliser: #323's `normalize_wave4` for `hi` (NFKC,
candrabindu → anusvara, nukta dropped, punctuation and the danda removed). Pooled WER and CER over sentences; 95%
intervals and differences by paired bootstrap over sentences (seed 428). Numbers: `hindi-live-vs-apple.json`
(`languages.py score-hi`), which `HindiRoutingTests` reads.

IndicVoices Hindi (everyday speech, 400 clips): ours live 19.8% vs Apple 39.9%, see `hindi-indicvoices.md`.

## Live path (what the app shows)

| | WER [95% CI] | CER [95% CI] |
|---|---|---|
| **Seal, IndicConformer 4-bit, live** | **11.7% [10.4–13.1]** | **5.2% [4.3–6.1]** |
| Apple DictationTranscriber hi-IN, whole clip | 27.1% [25.4–28.6] | 14.6% [13.2–16.0] |
| Ours minus Apple, points | **−15.4 [−16.9, −13.9]** | −9.4 [−10.5, −8.3] |

353 of 353 sessions stayed on our engine (no fallbacks). Word lag p50 0.56 s, p95 1.28 s; line lag p50 1.30 s,
p95 2.37 s. Decode p95 at most 0.41 s per re-decode (Mac mini M4, CPU and GPU).

## Whole clip (the engine alone), every build

| Build | WER [95% CI] | CER | Minus Apple, points [95% CI] | Live minus this, points | Size |
|---|---|---|---|---|---|
| ONNX fp32 (Android) | 7.7% [6.9–8.8] | 2.7% | −19.4 [−20.7, −18.0] | – | 466 MB |
| ONNX int8 (Android) | 8.8% [7.7–10.0] | 3.2% | −18.3 [−19.6, −16.9] | – | 138 MB |
| Core ML fp16 | 7.7% [6.8–8.7] | 2.7% | −19.4 [−20.7, −18.1] | – | 237 MB |
| Core ML 6-bit | 7.9% [7.0–8.9] | 2.8% | −19.2 [−20.5, −17.9] | – | 113 MB |
| **Core ML 4-bit (shipped)** | **8.3% [7.2–9.4]** | **3.0%** | **−18.8 [−20.1, −17.5]** | **+3.4 [+2.7, +4.2]** | **90 MB** |
| Apple DictationTranscriber hi-IN | 27.1% [25.4–28.6] | 14.6% | – | – | – |

Sizes: ONNX on disk (fp32 is `model.onnx` + `model.onnx_data`); Core ML compiled `.mlmodelc` plus vocab (the pack's
`sizeOnDisk`). 4-bit costs 0.5 points against fp16, and the live path 3.4 more: it re-decodes the open stretch every
~0.5 s and commits words as they settle, so a word cut at a window edge can be committed before the model sees its end.
Narrowing that gap is follow-up work, not a ship blocker (ours live is still under half Apple's best case).

## Swift against Python

The app's Swift path (`FastConformerFeatures` + `CoreMLFastConformerCTC` + greedy CTC) on 25 clips, 4-bit: 2 of 658
words differ from the Python scorer (0.3%; `FastConformerIntegrationTests`, opt-in).

## Break-it (Lekha voice, said text vs spoken-form reference)

| Clip | Ours (live) | Apple (whole clip) |
|---|---|---|
| Hinglish 1–4 (office, phone charge, weekend movie, WhatsApp) | 6 / 37 words | 8 / 37 |
| Numbers 1–3 (7:45, ₹1250, 15 August 1998) | 6 / 35 | 18 / 35 |
| Danda 1–2 (three sentences with ।, ? and !) | 0 / 28 | 5 / 28 |

- **Hinglish:** English words come out in Devanagari (ऑफिस, मीटिंग, लैपटॉप, ईमेल एड्रेस), never Latin: the model has no
  Latin pieces. Misses: phone → सोन, WhatsApp → वेबसाइट.
- **Numbers** come out as words (सात बजकर पैतालीस मिनट, एक हजार दो सौ पचास रुपये), never digits: the vocabulary has none.
  Apple mixes digits and words and dropped "3".
- **Danda:** none is written (the vocabulary has no punctuation); sentences run on in one line, words intact.
- **Stray virama:** the model wrote अ्ठानवे (virama after a vowel letter), which draws on a dotted circle. The app now
  drops a virama that follows no consonant (`FastConformerWords.strayViramasDropped`, tested).
- **Memory warnings** at 3 s and 9 s on 3 clips: same text as without, no fallback.
- **Pack deleted mid-session:** the session finishes on the loaded model; the next Start reports the model missing
  (`FastConformerIntegrationTests`).
