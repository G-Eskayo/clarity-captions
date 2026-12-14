I now have everything needed to write a concrete plan.

## North-star fit

**Reuses, before adding anything:**
- `CaptionLanguage.sameLanguage` / the existing pure, data-in-data-out static-function style on `CaptionLanguage` (`Packages/CaptionCore/Sources/CaptionCore/CaptionLanguage.swift:58`, alongside `defaultChoice`/`resolve`/`TranslationTargetList.rows`) — the new swap-eligibility check is one more small pure function in that same enum, not a new type.
- `CaptionLanguageSwitch.Shown.downloading` (added by this same PR, `CaptionLanguage.swift:194-200`) — reused as the "a pick is in flight" signal to disable the swap button, instead of inventing new state.
- `CaptionLanguageCenter.supported` / `CaptionLanguageCenter.choose(_:)` and `TranslationCenter.setTarget(_:)` (`Apps/Spike/Sources/CaptionLanguageCenter.swift:58`, `Apps/Spike/Sources/TranslationCenter.swift:175`) — swap is just "call both with the old value of the other," no new center logic. The existing "newest pick wins" guard in `CaptionLanguageSwitch.finished` (`CaptionLanguage.swift:214-216`) already makes a double-tapped swap safe with no new code.
- `languagePairRow` and the dim-while-busy convention already in `SettingsPage.swift` (`purchaseBusy` → `.disabled(...)` + `.opacity(0.6)`, `SettingsPage.swift:221-222`) — the swap button reuses that exact disabled/dimmed look rather than a new affordance. (Not ADR 0012, which is about de-emphasizing background *speech*, not buttons — citing it would have been a stretch.)
- SF Symbols as the existing icon pattern in this file (`Image(systemName: "gearshape"/"translate"/"checkmark")`) — the ⇄ glyph is `Image(systemName: "arrow.left.arrow.right")`, no new asset.
- The already-open optional `swap-notes` Decision on PR #256 covers "icon/size/color," so no new Decision is needed for that detail.

**Why this is the simplest sufficient approach:** the owner's chosen option (B) only specifies *placement*; everything else — what swap actually does, and when it shouldn't be allowed — already has an answer somewhere in the existing code or the merged `docs/design/from-into-spec.md`. No new abstraction, no new center, one new pure function.

**Where it spends, not saves, tokens/resources:** real new code (small), and a second screenshot pass by the pipeline, because the look genuinely changes this time (unlike the last two replies on this PR, which could honestly say "the look didn't change").

**Phone-OS direction:** neutral — a Settings control, not infrastructure.

**More capable or more passive:** more capable — fewer taps to reverse a language pair she set up wrong, with no behavior hidden from her (disabled state is visible and dimmed, never a silent no-op).

**Machine:** none — plan only, no execution yet.

## Earlier answers to the same question (ticket's checklist)

