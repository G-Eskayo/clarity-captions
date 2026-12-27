# Spike: CaptionCore's Swift on Android with the Swift SDK for Android (#362)

**Question.** Should Android share our one copy of CaptionCore's engine logic, compiled for Android with the Swift SDK
for Android (design `cross-device-backend.md` §5, option B)? Or should it get a Kotlin port that the golden fixtures
keep in step (option A)?

**Answer, in short.** It works. `TailCommitter.swift`, unchanged, runs inside a Kotlin app on an arm64 Android
emulator. It gives the **same output as the Mac, byte for byte**, over 1,244 committer steps, many in Hebrew and
Vietnamese, in both release and debug builds. Calling Swift from Kotlin costs about 1–2 µs per hop. A hop comes every
0.5–1.5 s, so that cost doesn't matter. The real costs are elsewhere:

- **App size:** linking all of Foundation pulls in ICU, which adds **+21 MB download per ABI**. Foundation Essentials
  alone adds **+4.7 MB**, but TailCommitter needs one small change for that.
- **A second toolchain:** the swift.org open-source toolchain, matched exactly to the SDK version.
- **Most of CaptionCore doesn't build yet:** 26 of 100 files compile as they are.

Recommendation: share. Put the pure engine logic in its own target on Foundation Essentials. The numeric front ends
(Accelerate) and model hosts (Core ML) sit behind seams, which they already have to for ONNX. The owner picks in the
PR's Decisions block.

Measured 2026-12-23 on the M4 Mac mini. The emulator runs Android 15 (API 35, `google_apis` arm64-v8a, userdebug), so
it is arm64 on Apple silicon, not a phone. Times on a real phone will differ; the pass/fail results won't.

## 1. Toolchain and its support status

| | What we used | Source |
|---|---|---|
| Swift SDK for Android | **6.3.3-RELEASE** (`swift-6.3.3-RELEASE_android.artifactbundle`, 333 MB; sha256 `d160cc32…a7f5`; PGP signature good from the "Swift 6.x Release Signing Key" `EF80A866B47A981F`) | download.swift.org |
| Host toolchain | swift.org **open-source 6.3.3-RELEASE** `.pkg` (1.5 GB; Developer ID "Swift Open Source (V9AUD2URP3)", notarised). Expanded with `pkgutil --expand-full`, not installed | download.swift.org |
| Android NDK | r27d (`ndk;27.3.13750724`). The 6.3 SDK's setup script needs ≥ 27; swift.org's page for 6.4 asks for r30 | Google `sdkmanager` |
| Emulator, image | emulator 37.3.10; `system-images;android-35;google_apis;arm64-v8a` r9 | Google `sdkmanager` |

- **Xcode's Swift can't use the SDK.** Xcode 26's `swift` is also called 6.3.3, but it refuses the SDK's modules:
  "compiled module was created by an older version of the compiler; rebuild 'Foundation'". swift.org says the SDK
  "requires using an open-source toolchain and for the Swift SDK version to match exactly"
  ([Getting Started with the Swift SDK for Android](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html)).
  So CI needs a second toolchain, pinned to the SDK, and every Swift upgrade moves both together.
