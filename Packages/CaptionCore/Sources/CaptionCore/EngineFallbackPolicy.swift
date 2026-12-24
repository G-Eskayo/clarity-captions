import Foundation

/// Which speech recognizer captions run on (ADR 0025). Changed only from the developer panel; users never see it.
public enum CaptionEngineChoice: String, CaseIterable, Sendable {
    case parakeet
    case apple

    public static let key = "captionEngine.v1"

    /// The developer panel's pick, Parakeet unless set. Only an Xcode build has the panel (owner, PR #155), so any
    /// other build ignores a pick saved earlier: nobody can be pinned to a choice they can't reach.
    public static func stored(in defaults: UserDefaults = .standard, developerBuild: Bool) -> CaptionEngineChoice {
        guard developerBuild else { return .parakeet }
        return defaults.string(forKey: key).flatMap(CaptionEngineChoice.init(rawValue:)) ?? .parakeet
    }
}

/// Seal's own model for a caption language (ADR 0025, #220): Parakeet Ultra wherever it won (CaptionEngineRouting), the
/// ivrit.ai streaming zipformer for Hebrew (owner, 2026-10-30: Hebrew moves off Apple's engine, which made about four
/// times the errors on conversation, #217), Parakeet's Greek fine-tune for Greek (#331, FLEURS: 10.8% vs 12.8%), and
/// AI4Bharat's IndicConformer for Hindi (#428, while `CaptionEngineRouting.hindiOnSeal`). X-ASR on the offline zipformer
/// for Mandarin in Simplified characters (#417, while `CaptionEngineRouting.mandarinOnSeal`). Every other language runs
/// Apple's engine.
public enum SealModel: String, Sendable, Equatable {
    case parakeetUltra
    case hebrewZipformer
    case parakeetGreek
    /// AI4Bharat's IndicConformer-hi, a FastConformer CTC model, Core ML, re-decoded like Parakeet (`FastConformerCTCBackend`).
    case hindiFastConformer
    /// X-ASR's zh-en zipformer, 6-bit Core ML, re-decoded like Parakeet (`OfflineZipformerBackend`, #368).
    case mandarinZipformer

    /// Runs on `ParakeetHost`, whichever weights it has.
    public var isParakeet: Bool { self == .parakeetUltra || self == .parakeetGreek }

    /// The recognizer that runs this model from its folder (in the app or its downloaded pack).
    public func recognizer(modelURL: URL) -> SpeechRecognizerSetup {
        switch self {
        case .parakeetUltra, .parakeetGreek: .parakeet(modelURL: modelURL)
        case .hebrewZipformer: .zipformer(modelURL: modelURL)
        case .hindiFastConformer: .fastConformerCTC(modelURL: modelURL)
        case .mandarinZipformer: .offlineZipformer(modelURL: modelURL)
        }
    }

    /// Languages with a model of their own. Apple's live engine has none of them.
    static var own: [Locale.LanguageCode: SealModel] {
        var own: [Locale.LanguageCode: SealModel] = [.hebrew: .hebrewZipformer, .greek: .parakeetGreek]
        if CaptionEngineRouting.hindiOnSeal { own[.hindi] = .hindiFastConformer }
        return own
    }

    public static func forLanguage(_ locale: Locale) -> SealModel? {
        if let model = locale.language.languageCode.flatMap({ own[$0] }) { return model }
        if CaptionEngineRouting.mandarinOnSeal, CaptionEngineRouting.isSimplifiedMandarin(locale) { return .mandarinZipformer }
        return CaptionEngineRouting.parakeetWins(locale) ? .parakeetUltra : nil
    }
}

