# One memory warning no longer costs accuracy

- **Source:** our measurement, 2026-12-21, Mac mini M4 (`docs/perf/memory-warning-2026-12-21.md`). The whole-system
  replay on 9 EdAcc test conversations (1,805 words) with pretend memory warnings.
- **What we took:** after one warning the old build got 18.8% of words wrong and the new one 14.1%: 4.7 points fewer
  (95% interval 1.9 to 7.6). With no warning it is 15.6%; the gap between that and 14.1% is not a gain. Pausing the
  speaker names gave back 45 to 71 MB of the app's memory, and the 93 MB the Neural Engine held.
- **Confidence:** Ours. Few conversations, one Mac under load, pretend warnings. Not run on an iPhone.
- **Drives:** #284 (speaker names go first, Apple's engine only on a further warning).
- **Public use:** No (internal).
