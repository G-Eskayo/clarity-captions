# What a memory warning costs, before and after #284

Mac mini M4, macOS 26.7.4, the shipped models, the branch before main (#396) was merged in. Not run on an iPhone.

## Accuracy

The #273 replay (the microphone's own path, in real time) with pretend memory warnings: 9 EdAcc test conversations, 17
speakers, 12.6 minutes, 1,805 words. Warnings at 8 s, and at 8 s and 16 s. Lower is better.

| Session | Words wrong | 95% interval | Engine at the end |
|---|---|---|---|
| No warning | 15.6% | 10.9 to 19.0 | Seal's |
| One warning, now | 14.1% | 9.8 to 17.2 | Seal's, 9 of 9 |
| Two warnings, now | 17.7% | 12.4 to 21.1 | Apple's, 9 of 9 |
| One warning, before #284 | 18.8% | 13.6 to 22.2 | Apple's, 9 of 9 |

- **After one warning, the old behaviour got 4.7 points more words wrong than the new one** (95% interval 1.9 to 7.6,
  same conversations).
- **One warning isn't better than none.** Both are Seal's engine. Of the 27 fewer errors, 8 are one conversation where
  a [Knocking] label cut a sentence and the screen showed it twice (these builds are from before #396, which changed
  that); the rest is run-to-run difference, in both directions.
- Two warnings now against one before: 1.1 points fewer wrong, not a clear difference (interval -0.8 to 2.8).
- Longest quiet spell on screen around the switch: middle value 1.9 s now, 3.2 s before (0.6 s with no switch). The Mac
  was busy with other work, so treat the times as rough.

**What was left out.** The Mac was overloaded for part of the run. A session was thrown away and run again, by one rule
for every arm (19 sessions), if a model was missing, a model load timed out, or Apple's speech service crashed. The list was cut from
16 to 12, 10 and then 9 conversations for machine time, each time before any score was looked at. The two-warning
sessions were all run again after the handover was changed.

## Memory freed by pausing the speaker names

`testPausingTheLabelsFreesTheSpeakerModelsMemory`, the real speaker model, loaded and let go four times, run twice.

| | Loaded | After letting go |
|---|---|---|
| The app's own memory | 111 to 146 MB | 59 to 84 MB (45 to 71 MB less) |
| Held by the Neural Engine for it | 93 MB | 0 |

The two can overlap, so don't add them. Nothing piled up over the four rounds.

## Run it again

    system-replay run ... --path source --tail 0 --memory-warnings 8,16
    CAPTION_PARAKEET=1 swift test --filter testPausingTheLabels
