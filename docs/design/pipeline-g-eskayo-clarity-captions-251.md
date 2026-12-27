## North-star fit

**Reuses before adding anything new:**
- The facts→pure-decision split already used for exactly this kind of "what can this device do right now" question: `FirstRunFacts` → `FirstRun.step(for:)` (`Packages/CaptionCore/Sources/CaptionCore/FirstRun.swift:10-47`). The readiness model is the same shape, generalized from one screen to every screen.
- `LanguagePack.verify(in:)` (`Packages/CaptionCore/Sources/CaptionCore/LanguagePack.swift:87`) already does sha256 verification for Seal's own packs — reused as-is for "Seal's own engine: pack present and verified, or not."
- `VoiceCoverage.voice(for:among:)` (`Packages/CaptionCore/Sources/CaptionCore/VoiceCoverage.swift:11`) already answers "does an on-device voice exist for this language" — reused as-is for the in-ear-voice fact.
- `CaptionLanguageList.rows`/`TranslationTargetList.rows` (`Packages/CaptionCore/Sources/CaptionCore/CaptionLanguage.swift:132`, `:235`) already group and sort languages; their grouping logic is the base the unified row builder extends rather than replaces.
- `EngineWarmupHost`'s `NotificationCenter` triggers (`willEnterForeground`, `didEnterBackground`) (`Apps/Spike/Sources/EngineWarmupHost.swift:34-45`) are the existing pattern for "refresh on real triggers, never a timer" — reused for the readiness refresh.
- `CaptionLanguageSwitch`'s "only the newest pick counts" and `SpeechSupport`'s timeout-safe async lookup are the existing patterns for races and hangs; the readiness model follows both rather than inventing new concurrency handling.