- `~/.claude/projects/-Users-gileskayo/memory/feedback-seal-speak-swap-button-dropped.md` currently says "never propose a swap/⇄ control again." **This is now wrong** — Gil's 2026-12-14 decision reverses the 2026-11-03 one. Amend it with an "Amendment (2026-12-14)" note: Gil chose B (swap button at the right, beside the `›` marks); the control is being rebuilt, not re-offered — so the memory's *don't propose it* rule flips to *it exists, don't propose removing it either without a new decision*.
- `docs/design/from-into-spec.md` row 26 (merged via PR #295) currently says "A swap button… None… Built in PR #256, Commit `b479be2` (owner's 'Neither')." This is the same stale answer in a committed doc, not just memory — it must be corrected in the same branch, to "Built in PR #256 (rebuilt): at the right, beside the `›` marks" with the new evidence (file/line/test), once built. Flagging this myself since the ticket's checklist only names the memory file, but the doc is the authoritative, owner-approved spec and would otherwise contradict the shipped code.

## Decisions

None needed. The only open cosmetic question ("icon, size or color") already has a standing optional Decision (`swap-notes`) on PR #256; this plan uses the existing SF Symbol convention as the default and leaves that Decision for Gil to answer if he wants something different. Nothing else here requires a fresh choice — see "How we'll try to break it" note below on why the repeated edge-case question isn't treated as a new Decision either.

## Tests first (CaptionCore; written before the production code)

New file or addition to `CaptionLanguageTests.swift`, for a new pure function `CaptionLanguage.canSwap(from: Locale, into: Locale?, supported: [Locale]) -> Bool`:

1. `testNoIntoCannotSwap` — `into == nil` → `false` (empty input: nothing picked yet).
2. `testSameExactLanguageCannotSwap` — `into == from` → `false` (no-op).
3. `testSameLanguageDifferentRegionCannotSwap` — `from = en-US`, `into = en-GB` → `false` (region-tolerant "same language," consistent with #252's own same-language rule — a person's natural mistake, swapping would be invisible).
4. `testDifferentSupportedLanguageCanSwap` — `from = en-US`, `into = fr-FR`, `supported` contains `fr-FR` → `true` (happy path).
5. `testIntoNotInSupportedCannotSwap` — `into` is a Translation-only language (e.g. one `LanguageAvailability` offers that `SpeechTranscriber` doesn't) → `false` (malformed-for-this-use input: the real reason this function must exist — Into's universe is bigger than From's, confirmed by `CaptionLanguagePage.swift` using `SpeechTranscriber.supportedLocales` for From vs `LanguageAvailability().supportedLanguages` for Into).
6. `testEmptySupportedListCannotSwap` — `supported = []` (engine list not loaded yet, e.g. Settings opened before `refresh()` finishes) → `false` (fails closed, no crash).
7. `testSameLanguageDifferentScriptCanSwap` — `from` and `into` share a language code but differ in script (Simplified vs Traditional Chinese), `into`'s script present in `supported` → `true` (scripts must stay "different languages" per the existing convention in `TranslationTargetList`).
8. `testSupportedRegionMismatchStillMatches` — `into = es-ES`, `supported` only has `es-MX` → `true` (region-tolerant matching must not wrongly block a legitimate swap).

Each test is a plain data-in/data-out call, no device, no async — same style as `CaptionLanguageTests.swift`'s existing tests.

**Not unit-tested, stated plainly:** the SwiftUI wiring — the swap button's placement/dimming in `SettingsPage.swift`, the `onSwap` closure in `ContentView.swift` that calls `translation.setTarget(oldFrom)` then `Task { await languages.choose(oldInto) }`, and its interaction with an in-flight From download or a running captioning session (rows 24/25 in `from-into-spec.md` are already "Decided, not built" and out of scope here — swap will share that same, already-documented limitation, not fix it). I can't run or tap the app; the pipeline's simulator build (`swift test` + app build) is the only automated check of that glue, and its screenshot pass is the only look-proof.

## Task List

1. Set up a worktree on **`fix/252-swap-languages`** (not a fresh ticket branch — this amends the existing PR #256 per the ticket's instruction), rebased onto current `main` first (last denial was "Conflicts with main"; `docs/design/from-into-spec.md` now exists on main and must be merged in before step 6).
2. `CaptionCore`: add `CaptionLanguage.canSwap(from:into:supported:)` — write tests 1–8 above first (red), then the function (green).
3. `LanguageSettingsState` (`Apps/Spike/Sources/LanguageSettings.swift`): add `var canSwap: Bool = false`, set in `.current()` via `CaptionLanguage.canSwap(from: captions, into: translation.target, supported: languages.supported)`.
4. `SettingsPage.swift`: insert a right-aligned swap row between the `From` and `Into` `languagePairRow`s (only in the `else` branch — i.e. not on Mac's Room/Calls layout, which has no single From to swap), using `Image(systemName: "arrow.left.arrow.right")`, `44pt` min tap target (reuse the existing `UIFontMetrics` pattern), `.disabled` + `.opacity(0.6)` when `!language.canSwap || language.from.downloading != nil`, and an `onSwap: (() -> Void)?` parameter plus accessibility label ("Swap From and Into").
5. `ContentView.swift`: wire `onSwap: { let oldFrom = languages.current; guard let oldInto = translation.target else { return }; translation.setTarget(oldFrom); Task { await languages.choose(oldInto) } }` on the `SettingsPage(...)` call.
6. `docs/design/from-into-spec.md` row 26: correct it to reflect the rebuilt swap (new evidence: file/line/test from steps 2–4), since it currently states "None… Built." Leave the "Not covered" section's other rows (24, 25, 11) untouched — still open, still someone else's ticket.
7. Amend memory `feedback-seal-speak-swap-button-dropped.md` with an "Amendment (2026-12-14)" note (per "Earlier answers" above).
8. Run `swift test --package-path Packages/CaptionCore`; confirm the new tests pass and nothing else regresses (watch for the known, unrelated, date-dependent `testRetentionPolicyIsExpired30DaysAgo` failure already documented on this PR — not caused by this change).
9. Push to `fix/252-swap-languages`; let the pipeline build the iOS Simulator app and retake screenshots (the look changed this time — say so plainly, don't claim "images stand").
10. Post the `<!-- marvin:decisions-addressed -->` reply on PR #256: swap-place → B, built (name the commit); swap-notes → left optional/default, as before; restate the recurring edge-case note is answered by the merged `from-into-spec.md` (PR #295) plus its still-open "Not covered" rows, not newly re-answered here; confirm the memory and spec-doc amendments; say screenshots were retaken and pinned to the new commit.