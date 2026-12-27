# Seal Speak Android test build (#341)

A test build of Seal Speak for Android that measures itself during every conversation, for a remote tester with a
cheap phone (Galaxy A26 5G or A16 5G). The tester presses **Start**, talks, presses **Stop**, and later **Send
results**. Nothing else: measuring needs no setup and nothing is uploaded.

It has two parts:

- **`measure/`, the measurement layer.** A module the real captions screen (#411) plugs into. It records per
  conversation: caption delay (median, 95th percentile), delay until a word is settled, real-time factor, peak and
  steady memory, battery drain per hour (% and mAh), battery temperature (K) and Android's thermal status, conversation
  length, crashes and ANRs (picked up on the next launch from `ApplicationExitInfo`), phone model, Android version,
  app build and speech pack. **Numbers only**: no audio and no caption text ever reach a file
  (`measure/test/.../NumbersOnlyTest.kt` proves it by feeding known captions and audio and reading every byte written).
- **`app/`, a minimal test screen.** Start/Stop, the live captions, Send results. Live captions come from the
  Parakeet v3 int8 pack through sherpa-onnx, and the shared Swift `TailCommitter` and `AdaptiveHop` from
  `Packages/CaptionCore`, compiled with the Swift SDK for Android on Foundation Essentials (the #362 choice) and called
  through JNI (`swift/`, `libSealCore.so`). Deliberately plain: the real screen is #411's (`../android/`).
  The caption loop, the engine and the audio sources live in `app/engine/`, which both apps build.

## Plugging the meter into a captions screen

```kotlin
// once per process (Application.onCreate): finishes a conversation the last process left open
ConversationMeter.onAppStart(context)

val meter = ConversationMeter.start(context, pack = "parakeet-v3-int8", threads = 2, provider = "cpu")
meter.audio(chunk, 16000)              // each mic chunk (counted, never kept)
meter.decoded(computeSeconds, windowSeconds)
meter.shown(finalWords, volatileWords) // what is on screen; only word end times are kept
meter.stop()

startActivity(ResultsShare.intent(context, DeviceProbes.device(context, pack, threads, provider)))  // "Send results"
```

The results email goes to `ResultsConfig.RESULTS_EMAIL` (`measure/src/.../ResultsConfig.kt`): MARVIN's own mailbox,
so MARVIN files the results and can follow up with quiet testers. Set back to the placeholder `RESULTS_EMAIL_TBD`, the
share sheet opens with an empty "To" line.

## Results file

`seal-results.json` (schema `seal-android-results` v1, every field in `measure/src/.../Schema.kt` with units in
its name) is attached; the readable summary (`seal-results.txt`) is the email body. A `null` means "not measurable
here" (for example battery drain over less than five unplugged minutes), never zero.

## Build and run (no Gradle)

Like `android-spike/`, everything is built with the Android SDK's own tools and the Kotlin compiler inside Homebrew's
Gradle; the toolchains and caches are the spike's, on the cold drive (`env.sh`).

```sh
./run-tests.sh                 # JVM unit tests: measurement core, word and byte helpers (JUnit 4)
(cd swift && swift test)       # the Swift wrapper around TailCommitter, on the Mac
./build-swift.sh               # libSealCore.so, arm64-v8a, Foundation Essentials, runtime linked in
./build-apk.sh release         # the app (and: ./build-apk.sh release fake-mail)
./emulator.sh boot && ./emulator.sh install
./emulator.sh conversation 1800 1.0 --battery-sim   # a 30-minute conversation of recorded audio, real time
./emulator.sh share            # Send results, into the fake mail app, checked
./emulator.sh crash            # crash mid-conversation, relaunch, check the record
./emulator.sh shots <dir>      # screenshots, light and dark
```

The emulator has no microphone, so `emulator.sh` plays recorded audio in (`--es fixture`, real time by default).
`tools/fake-mail` is a stand-in mail app for the emulator that records exactly what the share sheet hands it.

Inputs not in the repo: sherpa-onnx 1.13.8's Android libraries (`sherpa-onnx-v1.13.8-android.tar.bz2`), the
Parakeet pack (`sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8`, about 640 MB, pushed to the app's external files folder
under `packs/parakeet-v3-int8/`), and JUnit 4.13.2 + Hamcrest 1.3 for the JVM tests. `env.sh` says where each is.

## Not done here

- The pack is pushed with adb. A tester's phone needs it delivered with the app (Play Asset Delivery install-time
  pack, which needs a Gradle/bundletool build): that is part of #411 / Play internal testing.
- Real-phone numbers, real battery drain, NNAPI/QNN: need the phone.
- The mail-sorter filing (MARVIN side) is a follow-up.
