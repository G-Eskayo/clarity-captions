## North-star fit

- **Reuses:** the exact pattern already live in this repo for turning wave-screen decisions into child work — `#317` ("Languages plan... runs #236 to the end") tracks a checklist of child tickets filed from each wave's results, and `#331` ("Greek: beat Apple's engine... final sigma, the myned-ai fine-tune, then our own") is the existing single-language "beat-it" ticket template. Nothing new needs inventing: file child tickets in that same shape, add them to `#317`'s checklist, and reply on PR #352 with the `<!-- marvin:decisions-addressed -->` marker the ticket pipeline already scans for (`lib/owner_decisions.py`).
- **Simplest sufficient approach:** none of the chosen options (build the Hindi pack, screen five more Indic languages, ship an Africa pack, four beat-Apple screens) can actually be executed inside this one PR — they need model downloads, GPU/Mini conversion runs and multi-hour FLEURS/IndicVoices/LOTUSDIS scoring that this headless worktree can't run. The PR body itself anticipates this ("if the work belongs in a new PR, link PR #352 from it"). So "carrying out the chosen options" here means: file the follow-on tickets in the owner's explicit order, fix the one small thing that *is* in scope (the now-resolved share-alike licence note, still open text in `docs/perf/wave4-screen.md` on PR #352's own branch), and close the loop with a PR reply — not attempt the ML engineering itself.
- **Where it saves/spends:** spends a small, bounded amount of ticket-filing and one doc edit; explicitly avoids the much larger spend of trying (and likely failing or fabricating) model conversions/benchmarks with no GPU, no model downloads and no Mini access from this worktree.
- **Capability, not passivity:** turns the owner's one decisions comment into trackable, assignable work (so nothing he approved silently disappears) and surfaces the two real open questions (Omnilingual v1 vs v2 for the one Africa pack; what "clears the bar" means for the Indic five, which have no Apple baseline) instead of guessing silently.
- **Correction to the ticket's own framing:** the ticket's "Earlier answers to the same question" list cites `docs/life-of-a-ticket.md`, two `instance/docs/plans/...` files and three `~/.claude/projects/.../memory/*.md` files. **None of these six paths exist in this repo** (`git ls-files` has no `instance/` directory and no `docs/life-of-a-ticket.md`); they belong to the separate MARVIN "instance" repo and to global memory. A PR on `clarity-captions` cannot amend them. I checked all six anyway (three are reachable as memory files) and found: `project-marvin-everywhere-build.md`'s "#317" is a **different repo's PR #317** (a MARVIN launcher-chain PR), a false-positive citation match, not this repo's `#317` — no amendment needed. `project-seal-best-engine-per-scenario.md` and `project-seal-own-language-packs.md` only *record that `#317/#322/#323` were filed*, they don't restate an answer the new decisions supersede — no amendment needed either. This goes in the PR reply as "kept, not amended — see why" rather than silently skipping the criterion.
- **Pre-existing gap surfaced, not fixed here:** every doc on this thread (`docs/perf/wave4-screen.md`, the evidence file, PR #352's own body) cites "**ADR 0032**" as the settled "beat Apple everywhere" rule, but no such file exists under `docs/adr/` (it jumps `0031 → 0034`). It's drafted on PR **#328** (Step 0 of `#317`'s plan), which is still a **DRAFT blocked on code-review must-fix findings**. I'm not fixing #328 under this ticket — it's out of scope for "act on PR #352's decisions" — but it belongs in the reply as a flagged dependency, since every new child ticket I file will keep citing an ADR number that isn't actually merged yet.

## Tests (no CaptionCore/app code changes in this ticket's scope — process checks stand in)

This ticket touches no Swift code, so there is no XCTest surface to add to. The ticket's own "How we'll try to break it" gives two cases, which I verified now rather than deferring to execution time, plus misuse cases that section didn't cover:

1. **"The notes contradict a chosen option"** — checked: PR #352's body prose, the machine-readable `marvin-decisions` JSON block, and the separate follow-up ordering comment all agree (Hindi/indic/africa/next-beat-apple all chosen "yes"/first option; the ordering comment only reorders, it doesn't reverse any choice; share-alike resolved "yes" in a third, later comment). No contradiction found — will re-check at execution time since time will have passed.
2. **"The PR changed since the decisions"** — the decisions comment is timestamped `2026-12-19T19:36:59Z`; before acting, re-diff `origin/engine/323-wave4-screen` against that timestamp (the PR branch currently matches what the decisions describe: 10 files, +2007/-0, all research/eval/docs).
3. **Duplicate-ticket misuse** — searched open issues by title keywords (Hindi, "beat Apple") before drafting new titles; found `#322`, `#323`, `#331` as related-but-distinct, no exact duplicates of the 10 planned tickets. Re-run the same search immediately before filing for real, in case another session filed one concurrently.
4. **Cross-repo/number-collision misuse** — the ADR-0032 and the memory-file "#317" cases above are exactly this failure mode; mitigated by checking repo context (`git ls-files`, `gh issue view <N> --repo G-Eskayo/clarity-captions`) before treating any bare "#N" as this repo's issue.
5. **Race on the reply itself** — before posting, re-fetch `gh pr view 352 --repo G-Eskayo/clarity-captions --comments` to confirm no `<!-- marvin:decisions-addressed -->` reply exists yet (avoid double-reply / double-filing if another agent acted on this ticket concurrently).
6. **Wrong-branch misuse** — the only content edit (the licence-key note) must land on `engine/323-wave4-screen`, not on this ticket's own `pipeline/g-eskayo/clarity-captions#359` branch (confirmed: this worktree is based on `main` at `a08434d` and does not contain that branch's commits), so it needs its own checkout/worktree, never a commit here.
7. **Stale-threshold misuse** — the Indic-five and Africa-pack decisions reference a numeric "bar" without a stated number; filing a ticket that silently invents one would be guessing, so it's raised as a Decision instead (below).

## Decisions

Two genuine open questions surfaced by the decisions themselves, which the owner hasn't actually answered yet — carried to the PR reply as a Decisions block rather than guessed:

<!-- marvin:decisions -->
### africa-version: The one Africa pack needs one Omnilingual version, but v2 beats v1 everywhere except Amharic (v1 37.5% vs v2 51.0% WER) — which version ships?
- [ ] v2 (best overall; Amharic gets its own beat-it ticket to close the gap, consistent with "ours, only engine")
- [ ] v1 (keep Amharic's better score; the other 7 languages lose 0.3–2 points)
- [ ] Wait for a fine-tune or ensemble that doesn't force the trade-off

### indic-five-bar: The five remaining Indic languages have no Apple engine to beat — what "clears the bar" to become a pack?
- [ ] Same practical ceiling Hindi cleared relative to Apple's loss (~15% WER or better, matching IndicConformer-hi's showing)
- [ ] A fixed WER ceiling regardless of language (state one)
- [ ] Ship whichever IndicConformer variant screens best per language, no ceiling — Omnilingual is already the floor

## Task List

1. Re-verify PR #352 is unchanged since the decisions comment (`2026-12-19T19:36:59Z`) and that no `<!-- marvin:decisions-addressed -->` reply already exists.
2. Checkout/worktree `engine/323-wave4-screen`, edit `docs/perf/wave4-screen.md`'s licence key: change the "SA" row's "share-alike needs a call" to record the owner's "yes, CC BY-SA acceptable with attribution" (2026-12-19), commit referencing `#359` and `#352`, push.
3. File 10 child tickets via `gh issue create --repo G-Eskayo/clarity-captions`, each `Part of #323, Part of #317`, in the owner's stated order, reusing `#331`'s single-language template for the beat-it tickets and `#323`'s screen template for the multi-language ones:
   1. Hindi pack: convert IndicConformer-hi with the `#329` FastConformer→Core ML translator, 4-bit, ship matching Android ONNX, score on IndicVoices conversational before packing.
   2. Indic five screen: Punjabi, Marathi, Telugu, Tamil, Gujarati on FLEURS (same harness as `wave4.py`); pack whichever clear the bar from Decision `indic-five-bar`.
   3. Africa: one Omnilingual 300M pack (Core ML 4-bit + Android ONNX), labelled early per Decision `africa-version`; note the UI label text is a look change needing a mock-up and owner approval before it ships (owner gate).
   4. Yoruba beat-it (first, weakest: 55.2% WER / 30.9% tone-ignored) — after the Africa pack ships.
   5. Amharic beat-it (second: 37.5% WER on v1) — after the Africa pack ships and Decision `africa-version` is answered.
   6. Indonesian beat-it: add a word-level LM/lexicon to Omnilingual's sherpa-onnx CTC decoding (its CER already beats Apple's 5.0%; only WER lags).
   7. Turkish beat-it: fine-tune or shrink Nemotron 3.5 streaming (680 MB, 17.2% vs Apple's 13.3%); training runs on the box or laptop, not the Mini.
   8. Thai beat-it: score Typhoon ASR Edge (33M/38 MB, now licence-cleared) on FLEURS and LOTUSDIS against Apple's 5.5% CER.
   9. East Asia screen: Japanese/Korean/Mandarin/Cantonese against Apple's `SpeechTranscriber` (not `DictationTranscriber`), using the candidates already named in `wave4-screen.md`'s Asia table.
   10. Malay + Tagalog screen on FLEURS (owner's explicit addition: "get Tagalog in there as well").
4. Edit `#317`'s tracking issue (`gh issue edit 317` / a comment) to add all 10 new tickets to its checklist under the right wave headings, per its own acceptance criterion ("every child ticket... filed, linked here").
5. Post the PR #352 reply carrying `<!-- marvin:decisions-addressed -->`: list the 10 ticket numbers filed (once step 3 runs), the ordering followed, the licence-key commit, the three memory-file "kept, not amended" findings with reasons, the `docs/life-of-a-ticket.md` / `instance/docs/plans/*` paths flagged as out of this repo's reach, the ADR-0032/PR-#328 draft dependency flagged, the two carried-over Decisions (`africa-version`, `indic-five-bar`), and confirm screenshots: "N/A — no UI change" (same as PR #352 itself).