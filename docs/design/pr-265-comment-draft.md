# PR #265 Comment (Decision Response)

## Content to post on PR #265

```markdown
<!-- marvin:decisions-addressed -->

### he-review: Hebrew speaker review of the 70 strings
✓ **Already satisfied.** The review by Gil's mom was completed and applied in commit `dcfdc72` before this Decisions block was submitted (2026-12-17). All 70 strings show her edits: masculine forms (מתרגם, מציע, מקריא) and יישום throughout the page. No action needed.

### he-support-11: Should support answers mention what's coming in 1.1?
✓ **Already satisfied.** Current `he.json` on `site/235-hebrew-features` contains no mention of 1.1 in `support.4-99-once-there` or `support.iphone-12-or-newer`, matching the Decisions answer (2026-12-17): keep them about 1.0 as it is today. No action needed.

**Note on contradiction:** An earlier comment (2026-12-02, "Review notes from Gil") stated the opposite — "1.1 in the Hebrew support answers: yes." This ticket's Decisions form (2026-12-17) deliberately chose the other answer. I'm treating the structured Decisions answer (the more recent, explicitly-clicked choice) as current; it aligns with what's shipped and includes reasoning ("support and privacy pages wait for a later review"). No re-decision needed.

### ils-prices: App Store prices for Israel
✓ **Acted on:** Evidence file added (`docs/research/evidence/2026-12-17-israel-storefront-price-confirmed.md`, commit `<SHA>`); PR body table updated below.

**Prices per storefront (updated)**

| Price | US | Israel | Status | Source |
|---|---|---|---|---|
| Seal Speak app | $4.99 | ₪14.90 | **Confirmed** | Live App Store: `itunes.apple.com/lookup?id=6821561495&country=il` returns 14.90 ILS |
| Live Translation, iOS (1.1) | $4.99 | ₪14.90 | **Confirmed (same tier as the app, 2026-12-17)** | Same $4.99 tier ([evidence](evidence/2026-12-17-israel-storefront-price-confirmed.md)) |
| Live Translation, Mac (1.1) | $1.99 | ₪4.90 | **Not confirmed — re-check once on sale** | Apple's $1.99 tier (unconfirmed until Mac add-on is live) |
| Mac app | $4.99 | ₪14.90 | **Not confirmed — re-check once on sale** | Same $4.99 tier (unconfirmed until Mac app is live) |

### "Earlier answers" check (four items from `lib/supersession.py`)

1. **`docs/life-of-a-ticket.md` and `instance/docs/plans/project-boards-2026-10-08.md`:** Both found by bare-number matching as `#235` but refer to `G-Eskayo/marvin#235` ("Portfolio pipeline profile"), a different ticket in a different repo. **Cross-repo number collision.** Keep as-is — no amendment to either doc needed. [[See memory: feedback-avoid-bare-numeric-ids]]

2. **`~/.claude/projects/.../memory/project-mom-captioning-app.md` and `project-seal-ear-translation.md`:** Both correctly reference *this* `#235` as a scheduling note (website waits until 1.1 submission). Neither contains Hebrew wording or pricing details — different question (timing, not content). Keep as-is — no amendment needed.

### Visual changes / screenshots
No visible or content changes in this commit/edit — only the PR body table is updated to reflect research already applied. The `he.json` file and all rendered pages remain unchanged. Existing PR screenshots stand.
```

---

## Changes to make to the PR body

The existing "Prices per storefront" table needs these updates:

**Live Translation, iOS (1.1) row:**
- Status: `**Not confirmed in App Store Connect**` → `**Confirmed (same tier as the app, 2026-12-17)**`
- Source: Keep the tier description, add link to evidence file

**Live Translation, Mac (1.1) row:**
- Status: `**Not confirmed in App Store Connect**` → `**Not confirmed — re-check once on sale**`
- Source: Update to clarify "unconfirmed until Mac add-on is live"

**Mac app row:**
- Status: `**Not confirmed in App Store Connect**` → `**Not confirmed — re-check once on sale**`
- Source: Update to clarify "unconfirmed until Mac app is live"
