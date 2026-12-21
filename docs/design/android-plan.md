# Android plan: Seal Speak 1.1 on Google Play (#259)

2026-12-21. The plan only, no Android code. Replaces the December 5 draft, which predates the decisions to ship 1.1 as base
captions on our own engines ([ADR 0034](../adr/0034-1-1-is-base-captions-on-our-own-engines-everywhere.md)) from one
shared backend ([ADR 0033](../adr/0033-one-engine-backend-across-devices.md)).

## In short

- **What ships:** the iPhone app's 1.1 without translation, with the same screens, words, colours and motion, for a one-time **$4.99**.
- **How:** a native Android app (Kotlin, Jetpack Compose). Our models run in their ONNX form through sherpa-onnx, and
  download from Google Play one language at a time.
- **The biggest unknown is speed.** No Seal model has been timed on an Android phone. Parakeet, the English engine, is
  the heaviest. So the first job is a speed test on a real phone, before any screens are built.
- **The longest fixed wait is Google's:** a personal account needs 12 testers for 14 days in a row before it can publish.
  We start that clock with an early working build, not the finished app.
- **Android waits for Japanese, Korean, Mandarin and Cantonese** (owner, 2026-12-21). We have no engine for them yet
  ([#385](https://github.com/G-Eskayo/clarity-captions/issues/385)), and 1.1 ships everywhere on the same day, so this also holds the iPhone and Mac.

## 1. What 1.1 on Android includes

| In 1.1 | Not in 1.1 |
|---|---|
| Live captions of the room, on our own engines | Translation of any kind (1.2, ADR 0034) |
| Speaker labels and sound labels | Call captions (Mac only, ADR 0027) |
| Caption language choice, one engine downloaded at a time | Face to face, headphone translation (1.2) |
| Saved conversations, kept 30 days and left out of backups | Tablet layouts beyond what scales by itself |
| First run, tour, Settings, credits | Widgets, Live Activity equivalents |

**The app keeps the screen awake while captioning, as on the iPhone.** The iPhone app has no background captioning yet
(ADR 0020 is deferred), so Android doesn't either. That also avoids Google's extra declaration and video for apps that
use the microphone in the background.

## 2. The app

| Choice | Plan | Why |
|---|---|---|
| Language and toolkit | Kotlin and Jetpack Compose | Compose draws everything itself, so our buttons, fades and colours can match the iPhone. Android's stock Material look is not used. |
| Android versions | Built for Android 16 (API 36), runs on Android 10 (API 29) and up | API 36 is Google's minimum for new apps since 2026-08-31. Android 10 is our choice, to be checked against speed. |
| Phones | 64-bit ARM only | The models are too heavy for older 32-bit phones. |
| Native code | Must support 16 KB memory pages | Required now for apps at our API level. Updates without it are blocked from 2027-02-01. Applies to sherpa-onnx and ONNX Runtime, so check their builds first. |
| Where the code lives | `Android/` in this repo | Same models, recordings, strings and tickets as the Apple apps. |

**Our engine logic** (when to commit a word, speaker smoothing, fallback rules) is about 1,860 lines of Swift. Whether
Android runs that same code or a Kotlin copy is settled by a one-day test already agreed on PR #338
([#362](https://github.com/G-Eskayo/clarity-captions/issues/362)). Swift's Android tools are now an official download
(Swift 6.4.4 with Android NDK 30). Either way, both apps must pass the same golden recordings
([#361](https://github.com/G-Eskayo/clarity-captions/issues/361)). PR #373 adds the first ones, for speaker labels.

## 3. Engines

| Job | Android engine | What we know | What we don't |
|---|---|---|---|
| English and European captions | Parakeet, ONNX, through sherpa-onnx | The v3 build (672 MB) beats Apple in 9 of 13 newer European languages, ties 3 and loses Greek | Phone speed and memory. The iPhone's better "Ultra" weights aren't on Android yet ([#333](https://github.com/G-Eskayo/clarity-captions/issues/333)) |
| Hebrew captions | Our zipformer, ONNX | The iPhone uses the same model in Core ML form | Phone speed; the Android build's own score |
| Vietnamese captions | Our VietASR fine-tune, ONNX int8 | 5.6% word errors on FLEURS, 5.7% on VIVOS (PR #377) | Phone speed. The owner hasn't picked this model yet |
| Speaker labels | Sortformer, ONNX | v2 is level with the iPhone's on meetings (−1.0 points, −3.2 to +1.0) and 2.3 points worse in noisy homes (+0.9 to +3.8). An int8 version is 142 MB | Phone speed. int8's full score is still being measured (PR #354) |
| Sound labels | YAMNet, 4.1 MB | At its own threshold it caught 55% of sounds against Apple's 49%, with more wrong labels (19 clips against 2) (PR #307). It has a class for each of the 13 sounds the iPhone captions from #394: Laughter, Applause, Doorbell, Telephone bell ringing, Knock, Music, Thunder, Dog (and Bark), Crying (and Baby cry), Shatter, Water tap (and Sink), Cough, Sneeze | Phone microphones across a room. The eight new sounds and the stop lines haven't been scored on YAMNet |

Where Ultra has been scored in ONNX form, it is close to the iPhone but not always level: Spanish 3.2% word errors against 2.8%,
French 6.2% against 4.5%, German 5.3% against 4.4%. That is a community export, so #333 makes our own.

**Languages Android can't caption yet:** Japanese, Korean, Mandarin and Cantonese. On the iPhone these run on Apple's
engine, and we have none of our own. **Decided (owner, 2026-12-21): Android doesn't launch until it has all four.**
Finding, scoring and packing those engines is [#385](https://github.com/G-Eskayo/clarity-captions/issues/385).

**Speaker labels, decided (owner, 2026-12-21):** start with Sortformer v2, which is ready now. The iPhone's v2.1 can replace it
later if we export it and it scores better.

## 4. The speed test comes first

On the M4 Mac, ONNX ran about a third as fast as Core ML for the same model. Parakeet also re-reads up to 15 seconds of
sound for every update, so a mid-range phone may not keep up. PR #375 was meant to measure this, but it failed review
and has no real numbers.

**The test (#341, redone):** a small app with no design, on a real mid-range phone, replaying the 20-second recording the
iPhone latency check uses. For each engine, record delay, memory, and heat over an hour. An emulator can prove that it
runs, not how fast.

**Pass:** the typical delay from spoken word to caption is no more than 10% over the iPhone's, measured on the same
recording (ADR 0015's budget). It also has to hold for an hour, with speaker labels running.

**If Parakeet fails**, in this order:
1. Try the phone's faster chips through ONNX Runtime, and longer gaps between updates.
2. Use a smaller streaming model for English. #344 tests small models trained on Parakeet's labels, Spanish first.
3. Launch on newer phones only, and say so on the store page.

If none of these work, 1.1's launch day has to change, or Android launches later. That would be the owner's call.

## 5. Downloads: a small app, then one language

The same idea as the iPhone's packs (ADR 0029), on Google's servers and never ours:

| Piece | Size | When it arrives |
|---|---|---|
| The app | Not measured | At install |
| Sound labels | 4.1 MB | Inside the app |
| Speaker labels | 142 MB (int8, if it passes) | Starts right after install |
| The chosen caption language | 672 MB for Parakeet; about 75 MB for a small one-language model | When the language is chosen, during first run |

- **Google's limits are not a problem:** 1.5 GB per pack, 30 GB in total for packs that download after install.
- **Fixing a model needs an app update** on Android. Apple's packs can be updated alone.
- **With no caption engine yet, nothing can be captioned.** The iPhone has Apple's engine to cover that gap and Android
  has nothing, so first run must show real progress and say when it's ready.
- Switching language removes the old engine once the new one is ready.

## 6. Looking the same as the iPhone

The baseline is the tag `v1.0-ui-baseline` plus everything approved since. Each screen gets its own ticket, and its PR
shows iPhone and Android side by side, light and dark.

| Screen | iPhone source |
|---|---|
| Captions, Start and Stop, pause veil | `ContentView.swift`, `MorphingControl.swift` |
| First run and tour | `FirstRunView.swift`, `TourOverlay.swift` |
| Launch animation | `LaunchOverlay.swift` |
| Settings, caption language list | `SettingsPage.swift`, `CaptionLanguagePage.swift` |
| Saved conversations | `SavedConversationsView.swift` |
| Credits and licences | `AboutCreditsView.swift` |

Differences Android forces, each needing the owner's OK with pictures:
- **Four of the six lettering choices are Apple's own fonts**, which can't ship on Android. Standard, Rounded, Serif and
  Typewriter need close open-licence matches. OpenDyslexic (the default) and Atkinson Hyperlegible come across as they are.
- **The back gesture** goes to the previous screen.
- **The microphone question** is Android's own window, as it is Apple's on the iPhone.

Text size, screen reader (TalkBack) and contrast are held to the same bar as on the iPhone. All UI languages and
right-to-left layout come from the same translations.

## 7. Google Play

- **Price: $4.99 once** (owner, 2026-12-21). **Set it before anyone can install the app from an open or closed test or the
  store.** Google lets a paid app become free, but an app that has been offered free can never become paid. It would need
  a new listing.
- **Payments profile:** needed for 1.1, because the app is paid.
- **Google's cut:** depends on country and programme. Google says 99% of developers who pay a fee qualify for 15% or less.
- **Testers:** Google makes people in closed tests buy a paid app. We can make up to 500 promo codes a quarter that give it
  free, so the 12 testers shouldn't have to pay. Google's page doesn't say codes work in closed tests, so try one first.
  Our own quick internal tests are free.
- **Account type, decided (owner, 2026-12-21): personal.** A personal account must have 12 testers opted in for 14 days in a row, then apply to publish.
  An organisation account needs a company and its D-U-N-S number. Google words the testing rule for personal accounts only.
- **Forms:** data safety (nothing collected, everything on the phone), content rating, target audience.

## 8. Order of work

Each step is its own ticket, filed once this plan is approved.

| Step | What | Needs | Done when |
|---|---|---|---|
| 1 | Speed test on a real phone (#341), Ultra export (#333) | **A test phone** | Every engine has a pass or fail |
| 2 | One-day Swift test (#362), golden recordings (#361) | Nothing | Shared code or Kotlin copy chosen |
| 2b | Japanese, Korean, Mandarin and Cantonese engines (#385) | Nothing | All four scored, chosen and packed |
| 3 | First app: the captions screen, English, live microphone | Steps 1 and 2 | It captions a real conversation; side-by-side pictures |
| 4 | Downloads from Google Play, speaker and sound labels | Step 3 | A fresh phone goes from install to captions |
| 5 | **Closed test starts: the 14-day clock** | Step 4, $4.99 set, 12 testers, promo codes | 14 days in a row with 12 or more testers |
| 6 | The other screens, one ticket each | Step 3 | Every pair approved |
| 7 | Store page, forms, then apply to publish | Steps 5 and 6 | Google approves |
| 8 | Release the same day as the App Store | Everything, including step 2b | #345 closes |

Steps 1, 2 and 2b can run at the same time, and so can 5 and 6. Testers get the new screens as updates during the 14 days.

**Where it's built:** the Mac mini has the Android tools, though only for Android 15 (API 35), so it needs the API 36 platform.
The Linux box (marvin#1786) helps later but nothing waits for it. Audio testing happens on the phone or the laptop, not on the Mini.

## 9. Risks

| Risk | What we do |
|---|---|
| Parakeet is too slow or hot on ordinary phones | Section 4, before building screens |
| 672 MB plus the model in memory is too much for cheap phones | Measure in step 1; set the minimum memory from it |
| The 14 days are interrupted because testers leave | Recruit more than 12 |
| Two copies of the engine logic drift apart | Golden recordings, run on both |
| Android holds back the iPhone release, most likely through the four new engines | Look at it again after step 1 and the first scores from step 2b |

## Sources

Google and Swift pages read 2026-12-21, listed in
[the evidence entry](../research/evidence/2026-12-21-google-play-rules-for-a-paid-app.md). Our numbers:
[Android vs Apple by language](../perf/europe-gap-languages-comparison.md),
[Spanish, French and German](../perf/language-accuracy-comparison.md),
[speaker labels](../perf/speaker-android-engines.md), [the shared backend](cross-device-backend.md), and PRs #307, #354,
#373, #375 and #377, which aren't merged yet.
