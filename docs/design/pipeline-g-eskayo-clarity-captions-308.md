## North-star fit

**Reuses before adding anything new:**
- `EarCenter.offered` (`Apps/Spike/Sources/EarCenter.swift:78`) — already the single flag that gates the mic-session route (`MicAudioSource.speaksIntoEar`), the voice-match recorder (`recorder.isRecording`), and the Settings row (`language.earOffered` in `LanguageSettings.swift:60`, read by `SettingsPage.swift:273`). I'm threading the new hold through this existing choke point instead of adding parallel `if`s.
- `EarState.init(on:hasVoice:headphones:)` (`Packages/CaptionCore/Sources/CaptionCore/EarTranslation.swift:146`) — the existing pure, tested 3-input truth table that `EarCenter.state` already feeds into `take()`/`speak()`. A 4th parameter with a build-wide default keeps every call site unchanged.
- The site's existing `RELEASE_11_ONLY` / `data-feat="…"` labelling (`scripts/check-site.mjs:26`) and the `site-src/lang/*.json` + `scripts/build-site.mjs` pipeline — no new mechanism, just removing `'in-your-ear'` and its section/keys the same way other features are labelled.
- `EarPhrases.isSpoken` already excludes face-to-face lines (`line.lane == nil`), and `TranslationCenter.earActive` (`TranslationCenter.swift:65`) already forces ear off during face-to-face — pre-existing, unrelated to this hold, confirmed still correct.

**Why this is the simplest sufficient approach:** one boolean constant (`EarFeatureHold.shipsInThisBuild = false`), read at the few places that already decide on/off. No build-config target, no remote flag, no new screen state — reversing it for 1.2 is flipping one `let`.

**Resource cost:** trivial; it even *saves* a little — `EarCenter.targetChanged` currently calls `warmUp()` (loads/renders speech buffers nobody will hear) whenever `isOn` is true, which I'll gate on the same flag.

**Phone-OS direction:** neutral — a temporary, reversible hold, not an architectural change.

