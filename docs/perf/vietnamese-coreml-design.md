# Vietnamese on Seal's own engine: gipformer on Core ML and Android (#319)

Method behind [`vietnamese-coreml-comparison.md`](vietnamese-coreml-comparison.md). It repeats Hebrew's recipe
(#217 measure, #220 convert and compress, #221 pack; [`hebrew-coreml-design.md`](hebrew-coreml-design.md)) for
Vietnamese, the first language of the #317 plan built on that recipe. Rule (ADR 0032, PR #328): Seal's own engine
must beat Apple's, and every model must also run on Android.

## Licences (checked before any download, 2026-12-18)

| Item | Licence | Role |
|---|---|---|
| gipformer 1.5 ([`g-group-ai-lab/gipformer1.5-68M-rnnt`](https://huggingface.co/g-group-ai-lab/gipformer1.5-68M-rnnt)) at revision `dd9227dc` | **MIT** at this revision. **CC BY-NC 4.0 from revision `c9afce3d` (2026-12-17)**, the day before this work | the model |
| FLEURS ([`google/fleurs`](https://huggingface.co/datasets/google/fleurs), `vi_vn` test, commit `70bb2e8`) | CC BY 4.0 | test data, never committed |
| sherpa-onnx 2.0.1 | Apache-2.0 | ONNX runtime wrapper: the reference and the Android path |
| coremltools 9.0 | BSD-3-Clause | conversion |
| Apple `DictationTranscriber` vi-VN | system framework | Apple's engine |

**The licence changed under us.** The research (`languages-batch.md`, 2026-10-30) planned on "gipformer, MIT". On
2026-12-17 the authors switched the model card to CC BY-NC 4.0 without changing the weights. Everything here uses
`dd9227dc`, the last MIT revision. Whether Seal Speak may ship weights received under that MIT grant is the owner's
call (a Decision on the PR; evidence `2026-12-18-gipformer-licence-switched-to-non-commercial`).

Not downloaded: `model.pt` (the PyTorch checkpoint). The conversion reads only the ONNX export, as data.

**Common Voice vi** was not used. Since 2025 it is distributed through Mozilla Data Collective behind a sign-in
(`language-accuracy-design.md`), which an unattended run can't do. FLEURS alone is 857 clips, 347 sentences, 3.0 h.
Neither is conversation; there is no clean conversational Vietnamese test set (GigaSpeech 2 is non-commercial,
`languages-batch/testsets-speakers.md`).

## The model

An icefall Zipformer2 transducer, 68.6M parameters, 2,000 SentencePiece tokens, decoder context 2. Unlike the Hebrew
model it is **offline**: the export's metadata says "non-streaming zipformer2", its encoder takes the whole utterance
(`x` of shape N × T × 80 plus `x_lens`) and returns `encoder_out` and `encoder_out_lens`, with no states.

## Converting with our own translator

`zipformer_coreml/onnx_mil.py` (#220) reads the ONNX export as data and rebuilds it in Core ML's MIL with every shape
fixed. No upstream model code runs. The offline export needed five additions, each with a test in
`tests/test_zipformer_coreml.py`:

- **`If`**: six of them, in the positional encoding, on a condition computed from shapes. With shapes fixed the
  condition is known, so only the branch taken is inlined.
- **`Sign`, `Atan`, `Sin`, `Cos`, `ScatterND`**: only inside that branch, on constants, so they fold in numpy.
- **Bool gathers and flips**: `x_lens` is a run-time input, so the padding mask is a run-time bool tensor that the
  graph then gathers and slices; MIL gathers no bool, so these go through int32 and back.
- **`Expand` to zero rows**: each downsampler pads the time axis with `(ds - T % ds) % ds` copies of the last frame.
  At a T that divides, that is an empty tensor, which `Concat` now drops.
- **Stepped constant indices**: the relative-position shift is a `GatherElements` whose index is a constant
  (heads × T, T) table, row r being `(T - 1 - r % T) + 0, 1, 2, ...`. Stored, these came to about 25 MB in every
  build (fp16 encoder 154.6 MB, against Hebrew's 130.6 MB). Such an index is now rebuilt at run time from its first
  column plus a range, which brought the fp16 encoder to 130.6 MB with the same transcripts. This also applies to any
  Hebrew rebuild; the Hebrew index tables are small (one 1.28 s chunk) and give the same values.

**The encoder window is 30 s** (3,000 fbank frames): one encoder call per 30 s, the true length passed in `x_lens`,
so the encoder masks the padding itself. A clip longer than 30 s is cut into 30 s windows decoded in turn with the
decoder context carried over (7 of the 857 FLEURS clips, up to 38 s). Decoding is greedy, at most one token per
encoder frame, as sherpa-onnx's offline greedy search.

**Check:** on the first three clips the Core ML fp16 transcripts are word for word sherpa-onnx's from the same ONNX
export in fp32, and the Core ML fp32 build scores exactly the reference's CER and WER on all 857 clips. The compiled
pack (`.mlmodelc`) reproduces the 4-bit build's scored transcripts.

## Compression

Hebrew's, unchanged (`zipformer_coreml/convert.py`): weight-only, post-training, no calibration audio; int8 linear
per output channel; palN k-means with one lookup table per 16 output channels; the six 2-D front-end convolutions
stay fp16 (at 4 and 2 bits they silenced the Hebrew encoder). The decoder and joiner stay fp16.

## Scoring

The #217 harness: FLEURS `vi_vn` test cut into four shards (`edacc_eval.cli fleurs-shards --languages vi`), CER and
WER with 95% bootstrap intervals over sentences (FLEURS has no speaker ids). The normaliser is the #158 one with a
Vietnamese entry: NFC, casefold, tone marks kept, numbers read out by num2words (`2023` → "hai nghìn lẻ hai mươi
ba"), "." groups thousands and "," marks decimals ("phẩy"), "%" is "phần trăm", only hums ("ừm", "hmm") are fillers.
The tone-blind secondary score strips diacritics. Every engine is scored on the same 857 clips.

The pick rule: **the smallest build whose CER interval overlaps the ONNX fp32 reference's** (Hebrew's "overlaps
int8" rule, with the export itself as the reference since that is what the conversion must reproduce). Apple is
reported next to it, not used to pick: under ADR 0032, a loss to Apple would open the work that beats it.

## Apple's engine

macOS 26.7.3 on the Mini has `DictationTranscriber` for vi-VN (no `SpeechTranscriber`, as `apple-27.md` found). Each
app may allocate 5 speech locales; the #318 run on the same Mini, under the same `engine-eval` signing identifier,
held all five ("Too many allocated locales, 5 maximum"). The Vietnamese run used a copy re-signed with its own
identifier (`VI_BIN` in the driver) rather than releasing #318's locales mid-run.

## Speed and memory

M4 Mac mini, macOS 26.7.3, one build per process, the first six FLEURS clips (the first is a warm-up and isn't
counted), CPU and GPU (the ANE was not asked; Hebrew's encoder failed the ANE compiler). An offline model has no
per-word latency: a segment's words appear once the segment is decoded. Reported: load time, compute per 30 s window
(encoder plus search), real-time factor, and the process's peak resident memory, which includes Python and torch and
so overstates the app; it is only good for comparing builds.

## Results

[`vietnamese-coreml-comparison.md`](vietnamese-coreml-comparison.md) (generated) and
[`vietnamese-coreml.json`](vietnamese-coreml.json). In short: the 4-bit build (39.7 MB) scores 3.8% CER / 6.4% WER
against the fp32 reference's 3.5% / 6.2% (intervals overlap) and Apple's 5.4% / 9.4% (intervals apart).

## The pack

`zipformer_coreml/pack.py` writes the ADR 0029 pack: the three compiled `.mlmodelc` folders (`xcrun coremlcompiler`)
plus `tokens.txt`, and `pack.json` in CaptionCore's `LanguagePack` shape: id `speech-vi-zipformer-pal4-v1`, kind
`speech`, `vi-VN`, engine `zipformer`, 16 files, 39.8 MB, with the MIT credit. The same file list is in
`scripts/models/vi-gipformer-pal4.sha256` (fetch-asr-models.sh's format). `minAppBuild` is 11, a placeholder for the
first build with the segment decoder below. The pack sits on the Mini's cold drive
(`/Volumes/MARVIN-Cold/cache/seal-engines/vi/pack/`); no release was published (the owner's call). The app tells the
offline encoder from Hebrew's streaming one by its inputs (`x_lens`, no states), as `zipformer_coreml/run.py` does, so
`LanguagePack.Engine` needs no new value.

## Android

sherpa-onnx runs the published ONNX directly (`OfflineRecognizer.from_transducer`, model type read from the export's
metadata); the int8 export is the Android build, scored above on the same clips. What an Android build needs:
`encoder.int8.onnx`, `decoder.int8.onnx`, `joiner.int8.onnx` and `tokens.txt` (73.2 MB), sherpa-onnx's Android AAR
(Apache-2.0) and the same MIT credit. No conversion, no new code in the model path; the app work is #259's. On a phone
the time per segment needs measuring (the Mini's 8-core CPU is not a phone).

## What Seal still needs before Vietnamese captions ship

1. **Live captions from an offline model.** `ZipformerBackend` (#222) is streaming: 1.28 s chunks with carried
   states. gipformer needs a segment decoder instead: voice-activity segments of up to 30 s, re-decoded as they grow
   (at about 60 ms per 30 s window, re-decoding every 0.5 s is cheap) so words still appear while someone speaks.
   That is app work with its own ticket, and a Decision (below) on how words update.
2. **The licence** (above).
3. **Phone checks P1–P4** on the owner's devices (below).

## Phone checks for the owner

- **P1** Vietnamese captions on the phone: pick Vietnamese, Start, speak; words appear in order and update as a
  sentence grows.
- **P2** First Start after the pack downloads: time to the first word (a Core ML load, no ANE compile: a few seconds).
- **P3** Ten minutes of Vietnamese conversation: no fallback to Apple, the phone no hotter than with English.
- **P4** Memory: no memory warning during P3.

## Run it again

```sh
EVAL_REPO=$PWD VI_PY=<python with coremltools 9, onnx, torch, torchaudio, sherpa-onnx 2.0.1, soundfile, num2words,
  rapidfuzz, scikit-learn> scripts/engine-eval/vietnamese-driver.sh
```

Downloads, builds and results go to `/Volumes/MARVIN-Cold/cache/seal-engines/vi` (`VI_WORK`), not the internal disk.
`VI_STAGES` picks stages (fetch convert sherpa coreml apple latency report). Local only: no cloud service, no paid
API.

## Complexity

Translation is O(nodes). Decoding is O(audio): one encoder call per 30 s window (attention inside it is O(T²) in the
window, a fixed cost) and one joiner call per 40 ms frame. The stepped-index rewrite stores O(rows) instead of
O(rows × columns) per relative-position table and adds one O(rows × columns) integer add per call.
