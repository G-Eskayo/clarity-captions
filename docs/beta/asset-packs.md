# Language packs from Apple's servers (#337, ADR 0029, ADR 0033 §4)

Seal's own caption models are not inside the App Store or TestFlight app. Each one is an **Apple-hosted Background
Assets pack** that downloads only when someone needs it. Hebrew is the first; every later language follows these
same steps.

## What's in a pack

One folder named after the pack id, at the root of the app's asset-pack space:

```
speech-he-zipformer-pal4-v1/
  pack.json                 id, languages, minimum app build, every file's size and sha256 (scripts/models/packs/)
  Encoder.mlmodelc/ ...     the model's files, exactly those in scripts/models/he-zipformer-pal4.sha256
```

- **Download policy: on demand.** The app asks for Hebrew when it is chosen as the caption language (in Settings or the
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
SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh      # the model, checked against its sha256 list
scripts/package-asset-packs.sh                         # build/asset-packs/speech-he-zipformer-pal4-v1.aar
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
   `build/asset-packs/speech-he-zipformer-pal4-v1.aar`. Use Transporter (drag the file in, then Deliver) or
   `xcrun altool --upload-asset-pack build/asset-packs/speech-he-zipformer-pal4-v1.aar --apple-id <app's Apple ID> -u <login>`.
   Wait for the "Ready for Internal Testing" email.
3. **Archive and upload the build** as usual (docs/beta/testflight.md). Internal testers get the newest processed
   pack version. For external testers, choose the pack version and submit it to TestFlight review with the build.
4. **On a phone with the TestFlight build:** choose Hebrew in Settings and watch the progress line. Caption a little
   Hebrew. Switch to English, then check that Settings → General → iPhone Storage → Seal Speak got about 39 MB smaller.
   Turn on airplane mode, choose Hebrew again (it says it needs the internet), turn it off, choose Hebrew, then turn
   airplane mode back on and caption.
5. **Release:** submit the pack version for App Review together with app version 1.1 (or on its own later).
