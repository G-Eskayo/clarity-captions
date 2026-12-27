# Seal Speak for Android (#411)

The real Android app, starting with its one screen: live captions in English from the microphone. Kotlin + Jetpack
Compose, built with Gradle. The north star is the iPhone's captions screen, 1:1: same words, colours, lettering,
spacing and fades. Every forced difference is listed in the PR for the owner.

## What it is built from

| Piece | Where | Shared with |
|---|---|---|
| The screen (Compose) | `app/src/main/kotlin/com/gileskayo/seal/ui/` | ports `Apps/Spike/Sources/ContentView.swift`, `MorphingControl.swift`, `OneScreenPieces.swift` |
| States, words, looks, line breaks | `app/src/main/kotlin/com/gileskayo/seal/model/` (pure Kotlin, JVM-tested) | ports `CaptionCore`'s `MainScreen.swift`, `CaptionStyle.swift`, `CaptionStream`'s pause rule |
| The caption loop, Parakeet through sherpa-onnx, audio sources | `../android-test-app/app/engine/` | the #341 test build (one copy, both apps build it) |
| TailCommitter + AdaptiveHop | `libSealCore.so`, the Swift `CaptionCore` code over JNI (#362's choice) | the iPhone, unchanged |
| Measuring every conversation | `../android-test-app/measure/` (the `:measure` module) | the #341 test build |

## Build

```sh
source env.sh                  # Gradle caches, SDK and emulator on the cold drive; never the Mini's system disk
../android-test-app/build-swift.sh   # libSealCore.so (once, or after CaptionCore changes)
./gradlew assembleDebug test   # the APK + every JVM test (the app's and the measure module's)
```

Native libraries are built outside Gradle and copied in by `copyNativeLibs`: `libSealCore.so` + `libc++_shared.so`
from `build-swift.sh`, and `libsherpa-onnx-jni.so` + `libonnxruntime.so` from sherpa-onnx 1.13.8's Android release.
`env.sh` says where; a missing one stops the build with what to run. arm64-v8a only.

Compile SDK 37.1 (Compose 1.13 requires it), target SDK 36, minimum SDK 29 (Android 10). Debug builds are signed with
the SDK's throwaway debug key. Release builds need the owner's upload key, named by environment variables
(`docs/android/release-signing.md`); without it `bundleRelease` stops and says so.

## The Google Play bundle (#437)

```sh
export SEAL_UPLOAD_KEYSTORE=... SEAL_UPLOAD_KEY_ALIAS=upload SEAL_UPLOAD_STORE_PASSWORD=...   # see the signing runbook
./gradlew bundleRelease -Pseal.versionCode=N        # app/build/outputs/bundle/release/app-release.aab
```

The speech pack is a **Play Asset Delivery** pack, the module `packs/speech_parakeet_v3_int8_v1`. Its files never enter
the repo: `stagePack` copies them from `PARAKEET_PACK` and checks each against the committed
`scripts/models/packs/speech_parakeet_v3_int8_v1.pack.json`. English is **install-time**: it comes with the app from
Google Play, so captions can start at once (Android has no Apple engine to cover a download). The app checks every file
against `pack.json` once per version (the "Getting ready" screen), then opens the captions.

Later language packs are **on-demand**, downloaded during setup with the iPhone's first-run screen (progress, Try again,
Use mobile data). `-Pseal.englishDelivery=on-demand` builds English that way, which is how that path is tested.
`docs/android/play-asset-delivery.md` has the sizes against Google Play's limits and the test results.

```sh
./play-local-test.sh fresh                                  # a new, wiped seal-437 emulator
./play-local-test.sh install app/build/outputs/bundle/release/app-release.aab
./play-local-test.sh captions <dir>                         # pack arrives, captions run; no adb push of the pack
./play-local-test.sh killed|full|offline|corrupt <dir>      # the ways a download can go wrong (on-demand bundle)
```

## Run on the emulator

The `seal-411` emulator is the iPhone 17 simulator's size (1206×2622 px at 3×), so screenshots compare pixel for pixel.

```sh
./emulator.sh boot && ./emulator.sh install      # debug APK, speech pack pushed by adb (debug builds only), fixtures
./emulator.sh shots <dir>        # the iPhone's demo conversation, Paper and Harbor, listening and paused
./emulator.sh live <dir>         # real captions from a recorded clip played in as the microphone
./emulator.sh mic <dir>          # microphone denied, denied for good, Open Settings, turned on, Start
./emulator.sh latency 3          # the iPhone's latency check: latency-fixture.wav at real time, three runs
./emulator.sh conversation 1800  # 30 minutes; memory every 5 minutes; numbers-only results pulled
./emulator.sh kill
python3 tools/compare_shots.py <iphone.png> <android.png> <out> <name>   # pixel comparison, every difference listed
```

Debug builds also take `--es demo static|paused --es theme paper|harbor` (the iPhone's `-ClarityDemoStatic` /
`-ClarityDemoPaused` / `-ClarityDemoTheme`).

## Settings (#440)

The gear opens Settings, the iPhone's page (`SettingsPage.swift`) on the captions' own background: the sample caption,
Colors, Size, Lettering, Stop when it's quiet, Test version (Send results; test builds only, `-Pseal.testBuild=false`
hides it), Caption language and About (Privacy policy, Help and contact, Credits → Full license texts). Every choice
is saved (`SettingsStore`) and the captions screen draws in it at once.

