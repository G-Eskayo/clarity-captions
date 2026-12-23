## North-star fit

**Existing code already satisfies this ticket — do not re-implement.** Branch `feat/337-hebrew-apple-hosted-pack` (PR #376, head `17be209f`) already delivers every item in #337's "What to build" and every acceptance criterion:

- Hebrew ships as an on-demand Apple-hosted pack (`speech-he-zipformer-pal4-v1`), nothing bundled — `scripts/models/packs/speech-he-zipformer-pal4-v1.pack.json`, `scripts/package-asset-packs.sh`, new `PacksExtension` target.
- App-side manager built on the existing `LanguagePack.swift` (reused directly, per #221) plus new `ModelPacks.swift` / `SpeechDownload.swift`: request, progress, sha256 verify, move into place, delete on language switch. Apple's engine captions while the pack is missing (ADR 0025 §2), matching the existing fallback pattern — no new fallback mechanism invented.
- iOS 26.0–26.3 compat handled via `pack.json` fallback for the Background Assets "is it on device" gap; Mac app keeps its bundled model (unchanged, outside App Store) — both per ADR 0029/0033 §4.
- GitHub Release from #298/#310 untouched, still the cold-store backup only.
- Owner steps (App Group/extension registration, ASC asset-pack upload, archive/upload, on-phone verification, App Review submission) are listed in the PR body with a link to `docs/beta/asset-packs.md`.
- Screenshots (light/dark × list/downloading/offline) are pinned to the PR.
- Both Decisions (`offline-words`, `low-disk-words`) are already answered (checked) in the PR body — nothing open for the owner to click.
- Tests: `LanguagePackTests.swift` and the new `ModelPacksTests.swift` cover exactly the adversarial set the ticket asks for — no network, low/unknown disk, cancelled download, corrupt/partial pack (including repeated corruption), manifest mismatches (missing, wrong pack, too-new app), path traversal/absolute-path rejection, unknown engine, update detection, and removal freeing space. `AppStoreRecordTests` was extended to guard the new extension's bundle ID. 1,250 XCTest + 62 swift-testing tests pass.
- CI on that branch is currently **green on all four checks** (App builds (iOS Simulator), CaptionCore unit tests, Mac app builds (macOS), Website checks), and the PR is `MERGEABLE`/`CLEAN`, `OPEN`.

History: the issue's comments show two automated send-backs for a failing "Mac app builds (macOS)" check, after which it was handed to a person (`ready-for-human` label, still present on #337 today). Commit `1222a1c2` ("Mac: the stand-in demo flags know languageRow, so the Mac app builds…") on the PR branch fixed exactly that failure; the latest CI run (07:44 UTC today) is a clean pass. The `ready-for-human` label on #337 is now stale relative to PR #376's state — it hasn't been flipped back, but the underlying blocker is gone.

This pipeline run started a fresh branch (`pipeline/g-eskayo/clarity-captions#337`) off `main` at `47e0d48`, which does **not** contain PR #376's work — main hasn't merged it yet. Building a second, parallel implementation here would duplicate ~1,500 lines of already-reviewed, already-tested, already-screenshotted work and risk diverging from the design the owner already approved (the Decisions are answered against *that* PR's copy).

- **Reuses:** `LanguagePack.swift` (#221) unchanged as the verify/manifest primitive; `CaptionEngineFactory`'s existing missing-model fallback path (ADR 0025 §2) unchanged.
- **Simplest sufficient approach:** none — the simplest approach is merging the branch that already exists, not writing a second one.
- **Token/resource cost:** re-implementing from scratch would spend a full build-test-review cycle re-deriving a design that's already settled and green; merging spends none.
- **Phone-OS direction:** unaffected either way; this is plumbing for how a model gets to the device, already landed correctly.
- **User capability:** no behavior to re-verify from me — the PR's own report already states precisely what's untested (a real Apple-server download, which only a TestFlight build can exercise) and what's owner-gated.

## Tests

No new tests to write. The tests-first list this plan would otherwise produce (no network / cancelled download / low disk / corrupt / partial / repeated-corrupt pack / manifest mismatch / path traversal / unknown engine / pack update / removal) is already present verbatim in `ModelPacksTests.swift` and `LanguagePackTests.swift` on the existing branch, and passing in CI. Writing a parallel set on a second branch would just be the same tests twice.

## Decisions

None open. Both decision points the design raised (`offline-words`, `low-disk-words`) are already answered in PR #376's body.

## Task List

TOO_VAGUE is not the issue here — the ticket is concrete, but concrete implementation work isn't the correct next action. The real next steps are verification and merge, not new code:

1. [ ] Confirm PR #376 is still green and mergeable at merge time (CI as of 07:44 UTC today: all 4 checks pass; `MERGEABLE`/`CLEAN`).
2. [ ] Fast-forward/merge PR #376 into `main` (owner action — merging is a shared-state, hard-to-reverse step this plan-only dispatch should not take unilaterally).
3. [ ] After merge, flip issue #337's label from `ready-for-human` to closed/resolved rather than re-queuing a fresh agent attempt — the blocker that caused the hand-off (`1222a1c2`'s Mac build fix) is already in the PR.
4. [ ] Close out this duplicate pipeline branch (`pipeline/g-eskayo/clarity-captions#337`) without opening a second PR against #337, to avoid two competing implementations.
5. [ ] Leave the remaining owner steps (App Group/extension registration in Xcode, uploading the `.aar` pack to App Store Connect, archiving/uploading the TestFlight build, on-phone verification of a real Apple download, submitting the pack for App Review) exactly as already listed on PR #376 — they require the owner's Apple account and cannot be done by any agent.