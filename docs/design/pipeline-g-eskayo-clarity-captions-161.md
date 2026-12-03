## North-star fit

- **Reuses before adding anything new:**
  - The `engine-eval` CLI's existing subcommand pattern (`Packages/EngineEval/Sources/engine-eval/main.swift`: `run`, `latency`, `memory`, `speakers`) — I add one more verb, `sounds`, to the same binary rather than a new executable target.
  - `SoundLabelKind.init(classifierIdentifier:)` and the five-label taxonomy already defined in `Packages/CaptionCore/Sources/CaptionCore/SoundLabel.swift` — the AudioSet-to-Seal mapping this ticket asks for is mostly this existing mapping, not a new one, since Apple's `.version1` identifiers (`laughter`, `applause`, `doorbell`, `telephone_bell_ringing`, `knock`) are themselves AudioSet class names.
  - The same `SNClassifySoundRequest(.version1)` + `SNAudioStreamAnalyzer` setup `SoundLabeler.swift` already uses — the new Apple-engine runner is a file-fed twin of it, not a new design.
  - EdAcc (already downloaded, already licence-checked at evidence E9, CC BY-SA) for the "at least an hour of plain conversation" requirement — zero new licensing or download work, and its `<laugh>` transcript tags double as ground truth for the laughter-in-speech case the ticket flags.
  - `car_call`'s self-contained single-comparison directory shape (`README.md` + `build.py`/`run.sh` + `score.py`, cache-and-delete, no corpus sharding) rather than the heavier EdAcc/FLEURS sharded-driver machinery — this test's audio is small (an hour of speech plus a few dozen short clips), so the lighter pattern is the sufficient one.