- **Caption language** lists what Android's own packs caption (`packs/LanguagePacks.kt`: today Parakeet v3's 21 rows).
  The rules (one row per language, the phone's region, the default and saved choice) are a Kotlin port of CaptionCore's,
  because CaptionCore needs full Foundation (ICU) there and `libSealCore.so` is Foundation Essentials only (#362).
  `CaptionLanguageParityTest` holds the port to the Swift answers: `tools/language-golden/run.sh` runs the shipped
  CaptionCore on `app/src/test/resources/caption-language-cases.json` and writes `caption-language-golden.json`.
- **Licences:** `app/src/main/assets/NOTICE.md` is written by `tools/make_notice.py` from `notice-android.md` (what only
  Android ships) and the repo's `NOTICE.md` (the fonts, the Apache text); `NoticeTest` checks the copy and that every
  native library is credited.

```sh
./emulator.sh settings <dir>                           # every Settings pair, Paper and Harbor, large text, Hebrew row
tools/iphone-settings-shots.sh <CaptionSpike.app> <dir> # the iPhone 17 simulator side, same names
```

Debug extras for Settings: `--es settings main|language|credits|license|test`, `--es section lettering|idleStop|language|about`,
`--es language <tag>`, `--es font <id>`, `--ei size 0-4`, `--es languages iphone` (the iPhone's demo list, Hebrew included),
`--es languageRow he-IL`, `--es languageDownload <tag> [--ef progress 0.42] [--es languageProblem offline|nospace|mobile]`,
`--ei measured N`.

## Not here yet

- Speaker and sound labels (plan step 4, second half).
- Saved conversations, first run and the tour (plan step 6, their own tickets).

## Saved conversations (#442)

Paused with words on screen, the dim shows **[ Save ]** over **[ New ]**, as on the iPhone: [ Save ] → [ ✔ ] →
[ Saved ] in green, and [ New ] asks first only when the conversation isn't saved as it stands. Tapping the dim clears
it; press and hold on the captions brings it back (the first three times a hint says so). The list icon opposite the
gear opens **Saved**: "Kept for 30 days, then deleted.", a search line, one row per conversation and [ Delete all ]
asked in place. A row opens the conversation dimmed with [ Share ] over [ Delete ]; tap to read, hold a word to
select and copy, hold empty space to bring the dim back.

The words stay on the phone: one JSON file per conversation (the iPhone's fields and dates) in the app's private
`files/SavedConversations`, backup off, deleted after 30 days. [ Share ] hands the text to Android's share sheet only
when tapped. The rules are pure Kotlin in `model/SavedConversations.kt` and `model/SavedConversationStore.kt`
(JVM-tested, including damaged files, huge transcripts, right-to-left text and ids that try to be paths).

```sh
./emulator.sh saved <dir>        # every state, the names tools/iphone-saved-shots.sh gives the iPhone's
./emulator.sh saved-flow <dir>   # real taps: Save, the list icon, open, the share sheet, hold, Delete
```

Debug builds also take `--es saved seed|empty|rtl|huge|corrupt` (fill the list first), `--es open
saved|deleteall|conversation|delete`, `--ez savedState true` (the iPhone's `-ClarityDemoSaved`) and
`--ez veilCleared true`, with `--es demo paused`.

## Face to face (#443)

The iPhone's face-to-face split (`FaceToFaceView.swift`), for a tablet or an unfolded foldable: her half at the
bottom, the other person's half turned 180° at the top, a short line between. Each half picks its language from a
stacked list, says what is happening ("Tap your language to start", "Listening"), shows its own speaker's words as
said and the other person's translated (a tap shows what was said), and her half has Stop, or Start and [ Leave ]
while paused. Android's back gesture leaves it, as Stop does.

Like the iPhone's, it is part of translation (1.2, ADR 0034): it is offered only on a screen whose short side is 600 dp
or more, with translation on, and a 1.1 build has none (`BuildConfig.SEAL_TRANSLATION`, `-Pseal.translation=true`
for one build). Android has no translator, second speech engine or voice matcher yet, so outside the debug demo
nothing is ever ready and the split doesn't open. The rules are pure Kotlin in `model/FaceToFace.kt` and
`model/FaceToFaceSession.kt` (JVM-tested); the screen is `ui/FaceToFaceScreen.kt`; `FaceToFaceHost.kt` ties them to
the captions.

```sh
SEAL_AVD=seal-443 ./emulator.sh boot      # the iPad mini simulator's size: 1488x2266 px at 2x (744x1133 dp)
./emulator.sh facetoface <dir>             # every state, the names tools/iphone-facetoface-shots.sh gives the iPad's
./emulator.sh facetoface-flow <dir>        # real taps: pick, pick across, pick again, sideways, font size, back, Stop
SEAL_SCALE=2 SEAL_INSETS=24,20,24,24 python3 tools/compare_shots.py <ipad.png> <android.png> <out> <name>
```

Debug builds take `--es facetoface choose|one|both|repick|paused|resumed` (the iPhone's
`-ClarityDemoFaceToFaceUntil`: the iPhone's own flow and stand-in words, held at that step), `--ez fast true` (no
waits) and `--ez saidOpen true` (`-ClarityDemoSaidOpen`), with `--es demo paused`.
