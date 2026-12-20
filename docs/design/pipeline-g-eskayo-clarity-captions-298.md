## North-star fit

**Reuses:** `scripts/ensure-local.sh`'s `ensure_local()` (shelled out to, not reimplemented) for the cold-store round-trip; the exact `SEAL_MODEL_PATH`/`SEAL_MODEL_HOST`/`SEAL_COLD_ENSURE` env vars and the `${SEAL_MODEL_PATH:-edacc-eval/models/release}/$VARIANT/$NAME` path formula from `scripts/fetch-asr-models.sh:11-29`; the `zipfile.ZIP_DEFLATED` zipping convention from `scripts/engine-eval/edacc_eval/sizes.py:32-43`; the `GH="${GH:-...}"` + `gh release create TAG ASSET --notes ...` + prerelease pattern from `scripts/release-mac.sh:12,67-74`; the fake-executable-on-`PATH`/env-override test pattern from `scripts/engine-eval/tests/test_ensure_local.py:14-18`; and the already-committed, already-correct `scripts/models/he-zipformer-pal4.sha256` manifest (part of "write the sha256 file" is already done on `main` — verified its content is populated, not a placeholder).

**Why simplest sufficient:** One new, self-contained script (`scripts/engine-eval/publish_model_release.py`) with its own manifest-check logic inlined (a ~15-line algorithm used by exactly one caller — not worth extracting into a shared module that would also require touching the already-shipped, device-facing `fetch-asr-models.sh`). I deliberately **do not modify `fetch-asr-models.sh`**: it's the on-device fetch path gated by ADR 0025, and the ticket's acceptance criteria don't require changing it — that script already fetches-and-verifies from the GitHub release by default once the release exists.

**Resource cost:** A few hundred lines of Python + tests, no runtime cost to the app, no network calls in CI (the one real network dependency, `gh`, is faked in tests via the `GH` env var, same way `marvin-cold` is faked today).

