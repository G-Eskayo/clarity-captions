## North-star fit

- **Reuses before adding anything new:**
  - `scripts/build-site.mjs`'s existing `buildAll()` / `--check` / CLI write loop (`scripts/build-site.mjs:117-150`) — extended, not replaced, with a new `unlistedPages()` export so unlisted pages go through the exact same "source → checked-in output, verified by `--check`" pattern every other page already uses. No parallel build mechanism.
  - The existing `SITE_PREVIEW_PUBLISH=he node scripts/build-site.mjs --out <dir>` preview feature (`scripts/build-site.mjs:21-23,146`) — already does exactly what `preview/he-review/` needs (a noindex/draft-banner Hebrew build that must never land in committed `site/`, per the deliberate `dest === SITE` guard at line 146). The deploy workflow just calls it with `--out site/preview/he-review` at deploy time; zero new logic.
  - `.github/run-check.sh site` / `.github/required-checks.json`'s `"site"` entry — the deploy workflow's build+verify step is literally `.github/run-check.sh site`, so "passes CI" and "safe to deploy" stay the same definition (mirrors the comment at the top of `run-check.sh`). I extend that check's test list rather than inventing a separate deploy-time verification path.
  - `scripts/required-checks.test.mjs`'s drift-detection pattern (parses a workflow file and diffs it against `required-checks.json`) — reused for a new drift test that keeps the deploy workflow's trigger `paths:` in sync with the `"site"` check's `paths`.
- **Simplest sufficient approach:** two-job GitHub Actions workflow (`build` → `deploy`), the standard documented `actions/configure-pages` + `actions/upload-pages-artifact` + `actions/deploy-pages` shape MARVIN's own `site.yml` already proved (per the ticket). "Stays on last good deploy on a broken build" falls out of `deploy` needing `build` to succeed — no extra rollback code. "One deploy at a time" is one `concurrency` block, no custom locking.
- **Token/resource cost:** spends a small amount on two new generated files (`site/CNAME`, `site-src/unlisted/beta/korea/index.html` → `site/beta/korea/index.html`) and ~20 lines of new check logic; saves a recurring human chore (hand-publishing to `gh-pages`) on every future site change — compounding, not one-off.
- **Phone-OS direction:** neutral — this is publishing infrastructure, not an app capability.
- **More capable, not more passive:** removes a manual step nobody was better off doing by hand; the owner was explicit this was a "remember to do it later" chore, not a skill he wants to keep exercising.
- **North star 1 (minimize resources):** I'm **not** adding `.nojekyll` back — Actions-based Pages deploys never run Jekyll, so it served no purpose and isn't a browsable path; carrying it over would be dead weight.
- **Scope limits (saying so plainly, per instructions):**
  - **ADR 0080 I4 lives in the separate MARVIN repo**, which this worktree has no access to and the playbook doesn't permit touching. I cannot do that edit from here. I'll call this out explicitly in the PR description as an unfinished acceptance criterion and recommend a follow-up (either a MARVIN-repo ticket or the owner editing it directly) — not fabricate or skip past it silently.
  - Retiring `gh-pages` is explicitly deferred by the ticket itself ("only after the live site is checked") — I will not delete or touch that branch.
  - The "fast path for urgent unlisted pages" is explicitly left for later in the ticket — not building it.

## Current gh-pages tree (checked directly via `git show origin/gh-pages:`, not assumed)

```
.nojekyll, CNAME (seal-speak.gileskayo.me), index.html, support.html, privacy.html, versions.html,
devices.css/js, demo.js, lang.css/js, motion.css/js, seal-data.js, for-mom-8089b966.html,
assets/**, he/{index,support,privacy}.html,
beta/korea/index.html   (hand-written tester page, already has noindex,nofollow)
preview/he-review/**    (a full snapshot of the SITE_PREVIEW_PUBLISH=he build)
```
`site/` today already matches gh-pages' top level 1:1 (built by `build-site.mjs`). The only things missing from `site/` are `CNAME`, `beta/korea/`, and `preview/he-review/`.

## Tests first (written before any implementation code)

Mapped to the ticket's "How we'll try to break it" list, plus misuse cases it didn't name:

