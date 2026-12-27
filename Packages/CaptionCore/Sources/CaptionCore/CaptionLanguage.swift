import Foundation

/// Language match between captions and device preferences (#289). Pure: the caption language and device languages
/// are passed in, so the check is tested without a device.
public enum CaptionLanguageMatch: Equatable, Sendable {
    case matches
    case mismatched

    /// Checks whether the caption language matches the device's first preferred language.
    public static func check(captions: Locale, devicePreferred: [String]) -> CaptionLanguageMatch {
        guard let firstID = devicePreferred.first else {
            return .matches
        }
        let preferred = Locale(identifier: firstID)
        return CaptionLanguage.sameLanguage(captions, preferred) ? .matches : .mismatched
    }

    /// User-facing warning when the caption language doesn't match the device's language.
    /// Pass the device word (e.g. "iPhone", "iPad", "Mac") to match the actual device.
    public func warning(deviceWord: String) -> String? {
        switch self {
        case .matches: nil
        case .mismatched: String(localized: "Not your \(deviceWord)'s language")
        }
    }
}

/// The language captions are made in (#37) and the one they're translated into (#53). Pure: the device's preferred
/// languages and the engine's supported list are passed in, so every rule is tested without a device.
public enum CaptionLanguage {
    public enum Choice: Equatable, Sendable {
        /// Use this language without asking.
        case use(Locale)
        /// First run asks. `suggested` are the regions of the device language when there are several, else empty.
        case ask(suggested: [Locale])

        /// The language to use, when there's no need to ask.
        public var locale: Locale? { if case .use(let l) = self { l } else { nil } }
    }

    /// The default caption language (#419: by row, one per language). The device's languages are tried in the person's
    /// order; each belongs to a row (en-AU to English · British spelling) and the row's Apple version is the one in the
    /// language's region, else the phone's (`region`), else the row's default (`CaptionLanguageGrouping`). English and
    /// Portuguese use their other row when the engine lacks theirs. A language the engine doesn't have moves on to the
    /// person's next language. Scripts are different rows (Traditional Chinese never silently becomes Simplified, and
    /// Cantonese never becomes Mandarin). Nothing in common with the engine: ask, with the whole list.
    public static func defaultChoice(preferred: [String], supported: [Locale], region: String? = nil) -> Choice {
        for id in preferred {
            let wanted = Locale(identifier: id)
            let place = wanted.region?.identifier ?? region
            let row = CaptionLanguageGrouping.label(wanted, region: region)
            if let locale = CaptionLanguageGrouping.representative(of: row, in: supported, region: place) { return .use(locale) }
            if let other = CaptionLanguageGrouping.neighbour(of: row),
               let locale = CaptionLanguageGrouping.representative(of: other, in: supported, region: place) { return .use(locale) }
        }
        return .ask(suggested: [])
    }

    /// The caption language to use now: the one she chose, while the engine still has it (or while its list hasn't
    /// come back). A choice the engine no longer has moves to its row's Apple version without asking (#419: a saved
    /// en-IE on an engine without it becomes British spelling); with no row of it left, the device's default.
    public static func resolve(saved: Locale?, preferred: [String], supported: [Locale], region: String? = nil) -> Choice {
        if let saved {
            if supported.isEmpty { return .use(saved) }
            if let match = supported.first(where: { bcp47($0) == bcp47(saved) }) { return .use(match) }
            if let moved = CaptionLanguageGrouping.representative(of: CaptionLanguageGrouping.label(saved), in: supported, region: region) {
                return .use(moved)
            }
        }
        return defaultChoice(preferred: preferred, supported: supported, region: region)
    }

    /// Where translation goes by default: the first of the person's languages that isn't the caption language. Nil
    /// when they read only the caption language, so there's nothing to translate into until they pick one.
    public static func translationTarget(captions: Locale, preferred: [String]) -> Locale? {
        preferred.lazy.map { Locale(identifier: Locale(identifier: $0).identifier(.bcp47)) }
            .first { !sameLanguage($0, captions) }
    }

    /// Same language and script; the region may differ.
    static func sameLanguage(_ a: Locale, _ b: Locale) -> Bool {
        a.language.languageCode == b.language.languageCode && script(a) == script(b)
    }

    /// Serbian's two scripts are one language here (#204): which one captions are written in is a setting of its own.
    private static func script(_ l: Locale) -> String? {
        if SerbianScript.isSerbian(l) { return nil }
        return maximalScript(l)
    }

    private static func maximalScript(_ l: Locale) -> String? {
        Locale.Language(identifier: l.language.maximalIdentifier).script?.identifier
    }

    /// Languages Seal captions with clearly more mistakes than the rest, until they get a model of their own. The list
    /// says so (owner, 2026-12-21). Serbian: about one word in five wrong on read speech (#204, docs/perf/shipped-path-languages.md).
    static let early: Set<Locale.LanguageCode> = [.serbian]

    /// Whether the language list calls this one early. By language, whatever the script or region.
    public static func isEarly(_ l: Locale) -> Bool { l.language.languageCode.map(early.contains) ?? false }