**User capability:** Not user-facing — this is ops tooling that removes a single point of failure (today the Hebrew model's only copies are the cold store and one Mac). Leaves the model recoverable from a GitHub Release like Parakeet Ultra already is, satisfying north star 2 directly.

**Licence check (acceptance criterion 3):** Already resolved — `docs/perf/hebrew-coreml-design.md:17-18` and `NOTICE.md:31-46` confirm `ivrit-ai/zipformer2-66m-streaming-he` (by Yakov Kolani) is **CC BY 4.0**, which permits redistribution with attribution. No stop condition triggered.

## Tests to write first

In `scripts/engine-eval/tests/test_publish_model_release.py`, using fake executables on `PATH`/`GH` env (reusing `test_ensure_local.py`'s pattern) instead of mocks, so the real `marvin-cold`/`gh` call shapes are exercised:

1. **Cold store asleep** (fake `marvin-cold` exits nonzero) → script exits nonzero; fake `gh` log is empty (no release touched) — ticket's own break-it case, "nothing published half-done."
2. **Local copy doesn't match the manifest** (corrupted/stale files) → check fails, script exits nonzero *before* zipping; no `gh` call — ticket's other break-it case.
3. **Empty local folder** (cold store "succeeds" but folder is empty) → same abort path as #2 (malformed/empty input).
4. **Happy path** → exactly one `gh release create models-he-zipformer-pal4 ... --prerelease` call with the right zip path and notes containing the CC BY 4.0 + ivrit.ai/Yakov Kolani credit; stdout shows **two distinct** `OK: N files verified in <dir>` lines (source dir, then the rezipped verify dir) — direct regression test for must-fix #2 from the prior attempt.
5. **Corrupted rezip** (test flips a byte in the zip after it's written, before the post-zip check runs) → the second check catches it and the script aborts with no `gh` call — closes the exact loophole the prior reviewer found (first-check-only would pass this; it must fail).
6. **Real manifests untouched** — after the full test run, `scripts/models/*.sha256` in the real checkout are byte-identical to before — regression test for must-fix #1 (the design only ever *reads* these files, never writes them).
7. **Release already exists, no `--replace`** → clear error, exit nonzero, no `create`/`delete` call.
8. **Release already exists, `--replace`** → `delete` called before `create`, in that order.
9. **`gh release create` itself fails** (fake `gh` exits nonzero) → exit nonzero, and — to avoid a destructive race where a failing concurrent run deletes a release a *different* run just succeeded in creating — **no delete is attempted**; the half-made state is left for `--replace` to clean up on a deliberate retry.
10. **Invalid model argument** (anything but `parakeet`/`hebrew`) → argparse usage error, exit 2, zero `marvin-cold`/`gh` calls.
11. **Wrong permissions** (manifest file chmod 000) → clean nonzero exit with a one-line message, not a raw traceback.

Not separately tested: concurrent invocations' temp-dir isolation — inherited for free from `tempfile.TemporaryDirectory()`'s uniqueness guarantee, same basis `fetch-asr-models.sh`'s own `mktemp -d` already relies on; re-testing it here would be redundant.

**Untested by automation:** acceptance criterion 2 ("`fetch-asr-models.sh` downloads and verifies it on a clean checkout") requires a real network call to a real GitHub Release and can't run in this sandboxed test suite. It should be checked once, manually, after the release goes live: `SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh` on a clean checkout. `swift test` is unaffected — no Swift files are touched by this ticket.

No Decisions needed: the ticket's acceptance criteria, break-it cases, and the retro comments' must-fix findings already pin every design choice (licence confirmed clear, pre-release not latest, manifest already correct).

## Task List

1. Write `scripts/engine-eval/tests/test_publish_model_release.py` with tests 1–11 above (fakes first, all red).
2. Implement `scripts/engine-eval/publish_model_release.py`:
   - `VARIANTS = {"parakeet": "ultra-pal6", ...}` / name mapping mirroring `fetch-asr-models.sh`'s case statement.
   - `_ensure_local(path)`: shells into `scripts/ensure-local.sh`'s `ensure_local()`.
   - `_check(manifest, folder)`: inlined sha256/size verification (same algorithm as `fetch-asr-models.sh`'s embedded check, independently implemented here).
   - `_zip(src, name, variant, out_dir)`: writes `{name}-{variant}.zip` with `zipfile.ZIP_DEFLATED`, skipping `.DS_Store`, arcname rooted at `{name}/`.
   - `_rezip_verify(zip_path, manifest)`: extracts to a fresh temp dir, re-runs `_check`.
   - `_gh(*args)`: wraps the `GH` env var (default `gh`) for `view`/`delete`/`create`.
   - `main()`: argparse (`model` choice, `--replace`, `--repo`, `--model-path`), wiring steps 2–9 in order, release notes built from a literal `RELEASE_NOTES` dict carrying the CC BY 4.0 / ivrit.ai / Yakov Kolani credit text (matching `NOTICE.md`'s existing wording), top-level exception handler printing a one-line error.
3. Run `pytest scripts/engine-eval/tests/test_publish_model_release.py` until green (tests unchanged from step 1).
4. Run the full `scripts/engine-eval` suite (`pytest`) to confirm no regressions elsewhere, and confirm `git status` shows `scripts/models/*.sha256` untouched.
5. Run `swift test --package-path Packages/CaptionCore` to confirm it's still green (expected: unaffected, no Swift files touched).
6. Dry-run the script against a local fixture folder (hand-built, matching the manifest) with `GH` pointed at a fake, to sanity-check the printed output and zip layout before it's ever pointed at the real `gh`/cold store.
7. Document the manual post-publish check for acceptance criterion 2 in the PR description (run `SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh` on a clean checkout once the release is live), and flag plainly that it's untested by automation in this sandbox.
8. Open the PR, naming #298 ("Closes #298"), stating the licence confirmation (CC BY 4.0, redistribution allowed) plainly, and noting the actual `gh release create models-he-zipformer-pal4 ...` run (publishing the real release) is an owner/operator action to run once this merges — not something this sandboxed session can execute (no `gh release` write access here).

## Changed while finishing (2026-12-20)

`--replace` is gone. Deleting first, or `gh release upload --clobber`, drops the only GitHub copy before the new one is
up. A changed model gets a new variant name instead. Parakeet is gone from the script too: its release already exists.
