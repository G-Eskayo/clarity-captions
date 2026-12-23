import Foundation

/// Plain facts from system reads: what's available for a single language across each dimension
/// (caption speech, translation pair, in-ear voice, Seal's own engine). No framework types leak
/// into this struct; it's a pure data snapshot taken at a point in time.
public struct LanguageReadinessFacts: Equatable, Sendable {
    /// Caption speech model for this locale: the region code or language code that iOS's SpeechTranscriber supports.
    public let speechLocale: Locale?
    /// True if the speech model is on the device already (SpeechTranscriber.installedLocales contains it).
    public let speechInstalled: Bool

    /// Translation pair from captions into this target (Apple's Translation API).
    public let translationTarget: Locale?
    /// True if Apple's translation for (caption language → target) is downloaded.
    public let translationDownloaded: Bool
    /// Current download progress for the translation pair, [0, 1]. Nil when not downloading.
    public let translationProgress: Double?
    /// Why a translation download failed, if it failed. Only set when the pair is in a failed state.
    public let translationProblem: TranslationDownloadProblem?

    /// True if the in-ear voice for this language is available on the device.
    public let inEarVoiceAvailable: Bool

    /// Seal's own bundled engine (e.g., Hebrew speech, Serbian translation) for this language.
    /// Nil if Seal doesn't have a custom engine for this language.
    public let sealEngine: SealLanguagePack?
    /// True if Seal's custom pack is verified on the device.
    public let sealEngineVerified: Bool
    /// Current download progress for Seal's pack, [0, 1]. Nil when not downloading.
    public let sealEngineProgress: Double?
    /// Why Seal's pack download failed, if it failed.
    public let sealEngineProblem: TranslationDownloadProblem?

    public init(speechLocale: Locale? = nil, speechInstalled: Bool = false,
                translationTarget: Locale? = nil, translationDownloaded: Bool = false, translationProgress: Double? = nil,
                translationProblem: TranslationDownloadProblem? = nil,
                inEarVoiceAvailable: Bool = false,
                sealEngine: SealLanguagePack? = nil, sealEngineVerified: Bool = false,
                sealEngineProgress: Double? = nil, sealEngineProblem: TranslationDownloadProblem? = nil) {
        self.speechLocale = speechLocale
        self.speechInstalled = speechInstalled
        self.translationTarget = translationTarget
        self.translationDownloaded = translationDownloaded
        self.translationProgress = translationProgress
        self.translationProblem = translationProblem
        self.inEarVoiceAvailable = inEarVoiceAvailable
        self.sealEngine = sealEngine
        self.sealEngineVerified = sealEngineVerified
        self.sealEngineProgress = sealEngineProgress
        self.sealEngineProblem = sealEngineProblem
    }
}

/// A minimal Seal's own language pack reference (not the full LanguagePack struct).
public struct SealLanguagePack: Equatable, Sendable {
    public let id: String
    public let languages: [String]
    public let kind: LanguagePack.Kind

    public init(id: String, languages: [String], kind: LanguagePack.Kind) {
        self.id = id
        self.languages = languages
        self.kind = kind
    }
}

/// Why a download (translation or Seal engine) failed, in plain words the UI can show.
public enum TranslationDownloadProblem: Equatable, Sendable {
    case offline
    case stalled
    case failed

    public var message: String {
        switch self {
        case .offline: String(localized: "Seal needs the internet. Turn on Wi-Fi and try again.")
        case .stalled: String(localized: "The download stopped moving. Check that Wi-Fi is on and try again.")
        case .failed: String(localized: "Seal couldn't finish the download. Check that Wi-Fi is on and try again.")
        }
    }
}

/// One language's readiness across a single dimension: caption speech, translation pair, in-ear voice, or Seal engine.
public enum LanguageReadinessDimension: Equatable, Sendable {
    /// All files are on the device and verified.
    case installed
    /// Download is in progress, [0, 1].
    case downloading(progress: Double)
    /// Not on the device but available to download; includes size in bytes.
    case downloadable(size: Int64)
    /// Not offered on this device (e.g., in-ear voice on iPad).
    case notOffered
    /// A previous download attempt failed and is waiting for retry.
    case failed(TranslationDownloadProblem)
}

/// Per-language readiness across all four dimensions: caption speech, translation, in-ear voice, Seal engine.
/// Built from facts, never cached; recalculated on demand when facts change.
public struct LanguageReadiness: Equatable, Sendable {
    /// How ready the speech model is (caption speech dimension).
    public let speech: LanguageReadinessDimension
    /// How ready the translation pair is (translation dimension).
    public let translation: LanguageReadinessDimension
    /// How ready the in-ear voice is (in-ear voice dimension).
    public let inEarVoice: LanguageReadinessDimension
    /// How ready Seal's custom engine is, if Seal has one for this language (Seal engine dimension).
    public let sealEngine: LanguageReadinessDimension

    package init(speech: LanguageReadinessDimension, translation: LanguageReadinessDimension,
                  inEarVoice: LanguageReadinessDimension, sealEngine: LanguageReadinessDimension) {
        self.speech = speech
        self.translation = translation
        self.inEarVoice = inEarVoice
        self.sealEngine = sealEngine
    }

    /// Builds the readiness for one language from facts. The face-to-face and in-ear voice code passes
    /// the result instead of raw booleans, so "never offers a not-ready language" is enforced at the type.
    public static func build(locale: Locale, facts: LanguageReadinessFacts) -> LanguageReadiness {
        let speech = buildSpeech(facts: facts)
        let translation = buildTranslation(facts: facts)
        let inEarVoice = buildInEarVoice(facts: facts)
        let sealEngine = buildSealEngine(facts: facts)
        return LanguageReadiness(speech: speech, translation: translation, inEarVoice: inEarVoice, sealEngine: sealEngine)
    }

    private static func buildSpeech(facts: LanguageReadinessFacts) -> LanguageReadinessDimension {
        guard let _ = facts.speechLocale else { return .notOffered }
        if facts.speechInstalled { return .installed }
        return .downloadable(size: 0)
    }

    private static func buildTranslation(facts: LanguageReadinessFacts) -> LanguageReadinessDimension {
        guard let _ = facts.translationTarget else { return .notOffered }
        if facts.translationDownloaded { return .installed }
        if let problem = facts.translationProblem { return .failed(problem) }
        if let progress = facts.translationProgress { return .downloading(progress: progress) }
        return .downloadable(size: 0)
    }

    private static func buildInEarVoice(facts: LanguageReadinessFacts) -> LanguageReadinessDimension {
        if facts.inEarVoiceAvailable { return .installed }
        return .notOffered
    }

    private static func buildSealEngine(facts: LanguageReadinessFacts) -> LanguageReadinessDimension {
        guard let _ = facts.sealEngine else { return .notOffered }
        if facts.sealEngineVerified { return .installed }
        if let problem = facts.sealEngineProblem { return .failed(problem) }
        if let progress = facts.sealEngineProgress { return .downloading(progress: progress) }
        return .downloadable(size: 0)
    }
}
