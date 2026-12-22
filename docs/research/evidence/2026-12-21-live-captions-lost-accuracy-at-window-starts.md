# Live captions lost Parakeet's accuracy at the start of each decoding window, and 8 s of context gets half back

- **Source:** our own runs, #285, 2026-12-21, M4 Mac mini: 108 EdAcc development conversations (113 min) through the
  app's window and settling code with a simulated clock, then the 40 test conversations (37.0 min, CC BY-SA 4.0) in
  real time through the whole mic path, main `3aa0f9c` and the fix at the same moment. Scored with #145's normaliser
  against the same model given each clip whole; 95% CIs resample conversations. `docs/perf/live-path-gap.md`.
- **What we took:** three of five errors the live path added sat within 1.5 s of the start of a decoding window, which
  started 1 s before the first unsettled word. Starting it up to 8 s back (1 s over a pause) cut the test-set gap from
  +2.8 points (CI +1.8 to +3.9) to +1.5 (CI +0.7 to +2.4); the test set was scored once. Finished lines settle sooner
  (p95 2.08 → 1.68 s); the first word shows 0.05 s later and CPU time rises 27%.
- **Confidence:** Ours. A Mac, clean recorded conversation; not the iPhone, its battery, or a noisy room.
- **Drives:** #285 (the rule and the check-live-gap.sh regression check); what is left of the gap.
- **Public use:** Internal.
