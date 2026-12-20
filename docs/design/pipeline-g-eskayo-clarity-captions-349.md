## North-star fit

- **Reuses**: the owner-decisions reply pattern already established on this same ticket family — PR #334's own decisions comment and PR #350's decisions comment (`<!-- marvin:decisions -->` / `<!-- marvin:decisions-addressed -->`), and the living-doc amendment convention already used in `~/.agents/instance/docs/plans/goals-seal-speak.md` (`## Log`, line 573 — "tick items, add new ones, log what changed at the bottom"). No new mechanism needed.
- **Simplest sufficient approach**: this ticket is bookkeeping, not engineering. Two of the three decisions on PR #334 are already fully carried out by work that happened after #349 was filed (see below); the third needs exactly one new GitHub issue. No CaptionCore/Swift code changes, no new ADR, no new PR branch work.
- **Token/resource cost**: cheap — a few `gh` calls, one new issue, one PR comment, a handful of doc/memory edits. No build, no `swift test` run needed since nothing in the package changes.
- **Capability**: documents the owner's decisions correctly so the next agent (building the segment decoder, or #353 on PR #350) doesn't have to re-derive them — leaves future work more capable, not Gil more passive (he already decided; this just carries it through).

## What I found (changes the ticket's premise)

Between #349 being filed (16:36) and now, the licence decision was **already acted on** by other work:
- **PR #350** (`Vietnamese: test the Apache-licensed alternatives to gipformer (#319)`, branch `engine/319-vi-alternatives`, stacked on #334) already tested Apache-licensed alternatives and got its own owner decisions: ship **VietASR 4-bit, Apache-2.0** (39.7 MB, ties Apple on CER, beats it on WER), and **yes, open a fine-tune ticket**.
- **Issue #353** (`Act on owner decisions on PR #350`) already exists to act on those, with its own, narrower supersession checklist. It is **not** this ticket's job to re-do.

So for #349, the "licence" decision is done — it just needs a reply pointing to #350/#353 — and the "build" decision needs no action (4-bit is already what both gipformer's and VietASR's builds use). The only decision with real unfinished work is **"live"**: no ticket yet exists for the app-side segment decoder that the decided decode cadence (re-decode ~every 0.5s, words may change) will govern. I checked (`gh issue list --search "segment decoder"`, and #317/#319/#334's own "What's left" list) — it's genuinely unfiled.

## Tests / verification (no code, so no XCTest — these are the process checks that replace them)

Per the ticket's "How we'll try to break it" plus the misuse cases a bookkeeping ticket can still get wrong:
1. **Re-read PR #334 and #350 live via `gh` immediately before posting the reply** (not from memory in this conversation) — catches the PR having changed since the decisions, or #353 having already closed/changed state.
2. **Don't claim "carried out" without checking it's still true**: re-verify #350's decision comment and #353's state (open/claimed) right before the reply, not just from this plan's snapshot.
3. **No duplicate ticket**: re-run `gh issue list --search` for "segment decoder" / "offline decoding" / "zipformer offline" right before filing, in case another session filed it in the meantime (two sessions can run concurrently per `feedback-claim-tickets-built-interactively`).
4. **Claim the new ticket or skip `ready-for-agent`** if I'm not building it now, per that same memory rule, so the pipeline doesn't double-build it.
5. **Supersession edits are additive, not destructive**: two of the cited memory files (`feedback-claim-tickets-built-interactively.md`, `project-seal-own-language-packs.md`) are also on #353's checklist — append an amendment note rather than rewriting, so a concurrent #353 run can't clobber or race this edit.
6. **Don't amend a false-positive citation**: `docs/adr/0062-...`, `instance/docs/plans/session-awareness-2026-10-09.md`, `project-marvin-everywhere-build.md`, `feedback-claim-tickets-built-interactively.md`'s own `#319`/`#317` mentions are all **a different repo's issue numbers** (MARVIN's own ticket pipeline, not clarity-captions) — verified by reading each. These get "kept, with reason", not amended, to avoid planting a wrong correction.
7. **Reply must carry `<!-- marvin:decisions-addressed -->`** or the dispatch system won't recognize it as answered — verify the exact marker text from PR #350's convention before posting.

