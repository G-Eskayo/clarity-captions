# Speech packs from Google Play (#437)

Android's half of the iPhone's packs (ADR 0029, `docs/beta/asset-packs.md`): each speech pack is a **Play Asset
Delivery** asset pack, so Google hosts it and there's no server of ours. One module per pack in `android/packs/`,
named after the pack. That name is also the pack's folder:

```
speech_parakeet_v3_int8_v1/
  pack.json            id, languages, minimum app build, every file's size and sha256 (scripts/models/packs/)
  encoder.int8.onnx    decoder.int8.onnx    joiner.int8.onnx    tokens.txt
```

`stagePack` copies the model files in from the cache (`PARAKEET_PACK`) and checks each one against the committed
`pack.json`. A wrong file stops the build. The app checks every file again before first use, once per version.

| Pack | Delivery | On the phone | Play download (compressed) |
|---|---|---|---|
| The app (code, sherpa-onnx, the Swift core) | install | 62 MB (base 22 MB + arm64 libraries 40 MB) | 22 MB |
| `speech_parakeet_v3_int8_v1`: English + 24 European languages | **install-time** | 672 MB, stored uncompressed | about 480 MB (`get-size total`: 502 MB with the app) |
| Later languages | on-demand, chosen in setup | per pack | per pack |

**Against Google Play's limits** (compressed download; Android docs read 2026-12-27): base module 500 MB (ours: 22 MB),
one asset pack 1.5 GB (English: about 480 MB), all modules plus install-time packs 4 GB (ours: about 502 MB),
fast-follow plus on-demand packs 30 GB (none yet). Every limit has plenty of room.

**Why English is install-time:** the iPhone downloads Parakeet in the background while Apple's engine captions. Android
has no such engine, so a downloaded English pack would mean no captions until it arrived. Install-time comes with the
app from Google Play, so the first launch only checks it ("Getting ready", a few seconds once) and then captions.
The cost: Android wants about twice the install-time size free to install **and to update** the app (about 1.4 GB).
A small app update is still a small download, because Play patches only what changed.

**Later languages are on-demand.** Setup shows the iPhone's first-run step: *Learning Hebrew*, a progress bar and the
percent. Every stop has its reason and a button: no internet, stopped moving (90 s with no progress), not enough space
(checked before asking: twice the pack plus 100 MB), Play's wait-for-Wi-Fi with *Use mobile data* (Play's own
question), and a damaged pack (deleted and fetched once more; a second failure stops). Play keeps downloading if the
app closes. A pack Play has already unpacked is checked and used at the next launch.

## Tests

- **JVM (84 tests, `./gradlew :app:testDebugUnitTest`):** `ModelPacksTest` and `PackCheckTest` run against a fake Play
  that can go offline, drop the connection halfway, hang, repeat the same progress, run out of room, deliver a damaged
  or partial pack, or deliver a wrong `pack.json`. Mutation check: switching off the retry, the forward-only progress
  or the stall watch each fails tests.
- **Emulator (`play-local-test.sh`, bundletool 1.18.3 `--local-testing`, fresh API 35 emulator the iPhone 17's size):**

| Run | Bundle | Result |
|---|---|---|
| install → pack → captions | install-time | pack in the app's split APK; checked in about 8 s on first launch; first caption 2.6 s after Start; RSS 939 MB |
| second launch | install-time | ready before the first frame (checked once per version) |
| no network | on-demand | "Seal needs the internet once…" at once; network back + Try again → ready |
| storage full (600 MB free) | on-demand | "Not enough space for English…" before any download; space freed + Try again → ready |
| app killed at 44% | on-demand | opened again: it finished on its own and captioned |
| one byte of the downloaded encoder changed | on-demand | refused, deleted, fetched again, ready |
| Play's own copy damaged too | on-demand | refused twice → "The download didn't finish." + Try again; good copy back + Try again → ready |
| on-demand → captions | on-demand | first caption 2.4 s; RSS 935 MB (same as install-time: sherpa-onnx reads both into memory once) |

**Not provable on the emulator:** local testing reads packs from the phone's own storage, so a network cut *during* a
download and Play's wait-for-Wi-Fi can't happen there (Android docs say so). The JVM tests cover both. The first
internal-testing upload should repeat the kill and airplane-mode runs on a real phone.
