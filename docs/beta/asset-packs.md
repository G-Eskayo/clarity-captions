# Seal's models from Apple's servers (#337, #387, ADR 0029, ADR 0033 §4)

No model is inside the App Store or TestFlight app. Each one is an **Apple-hosted Background Assets pack** that downloads
only when someone needs it. Every later language follows these same steps.

| Pack | Who gets it | Download |
|---|---|---|
| `diarizer-sortformer-pal6-v1`: speaker labels | everyone, starting with the install (`prefetch`) | 94 MB |
| `speech-parakeet-ultra-pal6-v1`: Parakeet | phones captioning in one of its 19 languages, English included (`onDemand`) | 493 MB |
| `speech-he-zipformer-pal4-v1`: Hebrew | phones captioning in Hebrew (`onDemand`) | 37 MB |
| `speech-el-parakeet-pal6-v1`: Greek (#331) | phones captioning in Greek (`onDemand`) | 493 MB |
| `speech-hi-indicconformer-pal4-v1`: Hindi (#428), IndicConformer 4-bit | phones captioning in Hindi (`onDemand`) | 86 MB |
| `speech-zh-xasr-pal6-v1`: Mandarin (#417), X-ASR 6-bit | phones captioning in Mandarin, zh-CN (`onDemand`) | 135 MB |

**Captions never wait on Parakeet or the speaker labels** (#387). Where Apple has an engine for the language (English,
Spanish, French, German, Italian, Portuguese), it captions until Parakeet is here and checked, and the next Start uses
Parakeet. Mandarin works the same way (#417): Apple's engine captions it until X-ASR is here, and takes over again
if the pack is missing or Seal's engine fails. Until the speaker labels are here, captions show none. The 13 languages Apple can't caption (Serbian joined them in
#204), Hebrew, Greek and Hindi (#428: Apple's live engine has no Hindi) wait for their pack, as before. `PackKeeper` does the background part: it looks at launch, on coming back to the front, and when the
caption language or the network changes.

**Mobile data** (owner, #200): a pack over 50 MB waits for Wi-Fi, says its size, and offers [ Use mobile data ]. The
exception is the speaker labels' first download, which iOS runs by itself as part of the install, under the phone's own
App Store setting. Build 11 has to show how that behaves.

## What's in a pack

One folder named after the pack id, at the root of the app's asset-pack space:

```
speech-he-zipformer-pal4-v1/
  pack.json                 id, languages, minimum app build, every file's size and sha256 (scripts/models/packs/)
  Encoder.mlmodelc/ ...     the model's files, exactly those in scripts/models/he-zipformer-pal4.sha256
```

- **Hebrew.** The app asks for it when it is chosen as the caption language (in Settings or the
  language list), or at first run when the phone's language is Hebrew. Until it is here, captions stay in the language
  they were in, on the engine that language uses.
- **Checked before use.** The app hashes every file against `pack.json` once per pack version (a fingerprint of
  `pack.json` and each file's size and date tells it when the pack changed). A pack that fails is deleted and asked
  for once more; a second failure shows the usual "couldn't finish the download" line and Try again. It is never used.
- **One caption engine at a time.** Choosing another caption language deletes the Hebrew pack once the new language
  is ready (ADR 0033 §4.2). Choosing Hebrew again downloads it again.
- **Airplane mode afterwards still captions**: finding and checking the pack never touches the network.

## Building a pack

```sh
scripts/fetch-diarizer-models.sh                       # each model, checked against its sha256 list
scripts/fetch-asr-models.sh
SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh
SEAL_ASR_MODEL=greek scripts/fetch-asr-models.sh
SEAL_ASR_MODEL=hindi SEAL_MODEL_SOURCE=local scripts/fetch-asr-models.sh   # no GitHub Release asset yet (#428)
SEAL_ASR_MODEL=mandarin SEAL_MODEL_SOURCE=local scripts/fetch-asr-models.sh   # no GitHub Release asset yet (#417)
scripts/package-asset-packs.sh                         # build/asset-packs/<id>.aar, one per pack
```

`pack.json` is generated from the sha256 list (`scripts/models/pack_json.py`), and a CaptionCore test checks the two
agree. A test can't tell whether Core ML loads the model from the pack folder on a real phone. The first TestFlight
build checks that.

## Updating a pack without an app update

Upload a new version of the same pack id. The system keeps downloaded packs current in the background, and the app
also asks (`AssetPackManager.checkForUpdates()`) at launch. The new files change the fingerprint, so the app checks
them again, and the engine uses them from the next Start, never mid-session.

A live version reaches **every installed app version**. So a model that older builds can't load gets a **new pack id**
(`...-v2`) and a new line in `ModelPackID`, never a new version of the old id. `minAppBuild` in `pack.json` is a
second guard: an older build ignores a pack that needs a newer one.

## Android (when there is an Android app, #43)

The same pack is a Play Asset Delivery **on-demand** pack holding the ONNX build (`builds.onnx` in `pack.json`,
cross-device-backend §3.4 and §4). Play packs update only with an app update.

## Owner steps (needs the App Store Connect account)

1. **Developer website, Identifiers:** let Xcode's automatic signing register the App Group
   `group.com.gileskayo.captions` and the new extension's ID `com.gileskayo.captions.packs`. Or add them by hand.
   Both the app and the extension need the App Group.
2. **App Store Connect → Seal Speak → Asset Packs (TestFlight tab):** upload
   every `.aar` file in `build/asset-packs/` (six with Hindi, #428, and Mandarin, #417). **Without them the app has no Parakeet and no speaker labels.** Until the Greek pack is there,
   choosing Greek in Settings says the download couldn't finish and captions stay in the language they were in; but a phone
   set to Greek can't get past its first run. So upload it before a build with Greek reaches anyone else. Use Transporter (drag the file in, then Deliver) or
   `xcrun altool --upload-asset-pack build/asset-packs/speech-he-zipformer-pal4-v1.aar --apple-id <app's Apple ID> -u <login>`.
   Wait for the "Ready for Internal Testing" email.
3. **Archive and upload the build** as usual (docs/beta/testflight.md). Internal testers get the newest processed
   pack version. For external testers, choose the pack version and submit it to TestFlight review with the build.
4. **On a phone with the TestFlight build:** choose Hebrew in Settings and watch the progress line. Caption a little
   Hebrew. Switch to English, then check that Settings → General → iPhone Storage → Seal Speak got about 39 MB smaller.
   Turn on airplane mode, choose Hebrew again (it says it needs the internet), turn it off, choose Hebrew, then turn
   airplane mode back on and caption.
   Then the same phone in English: Settings shows the download, captions work meanwhile, and a Start after it finishes
   shows speaker labels. Check the first Start after Parakeet arrives isn't slow.
5. **Release:** submit the pack version for App Review together with app version 1.1 (or on its own later).