## Decisions

None needed — every option on PR #334 is already chosen, and nothing here requires Gil to choose again.

## Task List

1. Re-fetch current state of PR #334, PR #350, issue #353 via `gh` (fresh, not cached from this plan) to confirm nothing changed.
2. Search again for an existing app-side segment-decoder ticket (avoid duplicate); if still none, file a new GitHub issue in `G-Eskayo/clarity-captions`:
   - Title along the lines of "Live captions from an offline model: segment decoder for the offline zipformer family".
   - Task/purpose/north-star per `feedback-tickets-task-and-purpose`; part of #317; links #334 (source of the "live" decision) and #319/#350/#353 (whichever model it'll eventually run against).
   - Spec: carry forward the "live" decision verbatim — re-decode the current sentence about every 0.5 s (~60 ms each time), words may change as the sentence grows — contrasted with `ZipformerBackend.swift`'s existing streaming decode as the pattern to extend from.
   - Label `feature:engine`; do **not** add `ready-for-agent` if not claiming it now, or add `claimed:mac-mini` if claiming — pick one per the claim rule.
3. Post a reply on PR #334 carrying `<!-- marvin:decisions-addressed -->`, stating for each decision:
   - **licence**: carried out via PR #350 (branch `engine/319-vi-alternatives`) + issue #353; no screenshots retaken (no UI change, engine-only).
   - **build**: already matches (4-bit, both gipformer's and VietASR's builds) — no change needed.
   - **live**: carried forward into new issue #<N> (filed in step 2); no code lands yet since it depends on the app-side segment decoder, not yet built.
4. Resolve the supersession checklist from #349's body, one by one:
   - `docs/adr/0062-sessions-share-a-live-working-on-list.md` (lives at `~/.agents/docs/adr/`, not this repo) — **keep**: its `#319` is MARVIN's own repo's PR number, unrelated.
   - `instance/docs/plans/goals-seal-speak.md` (at `~/.agents/instance/docs/plans/`) — **amend**: update the Track D lines (±452–454) so they no longer read "Vietnamese ... PRs waiting for Gil" / "licence-clean alternatives (#319)" now that both #334's and #350's decisions are in and being acted on (#349, #353); append a dated line to its own `## Log` section per its living-doc convention (serves as the amendment note).
   - `instance/docs/plans/session-awareness-2026-10-09.md` — **keep**: its `#319` is also MARVIN's own repo's duplicate-PR story, unrelated.
   - `~/.claude/projects/-Users-gileskayo/memory/feedback-claim-tickets-built-interactively.md` — **keep**: same false-positive (`#318`/`#319` there are MARVIN's own repo). Append-only if touched, since #353 also lists this file.
   - `~/.claude/projects/-Users-gileskayo/memory/project-marvin-everywhere-build.md` — **keep**: `#317` there is a stacked-PR number in MARVIN's own repo, unrelated.
   - `~/.claude/projects/-Users-gileskayo/memory/project-seal-best-engine-per-scenario.md` — **keep**: generic tracking reference to #317's children, no specific licence/build/live answer restated.
   - `~/.claude/projects/-Users-gileskayo/memory/project-seal-own-language-packs.md` — **amend (append-only)**: its 2026-12-17 line listing `#319` as the Vietnamese tracking ticket predates the licence pivot to VietASR; append a short note pointing to #350/#353 as the current state, without rewriting the historical line.
5. State plainly in the reply what is untested/unverified: nothing in the app or engine changed in this PR, so no build/test run is needed for #349 itself (verified by re-reading, not by `swift test`).
## Done (2026-12-20)

The segment decoder ticket is #368, "Live captions from an offline model". The memory and plan notes in step 4 were already amended on 2026-12-19.
