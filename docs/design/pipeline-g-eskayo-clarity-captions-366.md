Now I have full picture of the existing patterns. Time to write the plan.

## North-star fit

**Reuses before adding anything new:** every execution-layer piece already generalizes across zipformer languages without changes — `ZipformerBackend`/`ZipformerDecoder`/`CoreMLZipformer` (`Packages/CaptionCore/Sources/CaptionCore/ZipformerBackend.swift`) load tokens and weights from whatever pack folder they're given; `ModelPacks`/`LanguagePack` (`ModelPacks.swift`, `LanguagePack.swift`) verify and install any pack by its manifest; `zipformer_coreml.convert`/`decode`/`pack.py`, `edacc_eval.sherpa_run.make_streaming_transcriber`, and `edacc_eval.extra_sets` already ran the TalTech model successfully for #332 (`docs/perf/apple-less-languages.md`). The only places that name a language are small, explicit tables already shaped for this: `CaptionCore/Sources/CaptionCore/EngineFallbackPolicy.swift`'s `SealModel` enum/`forLanguage`, `CaptionEngineRouting.appleCaptionsLive`, `ModelPackID.all`, `zipformer_coreml/report.py`'s `HEBREW`/`VIETNAMESE` `Profile`s, and `ThirdPartyNotice.swift`/`NOTICE.md`. Vietnamese's `gipformer`-through-Core-ML work (PR #334, closed for a licence switch) and the Hebrew path (`hebrew-driver.sh`, `zipformer-coreml-driver.sh`, `docs/perf/hebrew-coreml-design.md`) are the templates to copy, not redesign.

**Simplest sufficient approach:** TalTech's export is already a *streaming* zipformer like Hebrew's (not an offline one like gipformer/VietASR), so none of Vietnamese's extra offline-decoder ONNX ops are needed — the Hebrew conversion path should apply directly. No new abstraction layer: extend the three small per-language tables above with one more entry each, the same way Vietnamese would have.

**Resources:** runs on the Mac mini (`claimed:mac-mini` label), reusing existing drivers and a 71 MB int8 model — far cheaper than training a new model. Core ML conversion and scoring are the only new compute; no network access or telemetry added to the shipped app.

**User capability:** a deaf user with an Estonian-speaking family gets accurate on-device captions where none exist today (Apple has no on-device Estonian at all) — this is a pure net-new capability, not automation replacing a human judgment.

## Research found during planning

- `docs/perf/apple-less-languages.md` and evidence `2026-12-19-open-engines-for-apple-less-languages.md` already hold the ticket's own quoted numbers — ticket #332's measurement is *this* repo state, already on `main`. The TalTech scores were produced with the existing streaming sherpa-onnx int8 path (`edacc_eval/sherpa_run.py::make_streaming_transcriber`) and `edacc_eval/extra_sets.py`.
- Vietnamese's own-engine work (ticket #319) shows the pattern but is **not yet wired into the Swift app** — PR #377 (merged) states "No app change and no UI... The Vietnamese pack still has the model it had before." So `SealModel`/`ModelPackID.all`/`CaptionEngineRouting.appleCaptionsLive` currently know only Hebrew. This ticket would be the **second** real case, which is enough to turn the one Hebrew-shaped `if` into a small table (mirroring how `parakeetLanguages`/`sealOnlyLocales` are already tables, not single cases).
- `zipformer_coreml/report.py`'s `Profile.apple`/`apple_name`/`apple_margin` fields assume a Dictation­Transcriber baseline. Estonian has none (Apple has zero on-device Estonian), so the comparison baseline is Parakeet, not Apple — the `Profile` fields need a generic rename (`baseline`/`baseline_name`) rather than a special case, since Estonian is the first `Profile` without an Apple row at all.
- No automated "was this test clip in training" checker exists anywhere in the repo — that's a manual research task (read TalTech's dataset/model card and any paper), consistent with how the evidence file for #332 already flagged licence provenance as "read second-hand, check at the source."
- No Android Kotlin app exists yet (`Android/` has no `.kt` files) — "Android" in scope here means only the ONNX/sherpa-onnx engine build and its score, per #317's standing rule ("every model we build must also run on Android... scored the same way"), not app UI work. #366's own "Done when" list doesn't restate this, but #317 is the still-open parent governing every child ticket, so it applies regardless.

## Tests (written first)

The ticket has no "How we'll try to break it" section, so these are derived from the north-stars' adversarial checklist against each surface this ticket touches:

