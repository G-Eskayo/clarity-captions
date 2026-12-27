# Africa screen (#421): Omnilingual 300M per language on FLEURS and on held-out sets, and what a fine-tune would start from

- **Sources:**
  - Our own measurement, [`docs/perf/africa421-results.md`](../../perf/africa421-results.md) (generated) and
    [`docs/perf/africa421-screen.md`](../../perf/africa421-screen.md) (method, reading, plan). sherpa-onnx 1.13.8,
    Omnilingual 300M CTC int8 v1 (2025-11-12) and v2 (2026-02-05), 4 threads, M4 Mac mini, macOS 26.7.3.
  - FLEURS test (google/fleurs `70bb2e8`, CC BY 4.0), 300 digit-free clips a language by sha1(clip id) (Oromo has
    40 in all).
  - WAXAL ASR test (google/WaxalNLP `v2.0` = `735f3682`, ungated; Amharic, Oromo, Lingala from Digital Umuganda,
    Luganda from Makerere, all CC BY-SA 4.0), 300 clips a language, bootstrap by speaker.
  - BibleTTS test (OpenSLR 129, CC BY-SA 4.0, ungated; Yoruba and Hausa), 300 clips, bootstrap by chapter.
  - Omnilingual ASR paper (arXiv 2511.09690), §3.3.1 training data, §3.5 splits, §5.6.1. Read 2026-12-27.
  - k2-fsa `scripts/omnilingual-asr/export-onnx.py` and `sherpa-onnx/csrc/offline-omnilingual-asr-ctc-model.cc`
    (master, read 2026-12-27): how the int8 file is made and how audio is fed.
  - Hugging Face API listings (2026-12-27): `csukuangfj/…-300M-ctc-2025-11-12` (fp32 v1, `98ab94b2`),
    `csukuangfj2/…-300M-ctc-v2-2026-02-05` (fp32 v2, `18ae6735`), `facebook/omniASR-CTC-300M` (Apache-2.0),
    `uctnlp/omniASR-CTC-300M-v2-Zulu-All-v2` (Apache-2.0, `Wav2Vec2ForCTC`), `clixahealth/hohe-asr-amharic-onnx`
    (CC BY 4.0, 877 MB int8).
  - Apple's locale lists on the same Mac: [`apple-speech-locales-macos-26.7.3.json`](../apple-speech-locales-macos-26.7.3.json).
- **What we took:**
  - **Apple has none of the 13 languages on device** (no locale for any of them in any of the probe's locale lists), so there
    is no Apple comparison: Omnilingual is the only engine.
  - **FLEURS is in Omnilingual's training data.** The paper's list of existing datasets names FLEURS, Common Voice v22,
    ALFFA and NaijaVoices (§3.3.1). It says FLEURS was kept out only for the speech-translation models (§5.6.1), and
    never says FLEURS *test* was held out of ASR training (**C**: FLEURS scores may be flattered).
  - **WAXAL is the cleanest held-out set** (released February 2026, after the model; not in the paper's list). But
    its Amharic, Oromo and Lingala come from Digital Umuganda's AfriVoice, which the paper cites among partner data
    (**C**). BibleTTS isn't named either, but Meta's earlier MMS work trained on Bible readings (**S**).
  - **The int8 pack is `quantize_dynamic(MatMul, QUInt8)` of a published fp32 export** of the same graph (**E**), so a
    fine-tune can start from the fp32 ONNX as data with our interpreter (`vi_finetune/onnx_torch.py`, two ops to add)
    and come back through the same quantisation call.
  - **sherpa normalises the waveform** to zero mean and unit variance (eps 1e-5) before the graph (**E**). Training
    must do the same.
  - **The vocabulary is characters** (9,812 in v1, 10,288 in v2), and every character of the Yoruba, Hausa, Amharic
    and Swahili FLEURS references is already in both (**Ours**).
  - **Readable (no worse than shipped Serbian, 19.0% WER):** only Swahili (v2 19.8%, on the line); Zulu close
    (CER 6.3%); the other 11 fall short (FLEURS 26.8% to 77%; Luganda and Lingala scored on WAXAL only). On WAXAL, v2 scores 41% to 50%.
  - **v2 beats or ties v1 in every language** but Amharic on FLEURS, and that loss is spacing: v2 writes the one-letter
    prepositions የ በ ከ ለ apart. Joining them makes the two equal on FLEURS (+0.2 points, a tie), and v2 wins WAXAL
    Amharic by 5.4. v1 is ahead only on BibleTTS (Hausa +1.9, Yoruba +2.6), the scripture domain.
  - **BibleTTS reads far better than FLEURS** (Hausa 10-12%, Yoruba 15-18%): one studio voice, scripture text that
    Meta's models have probably heard (**S**). It is the ceiling, not the everyday case.
  - **Addis Scribe Oromo** (OpenMDW-1.1) scores 21.7% on WAXAL against Omnilingual v2's 41.3%, matching its card's
    21.1%; it trained on WAXAL's training split.
- **Confidence:** Ours for the error rates (engine only, whole files, not the app's live path; FLEURS and BibleTTS are
  read speech, WAXAL is spontaneous picture description). C for training-data overlap.
- **Drives:** Decision `africa-version` (v1 vs v2), which languages the 1.1 pack labels early, and the Kaggle fine-tune
  jobs for the languages that fall short.
- **Public use:** Careful. Aggregate error rates only, with "read speech (FLEURS)" or "WAXAL" named. No audio or
  transcripts.
