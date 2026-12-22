# 0025 — Captions run on Parakeet Ultra (6-bit), with Apple's engine as the fallback

## Status

Accepted (2026-10-23, owner). Proposed 2026-10-22. Supersedes [[0001]]'s engine choice (SpeechAnalyzer) as the
default engine; Apple's engine stays in the app. Extends [[0014]] (bundled models) to the speech model. Design:
`docs/design/parakeet-engine-switch.md`, whose Decisions section holds the owner's answers. The phone checks there
gate shipping, not this record.

## Context

The #145 accent test (PR #149) ran four on-device engines over all of EdAcc: 31.4 hours, 122 speakers, 32 accents,
17,528 clips, scored the same way.

| Engine | WER (95% CI) | Correct word on screen, median / p95 (Mac) |
|---|---|---|
| Parakeet Ultra (FluidAudio) | 13.8% (12.7-14.7) | 0.24 / 1.34 s |
| Apple SpeechAnalyzer (today) | 17.2% (16.0-18.4) | 0.67 / 1.86 s |

Ultra had the lowest WER on every shard and every accent group with three or more speakers; the gains are largest on
Nigerian, Kenyan, Spanish and Vietnamese English. Confidence intervals don't overlap with Apple's.

The size test (#150) compressed Ultra's encoder: the 6-bit build (k-means palettization) keeps 13.8% at 498 MB; the
4-bit build gives 14.8% at 350 MB. The owner chose 6-bit, size being no concern, with 4-bit as the fallback, and
moved the switch into 1.1 as build 7 alongside the iPad work.

FluidAudio is already in the app for speaker labels ([[0002]], [[0008]]), at the pinned 0.17.5. A spike confirmed
it loads a compressed Parakeet folder from a local path with no network (`AsrModels.loadLocal`).

## Decision

1. **Default caption engine: Parakeet Ultra, 6-bit encoder**, run through FluidAudio 0.17.5's `AsrManager` with a
   committed tail-window decoder in CaptionCore (finals = words two consecutive decodes agree on; the rest shows
   as the volatile tail). `CaptionUpdate` and everything downstream stay as they are.
2. **Apple's SpeechAnalyzer stays** behind a `SpeechRecognizerBackend` seam and a developer-only flag. The app
   falls back to it automatically when the model is missing or fails to load, on a memory warning, on low available
   memory, or at critical thermal state. Users never see an engine setting ([[0013]]).
3. **The model ships in the app** under [[0014]]'s rules: compiled folder in the bundle, URL passed in with no
   default, `ModelHub.offlineMode` on, fetch script with a checked-in per-file sha256 manifest, project generation
   fails without it. Binaries are never committed.
4. **Credit under CC BY 4.0** in NOTICE.md, the credits screen and the model folder: Moondream's Parakeet Ultra,
   from NVIDIA Parakeet TDT 0.6B v3, Core ML conversion by FluidInference, with the change noted (encoder compressed
   to 6 bits for Seal Speak).
5. **Ships only if the iPhone checks pass** (design section 7: offline load, latency against Apple on the same phone,
   memory with Sortformer, 60-minute heat and battery, real-room accuracy, fallbacks), run on a real Release build
   on the owner's iPhone with both engines in it. If 6-bit fails memory or heat, 4-bit is tried; if both fail, the
   owner decides what build 7 ships with the real numbers in hand.
6. **The custom vocabulary list is removed** from the app, with its storage, its tests and its plumbing into the
   engine. It does not come back as an option or a later feature.
7. **Hosting:** the compressed model is a GitHub Release asset on this repo, pinned by a per-file sha256 manifest in
   the repo, with the Mac mini's copy as a fallback source. Two fetch scripts (diarizer, speech model). Apple's
   speech asset still installs in first run so the fallback works offline. The Mac app stays on Apple's engine in
   1.1. (Replaced by the owner on 2026-12-21, #380: the Mac uses Seal's own engines in 1.1.) Decoding starts at a 0.5 s adaptive hop.

## Consequences

- About 13.8% instead of 17.2% WER on accented speech, the product's core promise for a deaf user in mixed company.
- The app grows from about 247 MB to about 745 MB on disk. Already over the 200 MB cellular prompt, so no new prompt.
- The first launch after install compiles the model for the phone (35 s on a Mac); first run has to show a step
  for it.
- An offline model in a live loop re-encodes audio: each decode is a full 15 s encoder pass. Battery and heat are
  the main risk, handled by an adaptive decode interval, a silence gate and the thermal fallback.
- No custom vocabulary list on either engine.
- [[0015]]'s budget exempts model swaps and its baseline is still unmeasured, so the switch is judged against Apple's
  engine measured on the same phone in the same build.
- Two engines to keep working. The seam keeps the Apple path tested with the same fakes.

## Update 2026-12-21 (#340)

Parakeet no longer runs through FluidAudio. Our own host (`ParakeetHost.swift`, adapted from FluidAudio 0.17.5) runs the
same four Core ML graphs and gives the same tokens, times and confidences
(`docs/research/evidence/2026-12-21-own-parakeet-host-matches-fluidaudio.md`). The model, the window and the committer
are unchanged.

## Update 2026-12-21 (#284)

A memory warning no longer goes straight to Apple's engine (owner on #296: Apple's is only a last-resort backup).

- **First warning:** Seal frees the speaker-label model and stays on its own engine. Names return at the next Start: a
  model reloaded mid-session would number the speakers afresh.
- **A further warning:** Apple's engine. Within 3 s of the last step it counts only if the system hasn't said memory is
  fine again.
- **Never Apple's** where it can't caption the language, or its model isn't on the phone: switching would end captions.
- **Apple's engine runs before Seal's lets go.** If it won't start (its speech service refused under memory pressure in
  our replay), Seal's carries on, and nothing said during the warm-up is lost. Heat switches the same way.
- A step that frees nothing is never counted as done. 1.2 adds the in-ear voice between the two, when one is playing.
- Every downgrade shows one line under the status, and every step is in the beta report (`memorySteps`).

The order is `MemoryPressureLadder`; critical heat and a silent engine still switch as before.
