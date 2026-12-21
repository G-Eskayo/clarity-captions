# Why live captions lose some of Parakeet's accuracy, and what gets it back (#285)

Measured 2026-12-21 on the M4 Mac mini against main at `3aa0f9c`. Recorded English conversations with accented
speakers (EdAcc, CC BY-SA 4.0). "Alone" is the same model given each clip whole (#145). Raw numbers:
[live-path-gap-2026-12-21.json](live-path-gap-2026-12-21.json).

## What it says

1. **The fix gets back about half of what the live path lost.** On the 40 test conversations, main's live captions
   are 2.8 points behind the engine alone (17.2% against 14.4%, CI +1.8 to +3.9). With the fix they are 1.5 behind
   (15.9%, CI +0.7 to +2.4): 1.3 points better than main (CI −2.3 to −0.4). Its own CI (13.9% to 18.4%) now takes in
   the engine-alone 14.4%; main's (14.8% to 19.9%) didn't. The live path still loses something.
2. **Most of the loss was the short context at the start of each window.** Words within 1.5 s of a window's start
   held three of every five extra errors.
3. **Lines finish sooner and redraw less, but the first word comes 0.05 s later and it costs more CPU.** Finished-line
   lag p95 drops from 2.08 s to 1.68 s, and 36% fewer words change on screen. The first word shows 0.05 s later at
   the median (0.07 s at p95), each decode takes 0.02 s longer, and captioning uses 27% more CPU time: the model reads
   more text before the new words in each window. The number of decodes doesn't change.

## Where the errors were

The live path decodes a window of recent sound twice a second. Until now each window started 1 s before the first
unsettled word. The model hears the words nearest the start of a window badly, because it has almost nothing before
them.

108 development conversations (113 minutes, 14,946 words), errors the live path makes and the engine alone does not:

| Where the word sat | Before: extra errors / words | After: extra errors / words |
|---|---|---|
| Within 1.5 s of the start of its window | **332** / 8,308 (4.0%) | 34 / 167 |
| First or last word settled together | 94 / 2,927 (3.2%) | 233 / 9,974 (2.3%) |
| Beside a pause of 1.2 s or more (a line break) | 40 / 324 (12.3%) | 44 / 518 (8.5%) |
| Anywhere else | 76 / 3,105 (2.4%) | 80 / 4,005 (2.0%) |
| **All** | **542** | **391** |

A word counts once, in the first row that fits, so words move down the table when they stop being near a window's
start. Three of five extra errors sat at the window's start. The count beside
line breaks didn't fall. Words in the wrong alphabet were not a cause (one in 36 conversations), so tying the model to the
caption language was not tried.

## The change

`TailCommitter`: the window now starts up to **8 s** before the first unsettled word. The encoder always reads 15 s, so
the longer window doesn't add encoder work. It reaches at most **1 s** back over a pause of 0.8 s or more: with the
sentence before it in the window, the model skipped some one-word turns ("Sure.").

Tried on the development conversations (paired against main, 95% CI):

| Rule | WER | Behind the engine alone | Against main | Clips with no words | Settled-word lag p50 / p95 |
|---|---|---|---|---|---|
| Engine alone | 12.1% | | | | |
| Main, 1 s | 13.5% | +1.4 (+1.0 to +1.8) | | 29 of 843 | 1.17 / 2.70 s |
| 8 s | 12.6% | +0.4 (+0.1 to +0.7) | −0.9 (−1.4 to −0.5) | 39 | 1.14 / 2.26 s |
| **8 s, 1 s over a pause (chosen)** | 12.7% | +0.6 (+0.2 to +0.9) | −0.8 (−1.3 to −0.4) | 32 | 1.14 / 2.35 s |
| 8 s, and 3 s in all after a long quiet | 12.9% | +0.7 (+0.4 to +1.1) | −0.6 (−1.1 to −0.2) | 30 | 1.14 / 2.37 s |

8 s alone scores 0.1 better, but drops ten more clips whole. A lost reply is worse for a reader than a wrong word, so
the pause rule stayed. On a third of these conversations, 2.5 s and 4 s of context did less than 8 s, waiting longer
before settling a word (1.0 s, not 0.6 s) made nothing better and captions 0.3 s later, and matching settled words
letter by letter changed nothing.

## The 40 test conversations

Main and the fix played at the same moment, in real time, through the app's whole live path (mic path, `--tail 0`).
**The test set was scored once, after the rule was fixed.**

| | Engine alone | Main | Fix | Fix minus main (95% CI) |
|---|---|---|---|---|
| WER | 14.4% | 17.2% (14.8 to 19.9) | 15.9% (13.9 to 18.4) | −1.3 (−2.3 to −0.4) |
| Behind the engine alone | | +2.8 (+1.8 to +3.9) | +1.5 (+0.7 to +2.4) | |
| First word on screen, p50 / p95 | | 0.29 / 0.91 s | 0.34 / 0.98 s | +0.05 (+0.04 to +0.06) / +0.07 (+0.04 to +0.10) |
| Finished line, p50 / p95 | | 1.01 / 2.08 s | 1.02 / 1.68 s | +0.01 (−0.01 to +0.03) / −0.40 (−0.64 to −0.20) |
| One decode, p50 / p95 | | 0.065 / 0.095 s | 0.085 / 0.105 s | |
| CPU time for 37 minutes | | 311 s | 395 s | +27% |
| Words redrawn on screen | | 2,335 | 1,507 | −36% |
| Sessions that left Parakeet | | 0 | 0 | |

Lag CIs resample conversations. The Mac was shared with other work, at the same moments for both builds; memory
pressure was normal except for the last six conversations (warning, both builds, no session left Parakeet).

## Other checks

- **Soft voices** (12 development conversations made 20 dB quieter): 14.6% before, 13.6% after (−1.0, −2.4 to +0.1).
- **Other languages** (Spanish, French, German, Italian, Portuguese, and each mixed with English; synthetic voices, 839
  words): 12 word errors before, 14 after. Every lone "sí", "oui", "ja" in a one-language conversation came out right.
  Small and synthetic: it shows nothing broke, not that it got better.
- **The simulated replay against real time** (10 development conversations): 9.6% simulated, 9.5% real.

## The regression check

`scripts/system-replay/check-live-gap.sh` replays recorded conversations through the app's own window and settling code
with a simulated clock, and compares them with the engine alone. **It fails when the 95% CI's lower end is above +0.6
points.** The limit was set from the development runs before the test set was scored. Main fails it (+1.4, +1.0 to
+1.8); the fix passes (+0.6, +0.2 to +0.9). It never uses the test split. Run it on every build before it ships.

## Not shown

A Mac, not an iPhone; clean recordings with digital silence between turns; no noisy room. Battery on the phone isn't
measured.
