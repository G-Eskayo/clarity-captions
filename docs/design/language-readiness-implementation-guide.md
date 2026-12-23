# Language Readiness Feature Implementation Guide

This document describes the language readiness feature implementation, completed in steps 1-5 and 9, with guidance for the remaining app-layer work (steps 6-8).

## Completed: Core Domain Model (Steps 1-5, 9)

### Step 1: LanguageReadinessFacts
**File:** `Packages/CaptionCore/Sources/CaptionCore/LanguageReadiness.swift`

Plain data struct that holds system-read facts per language across four dimensions:
- `speechLocale`: speech model (Locale or nil)
- `speechInstalled`: whether speech is on device
- `translationTarget`: translation pair target (Locale or nil)
- `translationDownloaded`, `translationProgress`, `translationProblem`: translation state
- `inEarVoiceAvailable`: whether in-ear voice is available
- `sealEngine`: Seal's custom pack (or nil)
- `sealEngineVerified`, `sealEngineProgress`, `sealEngineProblem`: custom engine state

No framework types leak into this struct.

### Step 2: LanguageReadiness Enum
**File:** `Packages/CaptionCore/Sources/CaptionCore/LanguageReadiness.swift`

Pure enum built from facts, mapping each dimension to a state:
- `installed`: on device
- `downloading(progress: Double)`: [0, 1]
- `downloadable(size: Int64)`: available but not on device
- `notOffered`: not available on this device
- `failed(TranslationDownloadProblem)`: download failed

The `build(locale:facts:)` function is the only way to construct readiness, enforcing correctness.

**Tests (19 tests in `LanguageReadinessTests`)**: dimension visibility, transitions, Sendable conformance.

### Step 3: Transitions
**File:** `Packages/CaptionCore/Sources/CaptionCore/LanguageReadinessTransitions.swift`

Two types:

1. **LanguageReadinessTransition**: single language, all dimensions
   - `startDownload(for:)`: start or return false if already running
   - `updateProgress(for:)`: never goes backwards
   - `finishDownload(for:)`, `failDownload(for:)`: completion
   - `clearFailures()`: called on retry
   - `downloadState(for:)`: current state of one dimension

2. **LanguageReadinessTransitions**: thread-safe collection (per locale)
   - Wraps transitions in an NSLock
   - Methods for starting/updating/finishing downloads
   - `transition(for:)`: returns transition state for a language

**Tests (16 tests in `LanguageReadinessTransitionsTests`)**: progress, failure, independence, thread safety.

### Step 4: Unified Row Presentation
**File:** `Packages/CaptionCore/Sources/CaptionCore/UnifiedLanguageRow.swift`

Shared row builder for both caption languages and translation targets:

1. **ReadinessInfo**: readiness across all four dimensions with `summary()` method
   - Shows "Speech ready · Translation 50% · Voice ready"
   - `isFaceToFaceReady`: true if speech and translation both installed
   - `canCaption`: true if speech installed

2. **CaptionLanguageRow**: caption language with readiness

3. **TranslationTargetRow**: translation target with readiness

**Tests (8 tests in `UnifiedLanguageRowTests`)**: summary generation, face-to-face checks, equatable/identifiable.

### Step 5: Readiness Guards
**File:** `Packages/CaptionCore/Sources/CaptionCore/FaceToFaceReadinessGuards.swift`

Three guard enums that enforce readiness at the type level:

1. **InEarVoiceReadiness**: `.canUse()` checks if voice is installed, `.readyLanguages()` filters
2. **CaptionLanguageReadiness**: `.canCaption()` checks if speech is installed, `.readyLanguages()` filters
3. **TranslationReadiness**: `.canTranslateTo()` checks if translation is installed, `.readyTargets()` filters

### Step 9: Domain Documentation
**File:** `CONTEXT.md`

Added "Readiness" as a domain term:
> One source of truth per language/dimension, read live at startup and on foreground, never cached across a real device change.

## Remaining: App Layer (Steps 6-8, 10, 11)

### Step 6: LanguageReadinessCenter
**Location:** `Apps/Spike/Source/` (create new file)

A coordinator that reads system state and builds `LanguageReadinessFacts`, refreshing on:
1. App launch
2. `willEnterForegroundNotification`
3. Download finished/failed callbacks (if SDK provides them)

