# Hindi (#428) on IndicVoices: Seal's IndicConformer vs Apple, everyday speech

**Ours still wins, by more than on FLEURS.** On the app's live path, Seal's 4-bit IndicConformer makes **19.8%** word
errors on IndicVoices Hindi. Apple's best case, DictationTranscriber hi-IN given each whole clip, makes **39.9%**. That
is 20.1 points fewer [95% CI 18.2 to 22.1]. Both sides do worse than on FLEURS (11.7% vs 27.1%): this is people talking,
not read Wikipedia.

## Data

IndicVoices (`ai4bharat/IndicVoices`, gated on Hugging Face), `hindi/valid-00000-of-00001.parquet`: 5,530 clips from 514
speakers in Uttar Pradesh, Madhya Pradesh, Bihar and Rajasthan, rural and urban. Of the 5,504 with words left after
normalisation (no digits in this split), a **random sample of 400** (`random.Random(428)`): 214 speakers, 5,768
reference words, 0.59 h. 221 conversation, 162 extempore, 17 read.

Reference: the dataset's `text` (its sanitised transcript). Same normaliser as FLEURS (#323's `normalize_wave4` for `hi`;
it also drops tags such as `<unintelligible>`). Pooled WER and CER; 95% intervals and differences by paired bootstrap
**over speakers** (seed 428), because one speaker's clips are cut from one recording. The audio and transcripts are not
in the repo (the dataset's terms); only these scores are. Numbers: `hindi-indicvoices.json`, made by
`scripts/system-replay/indicvoices.py`.

**Caveat:** IndicConformer and IndicVoices both come from AI4Bharat, and their ASR models are generally trained on
IndicVoices' train split (not confirmed from this model's own card). The valid split is held out, but it is the same
collection (same states, prompts and recording setup), so treat this as likely closer to in-domain for us than for Apple.

## All 400 clips

| | WER [95% CI] | CER [95% CI] | Minus Apple, points [95% CI] |
|---|---|---|---|
| **Seal, IndicConformer 4-bit, live** | **19.8% [17.8–21.8]** | **8.7% [7.7–9.7]** | **−20.1 [−22.1, −18.2]** |
| Core ML 4-bit, whole clip | 17.6% [15.6–19.7] | 7.4% | −22.3 [−24.2, −20.5] |
| ONNX int8 (Android), whole clip | 18.6% [16.6–20.6] | 7.9% | −21.3 [−23.3, −19.5] |
| Apple DictationTranscriber hi-IN, whole clip | 39.9% [37.2–42.9] | 24.8% [22.4–27.7] | – |

The live path costs 2.2 points [1.3, 3.1] over the 4-bit whole clip (3.4 on FLEURS: these clips are shorter, median
3.9 s in the sample). 400 of 400 sessions stayed on our engine (no fallbacks). Word lag p50 0.52 s, p95 1.23 s; line lag p50 1.28 s,
p95 2.45 s; decode p95 at most 0.31 s.

## By kind of speech

| Kind | Clips (speakers) | Ours live | Apple | Ours minus Apple, points | Core ML 4-bit whole | ONNX int8 whole |
|---|---|---|---|---|---|---|
| Conversation | 221 (103) | 23.5% [20.5–26.8] | 45.6% [41.8–49.8] | −22.1 [−25.3, −19.3] | 22.7% | 22.7% |
| Extempore | 162 (97) | 16.8% [14.3–19.5] | 34.7% [31.6–38.4] | −18.0 [−20.5, −15.4] | 13.6% | 15.3% |
| Read | 17 (17) | 18.9% [8.6–30.4] | 48.6% [38.1–59.2] | −29.7 [−37.3, −19.7] | 16.2% | 17.8% |

Read has only 17 clips in the sample (260 of 5,530 in the split), so its interval is wide. Conversation is the hardest
for both. On it, int8 and 4-bit tie, and the live path costs only 0.8 points [−0.4, 1.9].
