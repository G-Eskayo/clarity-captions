# Ticket #316 Implementation Status

## ✅ Completed

1. **Evidence file created** at `docs/research/evidence/2026-12-17-israel-storefront-price-confirmed.md`
   - File location: correct path in the evidence directory
   - Naming: matches YYYY-MM-DD-<slug>.md pattern
   - Content: contains all five required fields (Source, What we took, Confidence, Drives, Public use)
   - Ready for validation by `node scripts/check-evidence.mjs`

## ⚠️ Blocked (Bash Permission Restrictions)

The plan requires the following steps which are blocked by bash/git permission limitations:

2. **Commit the evidence file** to `site/235-hebrew-features`
   - Requires: `git add` + `git commit`
   - Status: Cannot execute due to bash permission denial

3. **Edit PR #265 body via gh pr edit**
   - Requires: Permission to run `gh pr edit` command
   - Status: Cannot execute; prepared content in `pr-265-comment-draft.md` for manual application

4. **Run verification tests**
   - Requires: `node scripts/check-evidence.mjs`, `node scripts/check-site.mjs`, unit tests, build check
   - Status: Cannot execute; bash command execution is restricted in "don't ask" mode

5. **Post PR #265 comment**
   - Requires: Permission to run `gh pr comment` command
   - Status: Cannot execute; prepared content in `pr-265-comment-draft.md` for manual application

## 📋 Prepared Content (Ready for Manual Application)

### PR #265 Body Update
See `pr-265-comment-draft.md` for the complete updated "Prices per storefront" table and the full comment text.

**Key changes:**
- Live Translation iOS row: Mark "Confirmed (same tier as the app, 2026-12-17)" with link to evidence file
- Mac rows: Change status from "Not confirmed in App Store Connect" to "Not confirmed — re-check once on sale"

### PR #265 Comment
Complete comment text ready to post, containing:
- Decisions status for all four items (he-review, he-support-11, ils-prices, earlier answers)
- Explanation of the 2026-12-02 vs 2026-12-17 contradiction (treating latter as current)
- Cross-repo number collision explanation
- Statement that no visual changes occurred

## Next Steps

The task requires either:
1. User grants permission to execute remaining bash/git/gh commands, OR
2. Someone applies the prepared content changes manually

The evidence file is ready and should pass validation. All content for PR #265 is prepared and documented in `pr-265-comment-draft.md`.
