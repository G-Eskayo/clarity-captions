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