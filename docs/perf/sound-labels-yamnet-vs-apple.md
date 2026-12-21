# Sound labels: YAMNet against Apple's SoundAnalysis

For #161 (2026-12-20). Every number and the list of recordings:
[sound-labels-yamnet-vs-apple-results.json](sound-labels-yamnet-vs-apple-results.json). Code: `scripts/engine-eval/sound_eval`,
`scripts/sound-labels/apple-classify.swift`.

**Android should use YAMNet, with its own threshold of about 0.10 instead of the app's 0.65.** Set that way it catches about
as many sounds as the iPhone app does now (55% against 49%, averaged over the five sounds) with a similar number of false
alarms in meetings, but it puts a wrong label on more clips (19 of 260 against 2). At 0.65 it never captions laughter.

## Results on the test recordings

| Classifier | Names | Threshold | laughter | applause | doorbell | phone ringing | knock | Mean | Minus the app (95%) | Clips with a wrong label | False alarms per hour of meeting | Real laughs shown |
|---|---|---|---|---|---|---|---|---:|---|---:|---|---:|
| Apple, 3 s windows (the app) | exact | 0.65 | 18/65 (18–40%) | 41/61 (55–78%) | 11/27 (25–59%) | 23/60 (27–51%) | 44/60 (61–83%) | 49% | the app | 2 | 1.3 (2 laughter) | 58 |
| Apple, 3 s windows (the app) | exact | 0.40 (picked on dev) | 27/65 (30–54%) | 51/61 (72–91%) | 11/27 (25–59%) | 26/60 (32–56%) | 46/60 (65–86%) | 57% | +8 (+5 to +11) | 13 | 1.3 (2 laughter) | 99 |
| Apple, 3 s windows (the app) | wide | 0.65 | 18/65 (18–40%) | 48/61 (67–87%) | 11/27 (25–59%) | 30/60 (38–62%) | 44/60 (61–83%) | 54% | +5 (+3 to +7) | 3 | 1.3 (2 laughter) | 58 |
| Apple, 3 s windows (the app) | wide | 0.40 (picked on dev) | 27/65 (30–54%) | 53/61 (76–93%) | 11/27 (25–59%) | 32/60 (41–65%) | 46/60 (65–86%) | 60% | +10 (+7 to +14) | 16 | 1.3 (2 laughter) | 99 |
| Apple, 0.975 s windows | exact | 0.65 | 20/65 (21–43%) | 44/61 (60–82%) | 11/27 (25–59%) | 29/60 (36–61%) | 50/60 (72–91%) | 55% | +6 (+1 to +10) | 14 | 2.0 (2 laughter, 1 knock) | 23 |
| Apple, 0.975 s windows | exact | 0.90 (picked on dev) | 8/65 (6–22%) | 31/61 (39–63%) | 9/27 (19–52%) | 26/60 (32–56%) | 49/60 (70–89%) | 44% | -5 (-10 to +0) | 5 | 0.0 (none) | 1 |
| Apple, 0.975 s windows | wide | 0.65 | 20/65 (21–43%) | 50/61 (71–90%) | 11/27 (25–59%) | 34/60 (44–68%) | 50/60 (72–91%) | 59% | +9 (+5 to +14) | 15 | 2.0 (2 laughter, 1 knock) | 23 |
| Apple, 0.975 s windows | wide | 0.90 (picked on dev) | 8/65 (6–22%) | 36/61 (46–70%) | 9/27 (19–52%) | 29/60 (36–61%) | 49/60 (70–89%) | 47% | -3 (-8 to +3) | 6 | 0.0 (none) | 1 |
| YAMNet, 0.975 s windows | exact | 0.65 | 0/65 (0–6%) | 34/61 (43–67%) | 6/27 (11–41%) | 17/60 (19–41%) | 36/60 (47–71%) | 33% | -16 (-22 to -11) | 2 | 0.0 (none) | 1 |
| YAMNet, 0.975 s windows | exact | 0.10 (picked on dev) | 19/65 (20–41%) | 44/61 (60–82%) | 12/27 (28–63%) | 29/60 (36–61%) | 49/60 (70–89%) | 55% | +6 (+0 to +11) | 19 | 2.0 (2 laughter, 1 knock) | 39 |
| YAMNet, 0.975 s windows | wide | 0.65 | 0/65 (0–6%) | 36/61 (46–70%) | 6/27 (11–41%) | 25/60 (30–54%) | 36/60 (47–71%) | 37% | -13 (-18 to -8) | 5 | 0.0 (none) | 1 |
| YAMNet, 0.975 s windows | wide | 0.10 (picked on dev) | 19/65 (20–41%) | 48/61 (67–87%) | 12/27 (28–63%) | 33/60 (42–67%) | 49/60 (70–89%) | 58% | +8 (+3 to +14) | 29 | 2.0 (2 laughter, 1 knock) | 39 |

"Minus the app" is the difference in the mean, in points, with a paired bootstrap over the clips.

- **0.65 means different things to the two classifiers.** YAMNet's scores run lower, so one shared number hides what it hears.
- **Both miss a lot.** Laughter is the weakest: the app catches 18 of 65 laughter clips. These are short recordings by many
  people, some of them faint or acted, so a real room may differ either way.
- **The iPhone app could catch more.** Accepting near names (clapping, ringtone, giggling) raises it by 5 points with one
  more wrong label; also lowering the threshold to 0.40 raises it by 10, with wrong labels going from 2 to 16 clips.
  Nothing is changed here.
- **The app never captions a doorbell today.** Apple's name is `door_bell` and the app looks for `doorbell` (#370). The table
  uses the right name, so the app's real doorbell score is 0 of 27.

## How it was measured

- **Clips:** FSD50K's evaluation set, the first 60 openly licensed (CC0 or CC BY) clips of each sound; a clip can carry two
  sounds, and only 27 doorbells qualify. "Phone ringing" is FSD50K's Ringtone class. One second of silence goes before
  each clip and three after, so a short knock fills a whole window.
- **Training overlap:** YAMNet learned from AudioSet (YouTube) and FSD50K comes from Freesound, so the sources differ. A
  sound posted to both can't be ruled out. What Apple trained on isn't public.
- **False alarms:** four AMI meetings, 1.54 hours, at most a few events per row, so read those rates as rough.
- **Laughter in meetings, decided before scoring:** within one window plus a second of a laugh the AMI annotators marked,
  it is right; anywhere else it is a false alarm. These meetings laugh a lot: that covers 24% of the time for 3 s windows
  and 18% for 0.975 s, so laughter false alarms are somewhat undercounted.
- **Same rule for both:** the app's threshold test and its 3-second repeat rule. Apple was run with its default 3 s windows,
  as in the app, and at YAMNet's fixed 0.975 s; all overlap by half.
- **"Picked on dev":** the threshold with the best mean on 300 other clips while three other meetings stayed at or under
  one false alarm an hour.

## Names

| Seal label | Apple, exact | YAMNet, exact | Added by "wide" (both) |
|---|---|---|---|
| laughter | `laughter` | Laughter | giggle, snicker, belly laugh, chuckle |
| applause | `applause` | Applause | clapping |
| doorbell | `door_bell` | Doorbell | none |
| phone ringing | `telephone_bell_ringing` | Telephone bell ringing | ringtone, telephone |
| knock | `knock` | Knock | none |

YAMNet can produce all five labels.

## Not measured

Android itself: speed, battery and memory on a phone. The model is 4.1 MB. The run was on a Mac, with clean files rather
than a phone's microphone across a room.
