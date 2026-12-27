Now I have everything needed to write the plan.

## North-star fit

**Reuses before adding anything new:**
- `scripts/engine-eval/mlkit-android/` (`run.sh`, `MainActivity.java`) is the exact pattern to copy: a minimal single-Activity Gradle app that reads inputs pushed via `adb run-as`, runs a timed loop, writes a resumable `done.json` + `results/*.jsonl`, polled by a shell driver that owns AVD creation (`pixel_7`, `android-35`, `arm64-v8a`), boot-wait, install, and pull-back. I will copy this shape, not invent a new one.
- The model sources and configs are already pinned and must not be re-derived: Sortformer's ONNX contract and `fastV2_1` config (chunk 6/left 1/right 7, FIFO 40, cache 188) in `scripts/engine-eval/speaker_onnx/sortformer.py`; Parakeet/Hebrew/Arabic's `sherpa_onnx.OfflineRecognizer.from_transducer` / online-recognizer call shape in `scripts/engine-eval/edacc_eval/sherpa_run.py` and `hebrew_run.py`; Arabic's FastConformer CTC export and mel front end in `docs/perf/fastconformer-coreml.md`; Vietnamese's current pack is **VietASR 4-bit (Apache-2.0)**, not gipformer — `docs/perf/vietnamese-alternatives.md` explicitly supersedes gipformer (CC BY-NC as of 2026-12-17). Greek is `myned-ai`'s Parakeet TDT fine-tune ONNX export (`greek-driver.sh`).
- `docs/perf/speaker-android-engines.md` and `caption-latency-baseline.md` set the metric vocabulary (RTF as "×real time", "line's first label", peak memory) this ticket's new table should match, not reinvent.
- ADR 0033 §3.5 already named the exact unknown this ticket answers: *"Android: ONNX Runtime … NNAPI/QNN execution providers later."* "Later" is now.