- **Simplest sufficient approach:** one new CLI verb on an existing tool binary, one new small Python package beside its siblings in `scripts/engine-eval/`, no new SwiftPM dependency, no change to `CaptionCore` or the app. Nothing here ships to the phone.
- **Resources:** runs once on a Mac, on a small amount of audio (no multi-hour sharded corpus, no model bundled into the app). The only new network/storage use is this offline research tooling, consistent with every prior `[E]` ticket (#145, #158, #160) — never the shipping app (ADR 0007 untouched).
- **Phone-OS / capability:** this produces the checked evidence #259 (the actual Android sound-labels plan) needs before it's written (ADR 0026); it doesn't itself change what ships. It leaves the eventual engine choice to a human-reviewed evidence entry, not an automated switch — "research before build."

No owner decision is needed to start: the methodology choices below (clip sourcing, the windowing mismatch, the laughter-in-speech rule) are resolved in the plan itself with stated reasoning, not left open.

## Key methodology calls (stated up front, not silent)

1. **Licence-first, ADR 0026 §4:** confirm YAMNet's model licence before downloading anything. Record it as a go/no-go evidence entry; if it's not an allowed licence (CC BY-NC is explicitly out), stop and report that rather than proceeding.
2. **Clip sourcing avoids AudioSet overlap:** label clips (laughter, applause, doorbell, phone ringing, knock) come from Freesound.org, filtered to **CC0 or CC BY only** (ADR 0026 §4 rules out CC BY-NC, so ESC-50 — which is CC BY-NC per clip — is not used). Freesound draws from independent uploaders, not AudioSet's YouTube-sourced training clips, which directly answers the ticket's first break-it item; each clip's URL and licence is recorded in the manifest and the evidence entry. Target at least ~10 clips per label so hit rate is reported as counts, not bare percentages (break-it item 2).
3. **False alarms come from EdAcc, not synthetic silence:** at least 1 hour of EdAcc conversational audio, reused as-is. Its inline `<laugh>` tags give ground truth for genuine laughter. **Laughter rule (break-it item 3):** a `laughter` event is a *hit* if its window falls within a stated tolerance (±2 s, EdAcc's segment-level granularity) of a real `<laugh>` tag; a `laughter` event outside that tolerance, or any firing of the other four labels at all, is a *false alarm*. This is written down before scoring, not decided after seeing results.
4. **Windowing (break-it item 4):** YAMNet's released graph has a fixed 0.96 s window / 0.48 s hop, not reconfigurable. Apple's `.version1` internal window is undocumented and not under our control. Rather than silently compare mismatched windows, the harness scores at **per-clip** granularity ("did the label clear the threshold anywhere in the clip") and reports each engine's actual window/hop in the doc, so the mismatch is visible, not hidden. The one setting that *is* shared and controlled is the **confidence threshold: 0.65**, the same constant `SoundLabelDetector` already uses in `CaptionCore`.

## Tests to write first

Swift (`Packages/EngineEval`, pure/no-framework-call tests, EngineEvalKitTests or a new `SoundsKitTests`):
1. `SoundClassificationEvent` Codable round-trip.
2. Wrapper drops identifiers `SoundLabelKind.init(classifierIdentifier:)` returns nil for (reuses `CaptionCore`'s existing mapping/tests — not re-tested here, just confirmed it's filtered).

Python (`scripts/engine-eval/tests/test_sound_labels.py`), one per ticket break-it item plus misuse:
3. A label with only 1–2 clips renders as counts (`n/N`) alongside the percentage, and is flagged "low evidence" below a minimum count.
4. A `laughter` event inside the ±2 s tolerance of a ground-truth `<laugh>` tag is **not** a false alarm; one outside it **is**; exact boundary case at the tolerance edge.
5. The same threshold constant is applied identically to both engines' raw confidence values; the report always prints each engine's actual window/hop (fails loudly if either engine's output is missing that metadata).
6. Empty results file → zero hits, zero false alarms, no crash/divide-by-zero.
7. A malformed/corrupt JSONL line is skipped and counted, not fatal (same pattern as `ResultStore`'s corrupt-line handling).
8. A manifest clip with zero duration is excluded with an explicit message, not a divide-by-zero in false-alarms-per-hour.
9. Apple classifier failing on one clip (bad/unreadable WAV, `SNClassifySoundRequest` init throwing) is recorded as a per-clip error and the run continues to the next clip, not a crash (mirrors `ShardRunner`'s per-clip try/catch).
10. YAMNet model file missing or corrupt raises a clear error before any scoring, not a silent all-zero result.
11. Re-running the same clip through an engine twice gives identical events; the scorer's dedup-by-(clip, engine) logic doesn't double-count a rerun's duplicate lines.
12. Unreadable audio file (permissions) produces a clean per-clip error from the Swift CLI, not a crash.
13. A manifest clip with no matching result line is reported as "missing," never silently dropped from the table (mirrors `car_call`'s `collect`/`missing` reporting).
14. Threshold outside `[0, 1]` (e.g. `-1`, `2.0`) raises a clear validation error.
15. A clip_id typo'd between manifest and results produces an explicit "unknown clip" warning, not a silent skip.
16. A manifest/build-time check that no clip's recorded source is AudioSet/YouTube-derived (guards against item 1 by construction, not just by sourcing discipline).

## Task List

1. Research and record YAMNet's model licence (TF Hub / LiteRT model card) before downloading anything; write that finding into the evidence entry as a go/no-go gate.
2. Build the clip set in `scripts/engine-eval/sound_labels/` (`README.md`, `build.py`): Freesound CC0/CC-BY clips per label (≥10 each, URL + licence recorded) plus ≥1 hour of EdAcc audio with its `<laugh>` tag timings carried into `manifest.jsonl`. Cache under `~/Library/Caches/seal-sound-labels/set`; never commit audio.
3. Add the Apple-engine runner: `Sounds.swift` in `Packages/EngineEval/Sources/EngineEvalEngines` (reuses `SoundLabelKind.init(classifierIdentifier:)` from `CaptionCore`, the same `SNClassifySoundRequest(.version1)` wiring as `SoundLabeler.swift`) and a `sounds` subcommand in `engine-eval`'s `main.swift`, emitting one JSONL event per classification window.
4. Add the YAMNet runner: `scripts/engine-eval/sound_labels/yamnet.py`, running the licence-confirmed `.tflite` model via the LiteRT task library over the same manifest, emitting the same event JSON shape.
5. Add the scorer: `scripts/engine-eval/sound_labels/score.py` — per-label hit counts/rates, false-alarm rate per hour of conversation (with the laughter-in-speech rule), 95% CIs, markdown + JSON output, a stated recommendation rule.
6. Write the tests listed above, before any real run.
7. Run `scripts/engine-eval/sound_labels/run.sh`; produce `docs/perf/sound-labels-yamnet-vs-apple.md` plus raw `.json` result files.
8. Write the AudioSet-to-Seal mapping explicitly into the report, naming any Seal label YAMNet's 521 classes can't produce.
9. Write `docs/research/evidence/2026-12-02-sound-labels-yamnet-vs-apple.md` (licence, headline finding, which classifier an Android build should use); verify with `node scripts/check-evidence.mjs`.
10. Delete the cached clip set (`rm -rf ~/Library/Caches/seal-sound-labels`) once results are saved.
11. Run `swift test --package-path Packages/EngineEval` and `python -m pytest scripts/engine-eval/tests/test_sound_labels.py`; `swift test --package-path Packages/CaptionCore` is unaffected since no `CaptionCore` file changes (confirms the "research only" scope holds).