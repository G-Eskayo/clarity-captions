# Seal's own Parakeet host gives FluidAudio's words exactly, and the app loses 14 MB

- **Source:** our measurement, 2026-12-21, Mac mini M4. `ParakeetAgainstFluidAudioTests` (Packages/EngineEval) gave the
  same audio to FluidAudio 0.17.5's `AsrManager` and to `ParakeetHost.swift`, with the shipped 6-bit model: 221 windows
  cut at random places and lengths (0.3 to 14.5 s) from FLEURS test clips in nine languages (Russian, Polish, Greek,
  Ukrainian, Bulgarian, Serbian, Czech, Latvian, Maltese; Greek only without the alphabet filter, Russian and Polish both ways), plus one
  from an English AMI meeting.
- **What we took:** all 221 windows gave the same tokens, words, start and end times and confidences (8,212 tokens,
  largest confidence gap 0.000000; 7 windows were empty on both). A window took 63.3 ms on ours and 72.5 ms on FluidAudio's (debug build, both in one process,
  ours always first).
  The Release iPhone app went from 19,045,341 bytes to 5,050,904 (`docs/perf/install-size-2026-12-21.md`).
  One difference is on purpose: FluidAudio's Greek alphabet filter throws away the "unknown" that stands for final
  sigma, so "της" came out "τη". Ours keeps it. The app doesn't offer Greek yet, so nobody saw this.
- **Confidence:** Ours. One Mac, one model build. Only one English window; the languages are the ones on this Mac.
  Not run on an iPhone yet.
- **Drives:** #340 steps 2 to 4 (FluidAudio leaves the app), the window goldens for #361.
- **Public use:** Careful (our own test; say "matched the previous engine word for word on our test recordings").
