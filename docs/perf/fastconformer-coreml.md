# NeMo FastConformer to Core ML (#320)

One converter for NVIDIA's per-language FastConformers (Arabic first; Persian, Ukrainian, Polish, Dutch and the
IndicConformers next). No NeMo or PyTorch runs: a published ONNX export is read as data and rebuilt in Core ML MIL by
our translator, `scripts/engine-eval/zipformer_coreml/onnx_mil.py` (the #225 one), with the FastConformer ops added.
The same ONNX file is the Android build.

## Where the models come from

Every model in #320 and #321 already has a public ONNX export (evidence `2026-12-18-fastconformer-onnx-exports-and-coreml`):

| Language | Export (Hugging Face) | Head | Licence |
|---|---|---|---|
| Arabic | `OpenVoiceOS-Model-Exports/stt_ar_fastconformer_hybrid_large_pc_v1.0_onnx` (+ `_pcd_` diacritised) | CTC | CC BY 4.0 |
| Arabic | `LukeJacob2023/sherpa-onnx-stt_ar_fastconformer_hybrid_large_pc` | transducer (encoder/decoder/joiner) | CC BY 4.0 |
| Persian | `OpenVoiceOS-Model-Exports/nvidia-fa-fastconformer-hybrid-large-onnx` | CTC + TDT/RNNT | CC BY 4.0 |
| Bengali | `OpenVoiceOS-Model-Exports/ai4bharat-indicconformer-bn-onnx` | CTC | MIT |
| Urdu | `OpenVoiceOS-Model-Exports/ai4bharat-indicconformer-ur-onnx` (external `model.onnx_data`) | CTC | MIT |

Pin a commit when downloading. Files live under `/Volumes/MARVIN-Cold/cache/seal-engines/<lang>/`.

## Pipeline

- **Front end** (`fastconformer_coreml/frontend.py`): NeMo's mel in numpy (80 Slaney mels, preemphasis 0.97, Hann 400
  in a 512 FFT, hop 160, per-feature normalisation). Valid frames are `samples // 160` (NeMo's `get_seq_len`, no +1).
  Checked against onnx-asr's export of the NeMo preprocessor (`nemo80.onnx`) within 2e-3. The app needs a Swift port of
  this same function.
- **Encoder + CTC** (`onnx_mil.py`): fixed window of `frames` feature frames, `length` a run-time input so a short clip
  is zero-padded and masked exactly as the graph masks it. Ops added for FastConformer: LayerNormalization, Pad
  (constant, negative pads crop), Split (multi-output), Less, And, Not, LogSoftmax; each has a numpy reference checked
  against ONNX Runtime and a Core ML check (`tests/test_fastconformer_ops.py`). The whole Arabic graph's numpy reference
  matches ONNX Runtime (max 6e-5).
- **Decode** (`fastconformer_coreml/ctc.py`): greedy CTC over `vocab.txt`.
- **Offline window:** the model is offline (full attention), so live captions re-encode the window as Parakeet does
  today. A 26 s window costs 34 ms fp16 on the Mini (M4, `ComputeUnit.ALL`); attention is quadratic in the window.

## Run it

```sh
PY=<python with coremltools 9, onnx, onnxruntime, soundfile>   # the Mini's: /Volumes/MARVIN-Cold/cache/venvs/fastconformer-320
cd scripts/engine-eval
$PY -m fastconformer_coreml.run convert --onnx <export>/model.onnx --frames 2600 --precision fp16 --out ar-fp16.mlpackage
$PY -m fastconformer_coreml.run score --onnx <export>/model.onnx --mlpackage ar-fp16.mlpackage --vocab <export>/vocab.txt \
    --fleurs <dir with FLEURS test.tsv + test.tar.gz> --lang ar --limit 30 --out results.json
```

## First result: Arabic, FLEURS ar_eg, first 30 test clips

Per-clip rows: `fastconformer-ar-fleurs-ar_eg-30-fp32.json`, `-fp16.json`.

| Build | Size | Same text as ONNX | WER (provisional normaliser) |
|---|---|---|---|
| ONNX fp32 (Android reference) | 458 MB | - | 6.8% |
| Core ML fp32 | 422 MB | 30/30 | 6.8% |
| Core ML fp16 | 211 MB | 26/30 | 6.4% |

NVIDIA's card: FLEURS 8.2% (its own normaliser, full set). The provisional normaliser strips tashkeel, tatweel,
alef forms and punctuation but doesn't read numbers, so it is not yet comparable.

## Next for a new model

1. Download the CTC export, run `convert` and `score`; if `onnx_mil.Unsupported` names an op, add it with a numpy
   reference and a test in `tests/test_fastconformer_ops.py` (ORT checks the reference).
2. IndicConformer exports keep weights in `model.onnx_data`: `onnx.load` picks it up when it sits beside the file.

## Hindi (#428): IndicConformer-hi

`OpenVoiceOS-Model-Exports/ai4bharat-indicconformer-hi-onnx` (revision `8960b861`, MIT, not gated; AI4Bharat's own repo
is gated). Results and the live-path score: [`hindi-live-vs-apple.md`](hindi-live-vs-apple.md).

- **Two more ops:** Floor (the subsampled length) and Sqrt (its layer norms are unfused), with numpy references and
  Core ML checks in `tests/test_fastconformer_ops.py`.
- **4x subsampling, not 8x:** IndicConformer's encoder has two stride-2 convolutions, so a 3,000-frame window gives 750
  rows of 40 ms. The scorer and the app read the factor from the model's output shape (assuming 8x halved every clip:
  54% WER on the first Core ML score).
- **Palettisation without scikit-learn:** `fastconformer_coreml/kmeans.py`, a numpy 1-D k-means coremltools uses when
  scikit-learn isn't installed (`convert --variant pal6|pal4`). Front end left at fp16, as for Hebrew.
- **App:** `FastConformerCTCBackend` (CaptionCore) re-decodes the open stretch like the offline zipformer; the Swift
  mel (`FastConformerFeatures`) matches `frontend.py` within 2e-3, and the Swift path writes the scoring path's words
  (2 of 658 differ on 25 clips).

## Still open on #320

- 4-bit palettisation (front end excluded) and memory for Arabic (done for Hindi, #428).
- Full FLEURS ar_eg (428 clips) and Common Voice ar, with a real Arabic normaliser.
- Android: the ONNX build scored the same way on device (sherpa-onnx or onnxruntime-mobile).
