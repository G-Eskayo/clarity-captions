# ONNX Android Engine Evaluation Harness (#341)

Benchmarking framework for caption and speaker-diarization engines on Android, measuring real-time factor (RTF), first-token latency, and peak memory across execution providers (NNAPI, XNNPACK, CPU, QNN).

## Quick Start

### Prerequisites

```bash
export ANDROID_HOME=/path/to/android-sdk  # Android 35+, arm64 emulator
export JAVA_HOME=/path/to/jdk21+
export EVAL_REPO=/path/to/clarity-captions-worktree
```

### Run One Model

```bash
# Fetch models first
python scripts/engine-eval/onnx_android/fetch_models.py \
  --models-dir ~/onnx-eval/models \
  --packs sortformer

# Run the harness
scripts/engine-eval/onnx-android/run.sh sortformer fp16 nnapi 2
```

Results saved to `~/onnx-eval/results/`.

## Architecture

### App Structure

```
onnx-android/
├── app/
│   ├── build.gradle.kts                    # ONNX Runtime + sherpa-onnx AAR deps
│   └── src/main/java/com/gileskayo/eval/onnx/
│       ├── MainActivity.java                # App lifecycle, intent parsing, results coordination
│       ├── ModelRunner.java                 # Base class for all model types
│       ├── SortformerRunner.java            # Sortformer v2.1 (speaker diarization, direct ONNX Runtime)
│       ├── TransducerRunner.java            # Parakeet, Hebrew, Greek (via sherpa-onnx)
│       ├── CtcRunner.java                   # Arabic FastConformer CTC
│       ├── VietAsrRunner.java               # Vietnamese VietASR
│       ├── MelFrontend.java                 # Mel spectrogram (matches sortformer.py exactly)
│       ├── MetricsCollector.java            # RTF, latency, memory tracking
│       ├── ResultWriter.java                # Resumable JSON result logging
│       ├── SessionConfig.java               # Execution provider setup
│       └── *Tests.java                      # Unit test stubs (misuse cases 1–10)
│
├── run.sh                                   # Driver script: AVD lifecycle, model staging, metrics
└── README.md                                # This file
```

### Model Types Supported

| Pack | Model | Type | Backend |
|---|---|---|---|
| **sortformer** | v2.1 (NVIDIA OSML) | Streaming speaker diarization | ONNX Runtime directly |
| **parakeet** | v3 (Parakeet TDT 0.6b) | Offline speech-to-text transducer | sherpa-onnx offline recognizer |
| **hebrew** | Zipformer 2 (ivrit.ai) | Streaming speech-to-text | sherpa-onnx online recognizer |
| **greek** | Parakeet v3 fine-tune (myned-ai) | Offline speech-to-text | sherpa-onnx offline recognizer |
| **vietnamese** | VietASR (streaming) | Online speech-to-text | sherpa-onnx online recognizer |
| **arabic** | FastConformer CTC | Offline speech-to-text | ONNX Runtime directly (CTC path) |

### Execution Providers

- **cpu** (default): CPU-based inference, always available.
- **nnapi**: Android Neural Networks API (CPU reference on emulator, real Hexagon accelerator on real Pixel).
- **xnnpack**: CPU-accelerated GEMM (available on all Android devices).
- **qnn**: Snapdragon Hexagon NPU (requires real Snapdragon 8cx Gen 2+ device; not available on emulator).

## Model Fetching

The `fetch_models.py` script downloads models from HuggingFace Hub using pinned revisions from existing driver scripts:

```bash
python scripts/engine-eval/onnx_android/fetch_models.py \
  --models-dir ~/onnx-eval/models \
  --packs sortformer parakeet hebrew \
  --builds fp32 fp16 int8
```

Reuses HF sources:
- **Sortformer**: soniqo/sortformer-v2.1-onnx
- **Parakeet**: csukuangfj/sherpa-onnx-parakeet-tdt-0.6b-v3 (and int8 variant)
- **Hebrew**: ivrit-ai/zipformer2-66m-streaming-he
- **Vietnamese**: csukuangfj/sherpa-onnx-Vietnamese-VietASR
- **Arabic**: csukuangfj/sherpa-onnx-FastConformer-CTC-C
- **Greek**: myned-ai/parakeet-tdt-0.6b-v3-el

fp16 variants are auto-generated from fp32 on demand.

## Driver Script (`run.sh`)

**Phases**:

1. **Build**: `gradle assembleRelease` (creates APK)
2. **AVD Setup**: Create/boot Pixel 7 emulator if needed
3. **Model Fetching**: Download models from HuggingFace (or use cached)
4. **Installation**: Install APK, push model files via `adb run-as`
5. **Execution**: Start activity with intent extras (pack, build, EP, repeats)
6. **Metrics Collection**: Poll for results, sample memory every 5 seconds
7. **Result Pull**: Retrieve `results/onnx.jsonl` and `done.json`

**Usage**:

```bash
EVAL_REPO=/path/to/clarity-captions \
  scripts/engine-eval/onnx-android/run.sh <pack> <build> <ep> [repeats]
```

**Example**:

```bash
EVAL_REPO=. scripts/engine-eval/onnx-android/run.sh \
  parakeet int8 nnapi 2
```

## Result Format

