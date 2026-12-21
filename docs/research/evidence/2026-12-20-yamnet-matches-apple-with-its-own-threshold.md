# YAMNet catches about as many sounds as Apple's classifier, once it has its own threshold

- **Source:** our own run, `docs/perf/sound-labels-yamnet-vs-apple.md`: 260 [FSD50K](https://zenodo.org/record/4060432)
  clips (CC0 and CC BY only) and 1.54 hours of [AMI](https://groups.inf.ed.ac.uk/ami/corpus/) meetings (CC BY 4.0).
- **What we took:** averaged over five sounds, the app's Apple classifier caught 49%. YAMNet caught 33% at the app's 0.65
  threshold, with no laughter at all, and 55% at 0.10, a threshold picked on other recordings (+6 points, 95% interval 0 to
  +11). At 0.10 it put a wrong label on 19 clips against Apple's 2. False alarms in meetings were few for both.
- **Confidence:** Moderate. Real recordings and a held-out threshold, but short clips on a Mac, 27 doorbells, and too few
  false alarms to rank the two on them.
- **Drives:** #161: an Android build should use YAMNet with a threshold of about 0.10, not the iPhone's 0.65. Also #370.
- **Public use:** Careful: say "about as many sounds", not "better".