**User capability:** more protected, not more passive — keeps an unvalidated audio feature off every real device while leaving the tested on-screen translation and face-to-face fully working (north star 3's "nothing may break silently").

## Decisions

None open. The ticket itself specifies the remaining choices directly ("a build setting or a single constant" → I'm using a single constant, per the ticket's own permission), ADR 0010 (platform-agnostic core) settles where the gate lives, and the ticket's "$4.99 buys… one-way Live Translation and face to face" settles what the corrected copy says.

## Investigation findings (why some "Done when" items need no code change)

- `docs/app-store-listing.md` **already satisfies this.** It predates the Live Translation IAP entirely (still says "no in-app purchases") and never mentions "ear" or "headphone". Nothing to remove. (It has an unrelated pre-existing staleness — "no in-app purchases" vs. reality — but that's out of this ticket's scope.)
- The in-app purchase offer copy (`SettingsPage.swift:328` `translationOfferNote`, and `TranslationTargetPage`/`CaptionLanguagePage`) **already says nothing about the ear.** The only surface that currently promises in-ear translation for $4.99 is the **marketing site** — `site-src/lang/en.json` / `he.json` and `site-src/pages/index.html` — which is what "the purchase sheet" in the acceptance criteria maps to in code.
- Onboarding/tour files (`FirstRunView.swift`, `HowToUseTour.swift`, `TourOverlay.swift`) **never mention the ear** — confirmed by direct search. Nothing to change there.
- The caption mark (`TranslatedCaptionView.swift:28`) only shows the speaker-wave glyph when `speakingFirm != nil`, which only becomes non-nil when `EarCenter.state.speaks` is true — so gating `state` (below) silences this mark automatically, with no separate edit needed.

## Tests to write first

In `Packages/CaptionCore/Tests/CaptionCoreTests/EarTranslationTests.swift` (existing file, pure types, runnable via `swift test --package-path Packages/CaptionCore`):

1. `testShipsInThisBuildIsOffFor1_1_0` — `XCTAssertFalse(EarFeatureHold.shipsInThisBuild)`. The literal "one switch is off" assertion; this is the test that breaks the moment someone flips it back on without meaning to.
2. `testHeldBuildIgnoresOnHasVoiceAndHeadphones` — `EarState(on: true, hasVoice: true, headphones: true, shipsInThisBuild: false) == .off`. **This is the "restored saved setting from a TestFlight build where it was on" break case**: even with every other input favorable, held means off.
3. `testHeldBuildIsOffForEveryCombination` — loop `on`/`hasVoice`/`headphones` over all 8 combinations with `shipsInThisBuild: false`, assert `.off` every time (misuse case: don't trust that only one input was tested).
4. `testUnheldBuildKeepsTodaysTruthTable` — `EarState(on: true, hasVoice: true, headphones: true, shipsInThisBuild: true) == .speaking`, re-proving the pre-existing table isn't broken by the new parameter (regression guard for the eventual 1.2 flip).
5. `testOfferedIsFalseWhileHeldEvenOnIPhone` — `EarAvailability.offered(isiOSAppOnMac: false, shipsInThisBuild: false) == false`. **Covers the "Settings" / "translation sheet" entry point**: this is exactly the value `LanguageSettingsState.earOffered` surfaces to hide `EarSettingsRows`.
6. `testOfferedStillExcludesMacWhenUnheld` — `EarAvailability.offered(isiOSAppOnMac: true, shipsInThisBuild: true) == false` (existing Mac exclusion, not weakened by the new flag).
7. `testOfferedTrueOnIPhoneWhenShipping` — `EarAvailability.offered(isiOSAppOnMac: false, shipsInThisBuild: true) == true` (proves the flag isn't accidentally inverted).

**Face-to-face entry point:** already covered by the existing `testSoundLabelsAndFaceToFaceLinesAreNeverSpoken` (line 88) plus the new hold tests above — doubly protected, no new test invented just to pad the list.

**On-screen translation keeps working (criterion 3):** `CaptionTranslations`/`TranslationPurchase` have no dependency on `EarState`/`EarCenter` today (confirmed by reading `TranslationCenter.swift`), and this change adds none — no test needed, but I'll say so plainly rather than silently assume it.

Website regression (existing, must stay green, no new JS test needed — they already catch orphaned keys and mismatched labels):
- `node --test scripts/build-site.test.mjs` ("every English word is used by a page" catches leftover `f-ear-*` keys).
- `node scripts/build-site.mjs --check` (output matches sources).
- `node scripts/check-site.mjs` (RELEASE_11_ONLY/label consistency).

**Untested, stated plainly:** `EarCenter` itself (Apps/Spike, not a SwiftPM test target) — its `init`'s loading of persisted `isOn`/`matchOn`, `offered`, and the DEBUG `DemoMode.ear` override are only checked by the pipeline's App-build/Look-proof stage, not by `swift test`. I'm keeping as much of the actual decision logic as possible in the tested `EarState`/`EarAvailability` pure types specifically because `EarCenter` can't be unit-tested, per this repo's rule that CaptionCore tests are the only automated check of behavior.

## Task List

1. **CaptionCore — the one switch.** In `Packages/CaptionCore/Sources/CaptionCore/EarTranslation.swift`, add `enum EarFeatureHold { static let shipsInThisBuild = false }` and `enum EarAvailability { static func offered(isiOSAppOnMac: Bool, shipsInThisBuild: Bool = EarFeatureHold.shipsInThisBuild) -> Bool }`; give `EarState.init` a `shipsInThisBuild: Bool = EarFeatureHold.shipsInThisBuild` parameter that forces `.off` when false. Doc-comment referencing #308/#233.
2. **CaptionCore tests.** Add the 7 tests above to `EarTranslationTests.swift`. Run `swift test --package-path Packages/CaptionCore`.
3. **EarCenter wiring.** In `Apps/Spike/Sources/EarCenter.swift`: change `static var offered` to delegate to `EarAvailability.offered(isiOSAppOnMac:)`; change `targetChanged()`'s `if isOn { warmUp() }` to `if isOn, Self.offered { warmUp() }` (stops warming a voice nobody can reach while held). No other call sites need touching — `state`'s existing `EarState(on:hasVoice:headphones:)` call picks up the new default automatically.
4. **Link #233 to #308** via `gh issue comment 233 --repo G-Eskayo/clarity-captions` noting it stays open for 1.2, now gated by `EarFeatureHold.shipsInThisBuild`.
5. **Site copy — remove the in-ear promise.** In `site-src/lang/en.json` and `site-src/lang/he.json` (currently byte-identical copies for this section): edit `index.f-why-iphone`, `index.f-tr-price`, `index.f-t-tr-iphone`, `index.f-t-tr-ipad`, `index.f-t-tr-duo`, `index.f-prices`, `versions.v11-translation` to drop every "in your ear"/"into your headphones" clause while keeping face-to-face and one-way translation; delete the now-unused `index.f-ear-h`, `index.f-ear-intro`, `index.f-ear-aria` keys from both files.
6. **Site template.** Remove the `<section class="band scene" id="ear" aria-labelledby="ear-h">…</section>` block from `site-src/pages/index.html`.
7. **Site check list.** Remove `'in-your-ear'` from `RELEASE_11_ONLY` in `scripts/check-site.mjs`.
8. **Dead CSS cleanup.** Remove the now-unused `.ear`, `.ear-in`, `.ear-out`, `.ear-seal`, `.ear-phones`, `@keyframes ear-wave` rules from `site/devices.css` (lines ~359–369).
9. **Rebuild and verify the site.** Run `node scripts/build-site.mjs` (regenerates `site/index.html`, `site/he/index.html`, `site/versions.html`), then `node scripts/build-site.mjs --check`, `node --test scripts/build-site.test.mjs`, and `node scripts/check-site.mjs`.
10. **PR.** Note plainly that `EarCenter`'s runtime wiring (step 3) and the hidden Settings row are unverified by `swift test`/Node tests — only by the pipeline's App-build and Look-proof stages — and that `docs/app-store-listing.md` needed no change (already doesn't mention the feature).