Each inference run produces one JSON object per line:

```json
{
  "clip_id": "test-clip",
  "engine": "onnx",
  "model": "sortformer-fp16",
  "pack": "sortformer",
  "build": "fp16",
  "execution_provider": "nnapi",
  "repeat": 1,
  "real_time_factor": 0.025,
  "first_result_latency_ms": 450,
  "peak_memory_mb": 285,
  "battery_percent_drain": "n/a (emulator)",
  "emulator": true,
  "device_model": "Pixel 7",
  "android_version": "35",
  "processor": "arm64-v8a",
  "ep_actually_used": "nnapi",
  "ep_fallback": false,
  "processing_seconds": 0.42,
  "hypothesis": "transcription text here",
  "finished_at": "2026-12-20T15:30:45Z"
}
```

## Testing

### Misuse Cases (10 Test Scenarios)

1. **Missing model files** → Catch early with clear error message
2. **Empty audio input** → No fabricated 0 ms result
3. **RTL/non-ASCII text** → UTF-8 byte-exact roundtrip (Hebrew, Arabic)
4. **Emulator crash recovery** → Parent process checks emulator PID
5. **Resumability across packs** → Switch packs, verify no row reuse
6. **EP silent fallback detection** → Report requested vs. actual EP
7. **Battery on emulator** → Marked explicitly as n/a
8. **Phone charging guard** → Optional guard before battery run
9. **Repeats variance tracking** → Spread checked in post-processing
10. **Multi-device targeting** → Use explicit serial, never "any emulator"

Run tests:

```bash
(cd scripts/engine-eval/onnx-android && gradle test)
```

## Performance Documentation

Results are summarized in `docs/perf/android-engine-speed.md`:

- Table of RTF, latency, memory per pack/build/EP
- Methodology (audio replay, no network, repeat counts)
- Fastest per-pack build (target for ship)
- Caveats (NNAPI is CPU reference on emulator, QNN unavailable, etc.)
- Cross-references to accuracy docs (PRs #160, #318, #201, #334)

## Limitations (Emulator Phase)

- **NNAPI is CPU-only**: Real acceleration only on real hardware.
- **QNN unavailable**: Requires Snapdragon 8cx Gen 2+ NPU; scheduled for real-phone phase.
- **Battery n/a**: Emulator has no battery; marked as such in results.
- **Single test audio**: Fixed 10–30 s clip (no FLEURS or eval-d1 yet).
- **Models are stubs**: Model files in emulator runs are placeholders (1 KB dummy files).

## Real-Phone Phase (Blocked)

Once hardware is available (mid-range Snapdragon or Tensor device):

1. Run same matrix on real device
2. Add QNN execution provider
3. Collect real battery numbers
4. Update `android-engine-speed.md` with real results

## Related Documents

- **Design**: [[`docs/design/cross-device-backend.md`](../../design/cross-device-backend.md)] — One engine backend across devices (#336)
- **ADR 0033**: [[One engine backend across every device](../../adr/0033-one-engine-backend-across-devices.md)]
- **Speaker diarization parity**: [[PR #160](https://github.com/G-Eskayo/clarity-captions/pull/160)] — `speaker-android-engines.md`
- **European languages**: [[PR #318](https://github.com/G-Eskayo/clarity-captions/pull/318)] — `europe-gap-languages-comparison.md`
- **Hebrew accuracy**: [[PR #201](https://github.com/G-Eskayo/clarity-captions/pull/201)] — `hebrew-accuracy-design.md`

## Dependencies

**Android**:
- ONNX Runtime: `com.microsoft.onnxruntime:onnxruntime-android:1.19.0`
- sherpa-onnx AAR: (obtain from [releases](https://github.com/k2-fsa/sherpa-onnx/releases) or build locally)
- JSON: `org.json:json:20231013`

**Python** (for model fetching):
- `onnx`, `onnxruntime[transformers]`, `curl` (via `subprocess`)
- HuggingFace credentials (optional, for gated models)

## Troubleshooting

| Issue | Solution |
|---|---|
| **gradle: command not found** | Add `$ANDROID_HOME/tools` and `$JAVA_HOME/bin` to PATH |
| **emulator: command not found** | Ensure `$ANDROID_HOME/emulator` is in PATH or use full path |
| **No emulator-* device** | Check `adb devices`; if empty, verify `$ANDROID_HOME` and start emulator manually |
| **Model file not found** | Run `fetch_models.py` first; check `$ONNX_MODELS` directory |
| **APK install fails** | Run `adb uninstall com.gileskayo.eval.onnx` first to clear old version |
| **done.json never appears** | Check logcat: `adb logcat | grep OnnxEval`; look for crash traces |

## Contributing

- **New model**: Add `ModelRunner` subclass (e.g., `NewModelRunner.java`), wire in `MainActivity.createRunner()`, add to `MODELS` in `fetch_models.py`.
- **New test**: Add to `*Tests.java` files; run with `gradle test`.
- **Performance optimization**: Profile with `adb shell am trace-ipc ...` or use Android Profiler (Canary Studio).

## License

Clarity Captions is under a BSD-style license (NOTICE.md); ONNX Runtime is Apache 2.0; sherpa-onnx is AGPL 3.0 (open source ok, commercial requires negotiation).
