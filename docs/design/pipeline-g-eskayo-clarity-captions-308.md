## North-star fit

**Reuses:** the existing single choke point `EarCenter.offered` (`Apps/Spike/Sources/EarCenter.swift:78`), already the one place that gates whether "Speak it in my ear" exists on this device (iPhone/iPad/Duo, never Mac) — it already feeds Settings-row visibility (`SettingsPage.swift:273`, via `LanguageSettingsState.earOffered`), `MicAudioSource.speaksIntoEar`, and `recorder.isRecording`. No new conditionals: I fold a single new build constant into this one existing property instead of adding `if`s at each of its three call sites. The composition pattern (a pure "does this build ship it" gate feeding a pure state enum) mirrors `EarState.init(on:hasVoice:headphones:)` itself (`EarTranslation.swift:146`), which is already the tested, single place that decides whether the feature speaks.

**Simplest sufficient approach:** one new pure, testable type in `Packages/CaptionCore/Sources/CaptionCore/EarTranslation.swift` — `EarShipping` — with `static let inThisBuild = false` and `static func on(_ userTurnedOn: Bool) -> Bool`. `EarCenter.offered` ANDs it in once; `EarCenter.state`'s `on:` argument and `matchState`'s non-debug fallback route the user's saved `isOn`/`matchOn` through `EarShipping.on(_:)` once each. That is the "one switch" the ticket asks for, placed where the existing gate already lives, not scattered across Settings/UI/audio code.

**Where it saves/spends:** near-zero cost — one tiny enum, three call-site edits in already-existing gating code, a few words of site copy. No new abstraction, no new file.

**User capability:** leaves the user (Gil, and 1.1.0's buyers) more protected, not more passive — it stops an untested audio path from reaching anyone's ears in a paid build, while leaving on-screen translation, face to face, and everything else exactly as it already works. #233 reopens the switch for 1.2 once D1–D6 are done on a real device.

**Where it runs:** this is a Swift/XcodeGen change (`Packages/CaptionCore`, `Apps/Spike`) plus static site HTML (`site/`), so it's built/tested the same way as everything else in this worktree.

**Correction to the ticket's own framing:** the ticket lists "docs/app-store-listing.md" alongside the site/purchase sheet as something that must stop promising in-ear translation. I read the file in full — it never mentions "ear," "headphone," or in-ear translation anywhere (its "Version 1.1: iPad" section only covers iPad/Duo layout, not Live Translation at all). So no edit is needed there; I'll say so in the PR rather than touch a file that's already compliant.

## What I found already satisfies parts of "Done when"

- **Face to face** can't reach the ear feature already, independent of any switch: `EarPhrases.isSpoken` excludes any line with a `lane` (`EarTranslation.swift:101`, "Face to face has its own two-way screen; the ear is for one-way captions"), and `TranslationCenter.earActive` is `isActive && !faceToFace` (`TranslationCenter.swift:65`). This is already covered by the existing test `testSoundLabelsAndFaceToFaceLinesAreNeverSpoken`.
- **Normal on-screen translation continuing when the ear can't speak** is already structural: `TranslationCenter.run`/`demoFill` call `ear.take(...)` and `translations.take(from: latest)` as two independent loops (`TranslationCenter.swift:342-357`). When `ear.take` returns `[]` (because `state.speaks` is false), the `translations` loop is untouched — captions/translation keep working. No code change needed for this criterion once `state` is correctly gated.
- **Onboarding** (`HowToUseTour.swift`, `FirstRun.swift`, `TourOverlay.swift`, `FirstRunView.swift`) never mentions "ear" or "headphone" today — nothing to change there.

## Tests to write FIRST (`Packages/CaptionCore/Tests/CaptionCoreTests/EarTranslationTests.swift`)

All new tests live in CaptionCore because that's the only automated check available (Apps/Spike has no XCTest target; I can't run the app). I'll say plainly in the PR that Settings-row visibility, the onboarding/translation-sheet UI, and "search the built app's strings" are consequences of the same gate but aren't independently automatable — they follow from `EarCenter.offered` being false, which the pipeline's own screenshots can confirm visually.