**Why this is the simplest sufficient approach:** today the same three questions ("is it installed," "is it downloading," "can this device do it at all") are answered five separate times with slightly different code — `CaptionLanguagePage.loadRows`, `TranslationTargetPage.load`, `TranslationCenter.refreshConfiguration`/`setUpIntoSpeech`, `FaceToFaceReadyLanguages.init`, and `LanguageSettings`'s ad hoc booleans (`unsupportedPair`, `intoSpeech`, `earOffered`, `downloadProgress`). That's why Settings showed inconsistent lists (owner's comment) and Face to face offered an undownloaded language (#245) — there was no single place that could be wrong only once. One pure model in CaptionCore, fed by one set of system reads, collapses that to one derivation, tested once, trusted everywhere.

**Where it spends vs. saves resources:** spends a design pass now to unify five call sites into one; saves repeated, slightly-different system calls to `SpeechTranscriber`/`AssetInventory`/`LanguageAvailability` on every screen, and saves the send-back cost of each new screen getting the rule wrong again (as #245 and the owner's Settings bug already did twice).

**Phone-OS direction:** a single readiness source that every surface reads is exactly the "general, reachable from anywhere, proactive, reliable" shape the phone-OS north star asks for — this is infrastructure other features (Mac calls #213, the website #235) can read from later without re-deriving it.

**User capability:** directly serves "never overpromises" (north star 3's test) — the user is told the truth about what's ready instead of discovering it by a feature failing silently.

**Where it runs:** CaptionCore (pure, platform-agnostic per ADR 0010) for the model; the app layer only supplies live system facts. No new machine/device needed — this is Swift package logic verified by `swift test`.

**Scope call (not an owner decision, an engineering judgment within "make the most reasonable call and note it"):** this ticket is `[E]`-sized and touches captions, translation, in-ear voice, Seal's own engine, Settings, three Features, and the website. Acceptance criterion 3 explicitly allows "(or have follow-ups)" for Face to face and in-ear translation. I'm scoping this PR to: the CaptionCore readiness model (full, all four readiness dimensions, tested), the unified row-presentation fix the owner asked for, the Settings language screen(s) rebuilt on it, and *shallow* wiring of Face to face's `FaceToFaceReadyLanguages` and the in-ear voice check onto the new model's facts (both already take exactly this kind of boolean as input, so this is a few line change each). I'm filing two follow-ups rather than doing them in this PR: (a) migrating `TranslationCenter`'s live session/config plumbing (`refreshConfiguration`, `setUpIntoSpeech`) fully onto the model — that code also drives the actual `TranslationSession`, so reworking its plumbing is a separate, riskier change; (b) #235's website/App Store text — that's a different repo (`site-src/`, not Swift) and can't "derive" from CaptionCore at build time without its own pipeline, so it's a content-sync follow-up, not code here.

## Decisions

<!-- marvin:decisions -->
### merge-screens: Does "Your languages" merge From and Into into one list, or stay two pages (Caption language, Translate into) that share one presentation?
- [ ] A: One merged "Your languages" list (per ADR 0031, still Proposed) — bigger UI change, matches the ticket's literal screen name
- [ ] B: Keep today's two pages (`CaptionLanguagePage`, `TranslationTargetPage`), both rebuilt on the shared row model so they look and group identically — smaller UI change, defers ADR 0031's "Your languages" list structure to when it's Accepted

### unsupported-wording: What a language says when the device doesn't support it at all right now
- [ ] A: Generic wording ("Not available on this iPhone yet"), no claim about which iOS version would fix it — matches "from the system itself, never a saved guess," since no API tells us *why* a language is unsupported or which version would add it
- [ ] B: A maintained table guessing the unlocking OS version per language ("Needs iOS 27"), accepting it can be wrong (the evidence behind Hindi/iOS 27 is rated "Weak" in `docs/research/evidence/2026-10-30-apple-speech-locales-26-and-27.md`) and needs upkeep as Apple ships more OS versions
<!-- marvin:decisions -->

## Tests first

The ticket has no "How we'll try to break it" section, so this list is built from its acceptance criteria plus the adversarial checklist (bad/empty/huge/malformed input, each dependency failing, repeats/concurrency, wrong permissions, stale state, a person's mistakes), against the real `Speech`/`Translation`/`AVFoundation` APIs wherever a mock would hide their rules (the existing tests already do this by injecting real framework calls behind closures, e.g. `SpeechSupport.check`).

**Each state** (one test per state, per readiness dimension: caption speech, translation pair, in-ear voice, Seal's own engine):
1. Caption speech reports `installed` when the locale is in `installedLocales` (including a Seal-bundled language that needs no Apple install, e.g. Hebrew).
2. Caption speech reports `downloading(progress:)` with the live fraction while an install request runs.
3. Caption speech reports `downloadable` for a locale in `supportedLocales` but not `installedLocales`.
4. Caption speech reports `notOffered` for a locale in neither list and not Seal-bundled.
5. Translation pair reports `installed` / `needsDownload` / `unsupported` from `LanguageAvailability.status(from:to:)`'s three cases, including the same-language pair (#252: always ready, no API call needed).
6. In-ear voice reports available/unavailable from `VoiceCoverage.voice(for:among:)` with the device's real installed voice list.
7. Seal's own engine reports present-and-verified / present-and-corrupt (sha256 mismatch) / absent, reusing `LanguagePack.verify`.

**Each transition:**
8. Download started: `downloadable` → `downloading(0)` the moment a request is made, not after the first progress tick.
9. Progress: `downloading(p)` only moves forward even if an out-of-order/late progress callback reports a lower value (reuse the "latest wins" rule already in `CaptionLanguageSwitch.progress`).
10. Done: `downloading` → `installed` on success.
11. Failed: `downloading` → back to `downloadable`, carrying a plain-words `DownloadProblem` (offline/stalled/failed), never silently to `installed`.
12. Removed: `installed` → `downloadable` when a next refresh finds the asset gone (user deleted it in iOS Settings, or iCloud storage reclaimed it) — proves the model never caches a stale "installed."

**OS-version differences (device-driven, not a hardcoded table):**
13. The same locale resolves to `unsupported` when the injected facts say the OS's lists don't contain it, and to `needsDownload`/`downloadable` when the injected facts say they do — same code path, different injected facts, no `#available` branching and no per-OS lookup table in CaptionCore.
14. A locale's state flips from `notOffered` to `downloadable` between two refreshes with no app code change, simulating an OS upgrade mid-use (proves "from the system itself," not cached).

**The rule that no feature offers a not-ready language:**
15. `FaceToFaceReadyLanguages` never lists a language whose caption-speech readiness isn't `installed`, even if it's a candidate.
16. A translation pair that's `needsDownload` or `unsupported` is never offered as a one-way-translation target that silently starts a download (ADR/owner rule: no feature starts a download).
17. In-ear translation/"sound like the speaker" never offers a language whose voice readiness is unavailable; it falls back to the usual voice rather than crashing or silently picking a mismatched one (reuses `EarVoiceChooser.usual`).

**Misuse / edges the AC didn't spell out:**
18. Empty/zero system lists (e.g., Speech or Translation entirely restricted by MDM/Screen Time): every language resolves to `notOffered`/`unsupported`, no crash, no default to "ready."
19. A locale identifier the engine never heard of (malformed region, e.g. "xx-ZZ"): resolves to `notOffered`, not a crash or a force-unwrap.
20. Two refresh triggers firing at once (foreground notification and a download-finished callback arriving together): the model coalesces to one consistent read, never two conflicting in-flight refreshes stepping on each other.
21. A refresh that times out reading the system (mirrors `SpeechSupport.check`'s 5-second timeout pattern): resolves to a safe default (not a hang), and doesn't dead-end a first-time user.
22. Repeated refresh calls in a tight loop (e.g., rapid foreground/background flapping) don't pile up duplicate in-flight system reads.
23. A Seal pack that verifies today and is found corrupted on a later refresh (partial write, disk error) flips from present-and-verified to broken — a feature must stop offering it, not keep trusting the earlier verified result.
24. The naming/grouping test the owner's comment demands directly: given Apple's speech locales (with regional variants like en-AU, en-GB) and Apple's translation languages (a different set), the unified row builder presents both lists with the same naming and the same region grouping, and every row states what works with what ("captions and translation," "captions only," "needs download," "needs a newer iPhone/OS") — a golden-list test comparing the two presentations structurally, not just visually.

## Task List

1. **CaptionCore — `LanguageReadinessFacts`**: a plain-data struct (per readiness dimension: caption speech, translation pair, in-ear voice, Seal's own engine) that the app fills from live system reads; no framework types leak into it, following `FirstRunFacts`'s shape.
2. **CaptionCore — `LanguageReadiness`**: the pure enum/struct and `build(locale:facts:)` function mapping facts → `installed` / `downloading(progress:)` / `downloadable(size:)` / `notOffered` per dimension (caption speech, translation pair, in-ear voice, Seal engine present+verified). Tests 1–7, 13, 18, 19 first.
3. **CaptionCore — transitions**: progress/latest-wins, failure, and removal handling on top of (2), reusing `CaptionLanguageSwitch`'s and `SpeechDownload`'s existing race rules rather than re-deriving them. Tests 8–12, 20–23 first.
4. **CaptionCore — unified row presentation**: extend `CaptionLanguageList`/`TranslationTargetList`'s grouping into one shared row builder that names and groups Apple's speech locales and Apple's translation languages the same way, with a "what works with what" summary per row (owner's comment #2). Test 24 first.
5. **CaptionCore — Face to face and voice guards**: update `FaceToFaceReadyLanguages` and the in-ear voice path to take `LanguageReadiness` values (or the facts that back them) instead of raw booleans, so "never offers a not-ready language" is enforced at the type the rest of the app calls. Tests 15–17 first.
6. **App — `LanguageReadinessCenter` (or equivalent)**: one object that reads `SpeechTranscriber.supportedLocales`/`installedLocales`, `AssetInventory`, `LanguageAvailability`, `AVSpeechSynthesisVoice`, and `LanguagePack.verify`, builds `LanguageReadinessFacts`, and refreshes on launch, `willEnterForegroundNotification` (reusing `EngineWarmupHost`'s pattern), and download finished/failed callbacks. Verify during implementation whether the SDK exposes an asset-change notification to add as a fourth trigger; if not, the three above already satisfy "never on a timer."
7. **App — Settings**: rebuild `CaptionLanguagePage` and `TranslationTargetPage` (or the merged "Your languages" screen, per the `merge-screens` decision) to render from step 6's model instead of each calling the system APIs independently; replace `LanguageSettings`'s scattered `unsupportedPair`/`intoSpeech`/`downloadProgress`/`earOffered` booleans with reads of the shared model.
8. **App — Face to face / in-ear wiring**: pass step 6's facts into `FaceToFaceReadyLanguages` and the in-ear voice check from step 5, replacing their current separate system reads.
9. **CONTEXT.md**: add "Readiness" as a domain term (one source of truth per language/part, read live, never cached across a real-world change), linking the ADR/issue it comes from, following the existing glossary style.
10. **Screenshots**: add/confirm `DemoMode` launch-arg scenes covering each readiness state (installed, downloading with %, downloadable, not offered) on the rebuilt Settings screen, light and dark, for the pipeline's own screenshot pass — say plainly that the actual download/removal/OS-version transitions are untested by that pass (simulator stand-ins only, per the executor's standing limitation).
11. **Follow-ups to file** (not built in this PR, per the North-star-fit scope call): (a) migrate `TranslationCenter.refreshConfiguration`/`setUpIntoSpeech`'s live session plumbing onto the readiness model; (b) sync #235's website/App Store language claims to this model's routing tables.