- **Status:** Swift 6.3 (2026-03-24) "includes the first official release of the Swift SDK for Android"
  ([Swift 6.3 Released](https://swift.org/blog/swift-6.3-released/)). Still, swift.org's
  [Platform Support](https://www.swift.org/platform-support/) page lists Android only as **deployment-only**, with no
  platform owner, minimum API 23. The [Android workgroup](https://www.swift.org/android-workgroup/)'s charter still
  lists "achieving official support of a particular level for Android" and Android CI as goals. swift.org's current
  release is 6.4.4, so 6.3.3 is one minor release behind.
- **Java interop:** swift.org points to swift-java / Swift Java JNI Core. We used neither. The spike's JNI glue is 113
  lines of `@_cdecl` against `<jni.h>` (`android-spike/swift/Sources/SealJNI`), so no third-party code was needed.

## 2. Which CaptionCore files compile for Android as they are

`android-spike/tools/compile_survey.py` builds all 100 files of `Packages/CaptionCore/Sources/CaptionCore` as one
module for `aarch64-unknown-linux-android28`. It takes out what fails and builds again, until what's left builds.

**26 of 100 compile as they are:** AudioLevel, CallArrival, CaptionLatencyReport, EchoGuard, EmphasisLevel, FluidTiming,
GreekFinalSigma, LaunchAnimationGate, ListeningActivity, ListeningActivityTracker, LoudnessWordTracker, OneScreen,
SaidFold, ScreenLayout, SealChoreography, SealFeatures, SerbianScript, **SpeakerAligner**, **SpeakerLabelSmoother**,
SpeakerModelComparisonReport, SpeakerNaming, SupportLinks, VoiceCalibrationData, VoiceCoverage, WaitAtMost,
WordLagTracker.

What blocks the other 74:

| Blocker | Files | Engine logic among them |
|---|---|---|
| **No such module** (Apple only). Files per module: AVFoundation 13, Core ML 6, Accelerate 4, Speech 4, CoreAudio 3, CryptoKit 2, NaturalLanguage 2, and 1 each for AudioToolbox, CoreMedia, SoundAnalysis, Darwin and os | 29 | **ZipformerFeatures** (Accelerate: `vDSP` mean/add/multiply and the DFT as `vDSP_mmul`), **ZipformerDecoder**, OfflineZipformerDecoder, ParakeetHost, LiveDiarizer (Core ML), SortformerHost, SpeakerVoice (Accelerate), **LanguagePack** and ModelPacks (CryptoKit `SHA256`) |
| **API missing from Android's Foundation** | 18 | **TailCommitter** and **EngineFallbackPolicy**: only `ProcessInfo.ThermalState`. Elsewhere it is mostly `String(localized:)`: 94 round-1 errors name it, and most of the 54 "no exact matches in call to initializer" errors sit on those lines. That is UI text, which Android takes from its own resources, plus `enumerateSubstrings(.byWords)` ("isn't supported in swift-corelibs-foundation") and `DispatchSourceMemoryPressure` |
| **Uses a type from a file above** (knock-on) | 27 | ParakeetWords (needs `ParakeetToken` from ParakeetHost), CaptionStream, SpeakerPathReplay, ... |

The full table, one row per file, is [`android-spike/compile-survey.md`](../../android-spike/compile-survey.md). Of the about 1,860 lines of engine logic (§2 of
the design), these build today or with a one-line shim: TailCommitter, EngineFallbackPolicy, SpeakerLabelSmoother and
SpeakerAligner. Three pieces need work:

- **The feature front end (Accelerate):** it needs plain-Swift loops, or sherpa-onnx's own fbank on Android.
- **Pack hashing (CryptoKit):** it needs swift-crypto (a new dependency) or a platform seam.
- **The decoders' model calls (Core ML):** these are per platform by design (ModelRunner, §3.1 of the design).

## 3. One real piece called from Kotlin: TailCommitter

`android-spike/swift/Sources/CaptionCoreSlice/TailCommitter.swift` is a symlink to the shipped file, so this is the
code the iPhone runs. It needed one small shim (`AndroidShims.swift`, a 1-line type inside `#if os(Android)`), because Android's `ProcessInfo`
has no `ThermalState`. That type is used by `AdaptiveHop` in the same file, not by TailCommitter. The Kotlin app reads
`fixtures/scenarios.json` and passes it to Swift. It writes back one line per committer step: final words, open words,
commit point, next window start and settled flag. The Mac's `spike-cli` (Xcode's Swift) writes the same lines.

| Build on the emulator | Lines | sha256 of the output | Same as the Mac |
|---|---|---|---|
| Mac reference (`fixtures/mac-output.txt`) | 1,244 | `08eb5cc0…a829f` | |
| Android **release** (not debuggable, `d8 --release`), Swift runtime linked in | 1,244 | `08eb5cc0…a829f` | **byte for byte** |
| Android **debug** (debuggable, `d8 --debug`) | 1,244 | `08eb5cc0…a829f` | **byte for byte** |
| Android release, Swift runtime as separate `.so` files | 1,244 | `08eb5cc0…a829f` | **byte for byte** |
| Android release, Foundation Essentials variant (§4) | 1,244 | `08eb5cc0…a829f` | **byte for byte** |

The scenarios include ports of `TailCommitterTests` and long synthetic streams (400 hops each in English, Hebrew and
mixed NFC/NFD Vietnamese, with pauses, forced commits, jittered times and changed words). All of it goes through the
real hop loop.

## 4. Measured

### App size per ABI

Stripped `.so` files, as stored in the APK (uncompressed, 16 KB aligned, for `extractNativeLibs=false`), and `zip -9`
of the same files as the download estimate (as in `install-size-2026-10-29.md`).

| How the Swift runtime is packed | arm64-v8a on disk | arm64-v8a download | x86_64 on disk | x86_64 download |
|---|---|---|---|---|
| Linked into `libSealJNI.so`, **all of Foundation** (1 `.so` + `libc++_shared.so`) | 55.1 MB | **21.4 MB** | 56.2 MB | 21.9 MB |
| Separate runtime `.so` files (17 files; `lib_FoundationICU.so` alone is 40.2 MB) | 65.4 MB | 24.0 MB | 66.4 MB | 24.6 MB |
| Linked in, **Foundation Essentials only** (`variants/foundation-essentials.patch`) | 12.8 MB | **4.7 MB** | 13.7 MB | 5.1 MB |

The test app without Swift is 0.68 MB. With Swift for both ABIs it is 112.0 MB (all of Foundation) or 27.2 MB
(Essentials). Google Play delivers one ABI per device from an app bundle, so a user pays one column.

**ICU is the cost.** `import Foundation` on Android brings in FoundationInternationalization and ICU's data. TailCommitter
only uses one thing from it, `CharacterSet.alphanumerics`. The variant swaps that for the standard library's Unicode
general categories (L*, M*, N*, the same set), plus `#if canImport(FoundationEssentials)`. It gives the same 1,244
lines on the Mac and on Android.

### Call overhead (release build, arm64 emulator)

| | Measured |
|---|---|
| Empty JNI call into Swift (`noop`, 1 M calls) | 11–37 ns (debug build 81 ns) |
| 1 KiB byte array there and back | 0.35–0.67 µs |
| One committer hop through JNI (window start + ingest of 12 Hebrew/Vietnamese words) | 8.5–12.0 µs |
| The same hop loop run inside Swift on Android | 8.0–9.8 µs |
| The same hop loop on the Mac (Xcode's Swift, release) | 8.3–8.9 µs |
| First call, including `System.loadLibrary` | release, all linked in: 4–5 ms; separate `.so` files: 0.1–3.0 s; Essentials: 0.15 s |

The boundary adds about 0–2 µs to a hop. Each figure is one run per build, across three emulator boots, so treat them
as ranges, not a benchmark. The library-load times are first launch after install and vary the most.

### Build time

| | Clean | Again (no change) |
|---|---|---|
| `libSealJNI.so`, arm64-v8a, all of Foundation linked in | 42–153 s | 15 s |
| the same, x86_64 | 12–64 s | 6 s |
| Foundation Essentials variant, per ABI | 3–11 s | |
| APK (Kotlin compile, d8, aapt2, zip, align, sign) | 8–23 s | |

Most of the clean time is linking Foundation and ICU statically. The ranges come from runs with other builds going on
the same machine.

## 5. Trying to break it

- **Hebrew and Vietnamese across the boundary.** Text crossed three ways:
  1. As UTF-8 byte arrays.
  2. As Java strings through UTF-16 (`GetStringRegion` / `NewString`).
  3. Through `GetStringUTFChars`, the "modified UTF-8" call most JNI samples use.

  All three were exact on the emulator for:
  - Hebrew with niqqud: `שָׁלוֹם`
  - Vietnamese, both precomposed (NFC) and decomposed (NFD)
  - emoji, a CJK ideograph outside the Basic Multilingual Plane, and a zero-width-joiner sequence

  The byte-array path and the string path gave the same committer output. ART returned standard UTF-8 for the emoji,
  9 bytes, where the JNI spec's modified UTF-8 would give 13. That isn't something to rely on, because a desktop JVM
  (unit tests) follows the spec. The app should keep using byte arrays or UTF-16.
- **A release build on the emulator:** release (not debuggable, `d8 --release`, locally signed) matches byte for byte,
  like debug. The emulator image is userdebug. No CheckJNI warnings appeared in either build's logcat.
- **What a Kotlin port would get wrong.** TailCommitter decides agreement with Swift's `String ==`, which compares
  canonically. So an NFC `Việt` equals an NFD `Việt` (scenario `vi-nfc-vs-nfd` commits). In Kotlin,
  `"Việt"(NFC) == "Việt"(NFD)` is **false**, as the app prints. A straight port would never commit a word whose
  spelling form changed between decodes. A port also has to match `lowercased()` and `CharacterSet.alphanumerics` on
  Turkish İ, Greek final sigma and combining marks. If we port, the goldens need these cases; scenarios `vi-*`,
  `he-niqqud*`, `case-edge` and `astral` are ready to copy.

## 6. Recommendation

**Share the Swift (option B) for the pure engine logic.**

- It ran unchanged, matched the Mac byte for byte, and costs nothing that matters at the boundary.
- The one class of bug a port invites, text equality and case rules, is exactly what showed up.
- The size cost is acceptable on Foundation Essentials: +4.7 MB per ABI, against model packs of hundreds of MB.

What it takes:

1. Move the pure logic into its own target that imports only Foundation Essentials (`#if canImport`). That is
   TailCommitter, EngineFallbackPolicy, SpeakerLabelSmoother, SpeakerAligner, the routing table and pack-manifest
   parsing.
2. Inside that target:
   - Replace `CharacterSet` with the standard library's equivalent (shown in the variant).
   - Replace `ProcessInfo.ThermalState` with our own four-case enum that each platform fills in.
   - Put `SHA256` behind a seam, or use swift-crypto.
3. Put the Accelerate front ends behind the same seam as the model runner. Android uses sherpa-onnx's fbank, or a
   plain-Swift version checked against the goldens.
4. Add the swift.org toolchain, pinned to the SDK, to CI next to Xcode. Android builds then need a Gradle step that
   cross-compiles the `.so`.

**When to choose the port (A) instead:** if the second toolchain in CI is not wanted, or if "deployment-only, no
platform owner" is too young a support level to bet the Android app on. The goldens still guard parity, with the
text cases above added.

## Reproduce

`android-spike/README.md`. `./run-all.sh` runs everything from clean, through the shared test slot, in about 10 minutes.
