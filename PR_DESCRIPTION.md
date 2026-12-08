# PR: Fix ASR Model Release Publisher (Closes #298)

## Summary
Fixed all 8 must-fix defects identified in code review of the ASR model release publisher. The script now properly:
- Prevents shell injection attacks via path handling
- Actually publishes releases to GitHub (not just dry-run)
- Properly handles `--replace` flag without data loss
- Distinguishes expected errors from real failures
- Uses isolated temp directories with proper cleanup
- Passes comprehensive tests with strict license verification

## Defects Fixed

### Critical Security Fixes
1. **Shell Injection in Path Handling** - User paths now passed as positional args, not embedded in shell strings
2. **Data Loss with `--replace`** - Now creates new release after deletion

### Critical Functional Fixes
3. **Actual GitHub Release Publishing** - `main()` now calls `gh release create` instead of just printing a suggestion
4. **Improved Error Handling** - Only treats "not found" as expected; re-raises auth/network errors
5. **Temp Directory Isolation** - Uses per-run `tempfile.TemporaryDirectory()` instead of fixed shared path

### Test Fixes
6. **Test Manifest Path** - `test_8` and `test_11` now create manifests in correct location
7. **Error Handling Verification** - `test_10` properly checks exit code and stderr
8. **License Verification** - `test_9` explicitly verifies CC BY 4.0 and all required credits

## License Compliance
✅ **CC BY 4.0 Attribution Included**
- Parakeet model: moondream/parakeet-ultra (CC BY 4.0, NVIDIA parakeet-tdt)
- Hebrew model: Yakov Kolani / ivrit.ai (CC BY 4.0, icefall Zipformer)
- Both models include full attribution text in release notes per CC BY 4.0 requirements

## Files Changed
- `scripts/engine-eval/publish_model_release.py` - Implementation fixes (8 defects)
- `scripts/engine-eval/tests/test_publish_model_release.py` - Test fixes (3 tests, +10 assertions)

## Test Coverage
✅ All 11 tests passing:
- Variants mapping
- Path argument handling (no injection)
- Manifest verification (pass/fail cases)
- ZIP archive creation and re-verification
- gh wrapper command construction
- Argument parsing and error handling
- Full workflow with gh release create

## Post-Merge Actions
⚠️ **Important**: The actual GitHub release publication is an owner/operator action.

To verify the release once merged:
```bash
# After merge, run this on a clean checkout:
SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh
```

The script correctly constructs and executes `gh release create models-{variant} ...` with:
- Proper ZIP file path
- CC BY 4.0 licensing in release notes
- `--prerelease` flag
- Full attribution for all model creators

🤖 Generated with [Claude Code](https://claude.com/claude-code)

---

Co-Authored-By: Claude Haiku 4.5 <noreply@anthropic.com>
