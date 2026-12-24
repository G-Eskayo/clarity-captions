# Android test app: a 30-minute conversation on the emulator (#341)

The first live Android numbers for Seal Speak: Parakeet v3 int8 (sherpa-onnx 1.13.8, CPU, 2 threads) captioning a
30-minute conversation in the test app (`android-test-app/`), with the shared Swift `TailCommitter` and
`AdaptiveHop` deciding what is final, exactly as on the iPhone. The app measured itself; the numbers below are its
own results file, unedited: [`android-test-app-emulator-30min.json`](android-test-app-emulator-30min.json)
(conversation 2; conversation 1 is a 60-second smoke run).

**Emulator numbers are not phone numbers.** The emulator runs arm64 code on the Mac Mini's Apple Silicon cores
through the hypervisor, with a fake battery and no thermal sensor. They show the app works end to end and give an
order of magnitude. The phone (Galaxy A26 5G / A16 5G) gives the real ones.

## Setup

| | |
|---|---|
| Device | Android emulator, `sdk_gphone64_arm64`, Android 15 (API 35), 4 cores, 4 GB RAM, on the Mac Mini |
| App | `0.1-test341` (1), release (not debuggable), arm64-v8a only |
| Pack | `parakeet-v3-int8` (`sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8`) |
| Audio | Recorded, played in at real time as if from the mic (no mic on the emulator): the AMI meeting clip (60 s, `fixtures/golden/speakers`) and `Apps/Spike/Resources/latency-fixture.wav` (18.7 s), each followed by 2 s of silence, looped for 1,800 s |
| Battery | **Simulated**: the driver unplugged the emulator's fake battery and stepped it down 1 % every 3 minutes, only to check the drain arithmetic end to end |

## Results

| Measure | 30-minute conversation |
|---|---|
| Conversation length | 1,800.4 s (audio heard 1,800 s) |
| Caption delay (sound to screen), median | **1,036 ms** |
| Caption delay, 95th percentile | **1,858 ms** |
| Delay until a word is settled, median / 95th percentile | 2,101 ms / 5,873 ms |
| Words timed | 4,713 |
| Real-time factor (decode time / audio time) | **0.334** (a third of real time spent decoding) |
| One decode: real-time factor, median / time, 95th percentile | 0.037 / 0.465 s |
| Decodes | 2,200 (one every 0.82 s on average, from AdaptiveHop) |
| Memory, peak / steady | **1,288 MB / 1,278 MB** (resident; `dumpsys meminfo` agreed: 1,283 MB at 30 min) |
| Battery drain | 18.0 % per hour: the simulated 1 % per 3 min (9 steps in 30 min), so the arithmetic is right; not a measurement. mAh per hour: none, the emulator's charge counter never moves |
| Battery temperature | 298.15 K (25 °C) throughout: the emulator's fixed value |
| Thermal status | none for all 1,800 s; headroom 0.427 (emulator values) |
| Crashes / ANRs | 0 / 0 |

Every field in the record is filled. Conversation 1 (60 s) leaves battery drain empty, as it should: less than five
unplugged minutes.

## What the numbers say

- **It keeps up.** A third of real time goes to decoding, with the emulator's four cores at 2 threads. A phone core
  is slower than an M-series core under the hypervisor, so the A26 may sit nearer 0.5 to 1.0: the number to watch.
  AdaptiveHop stretches the hop when decodes slow, so a slow phone shows up as longer caption delay, not a backlog.
- **Caption delay about 1 s median, under 2 s at the 95th percentile**, on the same hop logic as the iPhone.
- **Memory is the risk.** About 1.3 GB resident, mostly the 653 MB int8 encoder plus ONNX Runtime's buffers. Worth watching for
  low-memory kills on a 4 GB phone (the low-end A16 configuration); the meter records those as `low_memory` exits.
- **Steady**: `dumpsys meminfo` read about 1,120 MB resident at 5 and 10 minutes and about 1,280 MB from 15 minutes on (ONNX Runtime's arena
  growing for longer windows) and then stayed flat to the end.

## Still needs the real phone

Real battery drain (% and mAh per hour, screen on), real temperature and thermal throttling, a real microphone,
NNAPI/XNNPACK against plain CPU, and whether 2 or 4 threads is better on the A26's cores.
