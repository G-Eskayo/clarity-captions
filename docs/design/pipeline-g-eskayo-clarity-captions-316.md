## North-star fit

**Reuses:** the `docs/agents/decisions-format.md` reply protocol (reply-with-marker pattern already used by every other `owner-decisions` ticket) and the evidence-file convention in `docs/research/evidence-log.md` (one file per entry, `YYYY-MM-DD-<slug>.md`, five required fields) — no new mechanism needed for either. For the "earlier answers" check I reuse `lib/supersession.py`'s own documented scope (`CONTEXT.md`, `docs/`, `instance/docs/plans`, memory — "never the PR's own files") to know what it *didn't* already check, rather than re-implementing its logic.

**Simplest sufficient approach:** nothing in `he.json`, `support.html` or any Swift/CaptionCore file needs to change — I verified the three decisions already match the code currently on `site/235-hebrew-features` (commit `dcfdc72`, which predates the Decisions submission). The only real deltas are (a) one new evidence file for the ILS price research, and (b) a PR-body text edit to the "Prices per storefront" status table. No new abstraction, no script changes.

**Resource note:** this ticket's attached playbook is `ios-app` (Swift/CaptionCore/Spike), but issue #316 and PR #265 are entirely about the marketing site (`site-src/`, `site/he/`, `scripts/check-site.mjs`) — there is no Swift code to touch here. `swift test --package-path Packages/CaptionCore` is irrelevant to this ticket; I will not run it as a gate, since nothing in `Packages/` or `Apps/` changes. Saying so plainly rather than forcing a Swift verification step that doesn't apply.

