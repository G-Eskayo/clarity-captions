# One engine backend across every device (#336)

Design for [[0033]]. No app code. 2026-12-19. Updated the same day with the owner's decisions on PR #338.

The owner (2026-12-19): *"I am trying to get to a backend that would work across all devices."* And: *"if we are fine
tuning our own languages and they are beating Parakeet, will we be able to replace Parakeet soon with something
smaller and more efficient?"* This doc answers both. Everything marked **measured** has a file or a command behind it;
everything marked **estimate** does not, and says what would measure it.

## 0. Scope set by the owner (2026-12-19)

- **The base app holds one caption-language engine at a time**, which the user chooses. Translation (the paid add-on)
  allows up to about **four** languages. The aim is the smallest install; the app never carries every language.
- **No server of our own.** Packs download from Apple-hosted Background Assets on Apple devices and Play Asset
  Delivery on Android ([[0029]]).
- Because a user downloads only one or two languages, **a 498 MB Parakeet pack used for a single language is the case
  to beat**, and per-language students of about 40 MB are the target (§8).

## 1. Short answer

**Recommended, with one change to the proposal.** Make the ONNX file the master copy of every model, give every
model one engine contract that both platforms implement, use one pack format everywhere, and keep Core ML as the
runtime on Apple devices. The change: **an Apple device gets only the Core ML build, and the iPhone app does not carry
ONNX Runtime** unless a model can't be converted. "One backend" means one model source, one contract, one pack
format and one scoreboard, not one runtime binary on every device.

Why the change, from what is already measured:

| Same model, same clips | Core ML (Apple fast path) | ONNX through sherpa-onnx / ONNX Runtime | Source |
|---|---|---|---|
| Vietnamese gipformer, speed on the M4 | 4-bit: **175×** real time | int8, 4 CPU threads: **51×** | PR #334 `vietnamese-coreml-comparison.md` |
| Vietnamese gipformer, size | 4-bit: **39.7 MB** | int8: **73.2 MB** | same |
| Vietnamese gipformer, CER | 3.8% (3.4–4.3) | 3.6% (3.2–4.1) | same (tie) |
| Greek Parakeet fine-tune, speed on the M4 | fp16: **66×** | fp32 ONNX Runtime: **20×** | PR #335 `greek-vs-apple.md` |
| Parakeet v3, Russian FLEURS WER | pal6 Core ML: **3.9%** | sherpa-onnx int8: **5.3%** | PR #330 `europe-gap-languages-comparison.md` |

Core ML is about 3× faster on the same Mac for the same model, and its 4-bit palettized builds are about half the size
of the int8 ONNX builds. Both are Mac numbers, not iPhone numbers (§6 says how to get the iPhone ones). Carrying both
builds on a phone would roughly double each pack for no benefit to that phone.

## 2. What exists today (measured from the repo, main at `e078a6c`)

