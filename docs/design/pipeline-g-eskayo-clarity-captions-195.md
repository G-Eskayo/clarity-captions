## North-star fit

**Reuses:** every piece of code this ticket's "What to build" describes already exists and already shipped in Mac 1.1 (3) (#178 → PR #179 → ADR 0027):
- Path 1 (banner): `Apps/Mac/Sources/CallFlow.swift` — `CallBannerSlot` + `CallFlow.send`/`perform` already drive `[ Caption call ]` → captioning → `[ Save transcript ]` / `[ Return ]` fading back to the room (`CallFlow.swift:138-156`, `:89-134`).
- Path 2 (notification): `Apps/Mac/Sources/CallNotifier.swift` already posts "You're getting a call" with Caption call / Not now actions, gated on `windowInFront` (`CallNotifier.swift:30-45`).
- Path 3 (Continuity): `Packages/CaptionCore/Sources/CaptionCore/CallWatcher.swift:25` already folds Continuity-handed iPhone calls into the FaceTime entry (`avconferenced`, `callservicesd`, `com.apple.TelephonyUtilities`), and `CallSignal.captioningWords` already renders "Captioning your call" for it (`CallWatcher.swift:41-45`).
- Path 4 (Zoom/Teams/WhatsApp/Webex): the same `CallSignal.callApps` table (`CallWatcher.swift:24-30`) already carries all four bundle IDs and names them in the top bar via `CallFlow.statusWords`.
- The "Core Audio process probe" the ticket says to rebuild "if the app's own logs don't show who held the mic" already exists as `Apps/Mac/Sources/CallAudioSelfTest.swift` (built for #178) and `CallWatcher.snapshot()`/`NSLog("[calls] ...")` in `CallFlow.send` (`CallFlow.swift:61`) already prints who's recording/playing on every state change.
- Existing unit coverage already exercises the logic end-to-end: `Packages/CaptionCore/Tests/CaptionCoreTests/CallArrivalTests.swift`, `CallSignalTests.swift`, `CallAudioCaptureTests.swift`.

**Simplest sufficient approach:** none — there is nothing left to build in code. This ticket's own text names its real remaining work: "check… each on **one real call**… and record what happened" and "Needs the owner (or a second person) to place real calls." Writing new code or scaffolding here would be inventing work the ticket doesn't ask for, against the north stars' own caution against output nobody needs (Watts check).

**Resource cost:** this plan spends no tokens on code; it spends them on confirming (above) that the four paths are already implemented so the owner doesn't re-litigate settled ground, and on naming exactly what only he can do next.

**Phone-OS direction:** N/A — no design decision here.

**More capable or more passive:** the acceptance criteria are inherently things a human must do (place a FaceTime/Continuity/Zoom/Teams/WhatsApp/Webex call, watch a real notification fire, read the log lines live, take screenshots of a live call) — there is no "do it for him" version that would make the owner more passive, because the instrument of record *is* his hands-on observation. An agent fabricating or guessing results here would make him less informed, not more.

## Why this can't be completed autonomously

I ran a full code audit (above) and found **no gap in the shipped code** for any of the four paths. Everything left on the ticket is live, real-time, physical-world verification:
- Placing/receiving a real FaceTime call, a Continuity-handed iPhone call, and Zoom/Teams/WhatsApp/Webex calls — each needs a second real person on the other end and two real devices.
- Turning on macOS notification permission for Seal Speak in System Settings on the real Mac (ticket says it was off).
- Watching the banner/notification live and copying the real `NSLog("[calls] …")` lines into the ticket.
- Screenshotting a *real* call, light and dark — the existing `-SealFakeCall`/`SealFakeShots` mock path (already built, `CallFlow.swift:158-204`) deliberately only covers pretend calls; it cannot stand in for this ticket's acceptance criteria, which require a real one.
- Writing the evidence entry from real measured results — fabricating one ahead of an actual call would violate `docs/research/evidence-log.md`'s point of existing (research that actually informed a decision) and the project's grounded-not-agreeable voice rule.

This session is headless with no human present and cannot place or receive calls, cannot act as "a second person," and cannot toggle the owner's own System Settings in a way that means anything. **I'm flagging this plainly rather than guessing or fabricating results.**

**Likely mis-triage worth noting:** the ticket carries `ready-for-agent`, which per `docs/agents/triage-labels.md` means "an AFK agent can pick this up with no further human context." This ticket's own body says the opposite ("Needs the owner… to place real calls"), which is the definition of `ready-for-human`. I'm not changing the label myself — that's a triage call — but the mismatch is worth the owner's attention rather than silently working around it.

## Tests

No new code, so no new tests. The "How we'll try to break it" cases (Bluetooth mid-call, call-before-app-open, two apps at once, iPhone-to-Mac handoff mid-call, notifications denied) are already exactly what `CallWatcher`'s route-change/end-grace handling and `CallArrivalTests`/`CallSignalTests` cover at the unit level (`endGrace` in `CallWatcher.swift:59`, debounced reevaluate at `:89-108`) — those are regression-tested already, not new to this ticket. The remaining break-attempts in that list (two real call apps open at once, a real mid-call Bluetooth switch, notifications denied on the real app) are by nature real-world conditions on real hardware during a real call, not unit-testable; they're part of the same manual verification above.

## Decisions

<!-- marvin:decisions -->
### retriage: should #195 be relabeled given it cannot be run AFK?
- [ ] Relabel `ready-for-agent` → `ready-for-human`, close out the agent attempt, and let the owner run the four real-call checks himself
- [ ] Keep `ready-for-agent` but add a comment noting an agent can only confirm code-readiness (done above), never the real-call acceptance criteria — leave open until the owner has time to place the calls
- [ ] Something else (specify)

## Task List

TOO_VAGUE: not because the ticket is unclear, but because every acceptance criterion is a real-world action (placing/receiving real FaceTime, Continuity, Zoom, Teams, WhatsApp and Webex calls; toggling a real macOS notification permission; photographing a live call) that only the owner (or a second real person on a real device) can perform. No code change exists to implement — the audit above found the four detection/UI paths and the Core Audio probe already shipped (PR #179, ADR 0027) — so there is no implementation task list to commit to; committing to one would mean inventing agent-doable busywork the ticket didn't ask for, or fabricating evidence of calls that never happened.