    public static func bcp47(_ l: Locale) -> String { l.identifier(.bcp47) }

    /// The speech engine's list plus the languages Seal captions with its own bundled model (#220: Hebrew, which
    /// Apple's SpeechTranscriber doesn't have). A language already listed keeps its place and isn't repeated.
    public static func adding(_ seal: [Locale], to speech: [Locale]) -> [Locale] {
        var seen = Set(speech.map(bcp47))
        return speech + seal.filter { seen.insert(bcp47($0)).inserted }
    }
}

/// The list behind "Caption language" and translation's "From" (#37, #53): the language people around her speak.
/// Apple's speech engine is told one language before it starts and doesn't detect it, so this is chosen, never guessed.
/// Pure: the engine's lists are passed in.
public enum CaptionLanguageList {
    public enum Translation: Equatable, Sendable {
        /// Translation is off or not bought: the list says nothing about it.
        case off
        /// Translates into her language.
        case translates
        /// Captioned, but Apple's Translation doesn't have it (Cantonese, 2026-10-28): said plainly, not hidden (#53).
        case captionsOnly
        /// Her own language: nothing to translate.
        case yourLanguage

        /// Where it sits in the list: what translates first, then captions-only, then her own language.
        public var listGroup: Int {
            switch self {
            case .off, .translates: 0
            case .captionsOnly: 1
            case .yourLanguage: 2
            }
        }
    }

    public struct Row: Equatable, Sendable, Identifiable {
        public let locale: Locale
        public let isCurrent: Bool
        /// The speech model is on the device: no download.
        public let onDevice: Bool
        public let translation: Translation
        /// False only for a chosen language the engine no longer lists, kept so she can see what's set.
        public let supported: Bool
        public var id: String { CaptionLanguage.bcp47(locale) }
        /// Captions in it have more mistakes than the rest: the list says so.
        public var isEarly: Bool { CaptionLanguage.isEarly(locale) }
        /// Which row it is (#419): the row's name comes from this, not from the Apple region behind it.
        public var label: CaptionLanguageGrouping.Label { CaptionLanguageGrouping.label(locale) }
    }

    /// The chosen language first, then one row for every other language the engine has (#419: regions of a language are
    /// one row, the phone's `region` picking the Apple version behind it), in a fixed order, grouped by `listGroup`.
    /// No language the engine lists is left out. `translation`: where captions are translated into and the languages
    /// Translation has; nil when it's off.
    public static func rows(speech: [Locale], installed: [Locale], current: Locale,
                            translation: (into: Locale, supported: [Locale.Language])?, region: String? = nil) -> [Row] {
        let key = CaptionLanguage.bcp47
        let installedIDs = Set(installed.map(key))
        func row(_ locale: Locale, supported: Bool) -> Row {
            let t: Translation
            if let translation {
                if CaptionLanguage.sameLanguage(locale, translation.into) { t = .yourLanguage }
                else if translation.supported.contains(where: { CaptionLanguage.sameLanguage(locale, Locale(identifier: $0.maximalIdentifier)) }) { t = .translates }
                else { t = .captionsOnly }
            } else { t = .off }
            return Row(locale: locale, isCurrent: key(locale) == key(current), onDevice: installedIDs.contains(key(locale)),
                       translation: t, supported: supported)
        }
        let currentRow = CaptionLanguageGrouping.label(current)
        let others = CaptionLanguageGrouping.collapse(speech, region: region)
            .filter { CaptionLanguageGrouping.label($0) != currentRow }.sorted { key($0) < key($1) }
        let currentSupported = speech.contains { key($0) == key(current) }
        let rest = others.map { row($0, supported: true) }.enumerated()
            .sorted { ($0.element.translation.listGroup, $0.offset) < ($1.element.translation.listGroup, $1.offset) }.map(\.element)
        return [row(current, supported: currentSupported)] + rest
    }
}

/// The caption language and translation choices, saved like the other settings. No stored caption language means
/// "follow the device".
public struct CaptionLanguageStore {
    public static let captionKey = "captionLanguage"
    public static let serbianScriptKey = "serbianScript"
    public static let translationOnKey = "translationOn"
    public static let translationTargetKey = "translationTarget"
    let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var captionLanguage: Locale? {
        get { defaults.string(forKey: Self.captionKey).map(Locale.init(identifier:)) }
        nonmutating set { defaults.set(newValue.map(CaptionLanguage.bcp47), forKey: Self.captionKey) }
    }

    /// Which script Serbian captions are written in (#204). Kept when the language changes, for the next time.
    public var serbianScript: SerbianScript {
        get { SerbianScript.chosen(defaults.string(forKey: Self.serbianScriptKey)) }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.serbianScriptKey) }
    }

    public var translationOn: Bool {
        get { defaults.bool(forKey: Self.translationOnKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.translationOnKey) }
    }

    public var translationTarget: Locale? {
        get { defaults.string(forKey: Self.translationTargetKey).map(Locale.init(identifier:)) }
        nonmutating set { defaults.set(newValue.map(CaptionLanguage.bcp47), forKey: Self.translationTargetKey) }
    }
}

