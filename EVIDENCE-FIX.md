# Evidence File Formatting Fix

## Issue
Site build (site_build_ok metric) regressed from 1 to 0 after adding four evidence files for ticket #343.

## Root Cause
The evidence files had incorrect markdown formatting that failed the `check-evidence.mjs` validator.

## Wrong Format (Original)
```markdown
**Source**: content
**What we took**: content
**Confidence**: content
**Drives**: content
**Public use**: content
```

## Correct Format (Fixed)
```markdown
- **Source:** content
- **What we took:** content
- **Confidence:** content
- **Drives:** content
- **Public use:** content
```

Key differences:
- Each field requires a leading `- ` (dash and space)
- Colon must be BEFORE the closing `**` (not after)
- One field per line

## Files Fixed
1. `docs/research/evidence/2026-12-21-fastlid-fleurs-eval.md`
2. `docs/research/evidence/2026-12-21-panlingua-fleurs-eval.md`
3. `docs/research/evidence/2026-12-21-kokoro-voice-eval.md`
4. `docs/research/evidence/2026-12-21-piper-voice-eval.md`

## Validation
- Evidence files now have proper formatting per check-evidence.mjs requirements
- Site build should now pass with `node scripts/build-site.mjs --check`
- Swift tests continue to pass (caption-core: 1336 tests passing)

## Why This Happened
The initial implementation created evidence files matching the content structure described in evidence-log.md, but didn't match the exact format validated by the checker script. The correct format was shown in:
- Existing numbered entries (E01-E29) like `E11-engine-accuracy-test-on-all-of-edacc...md`
- Test file `scripts/check-evidence.test.mjs` which demonstrates the required format
