## North-star fit

- **Reuses an existing pattern, not a new one.** The reply format is the `<!-- marvin:decisions-addressed -->` template already used on PR #231 ("## Your decisions, acted on" / "## New questions" / "## Branch" / "## Tests" / "## Screenshots") and PR #205 (a short "applied your revised answers in `<sha>`" form for a docs-only PR). This PR is docs-only like #205, so I'll use that shorter shape. The "Parakeet is one shared multilingual model, not split per language" fact is not new research — it's the same conclusion the owner already reached on PR #205/ADR 0029 ("Parakeet: one shared 498 MB pack, not one per language... a single model for all 25 languages with no language setting"), so the question gets answered from the repo's own prior decision, not invented.
- **Simplest sufficient approach:** edit the two existing design artifacts (ADR 0033, `docs/design/cross-device-backend.md`) in place on the `design/cross-device-backend` branch so their text matches what was actually chosen, then post one reply comment. No new files, no new ADR.
- **Spends tokens only where decisions actually diverge from the draft text.** `apple-runtime`, `adopt` and `first-step` already match what the doc proposed — those need no edit, just confirmation in the reply. `shared-logic`, `parakeet-test` and `student-bar` do diverge from the draft text and need real edits. Two already-filed tickets (#342, #344) are **exact duplicates** of each other and both still say "Spanish" — fixing that is cheap leverage now, before anyone starts the GPU run on the wrong language.
- **Leaves the owner more informed, not more passive:** the question ("can we split Parakeet?") gets a definitive technical answer grounded in cited evidence, not a guess, and the one real text mismatch (`shared-logic`) is surfaced explicitly rather than silently "fixed" to match the doc's own prior guess.

## Re-read of PR #338 before acting

Confirmed the branch is still at the single commit the decisions comment was made against (`45086ea`), no drift since. The machine-readable `marvin-decisions` JSON block matches the human-readable bullets exactly. One mismatch found between the owner's choice and the draft's own text (`shared-logic`, see below) — flagged in the reply rather than guessed past, per the ticket's own break-it case.

## Verification steps (standing in for tests on a docs-only change)

1. **Every chosen option traced to concrete text**, confirming no doc text still contradicts a ticked choice after editing:
   - `adopt` → ADR 0033 status line only; decision text already matches, no content edit.
   - `apple-runtime` → already matches ADR item 3 and design §1/§3.5/§3.6; no content edit, just confirm in reply.
   - `first-step` → already matches design §9 step 1; check whether #340's "golden-recording test against today's FluidAudio output" already covers the *cross-platform* fixture set the design means, or whether a narrower, Swift-only check is all #340 does — if it's narrower, a small follow-up ticket is needed; otherwise just confirm in reply and don't file a redundant ticket.
   - `shared-logic` → design §5's current recommendation ("A now, with a one-day spike of B") is **not the same thing** as the owner's choice ("spike first, then decide"). This is the "notes contradict a chosen option" break-it case from the ticket — fix the recommendation text to the owner's actual choice, and say so plainly in the reply rather than silently reconciling it.
   - `parakeet-test` → every "Spanish" instance in ADR 0033 item 8 and design doc §8.5/§9/§8.6 changed to "Russian"; §8.3's illustrative table (generic "Spanish only" user example) is left alone since it isn't about the test language, and I'll say so in the reply so it doesn't read as a missed spot.
   - `student-bar` → every "within 1.0 WER point (upper end of 95% interval)" phrasing in ADR 0033 item 8 and design §8.5 bullet 1 changed to "its 95% confidence interval must overlap Parakeet's."
2. **No fabricated numbers.** Where the Spanish→Russian swap removes a citation that doesn't carry over (the "Spanish has larger, cleanly licensed open data" rationale; the specific Spanish corpora list; Apple's Russian FLEURS baseline for the bar comparison), the edited text says plainly what still needs confirming (data licence/hours, Apple's Russian number from #318 if already measured) instead of inventing a figure — consistent with the doc's own existing "estimate, not checked here" convention.
3. **Duplicate-ticket check.** #342 and #344 are byte-identical, both open, both still say "Spanish." Keep #342 (filed first), close #344 as a duplicate linking to #342, and update #342's title/body text to Russian.
4. **Every owner question answered, none left as prose.** The "notes" question gets a definitive answer with its own evidence citation (PR #205/ADR 0029, plus the design doc's own §8.2–8.3 tables showing one pack already covers multiple languages) — not a prose question back to the owner, since nothing here is actually ambiguous.
5. **Screenshot line in the reply.** State plainly: no screenshots were retaken because nothing in the app's look changed (docs-only PR, same as its own description says).

## Decisions

None needed this round. Every item the owner can act on is a chosen option to carry out or a question with an existing, citable answer — nothing here opens a new design branch that requires his button-press. (If the Russian-corpora licence check in #342 turns up a real fork in the road, that's that ticket's own decision to raise, not this one's.)

## Task List

1. In a worktree on `design/cross-device-backend`: edit `docs/adr/0033-one-engine-backend-across-devices.md` — status `Proposed` → `Accepted (owner, 2026-12-19)`; item 8 text: Spanish → Russian, "within 1.0 WER point" → "its 95% confidence interval must overlap Parakeet's."
2. Edit `docs/design/cross-device-backend.md`:
   - §5: replace the "A now, with a one-day spike of B" recommendation with the owner's actual choice (spike Swift's Android SDK for about a day first, decide between A/B/C only after).
   - §8.5: Spanish → Russian throughout (title, teacher/data citations with the licence-check hedge, the bar in bullet 1), swap the ≤1.0-point rule for the overlap rule.
   - §8.6 and §9 step 6: Spanish → Russian.
   - §8.4 or a short new paragraph: add the direct answer to "can we split Parakeet" (no — it's one dense multilingual model with a shared encoder/decoder/vocabulary across its ~25 languages; no per-language sub-model to extract; cite PR #205/ADR 0029 and the existing §8.2–8.3 tables), and tie it to why the student project is the actual path to a smaller single-language footprint.
3. Check #340's acceptance criteria against the design's §9 step-1 scope (cross-platform golden fixtures vs. its own narrower per-step FluidAudio-parity check); file a small follow-up ticket for shared golden fixtures only if #340 doesn't already cover it, linking PR #338.
4. Update issue #342: title and body "Spanish" → "Russian"; close #344 as a duplicate of #342 with a short comment pointing to it.
5. Post the reply on PR #338 with the `<!-- marvin:decisions-addressed -->` marker: which options were already-matching (no-op), which text actually changed (with the commit sha), the `shared-logic` mismatch called out explicitly, the Parakeet-split answer with its citation, the duplicate-ticket cleanup, and the no-screenshots-needed line.
6. Run `check-evidence` (or whatever the repo's doc-consistency checker is) if it covers ADR/design docs, before opening the reply, to make sure the edited files still pass.