/// Which caption languages run on Parakeet (ADR 0029 decision 2): every language where Parakeet Ultra matched or beat
/// Apple's best locale on FLEURS (#158, #234; docs/perf/language-accuracy-comparison.md), and English (#145). Every
/// other language runs Apple's engine in that language. #332 adds the 12 European languages it won against Apple's
/// DictationTranscriber (#318); Apple's live engine has none of them, so Seal lists them itself. Parakeet takes no language setting (it hears the language),
/// so the table is by language, and every region of a won language goes to it. Each new win is one line here. Since #234
/// that is every language both engines caption; Apple keeps Japanese, Korean, Chinese and Cantonese, which Parakeet
/// doesn't cover.
public enum CaptionEngineRouting {
    public static let parakeetLanguages: Set<String> = [
        "en",  // #145, EdAcc: 13.8% vs 17.2%
        "es",  // #158, FLEURS: 2.8% vs 4.0%
        "fr",  // #158, FLEURS: 4.5% vs 7.5%
        "de",  // #158, FLEURS: 4.4% vs 7.2%
        "it",  // #234, FLEURS: 2.2% vs 3.6%
        "pt",  // #234, FLEURS (Brazilian): 3.9% vs 5.3%
        // #318, FLEURS, against DictationTranscriber (docs/perf/europe-gap-languages-results.json)
        "ru",  // 3.9% vs 11.0%
        "uk",  // 5.4% vs 10.9%
        "pl",  // 6.0% vs 12.6%
        "nl",  // 6.1% vs 15.9%
        "sk",  // 6.6% vs 10.1%
        "ro",  // 9.2% vs 16.8%
        "fi",  // 10.5% vs 16.5%
        "cs",  // 10.7% vs 15.1%
        "sv",  // 12.0% vs 15.7%
        "hu",  // 12.3% vs 20.2%
        "hr",  // 12.5% vs 20.3%
        "da",  // 15.1% vs 17.7%
        // #204, FLEURS, against Apple's Croatian model (docs/perf/serbian-asr-results.json): Apple has no Serbian
        "sr",  // 19.0% vs 23.6%; heard as Croatian, written in the script the user picks (`SerbianScript`)
    ]

    /// Won languages Apple's live engine (SpeechTranscriber) doesn't have at all (#332): the app lists them when
    /// Parakeet is in the bundle. Checked against docs/research/apple-speech-locales-macos-26.5.1.json by a test.
    public static let sealOnlyLocales: [Locale] = [
        "cs-CZ", "da-DK", "fi-FI", "hr-HR", "hu-HU", "nl-NL", "pl-PL", "ro-RO", "ru-RU", "sk-SK", "sv-SE", "uk-UA",
        "sr-RS",
    ].map(Locale.init(identifier:))

    /// Whether Apple's engine could take over a session in this language. False for the languages only Seal captions
    /// (these, Hebrew and Greek): switching to Apple there would end the captions, not save them.
    public static func appleCaptionsLive(_ locale: Locale) -> Bool {
        let code = locale.language.languageCode
        return code.flatMap { SealModel.own[$0] } == nil && !sealOnlyLocales.contains { $0.language.languageCode == code }
    }

    /// Hindi on Seal's IndicConformer (#428): on only while it beats or ties Apple on the app's live path, FLEURS hi_in
    /// replayed through scripts/system-replay against Apple's DictationTranscriber hi-IN (docs/perf/hindi-live-vs-apple.md,
    /// checked by `HindiRoutingTests`). Apple's live engine (SpeechTranscriber) has no Hindi, so, like Hebrew, Hindi waits
    /// for its pack and Apple never takes over a Hindi session.
    public static let hindiOnSeal = true

    /// Mandarin on Seal's X-ASR (#417): on only while it beats or ties Apple's engine on the app's live path, the same
    /// FLEURS clips replayed through scripts/system-replay (docs/perf/mandarin-live-vs-apple.md, checked by a test).
    /// Apple's engine has Mandarin live, so it takes over whenever the pack is missing or Seal's engine fails.
    public static let mandarinOnSeal = true

