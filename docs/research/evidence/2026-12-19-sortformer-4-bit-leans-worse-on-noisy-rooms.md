# Sortformer at 4 bits passes our ship rule but leans worse on noisy rooms; 6 bits stays

- **Source:** our own measurement, [docs/perf/speaker-scoreboard.md § Step 2b](../../perf/speaker-scoreboard.md#step-2b-4-bit-and-a-mixed-plan-2026-12-19)
  (#271): the shipped fp16 Sortformer v2.1's head palettized data-free at 4 bits (per tensor and per 16 channels) and
  in a mixed plan (feed-forward at 4, the rest at 6), chosen on six AMI calibration meetings, scored through the
  app's live speaker path on AMI test (16 meetings) and CHiME-6 eval (31 windows) on a Mac mini M4, 95% bootstrap CIs
  and a paired build-minus-fp16 bootstrap.
- **What we took:** pal4g (71.5 MB) and mix46 (75.6 MB) both pass the ticket's ship rule (DER CI overlaps fp16's on
  both sets, first label within 10%). On CHiME-6 both are worse than fp16 on 21 of 31 windows (pal6: 14 of 31);
  mix46's paired difference excludes zero (+0.93, +0.10 to +1.85 points). Their apparent AMI improvement comes from
  four meetings where fp16 swaps two speakers early, not from better labels.
- **Confidence:** Ours, moderate: one run per recording, Mac only, sets too small to resolve a sub-point loss.
- **Drives:** #271: keep shipping pal6 (92.6 MB); pal4g is a documented option if size matters more.
- **Public use:** Careful: aggregate scores on public corpora (AMI CC BY 4.0, CHiME-6 CC BY-SA 4.0), with the caveat.
