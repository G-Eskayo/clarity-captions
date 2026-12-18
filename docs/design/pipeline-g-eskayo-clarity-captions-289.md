I now have enough to write the concrete plan.

## North-star fit

**Reuse before adding anything new:**
- `CaptionLanguage.sameLanguage(_:_:)` (`Packages/CaptionCore/Sources/CaptionCore/CaptionLanguage.swift:52`) already implements exactly the "same language, region ignored, script counts as different" rule the ticket asks for — it's the function behind `CaptionLanguage.resolve`/`defaultChoice` and is `internal`, so the new type can call it directly from inside the `CaptionCore` module without widening its access.
- `LanguageSettingsState.name(_:)` and `.deviceWord` (`Apps/Spike/Sources/LanguageSettings.swift:72-83`) are the existing app-layer helpers that turn a `Locale` into the UI-language display name shown in Settings' `captionLanguageRow` (`Apps/Spike/Sources/SettingsPage.swift:186-201`, which already prints `"English · matches this iPhone"` when `followsDevice`). This file is *already* shared between the iPhone and Mac targets (`Apps/Mac/project.yml:34`), so adding the new "language line" helper there costs zero new wiring for Mac.
- Navigating straight from the captions screen to the caption-language list already has a precedent: `ContentView.swift:704`+`713` does `nav.gearTapped()` then `nav.open(.captionLanguage)` for the debug demo deep-link. `ScreenNavigator.open` (`OneScreen.swift:55`) only accepts a screen whose `.parent` is the current screen, so a bare `nav.open(.captionLanguage)` from `.captions` is silently ignored — the two-call sequence is required and already proven. I reuse it verbatim for the new tap target instead of inventing a new navigator case.
- Face to face already shows each half's language name next to its own "Listening"/status words (`FaceToFaceStatus.words(for:)`, rendered via `language` in `FaceToFaceView.swift`) — that's the precedent the ticket's mock-up A explicitly points to ("as face to face already shows it"). The one-way screen gets the same treatment, not a new visual language.
- For the Mac, the *real* resolved caption locale is computed in `CaptionMacModel.swift:95` via `MacCaptionLanguage.locale(preferred:hebrewBundled:)` (already in `CaptionCore`) — not the stale hardcoded `en-US` in `LanguageSettingsState+Mac.swift:12` (that stub predates Hebrew support and is scoped to Settings display only, a pre-existing gap outside this ticket). I reuse `MacCaptionLanguage.locale` itself rather than that stub, so the Mac's warning is judged against what it's actually captioning in.

**Simplest sufficient approach:** one small pure enum in `CaptionCore` (`CaptionLanguageMatch`) wrapping the existing `sameLanguage` comparison plus the two fixed strings mock-up A needs (no name interpolation required — the warning text itself, "Not your phone's language," is a fixed sentence; only the *language's own name* line needs a display name, and that's assembled by the existing app-layer `LanguageSettingsState.name`). No new persistence, no new settings, no new navigation case.

**Resource cost:** negligible — one pure value comparison per render, no I/O, no network (consistent with ADR 0007). Token/build cost: one new CaptionCore file + tests, two small view edits.

**Phone-OS direction:** neutral-positive — it's one more place the app tells the truth about its own state proactively instead of staying silent, which is the same posture as ADR 0018's plain-language caption states.

