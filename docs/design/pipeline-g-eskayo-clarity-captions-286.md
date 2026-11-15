## North-star fit

**Reuses:**
- `scripts/check-evidence.mjs`'s `problems()`/CLI pattern (pure function returning an array of problem strings, paired with a `.test.mjs`, a bottom-of-file `if (process.argv[1] === ...)` CLI block that prints and `process.exit`s) — the established shape for a static repo-hygiene check in this repo. Two new scripts follow it exactly rather than inventing inline bash/jq inside `required-checks.json`'s command strings (which is fragile — `spike-app`/`mac-app`'s existing commands are already hard-to-review one-liners, and this ticket already failed verification twice without a surviving PR to learn from, so the plan avoids adding a third hard-to-read inline-bash blob).
- `.github/required-checks.json` + `.github/run-check.sh` + the `site` job in `.github/workflows/ci.yml` — the existing "one more cheap, ubuntu-only, node-based required check" shape. A new check follows that shape instead of a new workflow file.
- `Packages/EngineEval/Package.swift:18` and `Packages/SystemReplay/Package.swift:22`, which already say `exact: "0.17.5"` with an explanatory comment — `CaptionCore/Package.swift` copies that exact style; EngineEval/SystemReplay need no code change, only inclusion in the new consistency check.
- `Packages/CaptionCore/Tests/CaptionCoreTests/ThirdPartyNoticeTests.swift`'s `repo` computed property + pattern of reading `NOTICE.md` straight from disk in an `XCTestCase` — reused for both the new NOTICE.md assertion and a lightweight Swift-side regression guard on the manifests, so a `swift test`-only run (no Node) still catches a regression.
- The real, already-present `Packages/CaptionCore/.build/workspace-state.json` on disk in this worktree confirms the exact JSON schema (`.object.dependencies[].packageRef.identity` / `.state.checkoutState.version`) SwiftPM writes for a resolved graph — the design relies on this confirmed shape, not a guess, for reading what `xcodebuild -derivedDataPath` resolves.

**Simplest sufficient approach:** one new cheap `ubuntu-latest` required check (text/JSON-only, no Xcode) catches the static cases — wrong requirement kind (`from:`/`upToNextMinor:`/`branch:`), and any `Package.swift`/`Package.resolved` disagreeing with another, across all three packages that reference FluidAudio. For "what the app build actually resolved" (the one case static analysis can't reach), a second small Node script is invoked as one extra line *inside* the already-running `spike-app` and `mac-app` `xcodebuild` commands, reading the derived-data `SourcePackages/workspace-state.json` that build just produced. No new macOS CI job, no new workflow file, no framework for hypothetical future pinned dependencies — only FluidAudio, as asked.

**Where it spends/saves:** adds one fast ubuntu job (seconds) plus one `node` invocation inside two jobs that already run `xcodebuild` (near-zero marginal cost) — no new macOS runner minutes. It spends a little now to remove a standing risk the ticket names explicitly: an accuracy change traceable to no PR (#273's whole finding).

**User impact:** infra/CI only, no UI behavior change for the app's user. It serves north star 3 indirectly — a build's accuracy becomes reproducible from its commit, which is what lets Gil (the developer) trust and act on accuracy regressions instead of chasing a silent dependency drift. Leaves the developer more able, not more passive.

**Scope note (ticket already resolves this, no owner decision needed):** "a transitive package of FluidAudio drifting" (e.g. the bundled `text-processing-rs` xcframework) is explicitly "noted in the report even if not pinned here" by the ticket itself — out of scope for pinning; I'll say so plainly in the PR rather than add transitive-pin machinery.

**NOTICE.md visibility note:** `NOTICE.md`'s raw text is shown in-app, one tap past the Credits page (`CreditsEntry.swift:25`, `AboutCreditsView.swift`). The ticket itself names `NOTICE.md` as an acceptable place for the "say so" sentence, so this is pre-approved by the ticket, not a fresh unapproved UI change — the pipeline's own look-proof screenshot step covers it.

No Decisions section: every choice above follows directly from the ticket's own text or from an existing, already-accepted pattern in this repo; nothing here needs the owner to pick between options.

## Tests to write first

**New: `scripts/check-fluidaudio-pin.mjs` / `.test.mjs`** (static, cross-package; mirrors `check-evidence.mjs`'s `problems()` shape), using temp-dir fixtures:
1. `from: "0.17.5"` on FluidAudio → problem, message says `exact:` is required. *(ticket attack)*
2. `.upToNextMinor(from: "0.17.5")` → problem. *(ticket attack)*
3. `branch: "main"` → problem. *(ticket attack)*
4. `exact: "0.17.5"` in every manifest, matching `Package.resolved` everywhere → **no** problems (happy-path regression guard, run against the real fixed repo files too).
5. Two packages' manifests both say `exact:` but disagree on the version (e.g. CaptionCore `0.17.5` vs EngineEval `0.17.6`) → problem naming both files and both versions. *(AC2's second seeded case)*
6. A package's `Package.resolved` pin is a version *older* than its own `Package.swift`'s `exact:` → problem ("stale resolved file"). *(ticket attack: "left at an old revision")*
7. `Package.resolved` with no `fluidaudio` pin at all (malformed/edited by hand) → problem, not a silent pass. *(malformed input)*
8. `Package.resolved` that isn't valid JSON → problem reported cleanly, no stack trace / unhandled throw. *(malformed input)*
9. A `Package.swift` with no FluidAudio dependency at all → **no** problem from this script (only packages that reference FluidAudio are checked).
10. Any problem found → the combined output string contains the literal sentence *"Moving to a new FluidAudio version is its own PR, scored by the #273 replay before it merges."* *(AC4)*

**New: `scripts/check-fluidaudio-resolution.mjs` / `.test.mjs`** (what an app build actually resolved vs. the manifest pin), using a fixture `workspace-state.json` shaped like the real one found at `Packages/CaptionCore/.build/workspace-state.json`:
1. Fixture's `fluidaudio` `checkoutState.version` equals the pin read from `Packages/CaptionCore/Package.swift` → exit 0.
2. Fixture's version differs from the pin → exit 1, message names both versions and ends with the same #273-replay sentence as above. *(the ticket's core AC3 case)*
3. Fixture has no `fluidaudio` entry in `dependencies` at all → exit 1 with a clear "app build did not resolve FluidAudio — can't verify the pin" message, not a silent pass. *(ticket attack: "resolving on its own without a committed resolved file" — missing data must fail loud, never be treated as "nothing to check")*
4. Fixture file is not valid JSON (simulates an unexpected SwiftPM/Xcode schema or a half-written file) → exit 1 with a readable error, no crash. *(malformed/dependency-failure input)*
5. The `workspace-state.json` path doesn't exist (build failed before resolving packages) → exit 1 with a clear error naming the missing path, not a confusing fs exception. *(dependency failing)*
6. Fixture with several unrelated pins plus `fluidaudio` buried among them (matches the real multi-pin shape seen in `EngineEval`'s resolved file) → correctly finds and checks only the `fluidaudio` entry. *(regression guard against a naive first-element assumption)*

**New Swift tests** (fast local guard independent of Node; `Packages/CaptionCore/Tests/CaptionCoreTests/FluidAudioPinTests.swift`, reading repo files via the same `repo` path pattern as `ThirdPartyNoticeTests`):
1. `Packages/CaptionCore/Package.swift` contains `exact: "` on its FluidAudio dependency line. *(AC1, belt-and-suspenders)*
2. The exact version strings in `CaptionCore`, `EngineEval`, and `SystemReplay`'s `Package.swift` are all equal to each other.
3. `NOTICE.md`'s `## FluidAudio` section mentions that the shipped version is the one pinned in `Packages/CaptionCore/Package.swift` for that commit — checked by substring match on wording I control, **not** a hardcoded version number, so this test doesn't go stale on a future version bump. *(the ticket's "say so in NOTICE.md" requirement)*

**Not applicable, stated rather than skipped:** this is a CI-config/build-tooling change with no network input, no user-facing input surface, and no concurrency or permissions boundary of its own — the "attacked like an adversary" rule (injection, XSS, auth bypass, etc.) doesn't apply to a repo-internal consistency check with no outward-facing surface. Repeats/idempotency is trivial for a pure static-analysis script and isn't worth a dedicated test.

**Untested by this plan:** I cannot run `xcodebuild` or GitHub Actions myself in this environment. The `spike-app`/`mac-app` verify steps (the pipeline's own "App build" stage) will exercise the real `-derivedDataPath` build and my inserted `check-fluidaudio-resolution.mjs` call against a real `workspace-state.json` for the first time; I'm relying on the schema already observed on disk in this worktree (`Packages/CaptionCore/.build/workspace-state.json`) being the same one `xcodebuild`'s SwiftPM integration writes under `$D/SourcePackages/workspace-state.json`. If CI shows a different path/shape there, that's the one real unknown in this plan.

## Task List

1. `Packages/CaptionCore/Package.swift`: change `.package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.17.5")` to `exact: "0.17.5"` (line 15). `swift test --package-path Packages/CaptionCore` should still pass unchanged (the committed `Package.resolved` already pins exactly this revision).
2. Add `Packages/CaptionCore/Tests/CaptionCoreTests/FluidAudioPinTests.swift` with the three Swift tests above; confirm they fail before step 1 (on the old `from:`) and pass after.
3. Add `scripts/check-fluidaudio-pin.mjs` and `scripts/check-fluidaudio-pin.test.mjs`: glob `Packages/*/Package.swift`, find each FluidAudio dependency line, require `exact:`, extract the version, cross-check all manifests agree, cross-check each sibling `Package.resolved`'s `fluidaudio` pin version agrees with its manifest. Write tests 1–10 above first, then the implementation to satisfy them.
4. Add `scripts/check-fluidaudio-resolution.mjs` and its `.test.mjs`: CLI args `<workspace-state.json path> <Package.swift path>`; read the manifest's `exact:` version, read the fixture/real JSON's `fluidaudio` `checkoutState.version`, compare. Write tests 1–6 above first, then the implementation.
5. Add a new `fluidaudio-pin` entry to `.github/required-checks.json` (`cwd: "."`, `paths: ["Packages/*/Package.swift", "Packages/*/Package.resolved", "scripts/check-fluidaudio-pin*"]`, `command: ["bash", "-c", "node --test scripts/check-fluidaudio-pin.test.mjs && node scripts/check-fluidaudio-pin.mjs"]`, `requires: ["node"]`), and a matching `fluidaudio-pin` job in `.github/workflows/ci.yml` (same shape as the `site` job: checkout, `actions/setup-node@v4`, `.github/run-check.sh fluidaudio-pin`).
6. Edit `.github/required-checks.json`'s `spike-app` and `mac-app` `command` strings: after the `xcodebuild ... build` call succeeds, append `&& node ../../scripts/check-fluidaudio-resolution.mjs "$D/SourcePackages/workspace-state.json" ../../Packages/CaptionCore/Package.swift` (paths relative to each job's `cwd`).
7. Run `node --test scripts/required-checks.test.mjs` to confirm the new check/job stay in sync (this file already generically validates any check listed, so it needs no edits itself).
8. Add a line to `NOTICE.md`'s `## FluidAudio` section (next to **License**/**Source**) stating the shipped version is whichever `Packages/CaptionCore/Package.swift` pins in that commit — no literal version number, so it never goes stale.
9. Run `swift test --package-path Packages/CaptionCore` (full suite) and the new/edited Node test files; confirm everything passes.
10. In the PR description: name this as part of #286/#273, state that the FluidAudio-transitive-dependency drift case is explicitly out of scope (noted, not pinned, per the ticket), and say plainly that the real `xcodebuild`/CI run of steps 5–6 is untested by me directly — it will run for the first time in the pipeline's own App build/CI stage.