1. **`scripts/build-site.test.mjs`** (new tests):
   - `unlistedPages()` returns `[['beta/korea/index.html', <exact bytes of site-src/unlisted/beta/korea/index.html>]]` when that's the only file under `site-src/unlisted/`.
   - `unlistedPages()` returns `[]` when `site-src/unlisted/` doesn't exist (dependency-missing case — must not throw).
   - `unlistedPages()` walks nested folders (two+ levels deep), proving the "one folder, many pages" shape works for a second hypothetical unlisted page, not just the one that exists today.
   - `buildAll()`'s own output and existing tests (lang/dir, `out.length >= 4`, etc.) are **unchanged** — unlisted pages are merged only at the CLI layer, never inside `buildAll()`, so I don't silently break the lang-prefix assumption in `'every built page says its language and direction'` (`f.split('/')[0]` would crash on `beta/korea/...` if unlisted pages were inside `buildAll().out`).
   - End-to-end: spawn `node scripts/build-site.mjs --check` against a copy of the repo with `site/beta/korea/index.html` deliberately made stale → exits 1 and names the file (catches "a person's mistake": editing the source and forgetting to rebuild).
   - Spawn `node scripts/build-site.mjs --out <tmp>` with `SITE_PREVIEW_PUBLISH=he` env var (out-of-process, since `PREVIEW` is read at module-load time) → asserts `<tmp>/he/index.html` exists, has `noindex` and the draft banner (proves the preview path that will feed `site/preview/he-review/` at deploy time still works, satisfying "every current path... is carried over").
   - Malformed/huge input: an unlisted source file that isn't valid UTF-8 / is empty → `unlistedPages()` must not throw (reads and passes through whatever bytes exist; failure, if any, surfaces as a `check-site.mjs` problem, not a crash).