**User capability:** more capable, not more passive — she can now *see* why captions are wrong instead of silently getting bad transcripts (the exact #273 failure mode) and can drop straight into the fix (tap → Settings › Caption language). It doesn't take any judgment away from her; it adds information she didn't have.

## Decisions carried forward (unanswered, optional)

The `wording` decision on #289 is still open and marked optional — nobody has picked different text yet. I'm shipping the proposed default text named in the ticket itself ("not your phone's language") rather than guessing at the alternate example. The PR will carry this decision block unresolved, per `docs/agents/decisions-format.md`:

```
<!-- marvin:decisions -->
### wording: Any change to the words ("not your phone's language", "Captions are in Spanish. Your phone is in English.")? (text) (optional)
```

One judgment call I'm making myself (not owner-worthy, because the mock-up and ticket title already settle it): the language line shows only while the headline reads **Listening** (`CaptionState.listening`, any `ListeningActivity`) — matching mock-up A's "under 'Listening'" literally — not during idle/preparing/paused/failed. If Gil wants it visible in other states too, that's a cheap follow-up, not a redesign.

## Tests first

The ticket has no "How we'll try to break it"/Attacks section, so these are drawn from "Done when" (the mismatch rule, the text per case, VoiceOver, colour-not-alone) plus the standard misuse sweep.

New file `Packages/CaptionCore/Tests/CaptionCoreTests/CaptionLanguageMatchTests.swift`:

1. Exact match (`en-US` captions, device preferred `["en-US"]`) → `.matches`.
2. Same language, different region both ways (`es-MX` captions vs device `es-ES`, and the reverse) → `.matches` — region ignored (ADR 0030).
3. Different language (`es` vs `en`) → `.mismatched`.
4. Same language code, different script (`zh-Hans` captions vs device `zh-Hant`) → `.mismatched` — scripts count as different languages, same rule `CaptionLanguage.defaultChoice` already enforces.
5. Bare language tag on either/both sides (no region) still compares correctly (`es-MX` captions vs device `["es"]`) → `.matches`.
6. **Bad input — empty device-preferred list** → `.matches` (never claim a mismatch with nothing to compare against; mirrors `CaptionLanguage.defaultChoice`'s own empty-input handling at `CaptionLanguageTests.swift:43-46`).
7. **Malformed input** — a garbage identifier in the preferred list (`"not-a-locale"`, `""`) → doesn't crash, resolves to not-matching the real caption language (`Locale(identifier:)` never throws; assert graceful `.mismatched` rather than a trap).
8. **Multiple preferred languages** — only the *first* preferred language decides (e.g. preferred `["fr-FR","en-US"]`, captions `en-US` → `.mismatched`), matching the existing `followsDevice` convention (`id == preferred.first`, `LanguageSettings.swift:64`) so behaviour can't silently drift to "anywhere in the list."
9. Case/format variance (`"EN-us"` vs `"en-US"`) → `.matches`.
10. Determinism/repeats — calling `check` twice with identical input yields identical output (pure value type; cheap, explicit regression guard).
11. Wording: `.matches.warning` is `nil`; `.mismatched.warning` equals the exact literal `"Not your phone's language"` (same assertion style as `MainScreenTests.swift`'s literal `StatusWords` checks).
12. Mac-specific: feed `MacCaptionLanguage.locale(preferred:hebrewBundled:)`'s own output through `CaptionLanguageMatch.check` for both the Hebrew-bundled and English-fallback branches, confirming a French Mac flags a mismatch against its own `en-US` captioning and a Hebrew-preferred Mac with the Hebrew engine does not.

No concurrency/stale-state/permissions tests are meaningful here — `CaptionLanguageMatch` is a stateless, `Sendable` pure function with no shared mutable state and no I/O; a repeats test (10) is the right-sized replacement for that category.

## Decisions
<!-- marvin:decisions -->
### wording: Any change to the words ("not your phone's language", "Captions are in Spanish. Your phone is in English.")? (text) (optional)

## Task List

1. `Packages/CaptionCore/Sources/CaptionCore/CaptionLanguage.swift`: add `public enum CaptionLanguageMatch: Equatable, Sendable { case matches, mismatched }` with `static func check(captions: Locale, devicePreferred: [String]) -> CaptionLanguageMatch` (reusing `sameLanguage`, first-preferred-only) and a `warning: String?` computed property returning `nil` / `String(localized: "Not your phone's language")`.
2. Write `Packages/CaptionCore/Tests/CaptionCoreTests/CaptionLanguageMatchTests.swift` covering the 12 cases above; run `swift test --package-path Packages/CaptionCore` red, then green after step 1.
3. `Apps/Spike/Sources/LanguageSettings.swift`: add a small helper on `LanguageSettingsState` (e.g. `func languageLineWarning(devicePreferred: [String] = Locale.preferredLanguages) -> String?`) that calls `CaptionLanguageMatch.check(captions:devicePreferred:).warning`, so both apps format the same way without duplicating logic.
4. `Apps/Spike/Sources/ContentView.swift`: add a `languageLine` view under `statusLine`/`statusDetail` inside `topRow` (`ContentView.swift:874-895`), shown only when `case .listening = model.state`: the caption language's name (`LanguageSettingsState.name(language.captions)`) as a tappable `Button` (icon `exclamationmark.triangle.fill` + the warning text when `language.languageLineWarning(...)` is non-nil, icon `.accessibilityHidden(true)`, combined into one `.accessibilityElement(children: .combine)` so VoiceOver reads name + warning together), wired to `go { $0.gearTapped(); $0.open(.captionLanguage) }` (reusing the existing two-step navigation pattern).
5. `Apps/Mac/Sources/CaptionMacModel.swift`: factor the `makeEngine` closure's locale resolution (`MacCaptionLanguage.locale(preferred:hebrewBundled:)` + Hebrew bundle lookup) into a small private/internal `resolvedCaptionLocale() -> Locale` used both by `makeEngine` and a new computed property exposing it for display, so the warning is judged against what the Mac actually captions in, not the Settings-only stub in `LanguageSettingsState+Mac.swift`.
6. `Apps/Mac/Sources/CallPopupView.swift`: add `languageWarning: String?` and `languageName: String?` params (both default `nil` so `CallArrivalMockup.swift`, `CallPopupMockup.swift`, `TranslationMockup.swift` keep compiling untouched), rendered next to `topWords` only when status is `.waiting`/`.captioning`, same icon/text/accessibility-combine treatment as the iPhone, no tap target (Mac can't change caption language yet, per the `mac` Decision).
7. `Apps/Mac/Sources/CaptionMacApp.swift`: at the real `CallPopupView(...)` call site, pass `languageName: LanguageSettingsState.name(model.captionLocale)` and `languageWarning: model.captionLocale's match against Locale.preferredLanguages` (via the same `LanguageSettingsState`-less path, or expose the helper on `CaptionMacModel` directly — whichever keeps the computation in one place per step 5).
8. Verify: `swift test --package-path Packages/CaptionCore` green; the iOS and macOS app-build verify steps (xcodebuild) the pipeline runs after this.
9. **Untested by this agent** (stated plainly per the playbook): the actual on-screen look, VoiceOver's real reading order, and the tap navigating correctly inside a running simulator — the pipeline's look-proof stage screenshots the real app for iPhone, iPad and Mac (normal + mismatched, light + dark) after this PR, which is what the ticket's "Done when" screenshot requirement is checked against.