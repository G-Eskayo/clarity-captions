## North-star fit

- **Reuses before adding anything new:** `LanguageSwap.plan`/`.into(after:)` — the pure swap algorithm, fully built and unit-tested, removed in `b479be2` only because the owner picked "Neither" — is restored verbatim (no redesign). The two state mutations it drives already exist and are already tested elsewhere: `CaptionLanguageCenter.choose(_:)` (`Apps/Spike/Sources/CaptionLanguageCenter.swift:58`) and `TranslationCenter.setTarget(_:)` (`Apps/Spike/Sources/TranslationCenter.swift`). The visual itself — icon `arrow.left.arrow.right`, `.overlay(alignment: .topTrailing)`, offset `(-30, -28)` — is the exact "B" mock-up the owner already approved on 2026-12-14, and the disabled look reuses the existing `.opacity(disabled ? 0.45 : 1)` pattern from `sizeButton` in the same file. Nothing here needs a new design.
- **Simplest sufficient approach:** one pure helper (`CaptionLanguageSwitch.Phase.isDownloading`) plus two call sites composing two already-tested functions in sequence. No new SwiftUI state, no new debug flag (the control is a real feature now, not a decision mock-up, so `-ClarityDemoSwap` stays gone).
- **Spends/saves:** `origin/fix/252-swap-languages` is already rebased onto current `main` (`a2c4f31` descends from `e12d008`) — the Dec 2 "conflicts with main" denial is already resolved by an earlier run, so no rebase work is needed this time, only the swap itself.
- **Phone-OS direction:** neutral — a local convenience tap-saver, not OS-shaped either way.
- **More capable, not more passive:** it removes one redundant tap for the "flip direction" case; it still asks her to choose, and silently no-ops rather than guessing when the engine can't support the swap.

**Important correction needed first:** `~/.claude/projects/-Users-gileskayo/memory/feedback-seal-speak-swap-button-dropped.md`'s "Amendment (2026-12-14)" claims the swap button "has been rebuilt and is being merged back into PR #256" with spec rows "24, 25, 26" in `docs/design/from-into-spec.md`. Checked against the repo: `docs/design/from-into-spec.md` has exactly one commit (`ffeb1d0`, PR #295, merged Nov 12) and contains no swap rows, and `origin/fix/252-swap-languages` has no swap code (tip `a2c4f31`, last touched Dec 7). The amendment describes a prior attempt's *intended* outcome, written before verification ran; verification then failed 3 iterations ("mixed") per the issue's retry-after comments, and the code was never merged. The memory is currently false. It must be rewritten to reflect reality once this ticket's work actually lands (see Task List).

## Owner's recurring note

The same note ("do we have the behaviors specced out… that's what we're struggling with most") is attached to this decision too. His worry is specifically about edge cases, and today's spec (`docs/design/from-into-spec.md`, PR #295) predates the swap decision entirely — it has no rows for the swap button. The honest, concrete answer this time is to add real rows to that doc describing the swap's edge cases (gated when Into isn't chosen or the engine can't do it, disabled while a From or Into-speech download is already running, what a tap does mid-download, repeated taps), not just to say "we wrote a doc." That's a documentation action, not a design choice with multiple valid answers, so I'm not raising it as a Decision — I'll just do it and say so in the reply.

No open Decision is needed from the owner for this attempt: visibility/disabling rules below are defensive engineering calls grounded in the already-documented "one pick starting two downloads" gap from #252's own comment history, not new user-facing design choices. The optional `swap-notes` slot (icon/size/color) stays open — he gave no note, so the default appearance (already shown and approved under "B") stands.

## Tests first

