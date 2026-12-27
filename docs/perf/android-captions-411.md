# Android captions screen (#411): emulator results

The first real Android app (plan step 3): the captions screen, English, live microphone. Measured on the Mac mini's
arm64 emulator, sized like the iPhone 17 simulator (1206×2622 px, 3×), Android 15 image, app built for API 36.
Audio is recorded and played in as the microphone at real time (the emulator has none). **An emulator is not a phone**:
these numbers say the app holds up; a real phone (#341's) still has to say how fast it is.

## Setup

| | |
|---|---|
| App | `android/` (Kotlin + Compose), debug build, Parakeet v3 int8 through sherpa-onnx 1.13.8, 2 threads, CPU; the shared Swift TailCommitter + AdaptiveHop over JNI |
| Measuring | the #341 ConversationMeter, wired into every conversation; plus caption delay per 5 minutes (`DELAY_WINDOW`, the same definition) |
| Emulator | `seal-411`: 4 GB, 4 cores, arm64, Android 15 (API 35) Google APIs image, on the Mac mini (16 GB) |
| Driver | `android/emulator.sh` |

## 30-minute conversation (memory and delay must not grow)

AMI meeting clip + latency fixture, looped for 1,800 s at real time (`conversation-loop.pcm`, the #341 run's audio).

| Measure | Run 1 (2026-12-27 02:50) | Run 2 (04:23) |
|---|---|---|
| Conversation length | 1,800.3 s (audio heard 1,800 s), ended by itself | 1,800.4 s, ended by itself |
| Crashes / ANRs | 0 / 0 | 0 / 0 |
| Memory, peak / steady (resident, the meter) | 1,349 MB / 1,338 MB | 1,348 MB / 1,337 MB |
| Memory every 5 minutes (`dumpsys meminfo` PSS) | 0:10 935 MB (pack loading), 5:12 1,238, 10:14 1,244, 15:16 1,244, 20:17 1,252, 25:21 1,248 MB | 0:10 930, 5:11 1,082, 10:13 1,094, 15:15 1,241, 20:17 1,244, 25:22 1,247 MB |
| Caption delay (sound to screen), median / 95th percentile | **986 ms** / 1,795 ms (4,748 words) | **946 ms** / 1,754 ms (4,790 words) |
| Delay until a word is settled, median / 95th percentile | 1,961 ms / 6,658 ms | 1,921 ms / 6,412 ms |
| Real-time factor | 0.319 (2,264 decodes; one decode RTF median 0.032, time p95 0.409 s) | 0.304 (2,323 decodes; 0.031, 0.376 s) |
| First caption after Start | 2.8 s (includes loading the 640 MB pack) | 2.9 s |
| Thermal status | none throughout (emulator values) | none |

The #341 test build's 30-minute run on the same audio: 1,036 ms / 1,858 ms delay, 1,288 MB peak. The real screen costs
about 60 MB more memory (Compose and the caption list) and no delay.

**Delay per 5 minutes** (run 2, `DELAY_WINDOW` in the log). This counter takes a word again when a revision moves it,
so its figures run higher than the meter's single median; it is here for the trend, which is flat:

| Minutes | 0-5 | 5-10 | 10-15 | 15-20 | 20-25 | 25-30 |
|---|---|---|---|---|---|---|
| Words | 1,128 | 1,252 | 1,208 | 1,213 | 1,248 | 1,180 |
| Delay median | 1,562 ms | 1,662 ms | 1,567 ms | 1,612 ms | 1,579 ms | 1,636 ms |
| Delay 95th percentile | 3,523 ms | 5,317 ms | 3,961 ms | 4,674 ms | 3,850 ms | 4,342 ms |
| Resident memory at the end | 1,174 MB | 1,192 MB | 1,335 MB | 1,342 MB | 1,341 MB | 1,342 MB |

**Memory and delay do not grow.** Memory settles once onnxruntime has seen the longest windows (by 5 minutes in run
1, by 15 in run 2) and then stays within 10 MB for the rest of the half hour; delay stays level throughout.

## Caption delay, the iPhone's way (ADR 0015)

The iPhone's latency check plays `latency-fixture.wav` (18.7 s) through the live captioning path at real time and
times every word from the end of its sound to its first appearance on screen, finished or still being heard (ADR
0012). The same here: the fixture is played in as the microphone, the ConversationMeter times each word the same way,
and time to first caption is logged apart. A warm-up conversation is run first and discarded.

First try (no warm-up; run 1 was the first launch after the microphone test):

| Run | Caption delay median | 95th percentile | Words timed | Decode RTF median | First caption |
|---|---|---|---|---|---|
| 1 | 4,697 ms | 7,530 ms | 77 | 0.328 | 2.7 s |
| 2 | 1,500 ms | 3,218 ms | 88 | 0.050 | 2.1 s |
| 3 | 848 ms | 1,485 ms | 89 | 0.035 | 0.7 s |

Run 1 decoded ten times slower than runs 2 and 3: the emulator shares the Mini with other jobs, and a fresh process pays
for reading the pack from flash. That is why the check now runs a warm-up first.

With the warm-up (2026-12-27 04:20):

| Run | Caption delay median | 95th percentile | Words timed | Settled, median | Decode RTF median | First caption |
|---|---|---|---|---|---|---|
| 1 | 891 ms | 1,431 ms | 88 | 1,682 ms | 0.032 | 0.83 s |
| 2 | 917 ms | 1,587 ms | 92 | 1,682 ms | 0.032 | 0.79 s |
| 3 | 888 ms | 1,495 ms | 92 | 1,709 ms | 0.031 | 0.67 s |

**Median of the three runs: 891 ms; 95th percentile 1,495 ms; first caption 0.79 s.** The iPhone's baseline file
(`docs/perf/caption-latency-baseline.md`) still has no measured numbers, so there is nothing to compare against yet;
these become Android's baseline for ADR 0015's 10 % rule, on this emulator. On a phone they must be measured again.

## Microphone permission: denied, then granted later

`emulator.sh mic`, on the emulator, through Android's own dialog:

1. Fresh install: "Ready", [Start captions].
2. Start captions: Android asks; **Don't allow**: "The microphone is off." with "Seal needs the microphone…", and Start
   captions asks again.
3. Start captions, **Don't allow** again (Android stops asking): the pill becomes **Open Settings**, with "Captions need it.
   Open Settings and turn on Microphone for Seal Speak." (the iPhone's words for the same moment).
4. Open Settings opens the app's page in Android's Settings.
5. Turned on there, then back: the screen is "Ready" again, no leftover message.
6. Start captions starts captioning from the microphone straight away, no question.

All six checked on screen by `uiautomator` (pass). The same steps are JVM tests (`MainScreenTest`).
