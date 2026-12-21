# Which other sounds can Apple's classifier hear?

For #388 (2026-12-21). It extends [the test of the five sounds Seal labels today](sound-labels-yamnet-vs-apple.md) to 18
more. Every number and the list of recordings: [sound-candidates-apple-results.json](sound-candidates-apple-results.json).
Code: `scripts/engine-eval/sound_eval/candidates.py`, `scripts/sound-labels/apple-classify.swift`.

**Thunder and sneezing are heard best. Music is heard well but needs a "lasting" rule. Running water, dogs, crying and
breaking glass are caught about as often as today's five sounds (49% on average), with few wrong labels. Door slams, crowds,
cheering and rain aren't good enough. Fire and smoke alarms are not reliable at all.**

## Results at the app's settings (3 s windows, 0.65)

"Over talk" is the same clip with meeting speech of equal loudness under it. "Wrong" is how many clips of *other* sounds
showed this label. "Meetings" is captions in 9.06 hours of meetings through a microphone on the table.

| Sound | Caught, alone | 95% range | Caught, over talk | Wrong, of about 1,000 clips | Meetings, in 9 h |
|---|---:|---|---:|---:|---:|
| Thunder | 57/60 (95%) | 86–98% | 57/60 (95%) | 3 | 1 |
| Alarm clock, **too few clips** | 11/12 (92%) | 65–99% | 11/12 (92%) | 8 | 0 |
| Sneezing | 43/47 (91%) | 80–97% | 30/47 (64%) | 10 | 1 |
| Music | 70/79 (89%) | 80–94% | 67/79 (85%) | 39 | **102** |
| Siren | 33/48 (69%) | 55–80% | 30/48 (62%) | 8 | 0 |
| Running water | 40/60 (67%) | 54–77% | 25/60 (42%) | 5 | 0 |
| Coughing | 38/60 (63%) | 51–74% | 31/60 (52%) | 3 | 10 |
| Dog | 37/63 (59%) | 46–70% | 31/63 (49%) | 4 | 1 |
| Car horn | 32/56 (57%) | 44–69% | 24/56 (43%) | 5 | 0 |
| Screaming | 34/61 (56%) | 43–67% | 24/61 (39%) | 7 | 0 |
| Glass breaking | 32/60 (53%) | 41–65% | 28/60 (47%) | 2 | 0 |
| Microwave | 30/60 (50%) | 38–62% | 17/60 (28%) | 1 | 0 |
| Crying, adult or baby | 16/34 (47%) | 31–63% | 14/34 (41%) | 2 | 0 |
| Rain | 38/87 (44%) | 34–54% | 39/87 (45%) | 4 | 0 |
| Cheering | 21/63 (33%) | 23–46% | 15/63 (24%) | 2 | 0 |
| Smoke or fire alarm, **too few clips** | 5/15 (33%) | 15–58% | 7/15 (47%) | 14 | 0 |
| Door slam | 17/63 (27%) | 18–39% | 13/63 (21%) | 16 | 4 |
| Crowd | 17/71 (24%) | 16–35% | 7/71 (10%) | 7 | 0 |

- **Fire alarms:** of 15, five were called a smoke detector. Others came out as a car horn, a telephone, a siren, an alarm
  clock or music. "Smoke detector" also appeared on 14 other clips, nine of them microwaves.
- **Coughs in meetings are partly real:** 4 of the 10 fall near a cough the annotators marked. The rest may be unmarked
  coughs, so 10 is the most that could be false.
- **Crying and screaming** get mixed up with each other, as do sneezing and coughing. Door slam appeared on 11 microwaves.
- Lowering the bar to 0.40 catches more rain (68%), cheering (62%) and door slams (62%), but door slam is then wrong on 32
  clips and on the table microphone appears 2.8 times an hour. Both other thresholds, 0.40 and 0.80, are in the results file.

## Music has to last

At the app's settings music would be captioned 11 times an hour in meetings (6.8 with worn microphones). We didn't listen
to those moments; most are probably false. Requiring several windows in a row fixes nearly all of it:

| Music must fill | Caught | Wrong clips, of 973 | Per hour, table microphone |
|---|---:|---:|---:|
| 1 window (3 s), as today | 70/79 | 39 | 10.9 |
| 2 in a row (4.5 s) | 64/79 | 19 | 0.9 |
| 3 in a row (6 s) | 55/79 | 7 | 0.3 |
| 4 in a row (7.5 s) | 47/79 | 0 | 0 |

Many music clips are only a few seconds long, so the drop in "caught" overstates the loss for a song. **These rows were
compared on the same recordings**, so the chosen length needs a check on others.

## Long sounds repeat today

The app shows a sound again if it's still there 3 s later. On clips of 16 seconds or more, thunder made 6 lines
in the middle case, dogs 5, music 5 and running water 3. `SoundLabelDetector` also remembers only the last sound, so two
sounds that alternate (music and a dog) would each repeat with no limit.

## How it was measured

- **Clips:** 1,052, all CC0 or CC BY, from [FSD50K](https://zenodo.org/record/4060432): up to about 60 to 90 of each sound from
  its evaluation set, plus 200 random clips with none of these sounds. The pad of silence, threshold and 3 s repeat rule are
  the same as in the first test.
- **Alarms:** FSD50K has one "Alarm" class, so fire alarms and alarm clocks were found by the uploader's title or tags. Fire
  alarms also use the development set (11 of 15). Fewer than 25 clips is marked "too few".
- **Apple's names** for each sound were fixed before scoring. They are in the results file.
- **Meetings:** AMI's 16 test meetings, 9.06 hours, CC BY 4.0, through worn microphones and through one table microphone,
  which is nearer to a phone on a table. Only laughs and coughs are marked in them, so a real door or dog counts as false here.
- **The live path:** the app feeds sound in small pieces instead of a file. Fed that way, with the app's own position
  numbers, the thunder, dog and sneeze clips gave exactly the same catches.
- **Not measured:** a phone's microphone across a room, a noisy restaurant, battery, and Android. The clips are mostly close
  recordings, so real rooms will probably do worse.

## The same sounds on Android

YAMNet has a class for all 18: Thunder, Alarm clock, Sneeze, Music, Siren, Water tap (and Sink), Cough, Dog (and Bark), Vehicle
horn, Screaming, Shatter, Microwave oven, Crying (and Baby cry), Rain, Cheering, Smoke detector (and Fire alarm), Slam and
Crowd. **None was scored.** The first test showed it needs its own threshold, about 0.10 instead of 0.65.
