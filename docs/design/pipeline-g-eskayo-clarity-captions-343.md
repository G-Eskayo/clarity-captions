## North-star fit

- **Reuses before adding anything new:**
  - `scripts/engine-eval/edacc_eval/fleurs.py` (`LANGUAGES` dict, `build_fleurs_shards`) for the FLEURS audio + reference language labels — this dict already *is* "our caption languages" (it aggregates the Parakeet set, Hebrew/Vietnamese, the 19 gap languages, and wave 4), so there is no new language list to invent.
  - `scripts/engine-eval/edacc_eval/wer.py`'s `bootstrap_ci` shape, generalized from error/word counts to hit/miss counts, instead of writing a new confidence-interval routine.
  - `Packages/EarSpike` — the existing Mac tool/package that already measures `AVSpeechSynthesizer` (`SynthLag.render`/`.speak`, `Voices.table`/`.best`, `AudioFiles.write`/`.writeM4A`, `SampleLines`) for exactly "size and speed" of a voice. This is the direct precedent for the Voice half of the ticket; building a separate tool would duplicate it.
  - The `docs/perf/<topic>-comparison.md` + `docs/perf/<topic>-design.md` + `docs/research/evidence/YYYY-MM-DD-<slug>.md` reporting convention used by #330/#334/#335, and the same ship-rule framing ("Part of", not "Closes", when a criterion isn't fully met, as #335 did).
  - `translation_eval/`'s package shape (`cli.py`, `report.py`, a `languages.py`-style table) as the template for a new `langid_eval/` package.
- **Simplest sufficient approach:** this is a *measurement* ticket like #318/#330/#334/#335, not a shipping-feature one. `docs/design/cross-device-backend.md` §3.2 marks `LanguageID` and `Voice` as engine contracts "(later)", and both acceptance criteria ask only for a comparison table and a listening set — not routing, not a pack, not an app change. So the plan below produces data and a report, and does **not** touch `CaptionCore`'s engine contracts, `Apps/Spike`, or `Android/`. If the ticket intended more, that's a scope question, but nothing in the acceptance criteria or the design doc supports it, so I'm treating "(later)" as still later.
- **Where it spends/saves:** runs once on the Mac mini (already-owned hardware, north star 5), fetches a few small (tens of MB) open models into a research venv the same way every prior language ticket has — no shipped-app cost (0 MB, 0 ms, no new dependency or network path in `Apps/Spike`/`Android/`), no server of our own.
- **Phone-OS direction:** groundwork for an Android-capable `LanguageID`/`Voice` contract (ADR 0032/0033) without yet paying the integration cost.
- **User capability:** no user-facing change in this ticket. The voice side is explicitly a human-judgment step ("a short listening set... for the owner") — correctly left to the owner's ears, not automated away.
- **Noise in the ticket's one comment:** the existing retry-after comment ("MeasureError" from `fetch-diarizer-models.sh`) is about Sortformer diarizer models, unrelated to language ID or TTS. I'm treating it as unrelated/misattributed queue output, not feedback on this ticket's design — there's nothing in it to correct for.

## Tests to write first

New `scripts/engine-eval/tests/test_langid_eval.py` and `test_voice_compare.py`, pytest, following the existing style (`test_fleurs.py`, `test_normalize_languages.py`). No "How we'll try to break it" section exists on this ticket, so these are derived from the general misuse checklist:

1. **Happy path first** — a handful of correct/incorrect predictions score the expected pooled accuracy (baseline before edge cases matter).
2. **Malformed input, a person's mistake** — a hand-edited manifest with a duplicate `clip_id` raises, mirroring `fleurs.read_tsv`'s existing duplicate guard.
3. **Empty input** — a language with zero clips (an earlier fetch step produced nothing) raises/flags instead of silently reporting `NaN` or `0%`/`100%` as if it were a real score.
4. **Dependency returns bad output** — the language-ID model returns a code outside our caption-language set (e.g. labels Hebrew as Yiddish): scored as a miss, never silently dropped from the denominator.
5. **Tiny/edge-size input** — bootstrap CI over a single language group (`k=1`) doesn't crash, returns a degenerate but valid interval, same shape as `wer.bootstrap_ci`.
6. **Licence rule enforced in code, not memory** — a candidate tagged non-commercial/share-alike (e.g. CC-BY-NC, matching the gipformer precedent in evidence `2026-12-18-gipformer-licence-switched-to-non-commercial.md`) is excluded from the "can ship" table automatically, never silently chosen as best, encoding ADR 0007's $4.99-paid-app constraint.
7. **Each dependency failing** — a TTS candidate with no voice for a requested language records "not available" for that row, not a crash and not a silently-skipped row.
8. **Bad/huge malformed input** — an empty string and a pathologically long sample line are both handled without hanging or crashing the batch.
9. **Misuse: undercounted size** — "model size" sums every file the engine needs (weights + vocoder/config), not just the largest file.
10. **Stale state** — rerunning after a model file's sha256 changes recomputes rather than reusing a stale cached measurement (the resumable-driver pattern already used elsewhere in `scripts/engine-eval`).

## Decisions
<!-- marvin:decisions -->
### piper-paid-voices: The ticket names "commercially licensed Piper voices" as an option. Spend money on a paid Piper voice to include it in this comparison?
- [ ] Yes, license one representative voice now so the comparison includes it
- [x] No, measure free/Apache-licensed open TTS only (Kokoro, Piper's free voices) first; revisit paid voices only if nothing free clears the bar
- [ ] Not now — skip Voice measurement entirely this round, language ID only

## Task List

1. `scripts/engine-eval/langid_eval/` package: `candidates.py` (model table: HF repo, licence, language coverage — excludes non-commercial licences per Decision above's logic), `score.py` (accuracy + bootstrap CI, reusing `wer.bootstrap_ci`'s shape), `cli.py`, `report.py`.
2. Tests 1–6 above, against `langid_eval`, written before the scorer's real logic.
3. Fetch/run each surviving open language-ID candidate against the FLEURS shards from `edacc_eval.fleurs.build_fleurs_shards` for every language in `LANGUAGES`; record accuracy, on-disk size, wall-clock latency on the Mac mini.
4. `docs/perf/language-id-comparison.md` (results table) + `docs/perf/language-id-design.md` (method) + one evidence entry per licence call.
5. Extend `Packages/EarSpike`: add a `voice-compare` command (or sibling Python tool for the non-Apple engines) that renders the same `SampleLines` text through `AVSpeechSynthesizer` (existing `SynthLag`/`Voices`) and through each surviving open-TTS candidate, writing one short clip per language per engine via `AudioFiles.write`/`.writeM4A`.
6. Tests 7–10 above, against the voice-compare harness, written before wiring in the real TTS candidates.
7. Run voice-compare for every caption language that has a voice in at least one candidate; record size and speed next to the clips.
8. `docs/perf/voice-comparison.md` (size/speed table, links to the listening clips via `marvin-show`) + an evidence entry.
9. PR: state plainly which criteria are met vs open for follow-up (no routing change, no UI change — no screenshots needed), carrying the Decision above for the owner's buttons if still open.