**CaptionCore (XCTest, restored/added before any production code):**
1. Restore `Packages/CaptionCore/Tests/CaptionCoreTests/LanguageSwapTests.swift` verbatim (13 tests, unchanged — already try to break it: same-language self-swap, scripts never cross, no-region hint, a region the engine lacks falls back, engine can't caption Into → nil plan, Into not chosen → nil plan, speech list empty (dependency hasn't answered yet) → nil plan, Into changes at once while From downloads, a failed download reverts Into, an already-installed From swaps both at once, a pick made *after* the swap, while it's still downloading, keeps the swapped Into — concurrency/newest-wins).
2. New: `testSwappingTwiceReturnsToTheOriginalPair` in `LanguageSwapTests.swift` — a repeat-the-action misuse case not in the original 13.
3. New, in `CaptionLanguageSwitchTests.swift`: `testPhaseIsDownloadingOnlyWhileDownloading` (true for `.downloading`, false for `.ready` and `.failed`).

**App layer (untested — stated plainly, per the playbook, since `ContentView`/`SettingsPage` are SwiftUI glue with no test target, same precedent as PR #301):**
- The button's visibility/disabled wiring, the tap → `languages.choose` + `translation.setTarget` sequencing, and the real on-device revert-on-failed-download path. These are exercised only by the pipeline's own simulator screenshots (enabled vs. disabled-while-downloading, light/dark) and are **not verified on a device**.

## Decisions

None required — see "Owner's recurring note" above for why.

## Task List

1. **CaptionCore:** restore `LanguageSwap` (struct, `plan`/`into(after:)`) in `Packages/CaptionCore/Sources/CaptionCore/CaptionLanguage.swift`, verbatim from `b479be2~1`. Restore `LanguageSwapTests.swift` and add the repeat-swap test. Refs #252.
2. **CaptionCore:** add `CaptionLanguageSwitch.Phase.isDownloading` (pure) + its two tests.
3. **App (SettingsPage.swift):** add `var onSwap: (() -> Void)?`, a `canSwap` computed property (`language.target != nil && !language.captionDownload.isDownloading && !language.intoSpeech.isDownloading`), and the real swap button at position B — same icon/position/offset as the approved mock-up, `.overlay(alignment: .topTrailing)` on the Into row, `.disabled(!canSwap)` with `.opacity` dimming, `accessibilityLabel("Swap From and Into")` — wired to `onSwap?()`, not a debug-only decoration. Only in the From/Into branch (never Room/Calls).
4. **App (ContentView.swift):** add a `swapLanguages()` method using `LanguageSwap.plan(from: languages.current, into: translation.target, speech: languages.supported, preferred: Locale.preferredLanguages)`; on a non-nil plan, call `translation.setTarget(plan.into)` immediately, then `await languages.choose(plan.from)` in a `Task`, then only call `translation.setTarget(plan.into(after: languages.change))` if it differs from `plan.into` (i.e., only revert on failure, avoiding a needless second `translations.reset()` on success). Wire `onSwap: swapLanguages` into the `SettingsPage(...)` call.
5. **Docs:** extend `docs/design/from-into-spec.md` with rows for the swap button's edge cases (hidden/disabled conditions, tap during a download, repeated taps), directly answering the owner's recurring note.
6. **Build/verify:** `swift test --package-path Packages/CaptionCore`; the app-build verify step (iOS Simulator) for `Apps/Spike`; state both results in the PR.
7. **Screenshots:** retake the existing From/Into scene (enabled swap, no download) and the existing download scene (`-ClarityDemoCaptionDownload fr-FR:0.4`, swap disabled), light and dark, pinned to the new commit SHA via `pr-shots`.
8. **PR #256:** push these commits to `fix/252-swap-languages`; post the `<!-- marvin:decisions-addressed -->` reply answering both the `swap-place: B` decision and the repeated note, naming what changed, the commit, and the screenshot pin (or why not).
9. **Memory:** rewrite `~/.claude/projects/-Users-gileskayo/memory/feedback-seal-speak-swap-button-dropped.md`'s "Amendment (2026-12-14)" to match what's actually true after step 8 (real commit/PR state), removing the fabricated "PR #295 rows 24–26" claim.