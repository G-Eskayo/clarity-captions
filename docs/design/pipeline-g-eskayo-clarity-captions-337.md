## North-star fit

**Reuses:** an already-built, already-tested implementation. PR #376 (`feat/337-hebrew-apple-hosted-pack`, commits `17be209`, `b0cc1a0`, `4b344ce`, `84511e3`) sits directly on top of this worktree's current `HEAD` (`1a48bd0` — merge-base equals `HEAD` exactly, zero drift) and already delivers every "What to build" item: `LanguagePack` (`Packages/CaptionCore/Sources/CaptionCore/LanguagePack.swift`, ADR 0029 manifest/sha256 pattern, already on `main`), the pack state machine `ModelPacks` (new file, `ModelPackSource` protocol = the `AssetPackManager` from #221), the real source `AppleModelPackSource`/`SealPacks` (`Apps/Spike/Sources/SealPacks.swift`, BackgroundAssets), a fake source for tests/screenshots (`DemoPackSource.swift`), Settings UI wiring, the Mac's bundled-model fallback (`IPhoneViewShims.swift`'s `CaptionEngineFactory`), 330+69 lines of adversarial tests, `docs/beta/asset-packs.md` owner steps, and pinned screenshots. CI on that PR is green except one check. **Re-implementing any of this from scratch would be pure waste** (north star 1): the correct move is to bring those exact commits onto this ticket's branch and fix the one thing that's actually broken, not redesign.

**The one gap:** `Mac app builds (macOS)` fails with `CaptionLanguagePage.swift:36:66: error: type 'DemoMode' has no member 'languageRow'`. Root cause, fully isolated by diffing `IPhoneViewShims.swift` (main vs. the PR branch): commit `4b344ce` added `DemoMode.languageRow: String?` (real `DemoMode`, `Apps/Spike/Sources/DemoMode.swift:129`) for the `-ClarityDemoLanguageRow` screenshot flag, and `CaptionLanguagePage.swift` (shared between iPhone and Mac via the `IPhoneViewShims.swift` stand-ins) now references it — but the Mac's inert `DemoMode` stand-in enum (`IPhoneViewShims.swift`) was never given a matching `languageRow` member. I diffed every shared file the Mac target compiles against the PR branch; `languageRow` is the *only* new `DemoMode` member referenced that the stand-in lacks. Simplest sufficient fix: one line, matching the existing style of that enum's other inert members (`static let languageRow: String? = nil`).

**Spends:** essentially nothing beyond that one line plus re-verifying both suites — no new abstractions, no redesign, no new files.

**Capability:** unchanged from the already-approved design — Hebrew installs and runs without shipping inside the app; the user stays more capable (captions keep working while a pack is missing, per ADR 0025) and the app gets smaller, not more passive.

**Machine:** stays on the Mac Mini per the ticket's `claimed:mac-mini` label and this worktree's host; no change needed.

## Tests (already written on the reused commits; verified, not re-derived)

The ticket has no "How we'll try to break it" section; its acceptance criteria state the adversarial list directly ("no network, cancelled download, low disk"), and `ModelPacksTests.swift` (PR branch) already covers it plus more, against a real `ModelPackSource` fake store — not a mock of CryptoKit/FileManager, which stay real:

1. `testMissingPackIsNotReadyAndNeverDownloadsByItself` / `testInstallDownloadsVerifiesAndReturnsTheFolder` / `testAlreadyReadyPackDoesNotDownloadAgain` — golden path, no redundant downloads.
2. `testOfflineWithNoPackSaysOfflineAndDoesNotAsk` / `testOfflineAfterInstallStillCaptions` — no network (AC bullet 2, ADR 0025 "captions never wait").
3. `testLowDiskRefusesBeforeDownloading` / `testUnknownFreeSpaceStillTries` — low disk, including the case disk-free can't be read.
4. `testFailedDownloadPassesTheErrorUpAndLeavesNothingReady` / `testCancelledDownloadThrowsAndLeavesNothingReady` / `testCancelledBeforeAskingNeverDownloads` — cancelled download, before and during.
5. `testCorruptPackIsDeletedAndAskedForAgain` / `testPartialPackIsRefusedAndAskedForAgain` / `testCorruptTwiceIsReportedNeverUsed` / `testFileDamagedAfterVerifyIsCaughtAtNextLook` — sha256 check (AC bullet 3): corrupt, partial, and damage discovered after an earlier verify passed (stale state).
6. `testVerifiedOncePerVersionNotEveryLaunch` / `testPackUpdateIsCheckedAgain` — stale-state vs. a real version bump (AC bullet 3, "pack updates ship without an app update").
7. `testMissingManifestIsRefused` / `testManifestForAnotherPackIsRefused` / `testPackForANewerAppIsNotUsedAndNotDeleted` — malformed/wrong/future manifest, a person's or a bad build's mistake.
8. `testRemoveFreesTheSpaceAndForgetsTheCheck` / `testRemovingAPackThatIsNotThereIsFine` — delete flow (AC bullet 2) and removing twice (repeat call, no-op not a crash).
9. `testHebrewIsTheFirstPack` / `testPackIDsAreUniqueAndCarryAFormatVersion` / `testTheShippedHebrewManifestMatchesTheRepoSha256List` — the manifest itself matches what's actually shipped, checked against the repo's own sha256 list (not assumed).
10. `AppStoreRecordTests` (+20 lines) — the new pack-extension bundle ID (`com.gileskayo.captions.packs`) is checked the same way the main app's ID always has been; the live app's ID stays guarded.