/// Switching the caption language (#37). Captions keep the old language until the new one's speech files are on the
/// device; a failed download changes nothing and says why; only the newest choice counts.
public struct CaptionLanguageSwitch: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case ready
        case downloading(Locale, progress: Double)
        case failed(Locale, DownloadProblem)
    }

    public private(set) var current: Locale
    public private(set) var phase: Phase = .ready

    public init(current: Locale) { self.current = current }

    private var wanted: Locale? {
        switch phase {
        case .ready: nil
        case .downloading(let l, _), .failed(let l, _): l
        }
    }

    private static func same(_ a: Locale, _ b: Locale) -> Bool { CaptionLanguage.bcp47(a) == CaptionLanguage.bcp47(b) }

    /// Returns the language to download, or nil when there's nothing to download.
    public mutating func choose(_ locale: Locale, installed: Bool) -> Locale? {
        if Self.same(locale, current) { phase = .ready; return nil }
        if installed { current = locale; phase = .ready; return nil }
        phase = .downloading(locale, progress: 0)
        return locale
    }

    public mutating func progress(_ p: Double, for locale: Locale) {
        guard case .downloading(let l, let shown) = phase, Self.same(l, locale) else { return }
        phase = .downloading(l, progress: max(shown, min(p, 1)))
    }

    public mutating func finished(_ outcome: DownloadOutcome, for locale: Locale) {
        guard let wanted, Self.same(wanted, locale), case .downloading = phase else { return }
        switch outcome {
        case .installed: current = wanted; phase = .ready
        case .failed(let why): phase = .failed(wanted, why)
        case .alreadyRunning: break
        }
    }
}

/// The Into list (#53): every language Apple's Translation has, except the one being captioned, each once, the current
/// one first. Scripts stay apart (Simplified and Traditional Chinese are two rows).
public enum TranslationTargetList {
    public struct Row: Equatable, Sendable, Identifiable {
        public let locale: Locale
        public let isCurrent: Bool
        public var id: String { CaptionLanguage.bcp47(locale) }
    }

    public static func rows(supported: [Locale.Language], from captions: Locale, current: Locale?) -> [Row] {
        var seen = Set<String>()
        // Named the way a person reads them: the script only where it tells two apart (Chinese).
        let locales = supported.map { lang -> Locale in
            let full = Locale.Language(identifier: lang.maximalIdentifier)
            let code = full.languageCode?.identifier ?? lang.maximalIdentifier
            let parts = [code, code == "zh" ? full.script?.identifier : nil, full.region?.identifier].compactMap { $0 }
            return Locale(identifier: parts.joined(separator: "-"))
        }
            .filter { !CaptionLanguage.sameLanguage($0, captions) && seen.insert(CaptionLanguage.bcp47($0)).inserted }
            .sorted { CaptionLanguage.bcp47($0) < CaptionLanguage.bcp47($1) }
        let isCurrent = { (l: Locale) in current.map { CaptionLanguage.sameLanguage($0, l) && ($0.region == nil || $0.region == l.region) } ?? false }
        var rows = locales.map { Row(locale: $0, isCurrent: isCurrent($0)) }
        // One tick: the closest match to the current target.
        if let i = rows.firstIndex(where: \.isCurrent) {
            let first = rows.remove(at: i)
            rows = [first] + rows.map { Row(locale: $0.locale, isCurrent: false) }
        }
        return rows
    }
}

/// The Mac's caption language when none is chosen (#378). It follows the Mac's own languages by the iPhone's rule
/// (`CaptionLanguage.defaultChoice`), but the Mac has no first run to ask in, so what the iPhone would ask is settled here.
/// Pure.
public enum MacCaptionLanguage {
    static let fallback = Locale(identifier: "en-US")

    /// A choice the device's languages settled is kept. Several regions and no exact match: the language's main region
    /// (English in Germany → US English), else the first there is. Nothing in common with the engine: US English.
    public static func settle(_ choice: CaptionLanguage.Choice) -> Locale {
        switch choice {
        case .use(let locale): return locale
        case .ask(let suggested):
            return suggested.first { locale in
                guard let code = locale.language.languageCode else { return false }
                let main = Locale.Language(identifier: Locale.Language(languageCode: code, script: locale.language.script).maximalIdentifier)
                return locale.region == main.region
            } ?? suggested.first ?? fallback
        }
    }

    /// What to caption in before the engine's list has been read, so a quick Start always has a language it can do:
    /// the Mac's first language if only Seal has an engine for it and that engine is in the app (`bundled`: Hebrew #220,
    /// Parakeet's extra languages #380), else US English.
    public static func beforeListed(preferred: [String], bundled: [Locale]) -> Locale {
        guard let first = preferred.first.map(Locale.init(identifier:))?.language.languageCode else { return fallback }
        return bundled.first { $0.language.languageCode == first } ?? fallback
    }
}
