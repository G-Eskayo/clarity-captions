## North-star fit

- **Reuses before adding anything new:**
  - `scripts/speech-locales/probe.swift` (header-comment style, standalone-file pattern: `swift scripts/<dir>/<name>.swift`, reads only Apple's own API, no network/microphone) — the exact shape for a new Swift driver that calls `SNClassifySoundRequest(classifierIdentifier: .version1)` on audio files. Unlike speaker labels (#160, PR #294), there is no Core-ML-vs-ONNX "port" question here: the driver calls the *same* production API `SoundLabeler.swift` uses, so there's no port-fidelity risk to measure.
  - `SoundLabelKind.init?(classifierIdentifier:)` and the `0.65` threshold in `Packages/CaptionCore/Sources/CaptionCore/SoundLabel.swift` — the Apple-identifier→Seal-label mapping and the confidence operating point this ADR 0016 already settled, applied identically to both classifiers so the comparison isn't biased by different thresholds.
  - `scripts/engine-eval/chime6-cut.py` + `speaker_eval/chime6.py`'s window list — reused as-is to get the "at least an hour of plain conversation" false-alarm set, instead of sourcing new speech audio. CHiME-6 is already vetted and in use for #160/#271.
  - `scripts/engine-eval/box-speakers.sh` / `box-speakers-score.sh` + `speaker_eval/` package shape (driver script → Python scoring package → `docs/perf/*.md` + two evidence entries, one for licence, one for the scoreboard) — PR #294's structure, reused wholesale for a `sound_eval` package and `box-sound-labels.sh`/`box-sound-labels-score.sh`.
- **Simplest sufficient approach:** no CaptionCore types, no app code, no new abstractions — one Swift file (Apple), one Python package (YAMNet + scoring, mirroring `speaker_eval`), two shell drivers, two evidence entries, one perf doc. Same shape as the sibling ticket that already shipped.
- **Resources:** runs once on this Mac (Swift needs macOS; YAMNet's TFLite model is small, CPU-only). No Xcode/simulator involvement — this ticket touches no `Apps/Spike` or `Packages/CaptionCore` files, so the ios-app playbook's App build / Look proof stages don't apply. (This is likely why the first automated attempt crashed on a missing iOS 26.5 simulator platform: that stage shouldn't run for a docs/scripts-only change. Flagging so it isn't mis-routed again — I cannot fix pipeline routing myself.)
- **Phone-OS / universal direction:** directly answers whether Android Seal can share one sound-label engine instead of needing a second platform-specific one — north star 2 and 5.
- **User capability:** no end-user-visible change; this produces the evidence behind a future build decision, nothing more.
- **Time/space complexity:** per-clip classification is O(clip duration) for both engines (fixed-size sliding window, no quadratic cost). Hit-rate/false-alarm scoring is O(N) in clip count; confidence intervals (Wilson, since these are independent per-clip pass/fail outcomes, not frame-level like DER) are O(N) as well — no bootstrap needed here, simpler than #160's frame-level DER stats.
- `swift test --package-path Packages/CaptionCore` is run only as an unchanged-smoke-check (no CaptionCore edits are planned); it is expected to stay green because nothing in it changes.

## Decisions

<!-- marvin:decisions -->
### clip-source: Where do the 5 event clips (laughter, applause, doorbell, phone ringing, knock) come from, given the ticket's own warning that AudioSet clips flatter YAMNet?
- [ ] FSD50K (Freesound-sourced audio, reuses AudioSet's label *names* but different underlying recordings than AudioSet itself), filtered to CC0/CC BY-licensed clips only (CC BY-NC excluded per ADR 0026's licence rule) — my default recommendation: no AudioSet audio overlap, clear per-clip licence metadata already in the dataset's CSVs, fastest to assemble with real counts per label
- [ ] Hand-picked Freesound.org clips per label, CC0/CC BY only, searched directly rather than through FSD50K's curation — slower (manual vetting per clip) but zero reliance on FSD50K's own label-cleaning choices
- [ ] AudioSet's own eval-split clips, used anyway but explicitly disclosed as "overlaps YAMNet's training distribution" per the ticket's own fallback ("use clips from elsewhere or **say which ones overlap**") — fastest, but the resulting YAMNet numbers must be read as an upper bound, not a fair comparison

## Tests (written first)

Mirrors `speaker_eval`'s split between pure-Python logic and real-engine drivers — the pure logic gets unit tests in `scripts/engine-eval/tests/test_sound_eval.py`; the two drivers (Swift/Apple, Python/YAMNet) are exercised for real on the clip set itself, not mocked, so neither engine's actual behavior is hidden by a stub. One test per ticket case, plus the misuse cases the ticket's list didn't spell out:

1. **AudioSet-overlap bias** (ticket): manifest validation flags/rejects any clip whose `source` field marks it AudioSet-derived unless an explicit `disclose_overlap=True` flag is set — test both the silent-rejection and the explicit-disclosure paths.
2. **Thin hit-rate** (ticket): the scoring function returns `(hits, total, rate, CI)`, never a bare rate; test that it raises/warns when `total` is below a stated minimum (e.g. 5 clips) instead of printing a number.
3. **Laughter-inside-speech** (ticket): one test with a pure laughter clip and one with a speech clip that contains laughter, scored through the same rule for both engines — assert the rule (defined once, in `sound_eval/labels.py`) buckets them differently and consistently, not per-engine.
4. **Threshold/window parity** (ticket): the comparison CLI takes one shared `--threshold`/`--window`/`--hop` config and passes the identical values into both the Apple-runner invocation and the YAMNet-runner invocation; test fails if the two runners are ever given different values (a config-mismatch guard, not just equal defaults).
5. **Bad/empty/huge/malformed input:** zero-length clip, a clip shorter than one classification window, a non-WAV/corrupt file, and a multi-hour clip — test that the manifest loader and both runners surface a clear error per case rather than a silent zero-score or a crash.
6. **Each dependency failing:** `SNClassifySoundRequest` init throwing (simulate via an unsupported classifier identifier) and the YAMNet TFLite interpreter failing to load (missing/corrupt model file, wrong input tensor shape) — both must exit non-zero with a clear message, not report "no sound heard".
7. **Repeats:** run every clip through each engine twice; test that per-clip results are identical, and that the scorer flags a mismatch if a rerun disagrees with itself (same check PR #294 did for speaker labels).
8. **Wrong machine:** the Swift driver run in an environment without `SoundAnalysis` available must fail loudly and immediately, not hang; test the error path when the request constructor throws.
9. **Stale state:** re-running the clip-fetch/cut step with clips already on disk must not re-download or double-count them — reuses and tests `chime6-cut.py`'s existing "already cut are skipped" idempotency, and the same idempotency added to the new FSD50K/Freesound fetch step.
10. **A person's mistakes:** CLI misuse (missing manifest path, wrong argument order, a manifest entry pointing at a nonexistent file) each produce a clear error, not a stack trace or a wrong silent score.
11. **Licence gate before any model file is added** (AC1): the model-download step refuses to run unless a licence-recorded marker (written only after the licence evidence entry is drafted) exists, and refuses when the recorded licence is in a disallowed set (e.g. "CC BY-NC") — test both the missing-marker and the blocked-licence cases.
12. **Evidence format** (AC4): both new evidence files pass `node scripts/check-evidence.mjs` (five required fields, correct `YYYY-MM-DD-<slug>.md` naming) — covered by running the existing checker, not a new test.
13. **Counts, not just percentages, and CI correctness:** a worked-example test for the Wilson-interval function against a known hand-computed case, plus the small-N warning from #2 at the statistics-module level.

## Task List

1. Draft the two evidence entries in order: `docs/research/evidence/YYYY-MM-DD-yamnet-licence.md` first (confirms Apache 2.0 or whatever the model source actually states, resolving E17's "unverified"), recorded before step 4 touches any model file.
2. Resolve the clip-source Decision above (or take the default if unanswered) and write `sound_eval/manifest.py`'s clip manifest for the 5 Seal labels, each clip tagged with source, licence, and AudioSet-overlap flag.
3. Reuse `chime6-cut.py` to cut ≥1 hour of CHiME-6 conversational audio as the false-alarm set; no new speech sourcing needed.
4. Add the licence-gate check (test #11) to `scripts/engine-eval/box-sound-labels.sh`, then fetch the YAMNet TFLite model only after the gate passes.
5. Write `scripts/sound-labels/apple-classify.swift` (mirrors `probe.swift`): runs `SNClassifySoundRequest(.version1)` via `SNAudioFileAnalyzer` over each manifest clip, emits per-clip classifications + confidences as JSON.
6. Write `scripts/engine-eval/sound_eval/`: `labels.py` (Apple-identifier↔Seal-label and AudioSet-mid↔Seal-label maps, reused from `SoundLabel.swift`'s literal strings), `yamnet_runner.py` (TFLite inference, shared window/hop config), `threshold.py` (shared 0.65-threshold pass/fail), `score.py` (hit rate per label with counts + Wilson CI, false alarms per hour from the CHiME-6 set), `report.py`, `cli.py`.
7. Write `scripts/engine-eval/tests/test_sound_eval.py` covering cases 1–4, 10, 13 (the pure-logic cases); run the real drivers (not mocked) for cases 5–9, 11 against small deliberately-bad fixtures.
8. Write `scripts/engine-eval/box-sound-labels.sh` (fetch + cut + run both engines) and `box-sound-labels-score.sh` (score + write report), mirroring the `box-speakers*.sh` pair.
9. Run the full pipeline on this box; commit the raw per-engine JSON results plus `docs/perf/sound-labels-yamnet-vs-apple.md` (AudioSet-to-Seal mapping, hit rate per label with counts, false alarms per hour, any Seal label YAMNet can't produce called out).
10. Draft the second evidence entry (`YYYY-MM-DD-sound-labels-yamnet-vs-apple.md`) stating which classifier an Android build should use, run `node scripts/check-evidence.mjs`, and run `swift test --package-path Packages/CaptionCore` as the unchanged-smoke-check.
11. Open the PR as "Part of #161" (final choice of Android engine stays Gil's, like #160), with `--comment`-free prose stating plainly: no app/UI change, no screenshots needed, no audio committed to the repo (only result JSON + the report), and that `swift test`/the app build were not expected to change.
## Changed while finishing (2026-12-20)

The first version only had placeholder clips and steps that scored nothing. It was rewritten and run: results in `docs/perf/sound-labels-yamnet-vs-apple.md`. False alarms use AMI meetings instead of CHiME-6, because AMI marks every laugh.