**Simplest sufficient approach:** one new eval-only Android app (`scripts/engine-eval/onnx-android/`), sibling to `mlkit-android/`, hosting ONNX Runtime/sherpa-onnx directly against each pack's existing int8/fp32 ONNX files — not the real app, not Kotlin ported engine logic (#362's spike), and not waiting on the golden fixtures (#361) or the Android app skeleton (#259), both still open. This ticket only needs the models to run and be timed/measured, which doesn't depend on either.

**Where it spends/saves:** spends new engineering time on the harness + fp16 conversions (one-off, reusable for every future Android pack); saves the much larger cost of guessing at Android viability later — ADR 0033's whole Android plan assumes "NNAPI/QNN later" without a number behind it.

**Phone-OS direction:** indirectly — it's groundwork for Android distribution (ADR 0034: 1.1 ships Android same day), not the phone-OS vision itself.

**User capability:** neutral for the end user today (no app code, no UI, no behavior change); it only de-risks an engineering decision (which Android runtime config to ship) before real users are affected.

**Machine:** the MacBook Pro (already `claimed:macbook-pro`) for the emulator phase — Android emulator needs a reasonably fast host and this ticket is explicitly staged "laptop's emulator (rough), then a real phone." The real-phone phase needs the owner's hardware, not a machine choice of mine.

## What's already true vs. what's missing

- Android ONNX scoring (accuracy, on desktop CPU) already exists (`sherpa_run.py`, `*-driver.sh`). **Nothing exists yet that runs these models on the Android runtime itself** — `cross-device-backend.md` §2 literally lists Android as "eval only" with no on-device ONNX harness, only the ML Kit translation one. This ticket is net-new work, not already satisfied.
- #361 (golden fixtures) and #362 (Swift-on-Android spike) are both still **OPEN**, but this ticket doesn't depend on either: it measures raw model speed on a real/emulated device, not caption-engine-logic correctness or language parity.

## Tests I will write first

This ticket ships no app code and no Swift, so there's no `swift test` surface and the ticket has no "How we'll try to break it" section of its own. These are the misuse cases for the harness (Kotlin/Java app + shell driver) I'll write checks for before/alongside the real runs:

1. **Missing/partial model files** (a pack's `encoder.onnx`/`tokens.txt` absent or half-copied) → harness fails loudly with the missing filename, never reports a fabricated 0 ms / ∞× RTF.
2. **Empty or truncated audio input** → recognizer call is skipped and logged, not silently scored as a 0-length success.
3. **Non-ASCII / RTL decode text** (Hebrew, Arabic) through the result writer → UTF-8 round-trips byte-for-byte (unit-style check comparing written JSON against the known reference string), mirroring the existing UTF-8-safe writer in `mlkit-android`'s `MainActivity`.
4. **Emulator/adb drops mid-run** (emulator killed, adb server restarts) → the driver detects the dead device (reusing the `kill -0 "$EMU"` check already in `mlkit-android/run.sh`) and fails with a clear message instead of polling forever.
5. **Resumability / cross-contamination** → rerunning after a partial run continues the same pack's results; switching pack/build without clearing state must not silently reuse a previous pack's partial `done.json` (reusing the `pair.txt` tag-check already in `mlkit-android/run.sh`). Test: run pack A partially, switch to pack B, assert B's results file has none of A's rows.
6. **Execution-provider silent fallback** — ONNX Runtime can accept an EP request (NNAPI/XNNPACK) and still run unsupported ops on CPU without saying so. The harness logs which EP the session actually reports per run; a test asserts the logged EP matches the requested one, or marks the row "fell back to CPU" rather than reporting it as an NNAPI/XNNPACK number.
7. **Battery claimed on a target with no real battery** (emulator) → harness must label the battery column `n/a (emulator)` rather than reporting `dumpsys batterystats`' meaningless simulated number.
8. **Person's mistake: phone plugged in/charging during the battery run** → before starting a battery measurement, check `dumpsys battery` reports not-charging; abort with that message rather than recording a falsely-flattering drain number.
9. **Repeats, not flaky** — every (pack, build, EP) cell is run twice; a test/check flags a spread above a stated tolerance instead of reporting one run's number as settled, matching the "repeats: two windows run twice" discipline in `speaker-android-engines.md`.
10. **Wrong/stale device selected** — when more than one emulator or device is attached (e.g., a leftover AVD from an earlier interrupted run), the driver must target by explicit serial, never "any `emulator-*`"; test with two devices attached and assert the right one is used.

## Decisions

<!-- marvin:decisions -->
### qnn-effort: How much effort on the QNN (Qualcomm) execution provider?
- [ ] A: Best-effort within this ticket — try the separate `onnxruntime-qnn` AAR on the real phone only (QNN needs real Hexagon NPU silicon, not the emulator); if it doesn't run cleanly within roughly a day, report "not attempted — needs the QNN SDK + a matching Snapdragon chip" and move on
- [ ] B: Skip QNN entirely for this ticket — report NNAPI vs XNNPACK only, and file QNN as its own follow-up ticket once a real phone's chipset is known
- [ ] C: Full effort — block this ticket on getting QNN working on the real phone before reporting anything

## Task List

1. **Build the harness app** `scripts/engine-eval/onnx-android/` (new Gradle app, sibling to `mlkit-android/`): bundles `onnxruntime-android` (+ sherpa-onnx's Android AAR for the recognizer types it hosts) and a `MainActivity` that, given a pack name + build (int8/fp16) + execution-provider flag via intent extras, loads the model from `run-as`-pushed files, replays a fixed local audio clip through the model in a real-time-paced loop, and writes `done.json` (RTF, first-result latency) to the app's files dir — same shape as `mlkit-android`'s `MainActivity`.
2. **Sortformer path**: port `speaker_onnx/sortformer.py`'s `OnnxSortformer` session call (named inputs `chunk`/`chunk_lengths`/`spkcache`/`spkcache_lengths`/`fifo`/`fifo_lengths`, `fastV2_1` config) to the harness directly against ONNX Runtime (sherpa-onnx doesn't host Sortformer streaming, per `cross-device-backend.md` §3.5).
3. **Caption-engine paths**: wire sherpa-onnx's `OnlineRecognizer`/`OfflineRecognizer` Android equivalents of the Python calls already used in `sherpa_run.py` (Parakeet v3, Greek fine-tune: offline transducer) and `hebrew_run.py` (Hebrew, Vietnamese: online/streaming; VietASR, not gipformer). Arabic: FastConformer CTC via the offline CTC path, matching `fastconformer_coreml/run.py`'s front end shape.
4. **Fetch/stage each pack's ONNX files** for the harness, reusing each existing driver script's HF source (not re-deriving URLs): Parakeet v3 int8 (`europe-driver.sh`), Hebrew (`hebrew-driver.sh`/`zipformer-coreml-driver.sh`), Vietnamese VietASR, Arabic (`fastconformer-coreml.md`'s HF exports), Greek (`greek-driver.sh`'s `myned-ai` export), Sortformer (`fetch-diarizer-models.sh`'s HF source, ONNX variant).
5. **Generate fp16 ONNX variants** alongside each pack's existing fp32/int8 build, via ONNX Runtime's standard float16 converter — a benchmarking-only artifact, not a release/pack-manifest change.
6. **Spike execution-provider wiring**: confirm which of NNAPI, XNNPACK are actually reachable through the chosen Android AAR's Java API (`SessionOptions.addNnapi()` / `addXnnpack()`) for each model's op set, logging actual EP-per-node where the API exposes it (addresses test 6). QNN per the Decisions answer above.
7. **Write the driver script** `scripts/engine-eval/onnx-android/run.sh`: AVD create/boot (arm64-v8a, reuse `mlkit-android/run.sh`'s pattern), install, push pack files via `run-as`, start activity with pack/build/EP extras, poll `done.json` alongside a `dumpsys meminfo` peak-sampling loop, pull results. Implements tests 1, 4, 5, 10.
8. **Add the battery path** for the real-phone phase only: `dumpsys batterystats --reset`, charging-state guard (test 8), post-run diff; emulator rows explicitly marked `n/a (emulator)` (test 7).
9. **Run the full matrix on the emulator** (rough pass): 6 packs × int8/fp16 × {NNAPI, XNNPACK} (QNN excluded — no real NPU), 2 repeats each (test 9), recording RTF, first-result latency, peak memory; battery marked n/a.
10. **Run the full matrix on a real mid-range Android phone** once the owner provides/borrows one (external dependency — **blocked** until hardware is available): same matrix plus QNN per the Decisions answer, plus real battery numbers.
11. **Write `docs/perf/android-engine-speed.md`** (or similarly named, following the existing `docs/perf/*.md` convention) with the required table (device, pack, build, RTF, latency, memory[, battery]) and the fastest-build-per-pack call-out the AC requires, plus the methodology/caveats above (emulator NNAPI is a CPU reference implementation, not real acceleration; repeats and tolerances; what's marked n/a and why).
12. **PR**: name the ticket (`Closes #341`), link the new doc via `marvin-show`, and state plainly in the PR which phase (emulator vs. real phone) is covered if the hardware isn't available yet when the PR goes up.