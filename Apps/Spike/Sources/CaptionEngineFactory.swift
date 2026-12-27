import CaptionCore
import Foundation
import os

/// The one place the iPhone and Mac apps (#380) make a captioning engine (ADR 0025). Seal's own model for the caption language
/// (Parakeet where it won, #234; the zipformer for Hebrew, #220) unless the developer flag says Apple, the model is missing,
/// memory is short, or it fell back twice in the last day (EngineFallbackPolicy).
enum CaptionEngineFactory {
    /// The speaker labels' model and Parakeet: the copy in the app (Debug, simulator, evaluation and the Mac), else the
    /// Apple-hosted pack once it is downloaded and checked (#387). Until then nil: Apple's engine captions, unlabelled.
    static var speakerModelURL: URL? {
        bundled("Sortformer_v2.1", "mlmodelc") ?? SealPacks.shared.readyURL(.speakerLabels)
    }
    static var parakeetModelURL: URL? { bundled("ParakeetUltra") ?? SealPacks.shared.readyURL(.parakeet) }
    private static func bundled(_ name: String, _ ext: String? = nil) -> URL? {
        #if DEBUG
        if DemoMode.pack != nil { return nil }   // the pack demo shows the download
        #endif
        return Bundle.main.url(forResource: name, withExtension: ext)
    }
    /// Hebrew's engine (#220) inside the app: only Debug and simulator runs with it fetched (scripts/fetch-asr-models.sh
    /// with SEAL_ASR_MODEL=hebrew). App Store and TestFlight archives leave it out; they get it from Apple (#337).
    static var bundledHebrewURL: URL? { bundled("HebrewZipformer") }
    /// Hebrew's engine: the copy in the app, else the Apple-hosted pack once it is downloaded and checked (#337).
    static var hebrewModelURL: URL? { bundledHebrewURL ?? SealPacks.shared.readyURL(.hebrew) }
    /// Greek's engine (#331): the copy in a Debug, simulator or Mac build that fetched it (SEAL_ASR_MODEL=greek), else its pack.
    static var greekModelURL: URL? { bundled("ParakeetGreek") ?? SealPacks.shared.readyURL(.greek) }
    /// Hindi's engine (#428, IndicConformer-hi): the copy in a Debug, simulator or Mac build that fetched it
    /// (SEAL_ASR_MODEL=hindi), else its pack.
    static var hindiModelURL: URL? { bundled("HindiIndicConformer") ?? SealPacks.shared.readyURL(.hindi) }
    /// Mandarin's engine (#417, X-ASR 6-bit): the copy in a Debug, simulator or Mac build that fetched it
    /// (SEAL_ASR_MODEL=mandarin), else its pack. Apple's engine captions Mandarin until it's here.
    static var mandarinModelURL: URL? { bundled("MandarinXASR") ?? SealPacks.shared.readyURL(.mandarin) }
    /// Caption languages only Seal has an engine for that are on this device now, so they need no download: Hebrew
    /// (#220) and Greek (#331), in the app or their packs downloaded, and the European languages Parakeet won that Apple's live engine
    /// doesn't have (#332).
    static var bundledLanguages: [Locale] {
        (hebrewModelURL != nil ? [Locale(identifier: "he-IL")] : [])
            + (greekModelURL != nil ? [Locale(identifier: "el-GR")] : [])
            + (hindiModelURL != nil && CaptionEngineRouting.hindiOnSeal ? [Locale(identifier: "hi-IN")] : [])
            + (parakeetModelURL != nil ? CaptionEngineRouting.sealOnlyLocales : [])
    }
    /// Every language Seal captions with its own engine that this build can offer: the ones on the device, plus each
    /// pack it can download from Apple (#337). The language list shows the rest as "Downloads once".
    static var sealLanguages: [Locale] {
        CaptionLanguage.adding(ModelPackID.all.filter { SealPacks.shared.offers($0) }
            .flatMap { $0.languages.map(Locale.init(identifier:)) }, to: bundledLanguages)
    }
    static func isBundled(_ locale: Locale) -> Bool {
        bundledLanguages.contains { CaptionLanguage.bcp47($0) == CaptionLanguage.bcp47(locale) }
    }
    /// Captioned by Seal's own engine (on the device or downloadable), so Apple's speech files don't apply.
    static func isSealLanguage(_ locale: Locale) -> Bool {
        sealLanguages.contains { CaptionLanguage.bcp47($0) == CaptionLanguage.bcp47(locale) }
    }
    /// The Apple-hosted pack to download before this language can caption, or nil: it's here, or Apple's engine captions
    /// the language meanwhile and the pack comes in the background (`PackKeeper`, #387).
    static func packToDownload(for locale: Locale) -> ModelPackID? {
        guard !CaptionEngineRouting.appleCaptionsLive(locale), !isBundled(locale), let pack = ModelPackID.forLanguage(locale), SealPacks.shared.offers(pack) else { return nil }
        return pack
    }
    /// The pack's model, in the app or downloaded.
    static func modelURL(_ pack: ModelPackID) -> URL? { pack.model.map { modelURL($0) } ?? speakerModelURL }
    static func modelURL(_ model: SealModel) -> URL? {
        switch model {
        case .parakeetUltra: parakeetModelURL
        case .hebrewZipformer: hebrewModelURL
        case .parakeetGreek: greekModelURL
        case .hindiFastConformer: hindiModelURL
        case .mandarinZipformer: mandarinModelURL
        }
    }
    /// The caption language she chose (#37). It picks the engine (#234, #220): Parakeet where it won, Hebrew the zipformer,
    /// Apple's engine elsewhere.
    static var captionLocale: Locale { CaptionLanguageCenter.engineLocale }
    /// Only an Xcode (debug) build has the developer panel, so only it honours the panel's engine pick (owner, PR #155).
    #if DEBUG
    static let developerBuild = true
    #else
    static let developerBuild = false
    #endif

