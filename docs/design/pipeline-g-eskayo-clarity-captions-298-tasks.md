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