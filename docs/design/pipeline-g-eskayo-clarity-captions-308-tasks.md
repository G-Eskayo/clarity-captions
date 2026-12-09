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