**Leaves the user more capable:** closes a loop Gil already decided (mom's review, the price confirmation) without making him re-litigate it, and surfaces — rather than silently resolves — a genuine contradiction in his own instructions so he isn't acting on stale guidance later.

## What I found (so this isn't guessed)

1. **`he-review`** (Reviewed: changes needed) — already carried out in `dcfdc72`, which landed *before* the 2026-12-17 Decisions comment was submitted. Spot-checked `index.f-tr-lede`, `index.f-duo-aria`, `index.f-ear-intro/aria` on `origin/site/235-hebrew-features`: all use mom's masculine forms (מתרגם, מציע, מקריא) and יישום, matching her fix. Nothing to act on.
   - **Side finding:** the PR body's own "Every string, English → Hebrew" table is stale — it still shows the pre-`dcfdc72` feminine forms (e.g. row 30 `מתרגמת`, row 42 `מתרגם`/`מקריא` mismatch) for strings mom's fix changed. The real site content is correct; only the PR's documentation table lags. Minor, optional cleanup — not an acceptance criterion, but worth fixing while I'm editing the body anyway.

2. **`he-support-11`** (No: keep rows 1–2 about 1.0 only) — current `he.json` (`support.4-99-once-there`, `support.iphone-12-or-newer`) already contains no 1.1 mention, matching this answer. Nothing to act on.
   - **Contradiction found, not guessed past:** an earlier Gil comment (2026-12-02, "Review notes from Gil") said the opposite — "1.1 in the Hebrew support answers: yes." `lib/supersession.py` never caught this because it explicitly excludes the PR's own comments from its scan. I will surface this plainly in the reply (both quotes, both dates) and state that I'm treating the 2026-12-17 structured Decisions answer as current — it's the more recent, deliberately-clicked answer, it already matches shipped code, and its note ("support and privacy pages wait for a later review") is a coherent reason for the reversal. This does not need a fresh Decisions block since nothing is ambiguous once stated this way.

3. **`ils-prices`** (confirmed ₪14.90; ₪4.90 unconfirmed, re-check at sale) — the PR body's "Prices per storefront" table currently marks the app row "Confirmed" but still marks the iOS Live Translation add-on row "Not confirmed in App Store Connect," which the owner's note resolves (same $4.99 tier ⇒ confirmed). The Mac rows stay "Not confirmed" per the note. Action: edit the PR body table (`gh pr edit --body`) and add the evidence file the repo's `CLAUDE.md` requires whenever research informs a decision — none exists yet for this iTunes-lookup / tier-inference research.

4. **"Earlier answers" checklist (4 items):**
   - `docs/life-of-a-ticket.md:1` and `instance/docs/plans/project-boards-2026-10-08.md:1` — both found by `lib/supersession.py` via **bare-number relation matching**, not by id. Checked both: they cite **`#235` in `G-Eskayo/marvin`** ("Portfolio pipeline profile" / `project:portfolio-website-updater`), a completely different ticket in a different repo, not `G-Eskayo/clarity-captions#235` (the Hebrew website ticket). Cross-repo number collision ([[feedback-avoid-bare-numeric-ids]]). **Keep as-is**, explain the collision in the reply — no amendment needed.
   - `~/.../memory/project-mom-captioning-app.md:1` and `project-seal-ear-translation.md:1` — both correctly reference *this* `#235`, but only as scheduling notes ("website refresh (#235) waits until 1.1 is submitted" / "The website (#235) follows the 1.1 submission"). Neither restates the Hebrew wording, the support-page 1.1 question, or the ILS price confirmation. **Keep as-is** — different question (timing, not content).

No fresh Decisions section is needed: every item above is either already satisfied by code on the branch, or resolved by the most recent explicit owner answer with a stated reason. Nothing here requires Gil to choose again.

## Tests / verification (run before claiming done)

1. Re-fetch `origin/site/235-hebrew-features` and re-diff the three decisions against current `he.json`/`support.html` immediately before acting — catches "the PR changed since the decisions."
2. After adding the evidence file: run `node scripts/check-evidence.mjs` — this is the actual automated gate for a malformed/incomplete evidence entry (missing one of the five required fields, wrong filename pattern, etc.).
3. Run the full existing site check suite to confirm the PR-body-only edit and new evidence file introduce no regression: `node scripts/check-site.mjs`, the unit test suite (`node --test` per `package.json`), `node scripts/build-site.mjs --check`.
4. No CaptionCore/Spike files touched → explicitly state in the PR reply that `swift test` and the app build are unaffected and were not re-run, rather than running an irrelevant gate.
5. Confirm no visual/content change occurred (I'm not touching `he.json`, `support.html`, or any site page) so the existing screenshots stand — state this explicitly in the reply per `docs/agents/pr-requirements.md`'s "N/A is acceptable for changes with no visible effect."

## Decisions

None needed — see "What I found," point 2, for why the apparent contradiction doesn't require re-asking.

## Task List

1. Add `docs/research/evidence/2026-12-17-israel-storefront-price-confirmed.md` (exact slug TBD at write time): Source = Apple iTunes Lookup API (`country=il`, `id=6821561495`) confirming ₪14.90 for the app; What we took = the Live Translation iOS add-on inherits the same confirmation by same-$4.99-tier inference (per Gil's 2026-12-17 note), the Mac rows (macApp, translationMac) stay unconfirmed pending sale; Confidence = Ours (direct API check) / Moderate (tier inference); Drives = PR #265 / ticket #316 price-status table; Public use = Careful (cite with the "unconfirmed until on sale" caveat for Mac prices). Run `node scripts/check-evidence.mjs` to validate the entry.
2. Commit the evidence file on `site/235-hebrew-features` with a message ending `Refs #316` (and naming PR #265).
3. Edit PR #265's body via `gh pr edit`: update the "Prices per storefront" table — mark the iOS Live Translation add-on row "Confirmed (same tier as the app, 2026-12-17)"; leave Mac app and Mac Live Translation rows "Not confirmed — re-check once on sale"; link the new evidence file.
4. (Optional cleanup, same body edit) Refresh the stale rows in the "Every string, English → Hebrew" table that still show pre-`dcfdc72` feminine forms, to match the real committed Hebrew text, so the PR's own documentation isn't self-contradicting.
5. Run `node scripts/check-site.mjs`, the unit test suite, and `node scripts/build-site.mjs --check`; record pass counts.
6. Post one PR #265 comment (from the account the `gh` gate allows) containing `<!-- marvin:decisions-addressed -->` that: states he-review is already satisfied by `dcfdc72` (no action needed); states he-support-11 is already satisfied by current `he.json`, explicitly flags the 2026-12-02-vs-2026-12-17 contradiction and the reasoning for treating the latter as current; states ils-prices was acted on (commit SHA + body edit); walks through all four "earlier answers" items with the cross-repo-collision explanation for two and the "different question" explanation for the other two; states screenshots were not retaken because nothing visible changed.
7. Verify the issue #316 acceptance criteria are all met by the reply/commit before considering the ticket closeable (it closes itself per the filing note once PR #265 is addressed).