1. `testOffForThisBuild` — `EarShipping.inThisBuild == false`. Locks in the 1.1.0 behavior; flipping it to `true` is the whole job of reopening #233 for 1.2.
2. `testASavedOnSettingFromAnOlderBuildHasNoEffect` — `EarShipping.on(true) == false`. Directly models "a saved setting from build 10 with the ear feature on, upgraded to 1.1.0."
3. `testOffBuildNeverReachesSpeakingEvenWithAVoiceAndHeadphones` — compose with the existing `EarState`: `EarState(on: EarShipping.on(true), hasVoice: true, headphones: true) == .off` and `.speaks == false`. Models "headphones plugged in while translating with the switch off: no ear route, captions as usual" — proves it even in the one combination (voice present + headphones present) that would otherwise speak.
4. `testOffBuildKeepsTheMicSessionAsItAlwaysWas` — compose with the existing `MicSessionSetup`: `MicSessionSetup(micMode: .standard, speaksIntoEar: EarShipping.on(true))` equals the plain "off" setup (same expectation as the existing `testEarOffIsWhatItAlwaysWas`). Proves the audio route is never started even though the user's stored intent was on.
5. `testASavedSoundLikeTheSpeakerSettingFromAnOlderBuildHasNoEffect` — compose with `EarMatchState`: `EarMatchState(on: EarShipping.on(true), voices: 3) == .off`. "Sound like the speaker" (#247) nests under the same switch; a stale `true` for it alone must not matter either.
6. `testNeverTurnedOnStaysOff` — `EarShipping.on(false) == false`. Trivial misuse case (empty/never-set input), cheap to keep.
7. Re-run the existing `EarPhrasesTests`, `EarStateTests`, `MicSessionSetupTests`, `EarRouteTests` unchanged — regression check that `EarState`'s own semantics (used directly, e.g. by a future 1.2 build with the switch back on) are untouched.

I will not touch `EarState.init` or `EarMatchState.init` themselves — their existing tests (`EarStateTests`, etc.) must keep passing unchanged, which is the proof that this is a wrapper, not a rewrite, of the capability logic.

## Task List

1. Add `EarShipping` to `Packages/CaptionCore/Sources/CaptionCore/EarTranslation.swift`: `static let inThisBuild = false` and `static func on(_ userTurnedOn: Bool) -> Bool { userTurnedOn && inThisBuild }`, with a doc comment pointing at #308 (off for 1.1.0) and #233 (the switch back on for 1.2).
2. Write the tests above in `EarTranslationTests.swift` first; confirm they fail against today's code (they will compile-fail, since `EarShipping` doesn't exist yet) before step 3.
3. In `Apps/Spike/Sources/EarCenter.swift`:
   - `static var offered: Bool { EarShipping.inThisBuild && !ProcessInfo.processInfo.isiOSAppOnMac }` (was device-only).
   - `var state: EarState { EarState(on: EarShipping.on(isOn), hasVoice: voice != nil, headphones: headphones) }`.
   - `matchState`'s final non-debug line: `return EarMatchState(on: EarShipping.on(matchOn), voices: matchVoices.count)`. Leave its `#if DEBUG` demo-screenshot branches untouched (they already bypass real settings, same as before).
   - Update the doc comments on `offered` and the type header to mention the 1.1.0/1.2 switch.
4. Run `swift test --package-path Packages/CaptionCore` and confirm the new tests pass and nothing else regresses.
5. Edit `site/index.html` and `site/he/index.html` (keep them in sync, as today):
   - The "Get Live Translation" price-note (~line 627 / 642): drop "the translation spoken in your ear, and" — $4.99 buys face to face on iPad/Duo, not in-ear.
   - The iPhone face-to-face price-note (~line 666 / 681): drop ", or in your headphones" from "captions in your language, or in your headphones."
   - The "Translation in your ear" scene (`id="ear"`, ~line 720-738 / 735-751): relabel its "Coming in 1.1" badge (text + `data-in`/`data-feat` values) to "Coming in 1.2," reusing the site's existing badge pattern rather than deleting the section — the feature isn't cancelled, just not in this build.
   - The device-comparison table's "Translation" row (~line 918 / 933): drop "spoken in your ear"/"in your ear" from the iPhone/iPad/iPhone Duo cells, leaving "Translated captions" (iPhone) and "Translated captions, and face to face [when open]" (iPad/Duo).
   - The device-comparison price-note (~line 928 / 943): reword "Why the difference" to credit face to face on iPad/Duo for the $4.99 tier, dropping the in-ear clause, per the ticket's own framing ("$4.99 buys one-way Live Translation and face to face").
6. Confirm `docs/app-store-listing.md` needs no edit (verified above) and say so plainly in the PR instead of touching it.
7. Run `swift test --package-path Packages/CaptionCore` once more (full suite) before opening the PR; state plainly in the PR which behaviors are untested (Settings-row disappearance, onboarding, and any built-app string search — all are consequences of `EarCenter.offered`/`EarShipping.inThisBuild` being false, confirmed by code inspection and the pipeline's own screenshots, not by an automated UI test).
8. Open the PR with "Part of #308", keep #233 open and linked, and note the untested-UI-behavior caveat from step 7.