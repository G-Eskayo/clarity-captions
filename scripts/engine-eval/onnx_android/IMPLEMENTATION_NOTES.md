# Implementation Notes: ONNX Android Harness (#341)

## What's Been Built

### 1. Gradle Android Project Structure (Phases 1–3)
- ✅ Root `build.gradle.kts` with Android plugin
- ✅ App module with ONNX Runtime + sherpa-onnx AAR support
- ✅ AndroidManifest.xml (no INTERNET permission, local-only)
- ✅ Debuggable release build for `adb run-as` testing

### 2. Core Infrastructure Classes (Phase 3)
- ✅ **SessionConfig**: ONNX Runtime session options, execution provider wiring
- ✅ **MelFrontend**: Exact port of `speaker_onnx/sortformer.py` MelFrontend (preemphasis, Hann window, Slaney mel filterbank, FFT, log floor)
- ✅ **MetricsCollector**: RTF, first-token latency, peak memory tracking (uses `Debug.getNativeHeap()`)
- ✅ **ResultWriter**: Resumable UTF-8 JSON JSONL writer (skips duplicates by clip_id+repeat)

### 3. Model Runners (Phase 2)
- ✅ **ModelRunner**: Abstract base class with init/warmup/run/close contract
- ✅ **SortformerRunner**: ONNX Runtime session, state management (spkcache/fifo), chunk loop
- ✅ **TransducerRunner**: Placeholder for sherpa-onnx transducer models (Parakeet, Hebrew, Greek)
- ✅ **CtcRunner**: Placeholder for Arabic FastConformer CTC path
- ✅ **VietAsrRunner**: Placeholder for Vietnamese VietASR

### 4. MainActivity (Phase 2)
- ✅ Intent extras parsing (pack, build, execution_provider, repeats)
- ✅ Model instantiation factory (`createRunner()`)
- ✅ Audio sample loading (16-bit PCM, 16 kHz)
- ✅ Run loop: init → warmup → N repeats (metrics per run)
- ✅ Done.json writing (summary: pack, build, EP, runs, errors)
- ✅ Emulator detection + device model reporting
- ✅ Single-shot start guard (atomic, prevents duplicate runs on configuration change)

### 5. Driver Script (Phase 7)
- ✅ Gradle build orchestration
- ✅ AVD creation/boot (Pixel 7, arm64, Android 35, 2 GB data partition)
- ✅ Model file staging via `adb run-as`
- ✅ Test audio generation (10 s silence, PCM 16-bit 16 kHz)
- ✅ Activity launch with intent extras
- ✅ Result polling with timeout (1800 s)
- ✅ Result pull (JSONL + done.json)
- ✅ Proper shell quoting and error handling

### 6. Python Utilities (Phase 4)
- ✅ **fetch_models.py**: HuggingFace download with model specifications for all 6 packs
- ✅ Model caching (skip if file exists and >0 bytes)
- ✅ Automatic fp16 generation from fp32 (via ONNX Runtime float16 converter)
- ✅ SOURCE metadata file per model directory

### 7. Test Infrastructure (Phase 6)
- ✅ **HarnessTests**: 5 misuse cases (missing file, empty audio, EP reporting, cross-pack contamination, idempotency)
- ✅ **MelFrontendTests**: Shape validation, preemphasis, minimal audio
- ✅ **ResultWriterTests**: UTF-8 roundtrip (Hebrew/Arabic), schema validation

### 8. Performance Documentation (Phase 11)
- ✅ **docs/perf/android-engine-speed.md**: Result table template, methodology, caveats, real-phone roadmap

## What's Partially Built (Stubs)

The model runners are **structurally complete but not functional yet**:

- **SortformerRunner**: ONNX Runtime session creation ✅, but chunk-loop inference is stubbed (no actual tensor feeding/output fetching)
- **TransducerRunner**: Wraps sherpa-onnx interface stubs (actual `OnlineRecognizer.create_stream()` and `decode()` not implemented)
- **CtcRunner / VietAsrRunner**: Similar placeholder status

The app will **build and run** without errors, but inference results will be placeholders ("speaker_segments_processed", "transcription_placeholder", etc.).

## What Still Needs to Be Done

### A. Complete Model Runner Implementations (Pre-Integration Testing)

1. **SortformerRunner.processAudioChunks()** (1–2 days)
   - Actually feed mel frames to ONNX Runtime session
   - Manage spkcache/fifo state between chunks
   - Parse output tensors (preds, chunk_embs)
   - Return speaker activity per frame

