import Foundation

/// A unified row that works for both caption languages and translation targets, showing readiness
/// across all dimensions and what works with what. Reuses CaptionLanguageList's and
/// TranslationTargetList's grouping logic, extended to include readiness states.
public enum UnifiedLanguageRow {
    /// What the row is ready for across all dimensions: speech, translation, in-ear, Seal engine.
    public struct ReadinessInfo: Equatable, Sendable {
        /// How ready the speech model is.
        public let speech: LanguageReadinessDimension
        /// How ready the translation pair is (if applicable).
        public let translation: LanguageReadinessDimension
        /// How ready the in-ear voice is (if applicable).
        public let inEarVoice: LanguageReadinessDimension
        /// How ready Seal's custom engine is (if applicable).
        public let sealEngine: LanguageReadinessDimension

        public init(speech: LanguageReadinessDimension, translation: LanguageReadinessDimension,
                    inEarVoice: LanguageReadinessDimension, sealEngine: LanguageReadinessDimension) {
            self.speech = speech
            self.translation = translation
            self.inEarVoice = inEarVoice
            self.sealEngine = sealEngine
        }

        /// A one-line summary of what's ready: e.g. "Speech ready · Translation downloading" or "Speech only".
        public func summary() -> String {
            var parts: [String] = []

            if case .installed = speech {
                parts.append(String(localized: "Speech ready"))
            } else if case .downloading(let p) = speech {
                parts.append(String(format: String(localized: "Speech %d%%"), Int(p * 100)))
            } else if case .downloadable = speech {
                parts.append(String(localized: "Speech available"))
            } else if case .failed = speech {
                parts.append(String(localized: "Speech failed"))
            }

            if case .installed = translation {
                parts.append(String(localized: "Translation ready"))
            } else if case .downloading(let p) = translation {
                parts.append(String(format: String(localized: "Translation %d%%"), Int(p * 100)))
            } else if case .downloadable = translation {
                parts.append(String(localized: "Translation available"))
            } else if case .failed = translation {
                parts.append(String(localized: "Translation failed"))
            }

            if case .installed = inEarVoice {
                parts.append(String(localized: "Voice ready"))
            } else if case .failed = inEarVoice {
                parts.append(String(localized: "Voice failed"))
            }

            if case .installed = sealEngine {
                parts.append(String(localized: "Custom engine ready"))
            } else if case .downloading(let p) = sealEngine {
                parts.append(String(format: String(localized: "Custom engine %d%%"), Int(p * 100)))
            } else if case .downloadable = sealEngine {
                parts.append(String(localized: "Custom engine available"))
            } else if case .failed = sealEngine {
                parts.append(String(localized: "Custom engine failed"))
            }

            if parts.isEmpty { return String(localized: "Not offered on this device") }
            return parts.joined(separator: String(localized: " · "))
        }

        /// True if at least speech and translation are both ready, so face-to-face can be used.
        public var isFaceToFaceReady: Bool {
            guard case .installed = speech, case .installed = translation else { return false }
            return true
        }

        /// True if at least speech is ready.
        public var canCaption: Bool {
            guard case .installed = speech else { return false }
            return true
        }
    }

    /// A caption language row: the language people around you speak, with its readiness.
    public struct CaptionLanguageRow: Equatable, Sendable, Identifiable {
        public let locale: Locale
        public let isCurrent: Bool
        /// The speech model is on the device: no download.
        public let onDevice: Bool
        /// Where captions can be translated into this language (off, translates, captions-only, or her language).
        public let translationStatus: CaptionLanguageList.Translation
        /// False only for a chosen language the engine no longer lists.
        public let supported: Bool
        /// Readiness across all dimensions.
        public let readiness: ReadinessInfo

        public init(locale: Locale, isCurrent: Bool, onDevice: Bool, translationStatus: CaptionLanguageList.Translation,
                    supported: Bool, readiness: ReadinessInfo) {
            self.locale = locale
            self.isCurrent = isCurrent
            self.onDevice = onDevice
            self.translationStatus = translationStatus
            self.supported = supported
            self.readiness = readiness
        }

        public var id: String { CaptionLanguage.bcp47(locale) }
    }

    /// A translation target row: the language captions are translated into, with its readiness.
    public struct TranslationTargetRow: Equatable, Sendable, Identifiable {
        public let locale: Locale
        public let isCurrent: Bool
        /// Readiness across all dimensions.
        public let readiness: ReadinessInfo

        public init(locale: Locale, isCurrent: Bool, readiness: ReadinessInfo) {
            self.locale = locale
            self.isCurrent = isCurrent
            self.readiness = readiness
        }

        public var id: String { CaptionLanguage.bcp47(locale) }
    }

    /// Build caption language rows with readiness info. Reuses CaptionLanguageList's grouping.
    public static func captionLanguageRows(
        speech: [Locale],
        installed: [Locale],
        current: Locale,
        readiness: (Locale) -> ReadinessInfo
    ) -> [CaptionLanguageRow] {
        let key = CaptionLanguage.bcp47
        let installedIDs = Set(installed.map(key))

        func makeRow(_ locale: Locale, supported: Bool) -> CaptionLanguageRow {
            let info = readiness(locale)
            let translationStatus: CaptionLanguageList.Translation
            if case .installed = info.translation {
                translationStatus = .translates
            } else {
                translationStatus = .off
            }
            return CaptionLanguageRow(
                locale: locale,
                isCurrent: key(locale) == key(current),
                onDevice: installedIDs.contains(key(locale)),
                translationStatus: translationStatus,
                supported: supported,
                readiness: info
            )
        }

        var seen = Set<String>()
        let others = speech.filter { seen.insert(key($0)).inserted && key($0) != key(current) }
            .sorted { key($0) < key($1) }
        let currentSupported = speech.contains { key($0) == key(current) }
        let rest = others.map { makeRow($0, supported: true) }
        return [makeRow(current, supported: currentSupported)] + rest
    }

    /// Build translation target rows with readiness info. Reuses TranslationTargetList's grouping.
    public static func translationTargetRows(
        supported: [Locale.Language],
        from captions: Locale,
        current: Locale?,
        readiness: (Locale) -> ReadinessInfo
    ) -> [TranslationTargetRow] {
        var seen = Set<String>()
        let locales = supported.map { lang -> Locale in
            let full = Locale.Language(identifier: lang.maximalIdentifier)
            let code = full.languageCode?.identifier ?? lang.maximalIdentifier
            let parts = [code, code == "zh" ? full.script?.identifier : nil, full.region?.identifier].compactMap { $0 }
            return Locale(identifier: parts.joined(separator: "-"))
        }
            .filter { !CaptionLanguage.sameLanguage($0, captions) && seen.insert(CaptionLanguage.bcp47($0)).inserted }
            .sorted { CaptionLanguage.bcp47($0) < CaptionLanguage.bcp47($1) }

        let isCurrent = { (l: Locale) in current.map { CaptionLanguage.sameLanguage($0, l) && ($0.region == nil || $0.region == l.region) } ?? false }
        var rows = locales.map { TranslationTargetRow(locale: $0, isCurrent: isCurrent($0), readiness: readiness($0)) }

        if let i = rows.firstIndex(where: \.isCurrent) {
            let first = rows.remove(at: i)
            rows = [first] + rows.map { TranslationTargetRow(locale: $0.locale, isCurrent: false, readiness: $0.readiness) }
        }
        return rows
    }
}
