# Clarity Captions — Android Plan (#259)

This plan describes what an Android version of Seal Speak would look like, synthesizing existing measurements and open questions from #43, #145, #158, #159, #160, #161, #200, and others. The goal is one document per ADR 0026: compare the engines the iOS version already uses against their Android paths, state plainly what isn't measured yet, and lay out the unresolved Decisions so the owner can choose.

## Engine

**Recommendation: Parakeet Ultra via sherpa-onnx.** The iOS version ships Parakeet Ultra on Core ML, and the same model weights run on Android via ONNX through sherpa-onnx. Measured data already supports the switch:

- **EdAcc overall (English, accented conversations):** Parakeet Ultra ONNX 16.1% WER (95% CI 14.9–17.2%) beats Apple SpeechAnalyzer's 17.2% (16.0–18.4%), measured on 32 shards, 17,528 clips, 31.4 hours, 122 speakers ([engine-accuracy-comparison.md](../perf/engine-accuracy-comparison.md), #145).
- **FLEURS (read speech, quiet):** Parakeet Ultra ONNX measured on three European languages, all beat Apple:
  - Spanish: 3.2% WER (2.7–3.7%) vs Apple 4.0% (3.4–4.5%)
  - French: 6.2% (5.5–6.9%) vs Apple 7.5% (6.7–8.3%)
  - German: 5.3% (4.7–6.0%) vs Apple 7.2% (6.5–7.9%)
  - Italian: Parakeet Ultra Core ML 2.2% (no ONNX Android data yet)
  - Portuguese: Parakeet Ultra Core ML 3.9% (no ONNX Android data yet)

  ([language-accuracy-comparison.md](../perf/language-accuracy-comparison.md), #158, #234).

**Speed note:** Every number above is Mac CPU (31.0× real time for Parakeet ONNX on 2012 Mac mini via sherpa-onnx; 115.6× real time for Apple SpeechAnalyzer on the same hardware). Android phone speed needs measurement; speed alone is not a blocker (the app shows transcripts with the hop clock, not wall-clock latency).

**Languages not yet covered:** Parakeet Ultra handles ~25 European languages and detects language automatically. Outside that:
- Japanese, Korean, Mandarin, Cantonese: not covered by Parakeet, candidates are SenseVoice, Zipformer, Whisper (none measured on Android yet, [cross-platform-engines.md](../research/cross-platform-engines.md) lists them)
- Indian languages: not covered; candidates same as East Asian
- Hebrew: Parakeet not measured; existing app uses Apple; Seal's own pack is planned for iOS (#201) and would carry to Android if built
- Arabic: not covered; not measured on iOS or Android yet

The recommendation assumes English + three measured European languages (Spanish, French, German) ship first; other languages follow once measured.

## Speaker labels

**Result from PR #294 (#160):** Sortformer v2 ONNX (via Recogment's export, CC BY 4.0) scores within the CI of the shipped v2.1 Core ML on the real-voice scoreboard (#276):
- **AMI test (16 meetings, 9.1 h):** DER 23.0% (19.3–26.1%) vs Core ML's 24.0% (20.4–27.3%), difference −1.0 (−3.2 to +1.0, includes zero)
- **CHiME-6 eval (31 windows, 5.2 h):** DER 44.8% (41.1–48.4%) vs Core ML's 42.5% (38.5–46.3%), difference +2.3 (+0.9 to +3.8, 2.3 points worse, mostly missed speech)

Sortformer v2 passes #271's ship rule on both sets (DER-on-screen CI overlaps fp16's, first-label time within 10%); on CHiME-6 specifically it is 2.3 points worse (+0.9 to +3.8, mostly missed speech). sherpa-onnx (untuned WeSpeaker/pyannote) far behind (~65% DER).

**Still open:** #160 carries the unresolved `android-speakers` Decision (which v2 / soniqo v2.1 / sherpa variant to use) and speed on a real Android phone. See the Decisions section below.

## Sound labels

**Status: unmeasured, #161 open.** No `docs/perf/` file exists for sound labels on Android or iOS yet. The Android path would be YAMNet (TensorFlow Lite / LiteRT, 521 AudioSet classes) per [cross-platform-engines.md](../research/cross-platform-engines.md); iOS uses Apple's `SoundAnalysis`. Neither has been scored against Seal's label set (laughter, applause, doorbell, etc.) yet.

**Blocker:** #161 runs the comparison test for sound-label accuracy. Until that's done, the Android plan assumes sound labels ship only after the measurement.

## Translation

**Result from #159:** Apple's Translation framework wins on FLORES-200 and WMT24++ speech transcripts across en→es, en→fr, en→de. ML Kit scores lower on caption-style tests (−3 to −18 chrF points vs Apple depending on language pair). OPUS-MT-big is competitive on FLORES but weaker on speech-style caption text. Latency: Apple ~59 ms median, ML Kit ~19–24 ms, OPUS-MT ~65–102 ms per line.

**Android candidates:**
- **ML Kit Translation:** ready-made, runs Android 8+, 59 languages including Hebrew, 30–50 MB per language, downloaded and managed by the app. Measured weaker than Apple on caption-style (−3 to −18 chrF depending on language pair).
- **OPUS-MT via CTranslate2 or Marian:** open models (OPUS-MT weights: Apache 2.0 / CC BY 4.0 depending on variant; Marian engine MIT), good on FLORES but needs a runtime we ship. No confirmed ready-made Android library; Bergamot ships inside Firefox on Android but not as a standalone SDK.
- **Apple's Translation framework:** iOS only; not available on Android.

**Still open:** #159's `android-translation` Decision picks which path to recommend. See the Decisions section below.

## Storage and language packs

**Base install size:** Parakeet Ultra ONNX size not yet measured on Android. Sortformer v2 ONNX ~350 MB. Play Asset Delivery (Android 5.0+) mirrors iOS's Background Assets:
- **Install-time (required):** the base app (~50 MB) plus the best caption engine for the phone's language and speaker labels, downloaded at first install.
- **Fast-follow (soft install):** the next-most-likely engine (e.g., Spanish captions on a Spanish phone, or additional language engines).
- **On-demand:** extra engines, translation languages, future expansions.

Each pack updates independently. Play Asset Delivery has caps on pack sizes and total app size; details need verification against current Play Console documentation.

**Model sizes (measured or known):**
- Parakeet Ultra ONNX: not yet measured on Android; on iOS Release it is 498 MB (6-bit quantization per #145)
- Sortformer v2 ONNX: ~350 MB
- YAMNet (audio classification, TFLite): ~3.7 MB
- ML Kit language models: ~30–50 MB per language (measured 45 MB for en→es, #159)
- OPUS-MT: ~79 MB (base model) to ~240 MB (big variant), per #159

**Seal's own packs (Hebrew, later Serbian):** sizes unknown, speculative; depends on the model and quantization chosen before build (#201 for Hebrew iOS, not yet scheduled for Android).

**per-app language (#200 ADR 0030):** Android 13+ `LocaleManager` + `locale_config.xml` lets users pick the app's language in Settings; AppCompat covers older Android. The app's UI ships all ~50 languages at ~0.6 MB total (like iOS), never as a pack.

## Google Play pricing

**Recommendation:** carry ADR 0007's one-time $4.99 USD, no-subscription/no-ads/no-IAP policy unchanged. Same reasoning: the app does one job well, the user owns their data, Seal profits once per install.

**Google Play fees and commissions (from model knowledge, cutoff January 2026; needs fresh verification):**
- Developer account registration: one-time $25 USD
- Google Play commission: 15% on the first $1M USD of revenue per year per developer account, then 30% above that (took effect July 2021; verify current rates in Play Console help)
- In-app billing: same commission structure if used (not applicable here, no IAP)

**Before anyone cites these figures externally, verify them against Google's current [Play Console help pages](https://support.google.com/googleplay/android-developer/answer/112622); this plan has no WebSearch access to check live.**

Regions: pricing is set per country. The base $4.99 USD is suggested; Play Console will auto-price other currencies.

## Parity (WER, latency, battery)

| Metric | English (EdAcc) | Spanish (FLEURS) | French | German |
|---|---|---|---|---|
| **WER** | | | | |
| Parakeet ONNX (Mac CPU) | 16.1% (14.9–17.2%) | 3.2% (2.7–3.7%) | 6.2% (5.5–6.9%) | 5.3% (4.7–6.0%) |
| Apple SpeechAnalyzer (Mac CPU) | 17.2% (16.0–18.4%) | 4.0% (3.4–4.5%) | 7.5% (6.7–8.3%) | 7.2% (6.5–7.9%) |
| Parakeet beats Apple? | Yes | Yes | Yes | Yes |
| **Latency (median, Mac CPU)** | | | | |
| Parakeet ONNX | 31.0× real time | (unmeasured) | (unmeasured) | (unmeasured) |
| Apple SpeechAnalyzer | 115.6× real time | (unmeasured) | (unmeasured) | (unmeasured) |
| **Speaker label DER** | | | | |
| Sortformer v2 ONNX (Mac CPU) | AMI: 23.0% (−1.0) | (same engine) | (same engine) | (same engine) |
| Sortformer v2.1 (iOS, Mac CPU) | AMI: 24.0% (baseline) | (same engine) | (same engine) | (same engine) |
| | CHiME-6: 44.8% (+2.3) | | | |
| | CHiME-6: 42.5% (baseline) | | | |
| **Battery** | (not measured; blocked on #141) | (not measured; blocked on #141) | (not measured; blocked on #141) | (not measured; blocked on #141) |

**Measurement device note:** EdAcc and FLEURS scored on M4 Mac mini (sherpa-onnx at 31.0× real time for English, 14.2–20.0× for FLEURS ONNX). Speaker labels on 2012 Mac mini (Recogment v2 at 0.25–0.30× real time). No Android phone or emulator speed measured yet.

**Battery parity blocked:** The iPhone baseline itself is #141 (open). Android battery parity is blocked on #141 first.

## UI parity

Each screen in `Apps/Spike/Sources/` maps to Android as follows:

| Screen | iOS | Android / Material equivalent | Difference |
|---|---|---|---|
| `ContentView` (live captions, Start/Stop) | SwiftUI list, system fonts | Jetpack Compose Lazy Column; Material 3 typography | — |
| `FirstRunView` (walkthrough) | SwiftUI card-stack animation | Jetpack Compose with Material transitions | Animation feels different; use Compose's built-in predictive back gesture |
| `TourOverlay` (tour highlights) | SwiftUI overlay, tap to advance | Compose Box overlay, same | — |
| `SettingsPage` | SwiftUI Form, system Settings link for language | Material 3 Settings list; system Settings link for per-app language (Android 13+, AppCompat fallback) | Android shows language picker directly in-app on older versions if needed |
| `CaptionLanguagePage` / `LanguageSettings` | iOS Settings > per-app Language | Android Settings > Apps > Seal > Language | Handled by system; app reads choice via `LocaleManager` (Android 13+) |
| `SavedConversationsView` | SwiftUI list, tap to view | Jetpack Compose Lazy Column with swipe-to-delete | Swipe gesture works similarly |
| `FaceToFaceView` (dual caption split) | SwiftUI VStack + caption direction per language | Compose Column + `layoutDirection` per caption language (like iOS, same rules: ADR 0030 §8) | — |
| `EarCenter` / `EarViews` (Ear feature) | SwiftUI, if implemented | Jetpack Compose | — |
| `AboutCreditsView` | SwiftUI Text + links | Material Composables + clickable AnnotatedString | — |
| `BetaFeedbackViews` | SwiftUI Form, mailto/feedback link | Material Form UI + intent to email | — |

**Key differences:**
- **Language choice:** Android 13+ `LocaleManager` via system Settings (ADR 0030 §2); app reads via `Locale.getDefault()`. On older Android, the app can offer a picker but reads from `Locale` (system-wide choice).
- **Right-to-left:** Compose's `CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl)` to override layout direction per caption language, same rules as SwiftUI's automatic mirroring (ADR 0030 §7, §9–§10); read via `LocalLayoutDirection.current`.
- **Text size:** Android system font-scale (Settings > Display > Font size) instead of iOS Dynamic Type; Compose respects it via `LocalDensity.current.fontScale` and `sp` units.
- **Back navigation:** Android's predictive back gesture and Material back button (usually a chevron or arrow), not iOS's `< Settings` title button (ADR 0030 §9).
- **Model downloads:** Play Asset Delivery instead of Background Assets (§ Storage and language packs above).
- **Microphone permission:** Android 6+ runtime permission, same flow; audio focus handling per ADR 0021.
- **Accessibility:** Material Composables have accessibility built in; check color contrast (WCAG AA, same as iOS, ADR 0030 §4; evidence `2026-10-29-seal-on-a-right-to-left-phone` for the audit).

## Chrome extension

**Recommendation: Skip.** Google Chrome ships its own on-device Live Caption at the OS/browser level for free, turning any audio on a tab, Zoom call, YouTube, etc. into captions shown in the bottom-right corner. A Seal extension would:
- Duplicate that feature for most use cases
- Serve desktop/tab-audio environments, not Seal's primary market (dinner table, phone on a table, CONTEXT.md)
- Require a separate JavaScript-based architecture and distribution outside Seal's app

**Otter (the competitive reference) has an Android app, a Chrome extension for Google Meet, and limited general-web presence**; Chrome's own built-in feature obsoletes the broader browser market for Seal's intended use (audio on any app/tab).

**Defer or revisit after:** Seal has real Android usage data and known user demand for desktop/tap-audio captions that Chrome's feature doesn't cover.

**Still open:** #43's `chrome-extension` Decision picks the final call. See the Decisions section below.

## Decisions

<!-- marvin:decisions -->

### android-translation: Which translation path should the Android plan recommend?

- [ ] A: ML Kit now — ready-made, on-device, 59 languages including Hebrew, but measured weaker than Apple's own translation on speech-style text (#159: −6 to −7 chrF / −0.12 to −0.14 COMET vs Apple on en-es)
- [ ] B: Hold for an OPUS-MT/Bergamot Android integration spike first — better measured quality (close to Apple on FLORES, #159), models Apache 2.0 / CC BY 4.0 (depending on variant), but no confirmed ready-made Android library yet (Bergamot ships inside Firefox, not as a standalone SDK)
- [ ] C: Defer translation to a later Android milestone; ship captions (+ speaker/sound labels once measured) first, translation after

### chrome-extension: Pursue, defer, or skip the Chrome extension (folded in from #43)?

- [ ] A: Skip — Chrome already ships its own on-device Live Caption at the OS/browser level for free, and a browser extension serves desktop/tab-audio, not Seal's primary environment (CONTEXT.md: the dinner table, a phone on or near a table); building one would duplicate a feature Chrome users already have, not add capability (recommended)
- [ ] B: Defer — revisit after the Android phone app ships and has real usage data
- [ ] C: Pursue — build it as a separate JavaScript extension (per #43's original scope), using the browser's on-device recognition or Whisper

## Risks and unknowns

1. **No engine has run on a real Android phone yet.** Every speed/WER number is from Mac CPU (M4 for Parakeet ONNX at 31× real time, 2012 i7 for Sortformer v2 at 0.25× real time). Phone speed, memory and Neural Engine behavior are unmeasured. Phone speed is not a gate (the app works with the hop clock, not wall clock), but memory and thermal behavior need a check on a device.

2. **#160 and #161 are open blockers to final engine choices, not blockers to this plan.** The plan names them, synthesizes what's known, and lays out the unresolved Decisions. Engine changes after measurement won't invalidate the plan's structure.

3. **Google Play figures need live verification.** This plan's commission and fee figures are from model knowledge (cutoff January 2026). Before anyone cites them externally, verify them against Play Console help pages.

4. **The small Android app itself is already approved separately** (marvin#1208, 2026-11-12) and should draw on this plan's settled choices as they land, not wait for every open item. When a Decisions lands (android-translation picks a path, android-speakers chooses a speaker model), those decisions inform the app's implementation.

5. **Sound labels are not in scope yet.** #161 is the measurement gate; this plan marks that section unmeasured rather than guessing.

6. **Non-European languages:** Hebrew for iOS is planned (#201); carry it to Android if built. For Japanese, Korean, Mandarin, etc., the cross-platform landscape isn't measured yet. This plan recommends English + three measured European languages (Spanish, French, German) ship first; other languages follow once measured per ADR 0026.