    /// Mandarin written in Simplified characters, which is what X-ASR writes: zh-CN (and zh, zh-Hans). Not Taiwan's or
    /// Hong Kong's Traditional characters, and not Cantonese (zh-HK, yue), which Apple's engine keeps.
    public static func isSimplifiedMandarin(_ locale: Locale) -> Bool {
        guard locale.language.languageCode == .chinese else { return false }
        if let script = locale.language.script, script != .hanSimplified { return false }
        guard let region = locale.language.region else { return true }
        return region == .chinaMainland
    }

    public static func parakeetWins(_ locale: Locale) -> Bool {
        locale.language.languageCode.map { parakeetLanguages.contains($0.identifier) } ?? false
    }
}

/// Why a session runs on Apple's engine when Parakeet was asked for. Goes in diagnostics and the beta report.
public enum FallbackReason: String, Sendable, Equatable {
    case modelMissing, loadFailed, lowMemory, locale, repeatedFallbacks, noWordsFromSpeech, memoryWarning, thermalCritical
}

public struct EngineSelection: Sendable, Equatable {
    public let engine: CaptionEngineChoice
    public let reason: FallbackReason?
    public init(engine: CaptionEngineChoice, reason: FallbackReason?) {
        self.engine = engine
        self.reason = reason
    }
}

public enum FallbackTrigger: Sendable, Equatable {
    case loadFailed
    case noWordsFromSpeech
    /// Memory warnings step down one at a time (`MemoryPressureLadder`, #284); `action` never answers them.
    case memoryWarning
    case memoryEased
    case thermal(ProcessInfo.ThermalState)
}

public enum FallbackAction: Sendable, Equatable {
    case none
    case normalHop
    case doubleHop
    case switchToApple

    /// Switches count toward the two-in-a-day pin; hop changes don't.
    public var countsAsFallback: Bool { self == .switchToApple }
}

/// The design's fallback table (§5), pure.
public enum EngineFallbackPolicy {
    /// Available memory below this before loading Parakeet: Apple for the session (start value, tuned by check C3).
    public static let memoryFloor: UInt64 = 400 * 1_048_576
    public static let pinWindow: TimeInterval = 86_400

    /// Which system memory warnings Seal acts on (`MemoryPressureLadder`). On an iPhone, both: the next step is iOS closing the app. A Mac's
    /// `.warning` is about everything running on it and is routine with swap in use (8 of 40 replayed sessions,
    /// docs/perf/whole-system-replay-results.md), so there only `.critical` counts (#380).
    #if os(macOS)
    static let memoryPressureEvents: DispatchSource.MemoryPressureEvent = [.critical]
    #else
    static let memoryPressureEvents: DispatchSource.MemoryPressureEvent = [.warning, .critical]
    #endif

    public static func engine(for choice: CaptionEngineChoice, now: Date, recentFallbacks: [Date], availableMemory: UInt64,
                              locale: Locale, modelPresent: Bool) -> EngineSelection {
        guard choice == .parakeet else { return EngineSelection(engine: .apple, reason: nil) }
        if SealModel.forLanguage(locale) == nil { return EngineSelection(engine: .apple, reason: .locale) }
        if !modelPresent { return EngineSelection(engine: .apple, reason: .modelMissing) }
        // Nothing to fall back to: Seal's engine, short of memory or not.
        if !CaptionEngineRouting.appleCaptionsLive(locale) { return EngineSelection(engine: .parakeet, reason: nil) }
        let inWindow = recentFallbacks.filter { $0 <= now && now.timeIntervalSince($0) <= pinWindow }
        if inWindow.count >= 2 { return EngineSelection(engine: .apple, reason: .repeatedFallbacks) }
        if availableMemory < memoryFloor { return EngineSelection(engine: .apple, reason: .lowMemory) }
        return EngineSelection(engine: .parakeet, reason: nil)
    }