**Python conversion/scoring (`scripts/engine-eval/`)**
1. `test_estonian_366.py::test_estonian_is_a_fleurs_language_with_apples_dictation_locale` — expect **no** Apple locale (Apple has none); asserts `edacc_eval.fleurs.LANGUAGES["et"]` exists and any code that assumes every FLEURS language has an Apple counterpart handles the missing case instead of crashing.
2. `test_estonian_streaming_export_is_recognised_as_online_not_offline` — feeds TalTech's config metadata through `zipformer_coreml.convert.is_offline`; a misclassification would silently route it through the wrong (offline/windowed) decoder.
3. `test_estonian_model_name_and_profile_do_not_collide_with_hebrew_or_vietnamese` — mirrors `test_model_names_keep_hebrews_and_give_vietnamese_its_own`.
4. `test_choose_build_with_no_apple_baseline_still_picks_a_pack` — a `Profile` with no Apple row (misuse: the existing `choose()`/`write()` code assumes an Apple cell exists); checks it doesn't crash or report a bogus Apple line when there is none.
5. `test_pack_not_recommended_when_coreml_build_loses_to_parakeet` — the "listed only if it still beats Parakeet" rule: a `choose()`/pack-writing call where Core ML's CER interval does **not** clear Parakeet's must refuse to write a pack (empty/no-op, not a crash), not just produce a worse number silently.
6. `test_pack_not_recommended_when_reference_missing` — same family as the existing Vietnamese test (`scores` missing the ONNX fp32 reference row) applied to the Estonian profile.
7. `test_sherpa_streaming_transcriber_handles_empty_and_silent_clips` — misuse case: a zero-length or all-silence WAV through `make_streaming_transcriber`; must return `""`, not raise.
8. `test_code_switched_estonian_english_clip_is_scored_not_crashed` — TalTech "also hears English"; a mixed-language reference/hypothesis must still align and score (reuses `docs/perf/face-to-face-code-switching.md`'s precedent for this kind of test), not throw in `mistakes()`/`align()`.
9. `test_malformed_onnx_config_fails_closed_not_silently` — a config.json missing `model_type`/`feature_dim` keys must raise a clear error in `convert.py`, not produce a corrupt/garbage Core ML build.
10. `test_pack_write_is_resumable_after_a_partial_run` — driver scripts (`*-driver.sh`) are resumable by convention (skip clips already in a result file); a test asserts `zipformer_coreml.run`/`pack.py` don't double-count or duplicate rows if re-run over partial output (repeats/wrong-order misuse case).

**Swift (`Packages/CaptionCore/Tests/CaptionCoreTests/`)**
11. `CaptionEnginePlanTests` — `SealModel.forLanguage(Locale(identifier: "et"))` returns the new Estonian case; old-code locale variants (e.g. a stale/legacy Estonian tag, mirroring the existing `"iw-IL"` Hebrew back-compat test) still resolve correctly.
12. `CaptionEnginePlanTests` — `CaptionEngineRouting.appleCaptionsLive(Locale(identifier: "et-EE"))` is `false` (no Apple fallback exists, same as Hebrew), checked against the existing `docs/research/apple-speech-locales-macos-26.5.1.json`-backed test so a future Apple OS update that *adds* Estonian is caught, not silently stale.
13. `ModelPacksTests` — `ModelPackID.forLanguage(Locale(identifier: "et"))` returns the Estonian pack id; `LanguagePack.verify` round-trips the Estonian pack's manifest (bad hash, missing file, path traversal — the pack's generic adversarial cases already exist in `LanguagePackTests`, this just confirms the new pack entry doesn't break them).
14. A wrong-permissions/stale-state case: pack present on disk but `pack.json` says `minAppBuild` newer than this build — `ModelPacks.install` must throw `.needsNewerApp`, not install (already generically tested; add the Estonian id to the parametrized cases if the existing tests are per-id rather than generic).
15. Concurrency: two callers requesting the Estonian pack install simultaneously share one download (`ModelPacksTests` likely already has a generic version of this — extend it to cover a second real pack id, not just Hebrew/Parakeet, to prove the sharing logic isn't accidentally keyed off something Hebrew-specific).

**A person's mistakes / stale state**
16. Someone picks Estonian as caption language, then loses network before the pack downloads: existing `CaptionLanguageSwitch.finished(.failed(...))` path, extended to assert it reports the Estonian pack's `DownloadProblem` correctly, not a generic Hebrew-only string anywhere.
17. Verify fails on an unrelated change — rerun `swift test --package-path Packages/CaptionCore` and the engine-eval pytest suite with only the Estonian table entries reverted; confirm the new tests fail (catches a test that silently always passes).

## Decisions

<!-- marvin:decisions -->
### contamination: TalTech's model card doesn't name its training corpora's overlap with our test sets. If research finds Common Voice (or FLEURS/VoxPopuli) clips were in TalTech's training data, what should this ticket do?
- [ ] Ship anyway, call out contaminated sets as "not independent" in the write-up and evidence entry, and lean on the sets that are clean
- [ ] Exclude any contaminated test set from the "still beats Parakeet" determination entirely, re-score and re-decide on the clean sets alone
- [ ] Hold the pack and ask for a held-out Estonian set before shipping

### build: Which Core ML build (precision/bit-width) ships in the Estonian pack?
- [ ] Follow the standing rule as-is: the smallest build whose CER interval overlaps the ONNX fp32 reference (`zipformer_coreml.report.choose`), filed with the actual sizes/scores once conversion finishes, same as PR #334/#377's pattern
- [ ] Wait for the owner's explicit choice once sizes and scores are in hand, posted on the results PR (not pre-decided here, since the real numbers don't exist yet)

## Task List

1. **Research (no code):** read the TalTech Estonian Speech Dataset's and the TV-broadcast training data's terms at the source (not second-hand); check whether FLEURS/Common Voice 22/VoxPopuli test clips used in `docs/perf/apple-less-languages.md` could have been in TalTech's training data. Record it as a new `docs/research/evidence/YYYY-MM-DD-<slug>.md` entry per `docs/research/evidence-log.md`'s format.
2. **Core ML conversion:** add a TalTech fetch step (pinned revision `7edbacc1`, mirroring `hebrew-driver.sh`'s `fetch` pattern) and an `estonian-driver.sh` (copy of `zipformer-coreml-driver.sh`'s shape) that converts the streaming export through `zipformer_coreml.convert`/`onnx_mil.py` (no new ops expected — it's a streaming export like Hebrew's, verified against `convert.is_offline`), builds fp32/int8/palettized variants, and scores them against the FLEURS/VoxPopuli/Common Voice shards `extra_sets.py` already built for #332.
3. **`zipformer_coreml/report.py`:** rename `Profile.apple`/`apple_name`/`apple_margin` to a generic `baseline`/`baseline_name`/`baseline_margin` (mechanical rename, Hebrew/Vietnamese profiles updated to match), then add an `ESTONIAN` profile with `baseline` pointed at Parakeet's result row (not Apple, since none exists) and `apple_margin=False` equivalent.
4. **Android build:** reuse `zipformer_coreml/int8.py`'s recipe (already proven on VietASR) to produce the Android ONNX int8 build, scored the same way via `edacc_eval.sherpa_run`, per #317's standing cross-platform rule.
5. **Shipped-path integration (Swift):**
   - `EngineFallbackPolicy.swift`: generalize `SealModel`/`SealModel.forLanguage` from the single Hebrew case to a small table (add Estonian as the second entry); generalize `CaptionEngineRouting.appleCaptionsLive`'s `code != .hebrew` check the same way (Apple has no on-device Estonian either).
   - `ModelPacks.swift`: add `ModelPackID.estonian` and include it in `.all`.
   - `ThirdPartyNotice.swift` and `NOTICE.md`: add TalTech's MIT credit entry, mirroring the Hebrew/ivrit.ai entries exactly.
6. **Pack:** run `zipformer_coreml/pack.py` against the chosen build to write `pack.json` and the `scripts/models/et-taltech-pal<N>.sha256` manifest — **only if** the chosen build's CER interval still beats Parakeet's (the `choose()` rule); if it doesn't, stop here and say so plainly rather than listing it.
7. **Shipped-path measurement:** write the P1–P4 check list for the owner's own devices (words in order and updating; first-Start time; ten minutes with no fallback or heat; no memory warning) in a new `docs/perf/estonian-coreml-design.md`, mirroring `hebrew-coreml-design.md`'s shape — say plainly that these (first-word time, memory, battery on a real phone) are untested by this agent and need the owner's device.
8. **Write-up:** `docs/perf/estonian-coreml-comparison.md` + `.json` (generated by `report.py`), and a second evidence entry recording the Core ML/Android results (distinct from step 1's training-data entry) per `evidence-log.md`.
9. **Tests:** all 17 tests listed above, written before their corresponding implementation step.
10. Run `swift test --package-path Packages/CaptionCore` and the full engine-eval pytest suite; note in the PR which parts (actual device battery/memory/first-word timing, actual Core ML compile/load on a real iPhone) could not be run in this environment.