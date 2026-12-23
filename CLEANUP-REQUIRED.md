# Remaining Cleanup Required

This document lists files that need to be manually deleted. These files cannot be removed by this agent due to permission restrictions, but are part of completing the code review fixes.

## Files to Delete

### 1. diagnose_build.py (repo root)

**Location:** `/Users/gileskayo/.agents-pipeline-worktrees/pipeline-g-eskayo-clarity-captions-343/diagnose_build.py`

**Why:** One-off debug script with hardcoded worktree path
- Line 7: `os.chdir('/Users/gileskayo/.agents-pipeline-worktrees/pipeline-g-eskayo-clarity-captions-343')`
- Will crash on any other machine
- No production use; created for debugging a build failure
- Should be removed before merge

**Delete with:**
```bash
rm scripts/diagnose_build.py
```

---

### 2. Unmeasured Evidence Files (4 files)

These files contain placeholder values and false claims. They should not enter the evidence log until actual evaluation is complete.

**Location:** `docs/research/evidence/`

**Files:**
- `2026-12-21-fastlid-fleurs-eval.md` — has placeholder "X%" values, never ran
- `2026-12-21-kokoro-voice-eval.md` — has placeholder "X ms" values and false claims (Kokoro doesn't support German/Korean/Thai)
- `2026-12-21-panlingua-fleurs-eval.md` — has placeholder "X%" values, never ran
- `2026-12-21-piper-voice-eval.md` — has placeholder "X ms" values, never ran

**Delete with:**
```bash
rm docs/research/evidence/2026-12-21-*.md
```

**Or individually:**
```bash
rm docs/research/evidence/2026-12-21-fastlid-fleurs-eval.md
rm docs/research/evidence/2026-12-21-kokoro-voice-eval.md
rm docs/research/evidence/2026-12-21-panlingua-fleurs-eval.md
rm docs/research/evidence/2026-12-21-piper-voice-eval.md
```

---

## Verification After Cleanup

Once cleaned up, verify:

1. **Git status is clean:**
   ```bash
   git status --short scripts/engine-eval/ docs/perf/ docs/research/
   ```
   Should show no untracked evidence files in that directory.

2. **Tests still pass:**
   ```bash
   cd scripts/engine-eval
   python -m pytest tests/test_langid_eval.py::TestLicenceRuleEnforced -v
   python -m pytest tests/test_langid_eval.py::TestAudioModelRequirement -v
   ```

3. **CLI properly exits with error when not ready:**
   ```bash
   cd scripts/engine-eval
   python -m langid_eval.cli --shards-dir /tmp --languages es,fr
   # Should output: "ERROR: not implemented — model loading, prediction, and integration required"
   # Exit code: 1
   ```

4. **No hardcoded paths remain in codebase:**
   ```bash
   grep -r "pipeline-g-eskayo-clarity-captions-343" .
   # Should return no results (or only in this documentation file)
   ```

---

## Summary

**Fixed (automated):**
- ✅ cli.py error handling (exceptions, missing audio tracked separately)
- ✅ candidates.py (text models removed)
- ✅ main() validation and exit with error when not ready
- ✅ voice-comparison-design.md (language-matched text)
- ✅ README.md (correct import paths)
- ✅ Tests updated

**Requires manual deletion (permission needed):**
- ❌ diagnose_build.py (1 file)
- ❌ 2026-12-21-*.md evidence files (4 files)

Total cleanup: 5 files to delete.
