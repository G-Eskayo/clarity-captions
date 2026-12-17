Now I have everything needed. Here is the plan.

## North-star fit

**Reuses before adding anything new:** the entire pure swap logic already exists and was fully tested — `LanguageSwap.plan`/`into(after:)` in `Packages/CaptionCore/Sources/CaptionCore/CaptionLanguage.swift` and the 13-case `LanguageSwapTests.swift`, both deleted verbatim in commit `b479be2` ("Neither: no swap"). They are revived unchanged — no new pure logic is written, only re-added. The button's position and geometry (`.overlay(alignment: .topTrailing)` on the Into row, `-30, -28` offset, `arrow.left.arrow.right`, gear color, no background) is exactly the owner-approved "B" screenshot's mock-up code, also just revived. The only genuinely new code is a thin orchestration method (`CaptionLanguageCenter.swap(into:)`) that composes two already-existing calls (`TranslationCenter.setTarget`, `CaptionLanguageCenter.choose`) the same way `set()` already composes `TranslationCenter.captionLanguageChanged()` today — same pattern, new call site.

**Simplest sufficient approach:** no new abstractions. The pure decision (which locale is From, which is Into, what happens if the download fails) stays in CaptionCore as a value type; the SwiftUI layer stays a thin button plus one boolean (`canSwap`) computed the same way every other derived `LanguageSettingsState` field already is.

**Resources:** net-new code is roughly the size of the diff `b479be2` removed (re-adding ~30 lines of CaptionCore + ~93 lines of tests + ~20 lines of SwiftUI), plus one new ~6-line method and one new state field. No new dependency, no new network call, no new file beyond what already existed once.

**Phone-OS direction:** neutral — a Settings control, not an architectural step.

**More capable or more passive:** more capable — restores a control the owner explicitly asked to have back, with a clearer state (disabled + a reason) than the never-wired mock-up had.

**Machine:** none to pick — pure Swift/XCTest, runs wherever `swift test --package-path Packages/CaptionCore` runs (this worktree).

**Check against the ticket's stated fit:** the issue states no explicit north-star fit of its own (it's an owner-decisions ticket); there is nothing to correct.

## What I found (current state, since re-reading the PR is required)