Pseudocode:
```swift
@MainActor
final class LanguageReadinessCenter {
    private let defaults: UserDefaults
    private let speechTranscriber: SpeechTranscriber
    private let assetInventory: AssetInventory
    private let availabilityAPI: LanguageAvailability
    private let speechVoices: AVSpeechSynthesisVoice
    private let languagePacks: [LanguagePack] // from app bundle or downloaded
    
    private var lastFacts: [Locale: LanguageReadinessFacts] = [:]
    
    nonisolated init() { ... }
    
    /// Refresh readiness for one language (called on demand or periodically).
    func refresh(for locale: Locale) -> LanguageReadinessFacts {
        let facts = LanguageReadinessFacts(
            speechLocale: speechTranscriber.supportedLocales.first { ... },
            speechInstalled: speechTranscriber.installedLocales.contains(...),
            translationTarget: ...,
            translationDownloaded: availabilityAPI.status(from: caption, to: target) == .installed,
            inEarVoiceAvailable: AVSpeechSynthesisVoice(language: ...) != nil,
            sealEngine: languagePacks.first { $0.languages.contains(...) },
            sealEngineVerified: LanguagePack.verify(...) == .ok
        )
        lastFacts[locale] = facts
        return facts
    }
    
    /// Current readiness, without refreshing.
    func readiness(for locale: Locale) -> LanguageReadiness {
        guard let facts = lastFacts[locale] else {
            return LanguageReadiness.build(locale: locale, facts: refresh(for: locale))
        }
        return LanguageReadiness.build(locale: locale, facts: facts)
    }
}
```

### Step 7: Settings Rebuild
**Location:** `Apps/Spike/Source/` (edit existing Settings views)

Replace scattered system reads with calls to `LanguageReadinessCenter`:

Old pattern:
```swift
var supported = SpeechTranscriber.supportedLocales
var installed = SpeechTranscriber.installedLocales
// ... separately check translation, voice, etc.
```

New pattern:
```swift
let readiness = languageReadinessCenter.readiness(for: locale)
// All four dimensions in one call, with download states
```

Rebuild settings UI on readiness changes:
- Show "Download" for `.downloadable`
- Show progress for `.downloading(progress:)`
- Show reason for `.failed`
- Disable for `.notOffered`

### Step 8: Face-to-Face and In-Ear Wiring
**Location:** App layer, wherever these features check language support

Replace boolean checks:
```swift
// Old
let canUseInEar = AVSpeechSynthesisVoice(language: ...) != nil
let faceToFaceReady = speechInstalled && translationInstalled

// New
let readiness = languageReadinessCenter.readiness(for: locale)
let canUseInEar = InEarVoiceReadiness.canUse(readiness)
let faceToFaceReady = readiness.isFaceToFaceReady
```

This guarantees the app never offers a not-ready language.

### Step 10: Screenshots
Add demo-mode scenes to the app's debug launch arguments that trigger each readiness state:
- `--speech-installed` → `.installed`
- `--speech-downloading 50` → `.downloading(progress: 0.5)`
- `--speech-downloadable` → `.downloadable(size: ...)`
- `--speech-not-offered` → `.notOffered`
- `--speech-failed-offline` → `.failed(.offline)`

Then take screenshots of Settings with each state visible in the rebuilt UI.

**Note:** Actual download/removal/OS-version transitions are untested by demo modes (simulator limitation).

### Step 11: Follow-ups to File
Two non-blocking tickets for future work:

1. **Migrate TranslationCenter's session plumbing**: `TranslationCenter.refreshConfiguration` and `setUpIntoSpeech` currently do live reads; migrate them to use the readiness model.

2. **Sync language claims**: Verify that the App Store language listing and website language claims match the readiness model's routing tables.

## Testing Strategy

**Unit tests (60+ tests in CaptionCore)**:
- Readiness dimension building from facts
- Transition state machines (progress, failure, retries)
- Unified row builders (grouping, sorting, filtering)
- Guards (type safety at the boundary)

**Integration tests (app layer, TBD)**:
- Settings UI rebuilds when readiness changes
- Face-to-Face and in-ear voice respect readiness guards
- Demo modes produce correct screenshots

**Manual testing**:
- Offline → download fails → retry works
- Download interrupted, resumed
- Download completes, language becomes ready
- Language removed, dimension returns to `.downloadable`

## Design Principles

1. **Never cached** — facts re-read on app launch and willEnterForeground
2. **Typed enforcement** — guards prevent offering not-ready languages at the type level
3. **User-facing words** — readiness dimensions map to plain English summaries ("Speech ready", "Downloading", etc.)
4. **One source of truth** — `LanguageReadinessCenter` owns all system reads
5. **Observable progress** — progress updates shown live, never jumps backwards
