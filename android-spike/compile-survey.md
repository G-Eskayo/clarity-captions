# CaptionCore files built for Android (spike #362)

Output of `tools/compile_survey.py` with the Swift SDK for Android 6.3.3, `aarch64-unknown-linux-android28`, main at `7b6c974`, 2026-12-23. Round 0: the file imports a module the SDK doesn't have. Round 1: an API Android's Foundation lacks. Later rounds, or "needs a file taken out": a type from a file that didn't build. Only the first error per file is shown.

| File | Compiles for Android | Apple imports | First error (round) |
|---|---|---|---|
| AudioLevel.swift | **yes** |  | |
| AudioSource.swift | no: module missing | AVFoundation | no such module AVFoundation (0) |
| AutoScroll.swift | no: API missing |  | no exact matches in call to initializer  (1) |
| BetaFeedback.swift | no: API missing |  | extraneous argument label 'localized:' in call (1) |
| CallArrival.swift | **yes** |  | |
| CallWatcher.swift | no: module missing | CoreAudio, Darwin | no such module CoreAudio, Darwin (0) |
| CaptionAlphabet.swift | no: API missing |  | extraneous argument label 'localized:' in call (1) |
| CaptionLanguage.swift | no: API missing |  | cannot convert value of type 'ExpressibleByNilLiteral' to specified type 'String' (1) |
| CaptionLatencyReport.swift | **yes** |  | |
| CaptionSelection.swift | no: API missing |  | 'byWords' is unavailable: Enumeration by words isn't supported in swift-corelibs-foundation (1) |
| CaptionSessionController.swift | no: needs a file taken out |  | cannot find type 'CaptionUpdate' in scope (1) |
| CaptionSessionLifecycle.swift | no: needs a file taken out |  | cannot find type 'CaptionState' in scope (2) |
| CaptionStream.swift | no: needs a file taken out |  | cannot find type 'SoundLabelKind' in scope (2) |
| CaptionStyle.swift | no: API missing |  | extraneous argument label 'localized:' in call (1) |
| CaptionTranslations.swift | no: needs a file taken out |  | cannot find type 'CaptionLine' in scope (3) |
| ConversationSession.swift | no: needs a file taken out |  | cannot find type 'CaptionState' in scope (2) |
| CreditsEntry.swift | no: API missing |  | no exact matches in call to initializer  (1) |
| DeviceMicAudioSource.swift | no: module missing | AudioToolbox, AVFoundation | no such module AudioToolbox, AVFoundation (0) |
| EarTranslation.swift | no: needs a file taken out |  | cannot find type 'MicMode' in scope (1) |
| EarVoiceMatch.swift | no: needs a file taken out |  | cannot find type 'SpeakerProfile' in scope (1) |
| EchoGuard.swift | **yes** |  | |
| EmphasisLevel.swift | **yes** |  | |
| EngineFallbackPolicy.swift | no: API missing |  | 'ThermalState' is not a member type of class 'FoundationEssentials.ProcessInfo' (1) |
| EngineWarmup.swift | no: needs a file taken out |  | cannot find type 'CaptioningEngine' in scope (2) |
| FaceToFace.swift | no: needs a file taken out |  | cannot find type 'SpeakerLanguages' in scope (1) |
| FaceToFaceEngine.swift | no: module missing | AVFoundation | no such module AVFoundation (0) |
| FaceToFaceLanguages.swift | no: module missing | NaturalLanguage | no such module NaturalLanguage (0) |
| FaceToFaceSplit.swift | no: needs a file taken out |  | cannot find type 'LanguagePair' in scope (1) |
| FaceToFaceStatus.swift | no: API missing |  | no exact matches in call to initializer  (1) |
| FailureReason.swift | no: needs a file taken out |  | cannot find type 'TranscriptionError' in scope (1) |
| FileAudioSource.swift | no: module missing | AVFoundation | no such module AVFoundation (0) |
| FirstRun.swift | no: needs a file taken out |  | cannot find type 'SpeechSupport' in scope (1) |
| FluidTiming.swift | **yes** |  | |
| GreekFinalSigma.swift | **yes** |  | |
| HowToUseTour.swift | no: API missing |  | no exact matches in call to initializer  (1) |
| IdleStop.swift | no: API missing |  | extraneous argument label 'localized:' in call (1) |
| LanguagePack.swift | no: module missing | CryptoKit | no such module CryptoKit (0) |
| LaunchAnimationGate.swift | **yes** |  | |
| LaunchSequence.swift | no: needs a file taken out |  | cannot find type 'FirstRunStep' in scope (2) |
| ListeningActivity.swift | **yes** |  | |
| ListeningActivityTracker.swift | **yes** |  | |
| ListeningLight.swift | no: needs a file taken out |  | cannot find type 'RGBA' in scope (2) |
| LiveDiarizer.swift | no: module missing | CoreML | no such module CoreML (0) |
| LoudnessWordTracker.swift | **yes** |  | |
| MacTranslation.swift | no: needs a file taken out |  | cannot find type 'RoomMicChoice' in scope (1) |
| MacTranslationRouter.swift | no: module missing | NaturalLanguage | no such module NaturalLanguage (0) |
| MainScreen.swift | no: API missing |  | extraneous argument label 'localized:' in call (1) |
| MemoryPressure.swift | no: API missing |  | cannot find type 'DispatchSourceMemoryPressure' in scope (1) |
| MenuBarPresentation.swift | no: needs a file taken out |  | cannot find type 'CaptionState' in scope (2) |
| MixedAudioSource.swift | no: module missing | AVFoundation | no such module AVFoundation (0) |
| ModelPacks.swift | no: module missing | CryptoKit | no such module CryptoKit (0) |
| OfflineZipformerBackend.swift | no: module missing | AVFoundation | no such module AVFoundation (0) |
| OfflineZipformerDecoder.swift | no: module missing | CoreML | no such module CoreML (0) |
| OneScreen.swift | **yes** |  | |
| PackKeeper.swift | no: needs a file taken out |  | cannot find type 'ModelPackID' in scope (1) |
| ParakeetBackend.swift | no: module missing | AVFoundation | no such module AVFoundation (0) |
| ParakeetCoreMLGraphs.swift | no: module missing | Accelerate, CoreML | no such module Accelerate, CoreML (0) |
| ParakeetHost.swift | no: module missing | CoreML | no such module CoreML (0) |
| ParakeetWords.swift | no: needs a file taken out |  | cannot find type 'ParakeetToken' in scope (1) |
| ProcessTapAudioSource.swift | no: module missing | AVFoundation, CoreAudio | no such module AVFoundation, CoreAudio (0) |
| RoomMicSource.swift | no: module missing | AVFoundation, CoreAudio, os | no such module AVFoundation, CoreAudio, os (0) |
| SaidFold.swift | **yes** |  | |
| SavedConversation.swift | no: needs a file taken out |  | cannot find type 'CaptionLine' in scope (3) |
| SavedConversationExport.swift | no: needs a file taken out |  | 'nil' requires a contextual type (2) |
| SavedConversationSearch.swift | no: needs a file taken out |  | cannot find type 'SavedConversation' in scope (4) |
| SavedConversationStore.swift | no: needs a file taken out |  | cannot find type 'CaptionLine' in scope (3) |
| ScreenLayout.swift | **yes** |  | |
| SealChoreography.swift | **yes** |  | |
| SealFeatures.swift | **yes** |  | |
| SerbianScript.swift | **yes** |  | |
| SortformerCoreMLStep.swift | no: module missing | CoreML | no such module CoreML (0) |
| SortformerHost.swift | no: module missing | Accelerate | no such module Accelerate (0) |
| SoundLabel.swift | no: API missing |  | extraneous argument label 'localized:' in call (1) |
| SoundLabeler.swift | no: module missing | AVFoundation, SoundAnalysis | no such module AVFoundation, SoundAnalysis (0) |
| SpeakerAligner.swift | **yes** |  | |
| SpeakerLabelSmoother.swift | **yes** |  | |
| SpeakerLabelState.swift | no: needs a file taken out |  | cannot find type 'CaptionLine' in scope (3) |
| SpeakerModelComparisonReport.swift | **yes** |  | |
| SpeakerNaming.swift | **yes** |  | |
| SpeakerPathReplay.swift | no: needs a file taken out |  | cannot find type 'SortformerStreamConfig' in scope (1) |
| SpeakerVoice.swift | no: module missing | Accelerate | no such module Accelerate (0) |
| SpeechDownload.swift | no: API missing |  | no exact matches in call to initializer  (1) |
| SpeechGate.swift | no: needs a file taken out |  | cannot find 'SampleWindow' in scope (1) |
| SpeechModelInstaller.swift | no: module missing | Speech | no such module Speech (0) |
| SpeechRecognizerBackend.swift | no: module missing | AVFoundation, Speech | no such module AVFoundation, Speech (0) |
| SpeechSupport.swift | no: module missing | Speech | no such module Speech (0) |
| StatusDot.swift | no: needs a file taken out |  | cannot find type 'CaptionState' in scope (2) |
| SupportLinks.swift | **yes** |  | |
| TailCommitter.swift | no: API missing |  | 'ThermalState' is not a member type of class 'FoundationEssentials.ProcessInfo' (1) |
| ThirdPartyNotice.swift | no: API missing |  | extraneous argument label 'localized:' in call (1) |
| TranscriptExport.swift | no: needs a file taken out |  | cannot find type 'CaptionLine' in scope (3) |
| TranscriptionEngine.swift | no: module missing | AVFoundation, CoreMedia, Speech | no such module AVFoundation, CoreMedia, Speech (0) |
| TranslationPurchase.swift | no: API missing |  | no exact matches in call to initializer  (1) |
| VoiceCalibrationData.swift | **yes** |  | |
| VoiceCoverage.swift | **yes** |  | |
| WaitAtMost.swift | **yes** |  | |
| WordLagTracker.swift | **yes** |  | |
| ZipformerBackend.swift | no: module missing | AVFoundation | no such module AVFoundation (0) |
| ZipformerDecoder.swift | no: module missing | CoreML | no such module CoreML (0) |
| ZipformerFeatures.swift | no: module missing | Accelerate | no such module Accelerate (0) |

26 of 100 files compile as they are; rounds: 5
