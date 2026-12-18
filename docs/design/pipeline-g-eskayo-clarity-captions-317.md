## North-star fit

**Reuses:** the ADR convention this repo already has for exactly this situation — amending a prior decision without touching code. `docs/adr/0013-radical-simplicity-for-older-users.md` carries `Amended by [[0019]] (2026-10-06): ...` on its Status line, and `0029-models-download-as-packs.md` itself amends `[[0001]]`'s wording the same way. New ADR 0032 follows that exact pattern (file layout: Status / Context / Decision / Consequences, see `0031-translation-languages-the-user-keeps.md`), and `0029`'s Status line gets the one-line forward pointer. No new structure invented.

**Simplest sufficient approach:** #317 is not a feature ticket — it has no "What to build" or "How we'll try to break it" section. It's the program tracker for the whole languages plan, and its own body says the real work happens "one child ticket at a time." I checked: every wave item already has its own filed, open child ticket (#318–#325, #259), and all of them already quote the owner's 2026-12-17 rule verbatim. The *only* piece of #317's plan that is concrete, undone, and has no ticket number of its own is **Step 0: the ADR**. That's what this PR builds. The rest of #317's acceptance criteria ("every child ticket closed," "per-language harness/build artifacts") span the whole program across many future PRs on the child tickets — they can't be satisfied here, and I'm not going to fake progress on them.

**Resource cost:** doc-only change, no model work, no build. Formalizing the rule now (rather than leaving it to live only inside ticket prose) is what lets every later wave ticket's PR cite one ADR instead of re-arguing the policy each time — compounding leverage, cheap now.

**User capability:** this doesn't touch the app; it's process infrastructure for Gil's own decision record. It lets him approve the policy once, on one PR, instead of re-confirming it piecemeal across #318–#325.

**Machine:** this worktree (Mac Mini), docs only — no build/engine work to place elsewhere.

## Decisions

None. The rule is already the owner's own verbatim text from #317 (dated 2026-12-17), repeated unchanged across every child ticket — there's no option set to put in front of him here, just formal recording for his normal ADR-PR review/approval (the same way 0029 and 0031 went "Proposed" → owner answers on the PR → "Accepted").

## Tests (doc-only change — no CaptionCore/XCTest code is touched)

There is no "How we'll try to break it" section on #317 to extend, and no app logic changes, so the adversarial-test list doesn't map onto XCTest cases here. What stands in for it:
1. **Numbering collision:** confirm `0032` is genuinely free (`ls docs/adr/` — done, last is `0031`) before creating the file, so two agents racing on ADRs don't collide.
2. **Stale/contradicted rule:** quote the owner's rule exactly as it appears in #317 and every child ticket, not a paraphrase that could drift from what he actually said.
3. **Orphaned amendment:** `0029`'s Status line must gain the forward pointer (`Amended by [[0032]]`) in the same PR — an ADR that amends another but isn't linked back is the "a person's mistake" failure mode here (future readers of 0029 won't know it's been superseded on this point).
4. **No code/build regression:** run `swift test --package-path Packages/CaptionCore` to confirm the doc-only diff didn't accidentally touch anything compiled (verify fails if code changes without a test changing — here the correct outcome is zero code diff).
5. **Evidence-log false positive:** confirm this ADR is *not* mistaken for a research evidence entry (it records a decision, not a sourced research claim) — don't put it under `docs/research/evidence/`, and don't run `check-evidence.mjs` expecting it to need an entry there.

## Task List

1. Create `docs/adr/0032-own-engine-must-beat-apples-in-every-language-and-task.md`:
   - Status: Proposed (2026-12-18, #317). Amends `[[0029]]` decision 2 (the three-tier Parakeet/Apple/Seal-pack routing) and its "15% WER bar" framing for own packs. Links the child tickets it's already reflected in (#318–#325, #259).
   - Context: quote the owner's 2026-12-17 rule from #317 verbatim; note why — Apple's engines and Apple's Translation can't reach Android, so "Apple wins, stop" was a dead end for the Android-parity goal (#259, `project-marvin-universal-goal` north star 2).
   - Decision: Seal's own engine is the permanent target in every language and task; Apple's engine/Translation is only the *interim* fallback on Apple devices until Seal's own wins; a language where Parakeet/Seal loses to Apple gets a follow-up ticket to close the gap, never a permanent route back to Apple (already how #318 and #320/#321 are written); every model Seal builds ships an ONNX/sherpa-onnx build scored the same way as its Core ML build, for Android.
   - Consequences: `0029`'s three-tier table stays structurally the same, but tier 2 ("Apple's built-in engines where Parakeet doesn't reach or loses") is no longer a resting state — it's provisional pending a follow-up ticket; no code changes today (the routing table in CaptionCore is untouched until a specific wave ticket's measurements land).
2. Edit `docs/adr/0029-models-download-as-packs.md`'s Status line to add `Amended by [[0032]] (2026-12-18): ...` (one sentence, matching 0013's pattern), so a reader of 0029 alone finds the update.
3. Run `swift test --package-path Packages/CaptionCore` — expect no change in output, confirming the diff is doc-only.
4. Open the PR against #317, body states plainly that this PR delivers Step 0 only — the ADR — and that the rest of #317's plan is tracked and executed through its already-filed child tickets (#318–#325, #259), not through further work on #317 itself. Owner reviews/approves the ADR on the PR per the normal ADR flow.