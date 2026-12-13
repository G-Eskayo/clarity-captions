I now have everything needed to write the plan.

## North-star fit

**Reuses:** `EarCenter.offered` (`Apps/Spike/Sources/EarCenter.swift:78`) — the single switch already gating "Speak it in my ear" by device (iPhone/iPad/Duo, never Mac, per ADR 0028) — and `EarState.init` (`Packages/CaptionCore/Sources/CaptionCore/EarTranslation.swift:146`), which already decides "can it speak" from `on`/`hasVoice`/`headphones`. The 1.1-vs-1.2 build switch extends exactly these two chokepoints rather than adding new `if`s at each UI entry point. On the site, it reuses `scripts/check-site.mjs`'s existing `RELEASE_11_ONLY` honesty check and the `versions.html` 1.1/1.2 copy split already used for every other not-yet-shipped feature.

**Simplest sufficient approach:** one pure `EarAvailability.shipsInThisBuild` constant in CaptionCore (testable), consumed through the two existing chokepoints, rather than a new build configuration, target, or compiler flag — radical simplicity, and it's a one-line flip for #233/1.2 later.

**Resources:** Removes a dead "coming in 1.1" marketing promise and the audio/synthesis work it would trigger; costs one small constant and ~6 lines of wiring. No new files, no new abstractions for a single call site each.

**Phone-OS direction:** Neutral — this is a release-honesty/reliability fix, not a capability.

**User:** More capable — a hearing/deaf user who upgrades from a TestFlight build won't get a surprise silent failure or an untested feature; captions and on-screen translation (unaffected by this gate) keep working normally.

I found one thing the ticket doesn't mention that's essential: `EarCenter.state` currently computes `EarState(on: isOn, ...)` **without** consulting `offered` at all. That's the actual bug behind "a saved setting from build 10, then upgrade" — a restored `isOn=true` plus a connected headphone would already make `state == .speaking` today, independent of the device-only gate. Fixing that composition is the core of this ticket, not optional extra scope.

## Tests to write first (CaptionCore, pure/testable layer)

In `Packages/CaptionCore/Tests/CaptionCoreTests/EarTranslationTests.swift`, new `EarAvailabilityTests` class (existing `EarStateTests` stay unchanged — `EarState.init` itself stays pure; the switch is applied to its `on` argument by the caller):

1. `testShipsInThisBuildIsOffFor1_1` — locks the production constant to `false`; forces a deliberate test edit when #233 resumes for 1.2.
2. `testOfferedIsOffWhenTheSwitchIsOff` — `offered(isOniOSAppOnMac: false, shipsInThisBuild: false)` → `false`, even on iPhone.
3. `testOfferedIsOnOnIPhoneWhenTheSwitchIsOn` — sanity check the 1.2 path still works: `offered(isOniOSAppOnMac: false, shipsInThisBuild: true)` → `true`.
4. `testOfferedIsOffOnMacRegardlessOfTheSwitch` — preserves the existing device-only exclusion (ADR 0028) even once `shipsInThisBuild` flips true.
5. `testOfferedDefaultsToTheBuiltInSwitch` — calling `offered(isOniOSAppOnMac:)` with no explicit `shipsInThisBuild` uses the real constant — misuse case: forgetting the parameter must fail closed, not open.
6. `testRestoredOnSettingDoesNotSpeakWhenTheSwitchIsOff` — the literal "build 10, then upgrade" attack: `EarState(on: true && EarAvailability.offered(isOniOSAppOnMac: false, shipsInThisBuild: false), hasVoice: true, headphones: true)` → `.off`, `.speaks == false`.
7. `testHeadphonesPluggedInWithTheSwitchOffNeverRoutesToTheEar` — the "headphones plugged in while switch is off" attack: same composition with `headphones: true`, `hasVoice: true` → `.off`.

Not covered by a CaptionCore test (stated plainly, per the playbook): "search the built app's strings for ear/headphone/Sound like the speaker" is a compiled-binary check; `EarCenter`'s actual wiring (`state`, `warmUp()`) is SwiftUI/app-layer with no XCTest target — only the app build (`xcodebuild`) verifies it compiles. I can't run or tap the app to confirm end-to-end.

## Decisions

None — the ticket's wording ("one switch," "describes what $4.99 buys in 1.1") is specific enough to implement directly; no open design choice needs the owner's pick.

## Task List

1. **CaptionCore — the switch.** Add `EarAvailability` to `EarTranslation.swift`: `public static let shipsInThisBuild = false` and `public static func offered(isOniOSAppOnMac: Bool, shipsInThisBuild: Bool = Self.shipsInThisBuild) -> Bool`.
2. **CaptionCore — tests first.** Add the 7 tests above to `EarTranslationTests.swift` before touching `EarCenter.swift`.
3. **App wiring.** In `Apps/Spike/Sources/EarCenter.swift`: change `static var offered` to call `EarAvailability.offered(isOniOSAppOnMac: ProcessInfo.processInfo.isiOSAppOnMac)`; change `var state: EarState` to `EarState(on: isOn && Self.offered, hasVoice: voice != nil, headphones: headphones)`; add `guard Self.offered else { return }` to the top of `warmUp()`. Update the doc comments to reference #308.
4. **Site — drop the 1.1 promise.** Remove the `<section id="ear">` block from `site-src/pages/index.html` (lines ~719–738, self-contained, no other references or anchors to it).
5. **Site — honesty-check list.** Remove `'in-your-ear'` from `RELEASE_11_ONLY` in `scripts/check-site.mjs` (otherwise the removed section leaves that feature with no "Coming in 1.1" label and the check fails — this is the likely trap in earlier failed attempts).
6. **Site — purchase-sheet and copy.** In `site-src/lang/en.json`: delete `index.f-ear-h`, `index.f-ear-intro`, `index.f-ear-aria`; edit `index.f-tr-price` to drop "the translation spoken in your ear, and" (keep "face to face on iPad and iPhone Duo"); edit `versions.v11-translation` to drop ", and spoken into your headphones if you want". Mirror all five edits in `site-src/lang/he.json` (currently English-fallback text for these keys).
7. **Rebuild the site.** Run `node scripts/build-site.mjs` to regenerate `site/` from the edited sources, then verify with `.github/run-check.sh site`.
8. **App Store listing.** No change: `docs/app-store-listing.md` predates the Live Translation feature entirely and names no ear/headphone promise — confirmed by search, nothing to fix for this ticket.
9. **Verify.** `swift test --package-path Packages/CaptionCore`; `.github/run-check.sh spike-app` (app build); `.github/run-check.sh site`.
10. **PR.** Note explicitly which behavior is untested (app-layer wiring, real-device audio route), link #233 (stays open for 1.2), and state the site/app-store-listing findings above so the owner doesn't have to re-derive them.