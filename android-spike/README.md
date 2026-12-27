# Android spike: CaptionCore's Swift on Android (#362)

A one-day spike. It checks whether Android can run our one copy of CaptionCore's engine logic, compiled with the
Swift SDK for Android, rather than a Kotlin port. Findings and numbers are in
[`docs/perf/android-swift-sdk-spike.md`](../docs/perf/android-swift-sdk-spike.md). This is a tool. It is never part of
Seal Speak.

## What's here

| Path | What it is |
|---|---|
| `swift/` | A SwiftPM package. `Sources/CaptionCoreSlice/TailCommitter.swift` is a **symlink** to the shipped file in `Packages/CaptionCore`, so there is still one copy. `AndroidShims.swift` adds the one missing type, `ProcessInfo.ThermalState`. |
| `swift/Sources/SpikeHarness` | Runs TailCommitter scenarios and prints every step the same way on every platform. Also has the hop benchmark. |
| `swift/Sources/SealJNI` | The JNI entry points (`@_cdecl` + `<jni.h>`, no generator). Built as `libSealJNI.so`. |
| `swift/Sources/SpikeCLI` | The Mac reference: `spike-cli fixtures/scenarios.json` and `spike-cli --bench`. |
| `app/` | The Kotlin test app. On launch it runs everything once and writes `results.txt` and `android-output.txt` to its external files folder. |
| `fixtures/scenarios.json` | TailCommitter decodes, many in Hebrew and Vietnamese. Made by `tools/make_scenarios.py`. |
| `fixtures/mac-output.txt` | What the Mac prints for those scenarios. Android must match it byte for byte. |
| `tools/compile_survey.py` | Builds every CaptionCore file for Android and reports which ones compile as they are. |
| `variants/foundation-essentials.patch` | The size variant: TailCommitter on Foundation Essentials, without ICU. |

## Run it

You need: the swift.org **open-source** toolchain 6.3.3 (Xcode's own Swift can't use the SDK), the Swift SDK for
Android 6.3.3, Android NDK r27d, the emulator, and an arm64 API 35 system image. `env.sh` says where each one lives.
By default that's `/Volumes/MARVIN-Cold/build-cache/android-362`; set `SPIKE_ROOT` to use another folder.

```sh
./run-all.sh                     # everything from clean, about 10 minutes
./build-swift.sh all static      # libSealJNI.so per ABI, with the Swift runtime linked in
./build-swift.sh all dynamic     # the same, plus the runtime .so files it needs
./build-variant-essentials.sh    # the Foundation Essentials variant
./build-apk.sh release with-swift static
./run-emulator.sh release-static=$SPIKE_ROOT/out/apk-release-with-swift-static/app.apk
```

The APK is built with the Android SDK's own tools (aapt2, d8, zipalign, apksigner), and the Kotlin compiler comes from
inside Homebrew's Gradle. That means nothing has to be downloaded from Maven. A real app would use Gradle and the
Android Gradle Plugin. The release APK is signed with a throwaway key that `build-apk.sh` makes locally.
