# iPhone (iOS) Speech Locale Probe Implementation

**Source:** Clarity Captions ticket #36 (Batch language support: research)

**What we took:** Technical implementation for on-device measurement of speech engine locale support across iOS devices.

**Confidence:** Implementation tested; real device data pending owner measurement.

**The decision this drives:** #36 — determining which languages can be supported on iPhone by checking actual device capability limits (model availability, storage reserved for speech models, platform API surface).

**Can it be cited publicly:** Internal — the probe itself (screenshot mechanism) can be mentioned; specific device measurements from the owner's iPhone should not be included without explicit approval.

---

## What was measured

The probe captures:
- `SpeechTranscriber.supportedLocales` and `.installedLocales` (Parakeet engine, on-device speech recognition)
- `DictationTranscriber.supportedLocales` and `.installedLocales` (dictation fallback engine)
- `SFSpeechRecognizer.supportedLocales()` (broader API used by other apps)
- `AssetInventory.maximumReservedLocales` (device-specific limit on how many speech models can be stored)
- OS version and timestamp

## How to collect a real iPhone measurement

1. Open Clarity Captions in a debug (Xcode) build on an actual iPhone (not Simulator)
2. Hold down the status word at the top for 1.5 seconds to open the developer panel
3. Tap "Speech locales…" — the app reads the current device state and immediately opens the share sheet
4. Export the JSON file via AirDrop, email, or Messages to a machine where it can be versioned
5. Save it as `docs/research/apple-speech-locales-ios-<version>.json` (matching the macOS naming scheme)
6. Update the subsection in `languages-batch.md` with the diff (the `speechDifferences` helper in the report type makes this a one-line comparison)

## What's still unknown

- **Per-locale download size on iPhone:** Whether each locale has the same binary size as on macOS is not confirmed. Established absence: no public documentation from Apple; can only measure post-download.
- **Real iPhone locale list vs. Simulator:** Simulator often returns a different (usually smaller) set than actual devices.
- **User-facing rollout:** Until a real device is measured, we cannot confirm whether Spanish (Tier A #36) or Hindi (Tier B, #36) will fit in the device's `maximumReservedLocales` limit alongside English.

## Next step

The probe is wired into the developer panel (`Apps/Spike/Sources/ContentView.swift`, button "Speech locales…"). Once the owner runs it and shares the JSON, this evidence is complete and `device-compatibility.md` can be finalized with real-device data points.
