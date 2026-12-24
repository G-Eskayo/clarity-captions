# The Swift SDK for Android runs our TailCommitter unchanged, at a size cost set by Foundation

- **Sources:** our spike, [`docs/perf/android-swift-sdk-spike.md`](../../perf/android-swift-sdk-spike.md) (#362,
  2026-12-23, Swift SDK for Android 6.3.3 on an arm64 API 35 emulator); swift.org,
  [Swift 6.3 Released](https://swift.org/blog/swift-6.3-released/) ("the first official release of the Swift SDK for
  Android", 2026-03-24); [Platform Support](https://www.swift.org/platform-support/) (Android listed as deployment-only,
  no platform owner); [Getting Started with the Swift SDK for Android](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html)
  (needs the open-source toolchain of exactly the SDK's version).
- **What we took:** `TailCommitter.swift`, called from Kotlin, gives the Mac's output byte for byte (1,244 steps,
  Hebrew and NFC/NFD Vietnamese, release and debug). The JNI boundary costs about 1–2 µs per hop. All of Foundation
  adds 21 MB download per ABI (ICU); Foundation Essentials adds 4.7 MB. 26 of 100 CaptionCore files compile as they
  are. Xcode's Swift can't use the SDK.
- **Confidence:** Ours (measured on an emulator, not a phone; timings are ranges over a few runs). Strong for the
  support status (swift.org's own pages).
- **Drives:** #362, the design's §5 choice between porting the engine logic to Kotlin (A) and sharing the Swift (B),
  before #259.
- **Public use:** Careful (emulator measurements; say so).
