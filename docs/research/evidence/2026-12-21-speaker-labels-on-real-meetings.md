# Speaker labels on real meetings: what splits one person, and what a label rule can fix

- **Source:** our own replays (#91): AMI dev and test meetings (CC BY 4.0) and CHiME-6 eval windows (CC BY-SA 4.0)
  through the app's speaker path, scored by `scripts/engine-eval/speaker_eval`; write-up in
  `docs/perf/speaker-label-stability.md`, "Real meetings".
- **What we took:** one person alone stays one label; extra people appear when two talk, as one-line "ghosts" (a label
  rule can stop those) and as confident multi-second slot hops (it can't: those need a speaker-embedding model). The new
  rule cuts missed turns and lost short replies by about 4–5 points on both test sets at the same label speed, but
  doesn't move the monologue split rate, and costs about 6% more label changes while a line is open on AMI.
- **Confidence:** Moderate (two corpora, test scored once, CIs over recordings; far-field table microphones, not a
  phone in a hand).
- **Drives:** SpeakerLabelSmoother's settings; the case for a voice-embedding model as the next #91 step.
- **Public use:** Internal.