**Gap this attempt adds no test for, and says so plainly:** the Mac build failure is a compile-time error in a debug-only (`#if DEBUG`, but the Mac stand-in itself is unconditional) stand-in enum — there is no meaningful unit test for "this shim enum has this member" beyond the compiler itself. The regression is caught by the `Mac app builds (macOS)` CI check, which this plan verifies locally before pushing (`xcodebuild` for `CaptionMac`, consistent with the "App build" playbook stage). This matches the existing pattern: nothing else in `IPhoneViewShims.swift` has a dedicated unit test either — it's exercised only by the Mac build succeeding.

**Untested, carried over from the PR body as-is (cannot be exercised from this worktree):** a real download from Apple's pack servers (simulator can't reach them — screenshots use `DemoPackSource`), the iOS 26.0–26.3 fallback path (compiled, not run on those OS versions), and a real captioning session.

## Decisions

Carried over unchanged from PR #376 — the owner hasn't answered these yet, and the attempt log gives no reason to guess:

## Decisions
<!-- marvin:decisions -->
### offline-words: What should it say when there's no internet? (the last two screenshots show today's words)
- [ ] Keep: "Seal needs the internet once, for Apple's Hebrew (Israel) speech files. Turn on Wi-Fi and try again."
- [ ] Change, because the files are Seal's: "Seal needs the internet once, to download Hebrew (Israel). Turn on Wi-Fi and try again."

### low-disk-words: What should it say when the phone is too full for the download?
- [ ] Keep today's general "couldn't finish the download" line
- [ ] Say why: "Not enough space for Hebrew (Israel). Free up some space and try again."

## Task List

1. Bring the existing, already-tested implementation onto this ticket's branch: cherry-pick (or merge) commits `17be209`, `b0cc1a0`, `4b344ce`, `84511e3` from `origin/feat/337-hebrew-apple-hosted-pack` — clean, since they sit directly on this branch's current `HEAD` with no divergence.
2. Fix the one known failure: add `static let languageRow: String? = nil` to the Mac's `DemoMode` stand-in enum in `Apps/Mac/Sources/IPhoneViewShims.swift`, matching the style of its other inert members (`select`, `veilCleared`, `settingsPush`).
3. Run `swift test --package-path Packages/CaptionCore` and confirm the full suite (including `ModelPacksTests`, `LanguagePackTests`, `AppStoreRecordTests`) is green, matching the counts already reported on PR #376 (1,250 XCTest + 62 swift-testing, 0 failures).
4. Build `CaptionMac` locally (the app-build verify step) and confirm it now succeeds — this is the regression check for step 2, since no unit test can cover a missing shim member.
5. Build the Spike app for the iOS Simulator (verify step) to reconfirm it still succeeds as it did on PR #376.
6. Re-pin the PR's screenshots only if any UI-visible text changed by the owner's Decisions answers (per PR screenshot rules); otherwise the existing pinned screenshots (list/hold/offline states, light and dark) still apply unchanged.
7. Open (or update) the PR with: the reused commits, the one-line Mac fix as its own commit, the Owner steps checklist from `docs/beta/asset-packs.md` (Apple account actions — upload pack, App Store Connect, TestFlight, on-device verification), the Decisions section above, and `Closes #337`.