# Seal's own Sortformer host gives FluidAudio's speaker labels frame for frame

- **Source:** our measurement, 2026-12-20, Mac mini M4. `SpeakerGoldenTests` (CaptionCore) runs the new host
  (`SortformerHost.swift` + `SortformerCoreMLStep.swift`) on three speaker goldens in `fixtures/golden/speakers/`
  (one minute of AMI ES2004a, far-field, four people, CC BY 4.0: plain, with silence around it, and stopped
  mid-chunk), each recorded from FluidAudio 0.17.5's `SortformerDiarizer` through the app's `LiveDiarizer`, with both
  model builds (fp16 on main, pal6 from PR #354). Two runs each.
- **What we took:** 100.00% of 0.08 s frames have the same set of speakers as FluidAudio on all three cases, both
  builds, both runs, with the same four speakers. A first version with the same maths in Double precision agreed on
  only 96.7–99.9% of frames: the streaming speaker cache turns last-bit mel differences into different labels. So the
  mel front end follows FluidAudio's Float arithmetic step for step (window placement, vDSP preemphasis, Float
  filterbank) and is checked bit for bit against FluidAudio's on real audio. The whole streaming path (chunking, FIFO,
  speaker cache compression, timeline) matches the Python port frame for frame on a model stand-in, so the Android
  reference and the Apple host are the same logic.
- **Confidence:** Ours. Three cases from one meeting, one Mac; the Neural Engine on an iPhone may round differently
  (it would move FluidAudio's output the same way, since both now feed the graph identical inputs).
- **Drives:** #340 step 1 (speaker labels move off FluidAudio), the golden format for #361.
- **Public use:** Careful (our own small test; say "matched the previous engine frame for frame on our test
  recordings").
