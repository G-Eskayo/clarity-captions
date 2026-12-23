## North-star fit

**Reuses before adding anything new:** this ticket adds no code — it carries out an architecture decision by updating the three docs that already carry the open question it resolves: `docs/design/cross-device-backend.md` §5/§9 (the A/B/C table and migration order), `docs/adr/0033-one-engine-backend-across-devices.md` point 9, and `docs/design/android-plan.md` §2/§8 (lines 43-47, 150). All three already cite #362 and already say "decided later" — I'm editing the existing sentences, not adding new sections or a new doc. The amendment style follows the repo's own convention (`docs/adr/0011`, `0022`, `0029`: a dated "Amended" note plus the resolved text in place).

**Simplest sufficient approach:** PR #430 is explicitly a one-day spike that "changes no app code" and "is a tool, never part of Seal Speak." The owner's decisions are a direction choice for work that hasn't started (the target split is real engineering, confirmed not yet done — `Packages/CaptionCore/Package.swift` still has one monolithic `CaptionCore` target, no Foundation-Essentials-only subset). So the proportionate action is: record the resolution where it's already tracked, open one new scoped ticket for the actual target-split work (since that's substantial and gated by #259, not something to fold silently into a housekeeping PR), and reply on PR #430. I am **not** writing Swift/Package.swift changes in this PR — that would be guessing at a design (which files move, how the seam is drawn) the owner hasn't been asked to approve yet.

**Tokens:** spends none on models — this is deterministic doc editing and a `gh` reply; no inference needed to know what the owner chose (it's verbatim in the comment).

**User capability:** closes a loop the owner opened (an unprocessed decision sitting on a PR for over an hour) without waiting on him again, and leaves the next real step (the target split) as a clearly scoped, start-able ticket instead of an open question buried in a design doc's prose.

**Decisions:** none needed from the owner here — both questions on PR #430 are already answered in his comment. Nothing else in this ticket is ambiguous enough to warrant a new Decisions block.

## Tests to write first

This is a documentation/process ticket with no Swift or Kotlin code change, so "tests" are verification steps performed before/while acting, not XCTest cases — stated plainly per the playbook's "say what's untested" rule.

From the ticket's "How we'll try to break it":
1. **Notes contradict a chosen option** — before editing any doc, diff my planned wording against the owner's exact comment text (`B, share the Swift: ... Foundation Essentials ... swift.org toolchain ... Accelerate and Core ML behind the per-platform seam` / `arm64-v8a only`) so nothing I write drifts from what he actually chose.
2. **The PR changed since the decisions** — re-fetch PR #430 (`gh pr view 430 --json commits,comments,mergeable`) immediately before pushing any commit, to catch a new commit, a new comment, or a changed mergeable state since the snapshot taken for this plan (single commit `52fc616`, CI green, no later comments).

Misuse the section didn't name, applied to this process:
3. **Repeats/concurrency** — check for an existing comment on PR #430 carrying `<!-- marvin:decisions-addressed -->` before posting, so a second run of this ticket doesn't double-post or re-edit docs that are already amended.
4. **Dependency failing** — if `gh` (issue create, PR comment) fails or the gate throttles, the task must say so plainly rather than claim the reply was posted.
5. **Stale state** — if `main` has moved under the `spike/362-swift-android` branch since this plan was drafted, re-check `mergeable` before pushing rather than assuming it's still clean.
6. **A person's mistake / cross-repo false positive** — the one "earlier answer" the scan found (`docs/design/pipeline-g-eskayo-marvin-213.md:1`) cites "#362," but read in full that file is a **marvin repo** design doc for an unrelated ticket (a ticket-board "revisit" feature), whose "#362" is **marvin's own** PR #362 (branch `pipeline/g-eskayo/marvin#213`) — a different repo's ticket number, not `clarity-captions#362`. Verified by reading the file's content (no mention of Android, Swift, or TailCommitter anywhere). This is a number collision across repos, not a restated earlier answer: it will be **kept as is**, with the reply explaining why, not amended.
7. **Empty/malformed input** — N/A: there is no user-facing input surface in this ticket.

## Task List

1. Fetch `spike/362-swift-android` and work on that branch (not `main`) for the doc edits, per the ticket's instruction to act on PR #430's branch where possible.
2. Re-verify PR #430's current state (commits/comments/mergeable) immediately before editing, per test 2/5 above.
3. Edit `docs/design/cross-device-backend.md` §5: mark B as the resolved choice (cite PR #430, 2026-12-23), fold in the spike's measured results (byte-for-byte match over 1,244 steps, ~1–2 µs JNI overhead, 26/100 files compiling as-is, +4.7 MB Foundation Essentials variant), and note the arm64-v8a-only scope; update §9's migration order to add the resolved step (Foundation Essentials target, swift.org toolchain) ahead of/alongside the existing "routing table as shared data" step.
4. Edit `docs/adr/0033-one-engine-backend-across-devices.md`: add an "Amended (2026-12-23, PR #430)" note to the Status line, and rewrite Decision point 9 to state the resolution (share, not port; arm64-v8a only) instead of "decides between sharing... and porting."
5. Edit `docs/design/android-plan.md`: rewrite lines 43-47 (no longer "settled by a one-day test... later") to state the resolution and what's next for #259 (links the shared target via JNI rather than writing engine logic twice in Kotlin); update the §8 order-of-work row for step 2 ("Done when: Shared code or Kotlin copy chosen" → done, B chosen) and reword the §9 risk row about "two copies drifting" to reflect that the logic is now shared, with the residual risk being the two-toolchain CI build instead.
6. Open a new, scoped GitHub issue for the actual implementation work this decision requires before #259 can build on it: moving CaptionCore's pure engine logic into its own Foundation Essentials-only SwiftPM target, wiring the swift.org Android toolchain into CI, and keeping Accelerate/Core ML behind the per-platform seam — arm64-v8a only. Labelled like #362 (`feature:engine`, `feature:android-chrome`), linking PR #430 and ADR 0033.
7. Commit the three doc edits on `spike/362-swift-android` with a message naming #432 and the new follow-up ticket (`Refs #432`).
8. Push, then confirm CI stays green (doc-only edits shouldn't affect `swift test` or the app-build checks).
9. Post a reply on PR #430 carrying `<!-- marvin:decisions-addressed -->`: what changed (the commit), confirm screenshots stand as "none" (no look change — matches the original PR), state the supersession check's result (kept, not amended — different repo's ticket number, explained), and link the new follow-up issue.
10. Leave ticket #432 for its own auto-close once PR #430 is addressed, per its filing note.