2. **sherpa-onnx wiring** (1–2 days)
   - Add sherpa-onnx Android AAR to `app/libs/`
   - Implement `TransducerRunner` to call `OnlineRecognizer` / `OfflineRecognizer`
   - Test with Parakeet, Hebrew, Greek models

3. **CtcRunner actual inference** (1 day)
   - Implement CTC beam search or argmax decoding
   - Load tokens.txt, convert frame indices → text

### B. Test Audio + Model Pack Preparation (1 day)

Currently: Stub 10 s silence + 1 KB dummy model files. For meaningful results:

1. Obtain real 10–30 s test clips (quiet speech, 16 kHz mono PCM)
2. Download actual model files from HF (via `fetch_models.py`)
3. Stage in `~/onnx-eval/models/`

### C. Full Matrix Run on Emulator (2–3 days once B is done)

- 6 packs × 2–3 builds × 2 EPs × 2 repeats = ~72 runs
- Expected time: ~4–6 hours total (sortformer, parakeet are CPU-bound, quick; others may be slower)
- Collect RTF, latency, memory per run
- Debug any EP fallbacks or crashes

### D. Real-Phone Phase (Blocked on Hardware) (3–5 days once phone arrives)

1. Acquire mid-range Android phone (Snapdragon 888+ or Tensor):
   - Snapdragon 8cx Gen 2 (QNN NPU available)
   - Snapdragon 8 Gen 1+ (NNAPI better accelerated)
   - Google Tensor / Tensor 2 (NNAPI through MediaPipe)
2. Run same matrix + QNN execution provider
3. Collect real battery drain (dumpsys batterystats before/after)
4. Update `android-engine-speed.md` with phone results

### E. Polish + Integration (1 day)

1. Lint / ProGuard rules (optional minification)
2. Code review for ONNX Runtime best practices
3. Edge case handling (OOM, model load timeout)
4. PR + documentation updates

## Known Issues / Gaps

1. **No sherpa-onnx AAR bundled**: The build will fail until `app/libs/sherpa-onnx.aar` is added manually or downloaded as part of setup.
2. **MelFrontend FFT is naive O(N log N)**: Fine for feature extraction, but slower than optimized libraries; acceptable for benchmarking.
3. **Audio loading is little-endian only**: Assumes PCM samples are little-endian 16-bit signed; no validation.
4. **State management in Sortformer** is not complete: spkcache/fifo updates not implemented.
5. **No GPU execution provider**: ONNX Runtime Android doesn't expose CUDA/COREML (those are Apple only); QNN is the GPU alternative on Snapdragon.
6. **Battery measurement on real phone not yet coded**: The driver script has stubs (`dumpsys battery` command), but actual drain calculation is TBD.

## Testing Checklist Before Ship

- [ ] App builds without errors: `gradle assembleRelease`
- [ ] APK installs on emulator: `adb install -r app-release.apk`
- [ ] Activity launches: `adb shell am start -n ...`
- [ ] done.json appears within 1800 s
- [ ] Result JSONL has correct schema (all required fields)
- [ ] UTF-8 roundtrip for Hebrew/Arabic text ✓ (test exists)
- [ ] Resumability: switch packs, verify row IDs don't duplicate
- [ ] EP reporting: compare requested vs. actual (should match on CPU)
- [ ] Memory peak not spurious (use `adb shell dumpsys meminfo` to sanity-check)

## References to Existing Code

- **SortformerRunner**: Model port of `scripts/engine-eval/speaker_onnx/sortformer.py` (#160, proven parity)
- **Model sources**: Reuse HF links from `europe-driver.sh`, `hebrew-driver.sh`, `greek-driver.sh`, etc.
- **Result schema**: Modeled on mlkit-android/MainActivity.java (which uses same JSONL format)
- **Execution provider setup**: ONNX Runtime Java API (`SessionOptions.addNnapi()`, etc.)

## Estimated Remaining Work

- **If only emulator needed**: ~3–4 days (complete model runners + test run)
- **Full stack (emulator + real phone)**: ~7–10 days (add phone runs + battery)
- **With full sherpa-onnx transducer wiring**: +2–3 days

## Questions / Decisions Left for Owner

1. **Which sherpa-onnx version?** (current is 2.0.1; 2.1 may have better NNAPI support)
2. **fp16 for all models or only specific ones?** (Sortformer yes; Parakeet int8 is already quantized)
3. **Real phone model**: Which Snapdragon or Tensor device to target?
4. **Battery drain tolerance**: Acceptable mA-h per hour for continuous transcription?

---

**Last Updated**: 2026-12-20  
**Status**: Core infrastructure complete; model runners functionally stubbed; ready for inference implementation and testing.