    static func plan(now: Date = Date()) -> CaptionEnginePlan { plan(for: captionLocale, now: now) }

    /// The language as the engine is told it: Serbian says which script to write (#204), the rest are untouched.
    static func inPickedScript(_ language: Locale) -> Locale { CaptionLanguageCenter.engineScript.applied(to: language) }

    static func plan(for language: Locale, now: Date = Date()) -> CaptionEnginePlan {
        CaptionEnginePlan.make(captionLanguage: inPickedScript(language), choice: CaptionEngineChoice.stored(developerBuild: developerBuild),
                               now: now, recentFallbacks: EngineFallbackHistory().recent(now: now),
                               availableMemory: availableMemory,
                               modelPresent: SealModel.forLanguage(language).flatMap(modelURL) != nil)
    }

    /// The recognizer a plan asks for, Apple's if its model isn't in the app.
    static func recognizer(for plan: CaptionEnginePlan) -> SpeechRecognizerSetup {
        guard let model = plan.sealModel, let url = modelURL(model) else { return .apple }
        return model.recognizer(modelURL: url)
    }

    /// What this app may still allocate. The simulator has no per-app limit and reports 0, which read as "memory is
    /// short" and kept every simulator run on Apple's engine; there it is the Mac's memory.
    /// A Mac has no per-app limit either: it swaps.
    static var availableMemory: UInt64 {
        #if os(macOS)
        return ProcessInfo.processInfo.physicalMemory
        #else
        let available = UInt64(os_proc_available_memory())
        #if targetEnvironment(simulator)
        if available == 0 { return ProcessInfo.processInfo.physicalMemory }
        #endif
        return available
        #endif
    }

    static func selection(now: Date = Date()) -> EngineSelection { plan(now: now).selection }

    /// One-way captions in the caption language, or (#208, one half of the split picked) in `locale`. #245: the split
    /// passes `.mustBeOnDevice`; its languages are set up in Settings, and it never downloads. `audioSource`: call audio
    /// on the Mac (#172), else the microphone.
    static func make(micMode: MicMode, locale: Locale? = nil, speechModel: SpeechModelPolicy = .downloadIfNeeded,
                     audioSource: AudioSource? = nil) throws -> TranscriptionEngine {
        let speakerModel = try sessionSpeakerModel()
        let plan = Self.plan(for: locale ?? captionLocale)
        let selection = plan.selection
        let recognizer = Self.recognizer(for: plan)
        var source = audioSource
        #if DEBUG
        if let file = DemoMode.audioFile { source = FileAudioSource(url: file) }
        #endif
        let engine = TranscriptionEngine(locale: plan.locale, micMode: micMode, diarizerModelURL: speakerModel,
                                         recognizer: recognizer, startReason: selection.reason, audioSource: source,
                                         speechModel: speechModel)
        engine.onFallback = { _ in
            var history = EngineFallbackHistory()
            history.record(Date(), now: Date())
        }
        return engine
    }

    /// #60 face to face: one engine per half, each in its half's language, picked per language the same way as one-way
    /// captions (ADR 0025, #234, #220: Parakeet where it won, the zipformer for Hebrew, Apple's engine for the rest). Since #208
    /// each half's language is the one its list picked. No engine loaded ahead is used: it was made for one-way captions.
    /// #245: never downloads a speech model.
    static func makeFaceToFace(micMode: MicMode, ownerLocale: Locale, partnerLocale: Locale) throws -> TranscriptionEngine {
        let speakerModel = try sessionSpeakerModel()
        let (ownerLocale, partnerLocale) = (inPickedScript(ownerLocale), inPickedScript(partnerLocale))
        func recognizer(_ locale: Locale) -> SpeechRecognizerSetup { Self.recognizer(for: plan(for: locale)) }
        let setup = FaceToFaceSetup(ownerLocale: ownerLocale, ownerRecognizer: recognizer(ownerLocale),
                                    partnerLocale: partnerLocale, partnerRecognizer: recognizer(partnerLocale))
        return TranscriptionEngine(locale: partnerLocale, micMode: micMode, diarizerModelURL: speakerModel, faceToFace: setup,
                                   speechModel: .mustBeOnDevice)
    }

    /// Nil while the speaker labels are still on their way (#387): captions start without them. A build that can't download
    /// them (the Mac, a build without the models fetched) must carry them, so there it's an error.
    private static func sessionSpeakerModel() throws -> URL? {
        if let url = speakerModelURL { return url }
        guard SealPacks.shared.offers(.speakerLabels) else {
            throw SpeakerModelError.modelMissing(URL(fileURLWithPath: "Sortformer_v2.1.mlmodelc"))
        }
        return nil
    }

    /// First run (on the Mac, app launch): Core ML compiles Parakeet for this device once (35 s on a Mac), so it happens
    /// here and not behind the first Start. Skipped when this launch would not use Parakeet anyway.
    static func warmUpSpeechModel() async throws {
        guard let model = plan().sealModel, model.isParakeet, let url = modelURL(model) else { return }
        try await TranscriptionEngine.warmUp(parakeetModelURL: url)
    }
}