- PR #256 (`fix/252-swap-languages`) currently has **no swap button at all** — "Neither" shipped in `b479be2`/`3734e4c`. The branch's tip (`a2c4f31`) has not changed since.
- The **latest** *Decisions from the owner* comment (2026-12-14T09:59:18Z, the one ticket #314 points at) reverses that: **B — at the right, between the two rows, beside the › marks (⇄)**. This supersedes "Neither".
- The owner's repeated note ("do we have the behaviors specced out...") was already answered once: `docs/design/from-into-spec.md` (PR #295, merged) is the spec table. Row 26 of that table still says *"A swap button between From and Into: None... Built in PR #256"* — now wrong, and it cites exactly this ticket's chain (#252, PR #256, `b479be2`), so it needs the "earlier answer" amendment the ticket requires.
- `~/.claude/projects/-Users-gileskayo/memory/feedback-seal-speak-swap-button-dropped.md` was **already amended** (dated 2026-12-14) to record the reversal to B. I checked it against the actual PR comment history — it's accurate and doesn't restate the older "no swap" answer as current. No further edit needed there; I'll say so in the reply rather than re-amend it.
- `swap-notes` (icon/size/color changes) carries no note — nothing to act on; choosing B already fixes the icon (⇄, `arrow.left.arrow.right`) since that's what B's screenshot showed.
- A prior automated attempt on this same ticket failed verification ("mixed verdict", 3 iterations) and left no commits on the branch — I found no artifact to learn from directly, so I re-derived the design from the pre-removal code rather than guessing at what went wrong.

## Design (no owner Decision needed — extends an already-approved pattern, doesn't invent one)

- The button only renders `#if !os(macOS)`: the pre-removal mock-up was iPhone-only, and Mac's dual-From "Room/Calls" layout (from `#213`) has no single From to swap with Into anyway. No `callCaptions` check is needed on top of that, since `callCaptions` is always nil off macOS.
- It's disabled, not hidden, when nothing would happen if tapped (`language.target == nil`, or `LanguageSwap.plan` finds no speech-engine match) — this is the same "greyed out, with the reason" convention the Into list already uses for unsupported languages (`CaptionLanguagePage.swift:151`), not a new UI idiom.
- A failed From-download after a swap puts Into back, exactly as `LanguageSwap.into(after:)` already decided and tested before removal.

## Tests first (CaptionCore, XCTest)

Ticket's "How we'll try to break it" is process-only (re-read the PR; don't let notes override the recorded decision — both already done above, no contradiction found). Extending to the actual code change per the "tests try to break it" north star:

1. Recreate `Packages/CaptionCore/Tests/CaptionCoreTests/LanguageSwapTests.swift` verbatim (13 tests) — these already cover: regions, scripts never crossing, no region + no hint (deterministic pick), a region the engine lacks falling back, the engine not having the Into language at all (nil plan — **bad input**), Into not yet chosen (nil plan — **empty input**), the engine's list not back yet (nil plan — **stale/incomplete state**), a swap whose From download is in flight and then succeeds, one that fails and puts Into back (**a dependency — the download — failing**), one where From was already installed (swaps both at once, no download), and one where a second, unrelated pick lands while the swap's own download is still running (**repeats/wrong order**) and must not disturb the swap's Into logic.
2. Restore the one-line comment in `CaptionLanguageListTests.swift` (`testIntoListsEveryTranslationLanguageIncludingTheOneBeingCaptioned`) that used to mention the swap — cosmetic, not behavior, but it stopped being true when the swap was removed.
3. No new CaptionCore test is needed for the revived `LanguageSwap` type itself beyond the restored 13 — its API is unchanged from before removal and I verified it still matches current `CaptionLanguageSwitch.Phase`/`DownloadOutcome`/`DownloadProblem` shapes.
4. `CaptionLanguageCenter.swap(into:)` and the SwiftUI button are **app-layer, untested**: `Apps/Spike` has no XCTest target (confirmed — only `CaptionCore` does, per this repo's own rule to keep the SwiftUI layer thin and push logic down into the tested package). This mirrors the existing, equally-untested `CaptionLanguageCenter.choose()`. I'm stating this plainly rather than adding a test harness beyond the ticket's scope.
5. Misuse not explicitly listed but worth naming and deliberately **not** guarding, because the codebase's existing convention already covers it the same way everywhere else (newest-pick-wins, not disabling mid-download): tapping swap again while a swap-triggered download is still running. `CaptionLanguageSwitch`'s existing "only the newest choice counts" semantics (already tested in `CaptionLanguageSwitchTests.swift`) absorb this; building a separate lock for swap alone would be new, untested, unrequested machinery.

## Decisions

None needed. B's icon, size, and color are already settled by choosing B over A (no `swap-notes` text was given); the swap's edge-case behavior while captioning is running (spec rows 24/25) is explicitly "decided, not built" elsewhere (#279) and out of this ticket's scope, which stays on #252 — carrying that answer in the reply, not re-asking it.

## Task List

1. On `fix/252-swap-languages`: restore `LanguageSwap` (struct, `plan`, `into(after:)`) in `Packages/CaptionCore/Sources/CaptionCore/CaptionLanguage.swift`, verbatim from `b479be2^`.
2. Restore `Packages/CaptionCore/Tests/CaptionCoreTests/LanguageSwapTests.swift` verbatim (13 tests); restore the one-line comment in `CaptionLanguageListTests.swift`. Run `swift test --package-path Packages/CaptionCore`, confirm green.
3. Add `canSwap: Bool` to `LanguageSettingsState` (`Apps/Spike/Sources/LanguageSettings.swift`), computed in `.current()` from `LanguageSwap.plan(from: captions, into: target, speech: languages.supported, preferred: preferred) != nil`, false when `target` is nil.
4. Add `func swap(into target: Locale) async` to `CaptionLanguageCenter` (`Apps/Spike/Sources/CaptionLanguageCenter.swift`): build the plan, set Into immediately via `TranslationCenter.shared.setTarget(plan.into)`, `await choose(plan.from)`, then correct Into via `plan.into(after: change)` only if it differs from what was already set (the failed-download revert case).
5. Add `onSwap: (() -> Void)?` to `SettingsPage`; replace the removed `swapProposal` mock-up with a real `Button` at the same position-B overlay on the Into row (`#if !os(macOS)`), wired to `onSwap`, `.disabled(!language.canSwap)`, `accessibilityLabel("Swap From and Into")`, and an `accessibilityHint` naming why when disabled (no Into chosen yet, vs. no speech-engine match).
6. Wire the call site in `Apps/Spike/Sources/ContentView.swift`: `onSwap: { Task { await languages.swap(into: language.target ?? language.captions) } }`.
7. Amend `docs/design/from-into-spec.md` row 26 with an "Amendment (2026-12-14)" note recording the new B decision and pointing at this commit, leaving the rest of the row's history intact.
8. Run `swift test --package-path Packages/CaptionCore` and the spike-app build (via the pipeline's app-build verify step) and record results; state plainly that the `swap(into:)` orchestration and the real button's on-device behavior are untested (no app-level XCTest target, no simulator tap access).
9. Push to `fix/252-swap-languages`; reply on PR #256 with `<!-- marvin:decisions-addressed -->`: what changed and the commit, confirm the already-amended memory file doesn't restate the old answer, note `docs/design/from-into-spec.md` row 26's amendment, answer the owner's spec question (point back at PR #295 as already covering it, unaffected by this reversal), and say whether screenshots were retaken (new look → yes, once the pipeline captures the existing translation-section scene) or why not.