| Piece | Runs on | How | File |
|---|---|---|---|
| Captions, Parakeet languages | iPhone, iPad, Mac | Parakeet Ultra 6-bit Core ML through **our own** host (#340 step 2; was FluidAudio `AsrManager`), re-decoding a window, our `TailCommitter` | `ParakeetBackend.swift`, `ParakeetHost.swift`, `ParakeetCoreMLGraphs.swift`, `TailCommitter.swift` |
| Captions, Hebrew | iPhone, iPad | ivrit.ai streaming zipformer 4-bit Core ML, **our own** Core ML host | `ZipformerBackend.swift`, `ZipformerDecoder.swift` |
| Captions, every other language; fallback | iPhone, iPad, Mac | Apple `SpeechAnalyzer` / `DictationTranscriber` | `SpeechRecognizerBackend.swift` (`AppleSpeechBackend`) |
| Engine choice | | `SealModel.forLanguage` + `CaptionEngineRouting.parakeetLanguages` + `EngineFallbackPolicy` | `EngineFallbackPolicy.swift`, `Apps/Spike/Sources/CaptionEngineFactory.swift` |
| Speaker labels | iPhone, iPad, Mac | Sortformer v2.1 Core ML through **our own** host (#340 step 1; was FluidAudio `SortformerDiarizer`) | `LiveDiarizer.swift`, `SortformerHost.swift`, `SortformerCoreMLStep.swift` |
| Translation | Apple only | Apple `Translation` framework | `TranslationCenter.swift` and others (`import Translation`) |
| Spoken voice (ear translation) | Apple only | `AVSpeechSynthesizer` | `EarCenter.swift` |
| Language ID (face to face, Mac router) | Apple only | `NLLanguageRecognizer` (text) | `FaceToFaceLanguages.swift`, `MacTranslationRouter.swift` |
| Sound labels | Apple only | `SoundAnalysis` | `SoundLabeler.swift` |
| Pack manifest | shared | `LanguagePack` (`pack.json`: id, kind, languages, engine, min build, files + sha256) | `LanguagePack.swift` (#221) |
| Pack download | **not built** | no Background Assets code in the app yet | |
| Android | **eval only** | ML Kit translation harness; sherpa-onnx scoring on Linux/Mac | `scripts/engine-eval/mlkit-android/`, `linux-sherpa-*.sh`, `speaker_onnx/` |

The engine logic that is ours, not a model, is about **1,860 lines of Swift** (feature front ends, zipformer decoder,
tail committer, speaker smoothing and alignment, fallback policy, pack manifest; `wc -l` over those files). That is
the code an Android app has to have too (§5).

What is already "ONNX first": the Hebrew, Vietnamese and Arabic Core ML builds are made **from the ONNX file** by our
own translator (`scripts/engine-eval/zipformer_coreml/onnx_mil.py`, extended for FastConformer in PR #329), and the
same ONNX file is scored as the Android build. Parakeet and Sortformer are the exceptions: their Core ML builds come
from FluidInference's conversion, and their ONNX builds are third-party exports (sherpa-onnx's Parakeet int8,
soniqo's Sortformer v2.1).

## 3. The design

### 3.1 Layers

```
  Platform layer (per device)    audio capture · Live Activity / Lock Screen · call captions · store download API
  ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
  Engine contract (same on all)  CaptionEngine · SpeakerLabeler · Translator · Voice · LanguageID
  ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
  Engine logic (same behaviour)  fbank/mel front ends · transducer & CTC decoders · TailCommitter · emitter ·
                                 speaker smoother/aligner · fallback policy · routing table · pack verification
  ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
  ModelRunner (per device)       Core ML (Apple)  |  ONNX Runtime, via sherpa-onnx where it fits (everything else)
  ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
  Model (one master)             model.onnx  →  Core ML build made from it by onnx_mil.py, scored side by side
```

The key seam is **ModelRunner**: "run this graph on these named tensors, give me the named outputs". Because the Core
ML build is generated from the ONNX graph by our translator, the input and output names, shapes and meaning are the
same on both runtimes. Everything above the seam is plain logic and can be tested once with the same fixtures.

### 3.2 The engine contract both platforms implement

Today's `SpeechRecognizerBackend` is close, but it takes `AVAudioPCMBuffer` and mixes Apple's engine in. The
platform-neutral contract keeps only the 16 kHz path the Seal models already use:

- **CaptionEngine** (speech to text)
  - `prepare(pack)` loads the model from a verified pack folder; never opens the microphone.
  - `start() → stream of RecognizedPiece` (text, isFinal, words with times, start/end), the type that exists today.
  - `feed(samples16k, level)`, `skip(to:)`, `settle()`, `finish()`, `cancel()` exactly as today.
  - `onTrigger(loadFailed | noWordsFromSpeech | memoryWarning | thermal)` feeds the same `EngineFallbackPolicy`.
  - Two model shapes behind it:
    - **Streaming** (zipformer transducer): fixed chunks (1.28 s), state carried between calls, each sample encoded
      once. Hebrew, Vietnamese.
    - **Windowed offline** (Parakeet TDT, FastConformer CTC): re-encode a window each hop, words committed by
      `TailCommitter` when two decodes agree. Parakeet, Greek fine-tune, Arabic.
- **SpeakerLabeler**: `feed(samples16k)`, per-frame speaker activity for up to 4 speakers; the existing
  `SpeakerLabelSmoother` and `SpeakerAligner` turn it into labels on caption lines. The #160 Python port already
  reproduces the app's path on ONNX (99.0% of frames the same, `speaker-android-engines.md`), so this contract is
  proven on both runtimes.
- **Translator** (later, #325): `translate(finalText, from, to) → text`, on finals only, with the same commit rule
  the app uses for Apple's Translation today.
- **Voice** (later): `speak(text, language)`, for ear translation.
- **LanguageID** (later): `identify(text or audio) → language + confidence`.

### 3.3 Models: one master, two builds, both scored

1. The **ONNX file is the master**, pinned by Hugging Face revision and sha256, kept on the cold store and as a
   GitHub Release asset (backup and build source, §4.3).
2. The **Core ML build is generated from it** (`onnx_mil.py`), then compressed (palettized 4/6-bit) and checked
   against ONNX Runtime on the same clips, as #319, #320 and #331 do now.
3. The **Android build** is the ONNX file itself or an int8 version of it (ONNX Runtime's dynamic quantization, as
   sherpa-onnx's published int8 builds are).
4. **Both builds are scored on the same clips with the same scorer and confidence intervals**, and each must pass the
   ship rule on its own. The Russian numbers above show why: the same Parakeet weights are 3.9% as pal6 Core ML and
   5.3% as int8 ONNX, so the Android build's quantization is its own decision, not inherited.

### 3.4 Packs: one format, one build per device

- `pack.json` (`LanguagePack`) gains a `builds` map: `{"coreml": [files], "onnx": [files]}` with sizes and sha256
  per build. The pack id, languages, credit line and minimum app build are shared.
- The release step uploads the **Core ML files to Apple** and the **ONNX files to Google Play**. A phone downloads
  only its own build.
- The language → engine table (`CaptionEngineRouting`) becomes data shared by both apps (a JSON file in CaptionCore,
  read by both), with the score that put each language there.

### 3.5 Runtimes per device

| Device | Captions and speakers | Why |
|---|---|---|
| iPhone, iPad, Mac | **Core ML**, through our own hosts | ~3× faster on the M4 for the same model (§1); 4-bit palettes; the Neural Engine is the battery path |
| Android | **ONNX Runtime**, through sherpa-onnx for the models it supports (zipformer, Parakeet TDT, NeMo CTC); ONNX Runtime directly for Sortformer streaming, which sherpa-onnx doesn't host | Runs on every Android phone; NNAPI/QNN execution providers later |
| Windows, Linux | ONNX Runtime (CPU; DirectML or CUDA where present) | Same files as Android |
| Web | sherpa-onnx WASM, **small models only** | The published Parakeet WASM bundle is 486–488 MB (sherpa-onnx v2.0.4 release assets): not a web download. A 40 MB student is |

### 3.6 What stays per platform

- **Audio capture**: AVAudioEngine and the Mac process tap on Apple; AudioRecord on Android.
- **The fast path**: Core ML hosts on Apple. On Android, the choice of ONNX Runtime execution provider per chip.
- **System features with no cross-platform form**: Live Activities and the Lock Screen, call captions (Mac process
  tap, [[0027]]), Apple's Live Translation in calls, interruptions and audio-session rules. Android gets its own
  equivalents (a foreground-service notification, its own caption overlay) under #259's 1:1 rule.
- **Store download API**: `AssetPackManager` (Apple) vs Play's `AssetPackManager` (§4).

## 4. Packs without a server of our own

### 4.1 What each store allows (from `smallest-install-and-language-packs.md` §4, with its citations)

| | Apple-hosted Background Assets | Google Play Asset Delivery |
|---|---|---|
| Size | 200 GB and 200 packs per app; no per-pack limit published | 1.5 GB per pack, 100 packs, 30 GB on-demand + fast-follow (compressed sizes) |
| When it downloads | `essential` (with install), `prefetch` (starts with install, finishes in background), `onDemand` (when the app asks) | install-time, fast-follow, on-demand |
| Update a pack without an app update | **Yes.** A new live version reaches every installed app version, so a model older builds can't load needs a **new pack id** ([[0029]] §5) | **No.** Packs update only with an app update |
| Remove | Yes, the app can remove a pack | Yes, `removePack` |
| Mobile data | Over 200 MB, the usual cellular rules | Over 200 MB, waits for Wi-Fi unless the app shows Play's confirmation dialog |
| Review | Packs go through App Review | Part of the app bundle review |
| Cost | Included in the Developer Program membership | Included in the Play developer account |
| OS floor | iOS / iPadOS / macOS 26 | Play Core library |

Neither needs a server of ours, neither sees user data, and both are free beyond the store accounts Seal already
needs. **Play for On-device AI** (beta, "AI packs" targeted by device model, chip and RAM, up to 1.5 GB each) is
worth trying for Android model packs once it leaves beta.

### 4.2 What it means for the one-engine-at-a-time rule

- The caption-language pack is `onDemand` / on-demand: Seal requests it when the user picks the language and removes
  the previous one when the user switches. Speaker labels are `prefetch` / fast-follow for everyone.
- Translation add-on: up to four language packs, each on-demand.
- On Android, fixing a model means shipping an app update. On Apple a pack can be fixed alone. Plan Android model
  updates with app releases.

### 4.3 Where GitHub Releases fit

The Parakeet and Hebrew models are GitHub Release assets (`models-ultra-pal6`, #298 for `models-he-zipformer-pal4`).
Those are **build and backup sources**: the fetch scripts pull them into Debug, simulator and evaluation builds and
into the pack-building step, so the cold store is never a model's only copy. The shipped app never downloads from
GitHub. That fits "no server of our own": no user ever talks to GitHub, and nothing of ours runs.

## 5. Engine logic on two platforms: port, shared Swift, or a shared core

The ~1,860 lines of engine logic (§2) must behave the same on Android. Three ways:

| Option | Cost | Risk |
|---|---|---|
| **A. Port to Kotlin, one set of golden fixtures** (recorded audio → expected pieces and labels, JSON) that both test suites must pass | Two copies to keep in step; fixtures catch drift | Low; the #160 Python port already showed a port can match the app 99% frame for frame |
| B. Compile CaptionCore's pure logic for Android with Swift's Android SDK | One copy | The Swift SDK for Android is new (a preview from swift.org's Android workgroup, late 2025, as far as we know); Swift + JNI on Android is little-trodden; not checked here |
| C. Rewrite the logic as a Rust or C++ core with Swift and Kotlin bindings | One copy, also serves Windows/Linux/web | A rewrite of working, tested code; a third language in the repo; the biggest up-front cost |

**Decided (owner, PR #338): spike B for a day first (#362), then choose between A and B**, before #259 writes engine
logic in Kotlin. C only if a third platform (Windows or web) becomes real. Whichever wins, the golden fixtures are the
contract.

**Spike B done (#362, [`docs/perf/android-swift-sdk-spike.md`](../perf/android-swift-sdk-spike.md)):** TailCommitter,
unchanged, gives the Mac's output byte for byte from a Kotlin app on an arm64 emulator (release and debug, Hebrew and
NFC/NFD Vietnamese). The JNI boundary costs about 1–2 µs per hop. Size per ABI: +21 MB download on all of Foundation,
+4.7 MB on Foundation Essentials. It needs the swift.org toolchain, not Xcode's. 26 of 100 CaptionCore files build as
they are. The A-or-B choice is the owner's, on the spike's PR.

## 6. Costs and risks

### 6.1 App size of bundling ONNX Runtime + sherpa-onnx on iOS (measured)

sherpa-onnx v1.12.35 `ios-no-tts` release (the last one with an iOS build; it carries ONNX Runtime 1.17.1 with its
Core ML execution provider). Linked into a minimal arm64 iOS program that creates a streaming recognizer, an offline
recognizer and a speaker-diarization pipeline, `-Os -dead_strip`, then `strip -x`:

| | Size |
|---|---|
| Static libraries as shipped (onnxruntime.a 64.6 MB + sherpa-onnx.a 13.8 MB) | 78.4 MB (not what an app pays) |
| **Linked into the app, stripped** | **16.1 MB on disk** |
| Same, `zip -9` (download estimate, as in `install-size-2026-10-29.md`) | **5.8 MB** |

Against today's 26.4 MB of non-model app, that is about **+61% of the code size**, or +2% of a Parakeet user's
install. A custom ONNX Runtime "minimal build" with only the operators our models use is usually several times
smaller (**estimate**, not built here; it also needs models in ONNX Runtime's own `.ort` format). Under the
recommendation the iPhone app pays **0 MB**, because it doesn't carry ONNX Runtime.

### 6.2 Battery and speed on iPhone

- **Measured (Mac only):** Core ML is about 3× faster than ONNX Runtime on CPU for the same model (§1).
- **Not measured:** the iPhone. ONNX Runtime has a Core ML execution provider, but it hands over only the parts of the
  graph it supports and runs the rest on CPU; how much of our graphs it takes is unknown.
- **Risk if ONNX ran on iPhone:** Parakeet re-encodes a 15 s window every hop ([[0025]]), so 3× the compute would
  mean several times the heat and battery in a live loop. The 60-minute heat and battery check from [[0025]] is the
  test, run once with the Core ML build and once with ONNX Runtime + its Core ML provider, on the owner's iPhone.

### 6.3 FluidAudio (#32)

FluidAudio runs Parakeet and Sortformer today, and it ships pieces Seal doesn't use (a TTS lexicon with no licence
found, NemoTextProcessing). We already have our own Core ML host for zipformers (`ZipformerDecoder.swift`), our own
Sortformer Core ML builder (`scripts/engine-eval/sortformer_mil/`) and a Python Sortformer streaming host matched to
the app (`speaker_onnx/`). Moving Parakeet and Sortformer to our own hosts behind ModelRunner removes FluidAudio,
closes #32, and makes the Apple and Android paths the same code shape.
**Step 1 done (#340):** speaker labels run on `SortformerHost.swift` (FluidAudio's streaming logic ported through the
Python reference) behind a `SortformerStep` seam, and give FluidAudio's segments frame for frame on the speaker goldens
(`fixtures/golden/`, both the fp16 and pal6 builds).
**Steps 2 to 4 done (#340):** Parakeet runs on `ParakeetHost.swift` behind a `ParakeetGraphs` seam and gives
FluidAudio's tokens, times and confidences exactly. The audio front end (mel) is one of the four graphs in the Parakeet
pack, so it needed no port; Android exports the same graph. FluidAudio was 14.0 MB of the 19.0 MB iPhone app.

### 6.4 Licences

| Piece | Licence | Paid-app OK |
|---|---|---|
| ONNX Runtime | MIT | yes |
| sherpa-onnx | Apache-2.0 | yes |
| coremltools (build time only) | BSD-3 | yes |
| FluidAudio (code adapted from it) | Apache-2.0 | yes, with its notice |
| ExecuTorch / LiteRT (TFLite) / MLX | BSD / Apache-2.0 / MIT | yes |
| Sortformer v2.1 weights | NVIDIA Open Model License | yes, with its notice ([[0014]]) |
| Parakeet v3 weights | CC BY 4.0 | yes, with credit |
| Vietnamese gipformer | **switched to CC BY-NC on 2026-12-17**; we hold the earlier MIT revision | **open question on PR #334** |

Runtimes are not the licence risk; models are. Each pack keeps its own credit line and licence check ([[0026]] §4).

## 7. Apple-only today, and the plan to replace each

| Feature | Apple today | Cross-device candidate | Status |
|---|---|---|---|
| Captions, Apple languages | SpeechAnalyzer / Dictation | Seal packs per language ([[0032]]) | in progress (#318–#323) |
| Translation | `Translation` | OPUS-MT big (Marian) in ONNX: 0.3 chrF behind Apple on FLORES en-es as written, 1.7 behind caption-style; ML Kit 3.5 behind (#159) | #325 |
| Spoken voice | `AVSpeechSynthesizer` | an ONNX TTS through sherpa-onnx (Piper/VITS, Kokoro-class); licence per voice | not started; ticket needed |
| Language ID | `NLLanguageRecognizer` (text) | a small ONNX language-ID model on audio or text; or the caption engine's own language guess | not started; ticket needed |
| Sound labels | `SoundAnalysis` | YAMNet (Apache-2.0) in ONNX/LiteRT | test designed, not run (`cross-platform-engines.md`) |
| Live Translation in calls, Live Activities | system | none: stays Apple-only; Android gets its own equivalent | permanent |

Translation size, for the four-language add-on (**estimate**): Marian models are one per direction, so four languages
with English in the middle are eight models. OPUS-MT base is about 75 M parameters (~75 MB at int8, less at 4-bit);
the "big" models that came close to Apple are about three times that. Translation, not captions, may end up the
biggest pack per user. #325 should measure a multilingual model against per-direction ones on size too.

## 8. Can we replace Parakeet with something smaller?

### 8.1 Where things stand (answers the owner's "which one is winning")

- **Parakeet beats Apple almost everywhere it covers**: all 6 shipped languages, and 12 of 13 European gap languages
  where Apple has a model (PR #330). It loses only in Greek (31.1% vs 12.8%).
- **Our per-language models so far are for languages Parakeet doesn't cover** (Hebrew, Vietnamese, Arabic, Serbian),
  plus one Parakeet-covered language where Parakeet lost: Greek, where our fix is a **fine-tune of Parakeet itself**
  (10.7% vs Apple 12.8%, PR #335).
- **No per-language model of ours has been raced against Parakeet in a language Parakeet covers.** "Ours beat
  Parakeet" isn't known yet anywhere except Greek, and there ours *is* Parakeet. That race is §8.4.

### 8.2 Sizes (measured)

| Model | Languages | Size (Core ML) | FLEURS result |
|---|---|---|---|
| Parakeet Ultra pal6 | ~25 European | **498 MB** | es 2.8%, ru 3.9%, uk 5.4%, pl 6.0% WER |
| Greek Parakeet fine-tune | 1 | ~450 MB pal6 (wins), 312 MB pal4 (ties Apple) | el 10.7% WER |
| Hebrew zipformer pal4 | 1 | **38.6 MB** | beats Apple |
| Vietnamese gipformer pal4 | 1 | **39.7 MB** | 6.4% WER vs Apple 9.4% |

### 8.3 Download per user (on disk; base app 26.4 MB measured; speaker labels pal6 92.6 MB measured, fp16 240.6 MB ships today)

| User | With Parakeet | With ~40 MB students | Saved |
|---|---|---|---|
| Spanish only | 26.4 + 92.6 + 498 = **617 MB** | 26.4 + 92.6 + 40 = **159 MB** (estimate) | 458 MB |
| Spanish + English (two engines) | **617 MB** (one pack covers both) | **199 MB** (estimate) | 418 MB |
| Hebrew + English | 26.4 + 92.6 + 38.6 + 498 = **656 MB** | **198 MB** (estimate) | 458 MB |
| Vietnamese only | **159 MB** (measured: no Parakeet needed) | same | 0 |

Under the owner's one-or-two-languages rule, students win on size until a user needs about **12 languages**
(498 ÷ 40). Android packs are about 1.8× larger (int8 ONNX: Vietnamese 73.2 MB), so ~75 MB per Android student.

Students also help battery, **estimated, not measured**: a streaming zipformer encodes each sample once, where
Parakeet re-encodes a 15 s window every hop.

What Parakeet does that students don't: it hears which of its 25 languages is spoken, so a bilingual conversation
needs no language switch. Two students need language ID and a switch between them (face-to-face code switching,
`docs/perf/face-to-face-code-switching.md`). That's the price of the smaller download.

### 8.4 Per-language packs or one shared model (#322)

- **Per-language students** (~40 MB each): smallest for one or two languages, each tunable on its own, streaming.
  Many models to build and score.
- **One smaller shared multilingual student** (e.g. ~150 M parameters for the 25 languages; **estimate** ~100 MB at
  4-bit): one build, keeps language detection, but every user pays for all languages and accuracy per language is
  likely worse than both Parakeet and a dedicated student.
- With the owner's one-engine-at-a-time scope, **per-language students fit better**. #322 measures it.

### 8.5 The test: a small Russian model against Parakeet

**Decided (owner, PR #338): Russian, not Spanish.** Ticket #342. Parakeet's numbers to match, on 300 FLEURS ru clips
(PR #330): **3.9% WER (3.2–4.6)** as pal6 Core ML and 5.3% (4.5–6.2) as int8 ONNX; Apple's dictation engine is at 11.0%.

**Step 0: score what already exists, before training anything.** Russian has small open models in the shape our
converter, Core ML host and scoring already handle (evidence `2026-12-19-open-russian-zipformers-apache`):

| Model (Zipformer2, Apache-2.0) | Encoder fp32 / int8 | At 4-bit Core ML (**estimate**) | Its card's Common Voice WER |
|---|---|---|---|
| `alphacep/vosk-model-ru` | 261 / 71 MB | ~38 MB | 6.1% |
| `alphacep/vosk-model-small-ru` | 90 / 25 MB | ~13 MB | 9.8% |
| `alphacep/vosk-model-small-streaming-ru` | 91 / 26 MB | ~13 MB | 11.3% |

The estimates scale Vietnamese's 39.7 MB for 68 M parameters. The cards' scores use another test set, so they don't say
how far these are from Parakeet. Their cards don't name the training data: look into that before shipping one.

**Step 1, only if none passes: fine-tune the closest one.**

- **Teacher:** Parakeet Ultra (CC BY 4.0, credit needed). GigaAM-v3 (MIT, 220–240M parameters, Russian) is a second
  candidate teacher; score it on the same clips first.
- **Target:** ≤ 45 MB at 4-bit Core ML and ≤ 80 MB int8 ONNX.
- **Data:** the Spanish plan's main sets don't carry over. Multilingual LibriSpeech has no Russian, and VoxPopuli's
  card doesn't list it. Candidates are Common Voice ru, Russian LibriSpeech and Golos, plus Parakeet's transcripts of
  unlabelled Russian. **Each set's licence and hours must be confirmed before downloading.**
- **Compute:** free GPU hours first (#339). The $300–750 rented estimate was for training on ~5,000 h of Spanish; a
  fine-tune should need less, and its first epoch sets the real number. Any rental stays under #311's cap.

**The bar it must clear** (same clips, same scorer as #330):

1. **As good as Parakeet (owner's choice): its 95% WER interval overlaps Parakeet's, and the paired difference is at most
   1.0 point at the top of its interval** (added 2026-12-19). Also clearly ahead of Apple.
2. The same on a second, less read-speech set. FLEURS flatters every engine (#201).
3. Live path: the app's replay (#273) with first-word time no worse than Parakeet's.
4. iPhone: 60-minute heat and battery no worse than Parakeet's ([[0025]]'s check).
5. The Android build passes the same rule against Parakeet's Android build ([[0032]] §4).

**What "overlap" lets through.** Fewer clips make wider intervals, so a worse model can pass a smaller test. On 300
clips, Parakeet's own int8 build (5.3%, 4.5–6.2) overlaps its pal6 build (3.9%, 3.2–4.6) while being 1.4 points worse.
So the clip set is fixed before any candidate is scored, uses every scorable FLEURS ru clip (620: the
775 less 155 with digits), and the paired difference from Parakeet is reported next to the overlap result.

- **If it passes:** Russian routes to the small model, and the next languages follow by user count.
- **If it fails:** we know the size of the gap, and stop or try a larger student (~120 M, ~70 MB).

### 8.6 Can Parakeet be split into single languages?

**No, not by cutting a language out. But nobody has to take the whole suite once a language has its own model.**

- Parakeet is one network. All ~25 languages share the same weights, so there is no "Russian part" to lift out, and
  removing a language would save almost nothing. A user of any Parakeet language downloads all 498 MB.
- **Replace it per language instead.** When a small model wins Russian, Russian users download only that (~40 MB or
  less) and never Parakeet. Every other language keeps Parakeet until it has a winner of its own. The routing table
  (§3.4) already works language by language.
- **Fine-tuning Parakeet on one language doesn't shrink it much:** Greek is still ~450 MB at 6-bit, 312 MB at 4-bit.
- **Cutting layers out of Parakeet and retraining for one language** could make it smaller. That is a training job like
  §8.5's, not a split, and hasn't been tried here.
- **The overlap case:** a user who needs a Parakeet language and a language with its own model downloads both.

### 8.7 Plain answer

Beating Apple is the easy part (Parakeet already does). **Matching Parakeet at a twelfth of the size is the unknown**,
and no measurement in this repo says yet whether a 40 MB model can. Russian's step 0 needs no GPU, so it gives the first
real answer. If a small model passes, Parakeet is replaced language by language, and a one-language user's install drops
from about 617 MB to about 159 MB (**estimate**).

## 9. Migration order

1. **First (owner, PR #338; #361): shared golden fixtures** for the engine contract (captions and speakers),
   recorded from today's Swift path.
   Nothing changes in the app.
2. **Speaker labels on our own Core ML host** (from `sortformer_mil`, the pal6 build #271 chose), behind the
   SpeakerLabeler contract; the Python ONNX port is the Android reference. First FluidAudio dependency gone.
3. **Pack download on Apple** (Background Assets, [[0029]]) with the `builds` map, so the base install shrinks.
4. **Parakeet on our own Core ML host** behind CaptionEngine; drop FluidAudio (#32). **Done (#340).**
5. **Routing table as shared data**; Android app (#259) reads the same file and the same packs.
6. **Russian small-model test** (§8.5, #342) in parallel with 1–5; step 0 needs no GPU.
7. Translation (#325), then voice, language ID and sound labels, each with its comparison test ([[0026]]).

## 10. Alternatives considered

| Alternative | Why not (now) |
|---|---|
| **Core ML + TFLite/LiteRT, two separate conversions** | Two converters, two sets of conversion bugs; our ONNX → Core ML translator already works for zipformer and FastConformer, and the ONNX file runs on Android as is. LiteRT stays an option per model (e.g. YAMNet) |
| **ExecuTorch** (PyTorch's on-device runtime; Core ML, XNNPACK, QNN backends) | Starts from PyTorch, not from the ONNX exports we use; NeMo models need NeMo/PyTorch at export time, which our pipeline avoids (#320). Worth a look if we ever train in PyTorch ourselves |
| **MLX** | Apple silicon only, so it doesn't help Android; Core ML is the battery path on iPhone |
| **ONNX Runtime on iPhone too** (the proposal as written) | +16.1 MB code; ~3× slower on the Mac for the same model; larger int8 packs. Kept as the fallback for a model that won't convert |
| **A shared Rust/C++ core** | See §5 C: right for many platforms, costly now |
| **Stay on FluidAudio** | Works, but ships unused parts (#32) and its models' conversions aren't ours, so their Android twins are third-party exports scored separately |
