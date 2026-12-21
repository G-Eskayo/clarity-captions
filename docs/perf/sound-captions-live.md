# Sound captions, measured through the app's own code

For #394 (2026-12-21). The owner chose the sounds and the start and stop lines on PR #389, which measured the candidates from
files. This runs the same recordings through the app's own `SoundLabeler`, fed in microphone-sized pieces.
Numbers: [sound-captions-live-results.json](sound-captions-live-results.json). Code: `scripts/sound-labels/live-replay.swift`,
`long_mixes.py`, `score_live.py`.

**The app catches the eight new sounds exactly as often as the file test did, apart from music, which now has to last. In the
recordings held back for the test, one stop line was wrong in 72 minutes of lasting sounds, and none appeared without its start.**

## Each sound

| Sound | Caught, alone | Wrong, of about 1,000 other clips | In 9 h of meetings, table microphone | Worn microphones |
|---|---:|---:|---:|---:|
| Thunder | 57/60 (95%) | 3 | 1 | 0 |
| Sneezing | 43/47 (91%) | 10 | 1 | 2 |
| Music (at least 6 s of it) | 55/79 (70%) | 7 | 3 | 1 |
| Running water | 40/60 (67%) | 4 | 0 | 0 |
| Coughing | 38/60 (63%) | 3 | 10 | 14 |
| Dog barking | 37/63 (59%) | 4 | 1 | 3 |
| Glass breaking | 32/60 (53%) | 2 | 0 | 0 |
| Crying | 16/34 (47%) | 2 | 0 | 0 |

- **Coughing and sneezing:** about 1.1 and 0.1 lines an hour at the table microphone. 4 of the 10 coughs fall near one the
  annotators marked; the others may be real and unmarked, so 10 is the most that could be false.
- **Music:** 0.3 lines an hour in meetings, against 11 without the 6-second rule. 24 of the 79 clips are under 9 s, too short to be sure of passing it.
- **Sneezing's 10 wrong clips:** 6 are coughs, 2 crying.

## Start and stop

Which sounds get a stop line was decided on half of 120 long mixes: one minute of a sound looped, a minute of it with
equally loud talk over it, then a minute of the talk alone.

| Sound | Stop line? | Why |
|---|---|---|
| Music | Yes, after 9 s without a trace | It goes on, and its end is heard |
| Running water, crying | Yes, after 24 s | They go on. Talk hides them for longer, and at 15 s running water "stopped" 4 times in 12 files while it ran |
| Dog barking | No | It comes in bursts: even at 24 to 30 s, false stops remained under talk |
| Thunder | No | Separate rolls; "stops" would be said between two of them |
| Laughter | No | In meetings half of it lasts two windows (about 5 s) or less |
| Applause, phone ringing | No | Usually short. **We had no long recordings of them to test** |
| Coughing, sneezing, glass, knock, doorbell | No | Over when they're heard |

"A trace" is a score of 0.15, far below the 0.65 needed to show a sound: talk over music hides most of it, not all. A sound
that lasted under 6 s gets no stop line.

**Held-back half (12 files each, 24 minutes with the sound playing):**

| Sound | Shown | Extra start lines | False stops, alone | False stops, under talk | Said it stopped, within the last minute | Middle delay |
|---|---:|---:|---:|---:|---:|---:|
| Music | 10 | 0 | 0 | 0 | 9 | 30 s |
| Running water | 10 | 0 | 0 | 0 | 10 | 26 s |
| Crying | 9 | 0 | 0 | 1 | 8 | 24 s |

The delay is long because the test has people talking the moment the sound ends, and talk leaves faint traces of music. In
the tuning half music took 12 s.

## Position in the audio

The app used to give every buffer the frame position 0. **That never changed what was heard:** same windows, same scores, at
160, 1,365 and 4,096 samples a buffer. But every window then claimed to end at zero seconds, so the app timed sounds by
whatever had been fed when the answer came back. Start and stop rules need the true time, so buffers now carry their position.

## Not measured

A phone's microphone in a real room, a noisy restaurant, battery, and Android. The mixes loop one clip, which is steadier than
real life. The quiet gaps before a sound is shown again (6 to 60 s) and the wait for a break in the talk (2, 5 and 10 s) were
chosen, not measured.
