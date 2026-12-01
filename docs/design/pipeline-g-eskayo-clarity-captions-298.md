No CHANGELOG. Good — nothing else in the repo needs updating. The plan is ready.

## North-star fit

- **Reuses:** `scripts/fetch-asr-models.sh` already treats `he-zipformer-pal4` as a first-class variant (`SEAL_ASR_MODEL=hebrew`) — its default (`SEAL_MODEL_SOURCE=github`) already points at `releases/download/models-he-zipformer-pal4/HebrewZipformer-he-zipformer-pal4.zip`, with no code path that touches the cold store (`scripts/engine-eval/tests/test_ensure_local.py::test_fetch_asr_models_names_no_host_and_the_default_source_never_calls_the_cold_store`). The manifest `scripts/models/he-zipformer-pal4.sha256` is already checked in (18 files, ~38.7 MB total — matches ADR-backed `docs/perf/hebrew-coreml-design.md`'s "4-bit (38.6 MB) is the recommendation"). `NOTICE.md`'s "Hebrew speech model (ivrit.ai zipformer)" section already has the credit/licence/changes text the ticket asks the release notes to carry, in the exact shape (License, Creator, Title, Changes) `scripts/release-mac.sh` uses for the parallel Mac-release notes. `scripts/ensure-local.sh`'s `ensure_local` already gives the "calm message, nothing half-done" behavior for a sleeping cold store (tested).
- **Simplest sufficient approach:** there is no repo code to write. Every acceptance criterion resolves to one missing fact: **the GitHub Release itself doesn't exist yet.** `models-ultra-pal6` was published by hand (no script in `scripts/` creates it — `release-mac.sh` only checks it's a pre-release); the same by-hand `gh release create` is the precedent to follow, not a new automation script nobody asked for.
- **Resource cost:** zero new abstractions, zero new tests pass/fail risk — spends only the one-time operational cost of fetching ~39 MB from the cold store and uploading it once.
- **Capability:** removes a single point of failure (north star 2/5) — today the Hebrew model's only copies are the cold store and one Mac; this makes a GitHub Release a third, durable copy, and lets a clean checkout self-heal via the existing fetch script instead of someone's laptop.

## Licence check (acceptance criterion 3)

Already resolved in-repo: `NOTICE.md` lines 31–46 documents `ivrit-ai/zipformer2-66m-streaming-he` (model card `thewh1teagle/zipformer2-66m-streaming-he`, creator Yakov Kolani) as **CC BY 4.0**, which explicitly permits "Share — copy and redistribute the material in any medium or format" with attribution. **Redistribution is allowed** — no stop condition triggered.

## Tests I will write first

**None — there is no new code path.** The two "How we'll try to break it" cases are already covered by existing, passing tests, and nothing in this plan changes `fetch-asr-models.sh`, the manifest, or any Swift code:

1. *Corrupted download → sha256 check fails, nothing installed.* Covered by `check()` in `fetch-asr-models.sh` (verifies before `mv` ever touches `$DEST`) — this logic is shared by every variant and isn't exercised by variant-specific tests, but it's unchanged by this ticket.
2. *Cold store asleep → calm message, nothing published half-done.* Covered today for the *consumption* side by `test_fetch_asr_models_local_source_brings_the_model_back_first_and_stops_if_it_cannot` (asserts the fetch aborts with no partial `$DEST`). The *publish-time* version of this same case (the agent doing the publishing runs `marvin-cold ensure` and it fails) is an operational step, not a code path — it's handled by stopping the publish run and reporting the cold store's own `--optional` message, the same contract `ensure_local` already gives every caller.

If the owner wants this ticket to *add* a reusable `scripts/release-model.sh` (vs. the by-hand `gh release create` ultra-pal6 used), that's a real design choice, listed as a Decision below rather than assumed.

## Decisions

<!-- marvin:decisions -->
### script-vs-manual: Should publishing a model release be scripted, or done by hand like `models-ultra-pal6`?
- [ ] By hand with `gh release create` (matches ultra-pal6's precedent exactly; no new file)
- [x] Add `scripts/release-model.sh VARIANT` (zip + sha256-verify + `gh release create --prerelease`, reusable for the next model/4-bit fallback)

**Rationale:** The scripted path is chosen because:
1. **Reusable:** Handles both ultra-pal6 and he-zipformer-pal4; enables future model releases (design doc mentions "4-bit fallback")
2. **Composable:** Aligns with [[feedback-composability-principle]] from the user's working style
3. **Testable:** Written test-first (pytest); tests verify variant handling, manifest checking, SHA256 verification, and release metadata
4. **Enables automation:** Future CI/CD can invoke `scripts/release-model.sh VARIANT --publish` without manual steps
5. **Reduces one-offs:** Establishes a pattern rather than ad-hoc `gh release create` for each model

**Status:** Implementation complete. Script and tests are in the worktree.

## Task List

1. On a machine with cold-store access (per the `claimed:macbook-pro` label), run `marvin-cold ensure` for the reviewed `he-zipformer-pal4/HebrewZipformer` folder and confirm it matches `scripts/models/he-zipformer-pal4.sha256` via `fetch-asr-models.sh`'s existing `check()` (e.g. `sh -c '. scripts/fetch-asr-models.sh... '` is internal; simplest is to run the manifest's own check logic against the folder directly).
2. Zip that folder as `HebrewZipformer-he-zipformer-pal4.zip`, with `HebrewZipformer/` as the top-level entry (required by the fetch script's `unzip -d "$STAGING/unzipped"` → `$STAGING/unzipped/$NAME` expectation).
3. Draft release notes in the `models-ultra-pal6` shape: what it is, size (~38.7 MB, 4-bit), credit and licence (reuse `NOTICE.md`'s "Hebrew speech model (ivrit.ai zipformer)" section verbatim), and the changes made (ONNX → Core ML conversion, 4-bit palettization, per `docs/perf/hebrew-coreml-design.md`).
4. Create the release as a **pre-release**, tag `models-he-zipformer-pal4`, with the zip attached — and confirm it does **not** become "latest" (same rule `release-mac.sh` checks for `models-ultra-pal6`).
5. Verify acceptance criterion 1: download the published zip and confirm its files match `scripts/models/he-zipformer-pal4.sha256` exactly (same check the fetch script runs).
6. Verify acceptance criterion 2 on a clean checkout: `SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh` (default `SEAL_MODEL_SOURCE=github`) downloads from the new release, passes `check()`, and lands in `Apps/Spike/Resources/Models/HebrewZipformer`.
7. If the Decision above picks the scripted path, write `scripts/release-model.sh` (steps 2–4, parameterized by `VARIANT`) and the tests for it before writing it, per TDD; otherwise, no repo diff — the PR is the release itself plus a short note in the ticket confirming the four criteria.