    /// `appleAvailable`: Apple's engine has the caption language. Without it there is nothing to switch to, so the session
    /// stays on Seal's engine, at the slower hop when the phone is critically hot (AdaptiveHop does the slowing).
    public static func action(for trigger: FallbackTrigger, running: CaptionEngineChoice,
                              appleAvailable: Bool = true) -> FallbackAction {
        guard running == .parakeet else { return .none }
        guard appleAvailable else {
            switch trigger {
            case .loadFailed, .noWordsFromSpeech, .memoryWarning, .memoryEased: return .none
            case .thermal(.serious), .thermal(.critical): return .doubleHop
            case .thermal: return .normalHop
            }
        }
        switch trigger {
        case .memoryWarning, .memoryEased: return .none
        case .loadFailed, .noWordsFromSpeech: return .switchToApple
        case .thermal(.serious): return .doubleHop
        case .thermal(.critical): return .switchToApple
        case .thermal: return .normalHop
        }
    }

    public static func reason(for trigger: FallbackTrigger) -> FallbackReason? {
        switch trigger {
        case .loadFailed: .loadFailed
        case .noWordsFromSpeech: .noWordsFromSpeech
        case .memoryWarning: .memoryWarning
        case .thermal(.critical): .thermalCritical
        case .thermal, .memoryEased: nil
        }
    }
}

/// When Parakeet last fell back on this device, kept for a day. Bounded: anything older is dropped on write.
public struct EngineFallbackHistory {
    public static let key = "captionEngine.fallbacks.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func recent(now: Date) -> [Date] {
        let stamps = defaults.array(forKey: Self.key) as? [Double] ?? []
        return stamps.map(Date.init(timeIntervalSince1970:))
            .filter { $0 <= now && now.timeIntervalSince($0) <= EngineFallbackPolicy.pinWindow }
    }

    /// Forget every fallback: the developer picked an engine on purpose (phone checks, ADR 0025).
    public mutating func clear() { defaults.removeObject(forKey: Self.key) }

    public mutating func record(_ date: Date, now: Date) {
        let kept = (recent(now: now) + [date]).map(\.timeIntervalSince1970)
        defaults.set(kept, forKey: Self.key)
    }
}

/// Trips once if Parakeet is producing nothing at the start of a session (design §5): no words at all through 20 s of
/// loud audio, or three failed decodes in a row. (The design's first draft said 10 s; a loud room where nobody has
/// spoken yet would have tripped it.) One word disarms it for the session.
public struct SilentEngineWatchdog: Sendable {
    public static let limit = 20.0
    public static let failuresInARow = 3
    private var speechSeconds = 0.0
    private var failures = 0
    private var done = false

    public init() {}

    /// `speech`: the last stretch was loud enough to be someone talking. Returns true exactly once, when it trips.
    public mutating func observe(seconds: Double, speech: Bool, words: Int, failed: Bool = false) -> Bool {
        guard !done else { return false }
        if words > 0 { done = true; return false }
        failures = failed ? failures + 1 : 0
        if speech { speechSeconds += seconds }
        if speechSeconds >= Self.limit - 1e-9 || failures >= Self.failuresInARow { done = true; return true }
        return false
    }
}

/// Which recognizer a session runs on, and in which language (#37 with ADR 0025, #234). The engine is always made for
/// the caption language she chose: a language Parakeet won runs Parakeet (CaptionEngineRouting), any other runs Apple's
/// engine in that language, and Apple's fallback from Parakeet keeps her language and region.
public struct CaptionEnginePlan: Sendable, Equatable {
    public let selection: EngineSelection
    public let locale: Locale
    /// Which of Seal's models runs, or nil for Apple's engine. `modelPresent` in `make` is this language's model.
    public var sealModel: SealModel? { selection.engine == .parakeet ? SealModel.forLanguage(locale) : nil }

    public static func make(captionLanguage: Locale, choice: CaptionEngineChoice, now: Date, recentFallbacks: [Date],
                            availableMemory: UInt64, modelPresent: Bool) -> CaptionEnginePlan {
        let selection = EngineFallbackPolicy.engine(for: choice, now: now, recentFallbacks: recentFallbacks,
                                                    availableMemory: availableMemory, locale: captionLanguage,
                                                    modelPresent: modelPresent)
        return CaptionEnginePlan(selection: selection, locale: captionLanguage)
    }
}
