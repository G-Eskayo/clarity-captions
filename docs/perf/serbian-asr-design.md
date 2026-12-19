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
| Whisper large-v3 sr (Sagicc) | Serbian fine-tune of Whisper large-v3 on Common Voice 13 + FLEURS sr **train**, int8 ONNX, greedy | MIT (base card Apache 2.0) | `Sagicc/whisper-large-v3-sr-onnx@792633a` |
| wav2vec2 XLS-R Južne vesti | CLASSLA's Serbian CTC model (300M, 58 h of a south Serbian news show) | **unspecified**: measured, not shippable until CLASSLA grants one | `OpenVoiceOS-Model-Exports/wav2vec2-xls-r-juznevesti-sr-onnx@780af10` |

Searched and left out: Serbian Whisper fine-tunes with no ONNX export (`Sagicc/whisper-medium-sr-*`,
`DrishtiSharma/whisper-*-serbian`, `classla/whisper-large-v3-mici-princ`), wav2vec2 models with no ONNX export
(`classla/wav2vec2-xls-r-parlaspeech-hr`, `dnikolic/wav2vec2-xlsr-530-serbian-colab`), `iluksic/nemotron-speech-
streaming-hr-0.6b` (`.nemo` only, NVIDIA Open Model License). NVIDIA publishes no Serbian model; its OpenMDW models
(Nemotron 3.5 ASR streaming and Transcribe 30B) list Croatian, not Serbian.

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