2. **`scripts/check-site.mjs`** (extend the existing self-test convention, inline `check(...)` self-tests plus real checks):
   - `pages` now built via a recursive `readdirSync(SITE, { recursive: true })` so `beta/korea/index.html` is actually in scope (today's non-recursive scan silently misses it — this is the gap that would let "a noindex page leak into the nav... unnoticed").
   - New rule: every path returned by `unlistedPages()` must (a) exist in `site/`, (b) contain a `noindex` robots meta. Self-test: a fabricated unlisted HTML string with noindex passes, one without fails.
   - New rule: no non-unlisted (public) page's HTML may contain an `href`/`src` pointing at an unlisted page's path — self-test with a fabricated "nav" snippet linking to `beta/korea/` must fail; a page not linking to it must pass. This is the direct test for "a noindex page leaking into the nav, sitemap or a language switcher."
   - Existing checks (local-only/no-analytics, broken-link/anchor, price/honest-claims) now also run over `beta/korea/index.html` by virtue of the recursive `pages` list — adversarial "outward-facing surface" coverage for the one new static page too, with no new code needed for those checks.
   - Regression guard: run the full existing check-site self-test suite (all the inline `check(BANNED...)`, `check(ratio...)`, etc.) to prove the recursive `pages` change doesn't change any existing pass/fail outcome for `he/`, `index.html`, etc.

3. **New `scripts/deploy-workflow.test.mjs`** (parses `.github/workflows/deploy-site.yml` as text, same regex-based structural style `required-checks.test.mjs` already uses — no new YAML-parser dependency, keeping with this codebase's "no dependencies" scripts convention):
   - **Two merges landing at once:** asserts `concurrency:` block exists with `cancel-in-progress: false` (queue, don't cancel a half-finished deploy).
   - **A broken build must leave the last good deploy up:** asserts the `deploy` job has `needs: build` (or equivalent), so a failing build/check step never reaches `actions/deploy-pages`.
   - **Wrong permissions:** asserts the workflow's `permissions:` block is exactly `contents: read`, `pages: write`, `id-token: write` — nothing broader (e.g. fails if `contents: write` ever creeps in).
   - **Drift test:** the workflow's `on.push.paths` list, translated from GitHub Actions glob syntax, matches `required-checks.json`'s `"site"` check's `paths` (translating `*`→`**`, since bash's `[[ ]]` already crosses `/` on a bare `*` per `run-check.sh`'s own comment, but Actions' `paths:` syntax needs `**` for that). Fails loudly if the two lists ever diverge, exactly like the existing ci.yml/required-checks.json drift test.
   - **Domain/HTTPS continuity:** asserts `site/CNAME` exists and its content is exactly `seal-speak.gileskayo.me` (no stray whitespace/newline issues), and that the upload step's `path:` input is `site` (so CNAME is always part of what's deployed — it can never silently get dropped from a future deploy).
   - **"Every gh-pages path still served" (operationalizing the crawl criterion without a live crawl):** a hardcoded list of every path captured today from `git show origin/gh-pages:` (the full list above) is asserted present in the union of `buildAll().out`, `unlistedPages()`, and a known exception set of exactly one item (`preview/he-review/**`, which is verified separately by the preview end-to-end test in `build-site.test.mjs` above, since it's generated only at deploy time, not committed). Any path on that hardcoded list that isn't accounted for fails the test with its name.

## Decisions

None needed. The ticket's "What to build" and acceptance criteria are concrete enough to implement without an either/or choice for the owner — the one genuinely deferred choice (a fast path for urgent unlisted pages) is explicitly left for later by the ticket itself, not something to decide now. I'm instead flagging two plain limitations (not decisions) in the PR: ADR 0080 I4 lives in a different repo I can't reach from this worktree, and `gh-pages` retirement is intentionally left undone pending the owner's post-merge check of the live site.

## Task List

1. `.gitignore`: add `site/preview/` (the ephemeral Hebrew-preview build output must never be committed).
2. `site/CNAME`: add literal file, content `seal-speak.gileskayo.me`.
3. `site-src/unlisted/beta/korea/index.html`: add, copied verbatim from `origin/gh-pages:beta/korea/index.html` (already carries `noindex, nofollow`).
4. `scripts/build-site.mjs`: add `unlistedPages()` (recursive walk of `site-src/unlisted/`, pass-through content with a "built by / edit the source" banner comment injected, mirroring the existing templated-page banner); merge it into the CLI's `--check` staleness comparison and the default write loop — without changing `buildAll()`'s own contract or output.
5. `scripts/build-site.test.mjs`: add the new tests from the "tests first" list above (unlistedPages behavior, empty/missing dir, nested folders, `--check` staleness via subprocess, preview end-to-end via subprocess).
6. Run `node scripts/build-site.mjs` to generate `site/beta/korea/index.html` from the new source; commit the generated output.
7. `scripts/check-site.mjs`: switch `pages` to a recursive scan; add the unlisted-page noindex check and the no-public-link-to-unlisted check, each with an inline self-test following the file's existing convention.
8. `.github/workflows/deploy-site.yml`: new workflow — `on.push.branches:[main]` with a `paths:` list mirroring `required-checks.json`'s `"site"` check (`*`→`**` translated); workflow-level `permissions` (`contents: read`, `pages: write`, `id-token: write`) and `concurrency` (`group: pages`, `cancel-in-progress: false`); `build` job running `.github/run-check.sh site`, then `SITE_PREVIEW_PUBLISH=he node scripts/build-site.mjs --out site/preview/he-review`, then `actions/configure-pages@v5` + `actions/upload-pages-artifact@v3` (`path: site`); `deploy` job (`needs: build`, `environment: github-pages`) running `actions/deploy-pages@v4`.
9. `.github/required-checks.json`: add `scripts/deploy-workflow.test.mjs` to the `"site"` check's `node --test` command list, so it's enforced by the same gate as everything else.
10. `scripts/deploy-workflow.test.mjs`: new file, the structural/drift/crawl-equivalence tests from the "tests first" list above.
11. Run the full `site` required check locally (`.github/run-check.sh site`) and `swift test` is untouched/unaffected — confirm green before opening the PR.
12. PR description: screenshots are N/A (no visible app or site-rendering change, only build/deploy plumbing and one already-live static page moving into source control) — state this plainly per `docs/agents/pr-requirements.md`; call out the ADR 0080 (MARVIN repo) and `gh-pages` retirement items explicitly as not done here, with the reason.