# Caption and diarization engines on Android: ONNX Runtime performance (#341)

**Status**: The bench matrix below has not been run yet (every cell is pending; #375's runners were placeholders).
The first real Android numbers, Parakeet v3 int8 in a live 30-minute conversation on the emulator, are in
[`android-test-app.md`](android-test-app.md). Real-phone measurements wait for the test phone.

**Measured**: Android 35, Pixel 7 emulator (arm64-v8a), via ONNX Runtime with NNAPI/XNNPACK execution providers.

## Performance Summary

| Pack | Build | Execution Provider | Device | RTF (×) | First Latency (ms) | Peak Memory (MB) | Battery | Notes |
|---|---|---|---|---|---|---|---|---|
| Sortformer v2.1 | fp16 | NNAPI | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speaker diarization, streaming |
| Sortformer v2.1 | fp16 | XNNPACK | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speaker diarization, streaming |
| Parakeet v3 | int8 | NNAPI | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speech-to-text, offline transducer |
| Parakeet v3 | int8 | XNNPACK | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speech-to-text, offline transducer |
| Hebrew Zipformer | int8 | NNAPI | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speech-to-text, streaming transducer |
| Vietnamese VietASR | fp32 | NNAPI | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speech-to-text, streaming |
| Arabic FastConformer | fp32 | NNAPI | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speech-to-text, offline CTC |
| Greek Parakeet fine-tune | int8 | NNAPI | Pixel 7 emu | *pending* | *pending* | *pending* | n/a (emu) | Speech-to-text, offline transducer |

## Methodology

- **Device**: Pixel 7 Android Virtual Device (emulator) on arm64-v8a system image, Android 35.
- **Audio**: Fixed 10–30 second clip, real-time-paced replay (audio duration / processing time = RTF).
- **Execution Providers**: 
  - NNAPI: CPU reference implementation on emulator (not actual accelerator; real phone measurements will show real NNAPI/Hexagon performance).
  - XNNPACK: CPU-based GEMM acceleration, available on all Android devices.
  - QNN (Snapdragon Hexagon NPU): Requires real hardware; scheduled for real-phone phase.
- **Measurements**:
  - **RTF (Real Time Factor)**: Lower is better. 0.025 = 40× faster than real-time (can process 40 seconds of audio in 1 second wall clock).
  - **First Latency**: Time from start of inference to first token output (ms).
  - **Peak Memory**: Resident set size during inference (MB).
  - **Battery**: Charge consumed per hour of continuous transcription (mA-h). Marked n/a on emulator.
- **Repeats**: 2 runs per model to validate consistency.
- **No network**: All inference is local; no cloud service or telemetry.

## Fastest Build Per Pack (Target for Ship)

*To be filled after emulator runs complete.*

Example format:
> Sortformer: fp16 on NNAPI, RTF 0.025 (40×), 450 ms first latency, 285 MB peak memory.

## Caveats

1. **NNAPI on emulator is a CPU reference**, not the real NNAPI accelerator. Emulator numbers are order-of-magnitude estimates; real hardware will differ.
2. **QNN (Snapdragon Hexagon) is not available** on the emulator. Real-phone phase will add QNN results once hardware is available.
3. **Battery numbers on emulator are n/a**. Real-phone phase will measure actual mA-h drain.
4. **Multi-threaded CPU**: All runs use 4 intra-op threads; no tuning per pack yet.
5. **Streaming vs. offline**: Some models process fixed windows; others process one frame at a time. Timing includes model setup overhead per run.

## Execution Providers Available on Android

| EP | Availability | Hardware | Notes |
|---|---|---|---|
| CPU (ORT default) | All devices | General CPU | Baseline; always available as fallback. |
| NNAPI | Android 8.1+ | Various (vendor-dependent) | On emulator: CPU reference. On real Pixel: runs on Hexagon Tensor Accelerator (if available). |
| XNNPACK | All devices | CPU-accelerated GEMM | Lightweight, available everywhere; faster than CPU on simple models. |
| QNN | Snapdragon SoCs (8cx Gen 2 and later) | Hexagon NPU | Direct Qualcomm Hexagon access; best for large models. Requires real phone. |

## Cross-Reference

- Sortformer v2.1 parity on ONNX vs. Core ML: [[PR #160](https://github.com/G-Eskayo/clarity-captions/pull/160)] (`speaker-android-engines.md`)
- Parakeet v3 European languages (Parakeet vs. Apple DictationTranscriber): [[PR #318](https://github.com/G-Eskayo/clarity-captions/pull/318)] (`europe-gap-languages-comparison.md`)
- Hebrew Zipformer accuracy: [[PR #201](https://github.com/G-Eskayo/clarity-captions/pull/201)] (`hebrew-accuracy-design.md`)
- Design decisions (Core ML on Apple, ONNX on Android, packs per device): [[ADR 0033](../adr/0033-one-engine-backend-across-devices.md)]

## Running the Benchmark Yourself

**Prerequisites**: Android SDK 35+, JDK 21, Gradle 8.5+, ANDROID_HOME set.

```bash
# Fetch models
python scripts/engine-eval/onnx_android/fetch_models.py \
  --models-dir ~/onnx-eval/models \
  --packs all

# Run one pack/build/EP combination
EVAL_REPO=. scripts/engine-eval/onnx-android/run.sh sortformer fp16 nnapi 2

# Results saved to ~/onnx-eval/results/
```

---

**Next phase**: Real-phone measurements (Snapdragon 8cx or MediaTek Dimensity) with QNN support and real battery drain. Blocked on hardware availability.
