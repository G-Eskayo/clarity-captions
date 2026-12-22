import Foundation

/// The letters captions are written in, as far as lettering cares (#400): a bundled font either has them or doesn't.
/// Vietnamese is Latin with letters of its own, which Atkinson Hyperlegible is mostly missing, so it counts separately.
public enum CaptionAlphabet: Equatable, Sendable {
    case latin, vietnamese, greek, cyrillic, hebrew, arabic
    /// Any other script, by its ISO 15924 code ("Jpan", "Thai").
    case other(String)

    /// What a language is written in. A script in the locale wins (`sr-Latn-RS` is Latin, `sr-RS` Cyrillic).
    public init(_ language: Locale) {
        let full = Locale.Language(identifier: language.language.maximalIdentifier)
        switch full.script?.identifier {
        case "Latn", nil: self = full.languageCode == .vietnamese ? .vietnamese : .latin
        case "Grek": self = .greek
        case "Cyrl": self = .cyrillic
        case "Hebr": self = .hebrew
        case "Arab": self = .arabic
        case let script?: self = .other(script)
        }
    }

    /// What `text` is written in, by its first letter; nil when it has none. The first letter, not the most common one:
    /// words are added to the end of a live line, so its lettering is settled as soon as it starts and never changes.
    public init?(firstLetterOf text: String) {
        guard let letter = text.unicodeScalars.first(where: { $0.properties.isAlphabetic }) else { return nil }
        switch letter.value {
        case 0...0x02FF, 0x1E00...0x1EFF, 0x2C60...0x2C7F, 0xA720...0xA7FF, 0xAB30...0xAB6F, 0xFB00...0xFB06: self = .latin
        case 0x0370...0x03FF, 0x1F00...0x1FFF: self = .greek
        case 0x0400...0x052F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F: self = .cyrillic
        case 0x0590...0x05FF, 0xFB1D...0xFB4F: self = .hebrew
        case 0x0600...0x06FF, 0x0750...0x077F, 0x0870...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: self = .arabic
        default: self = .other("Zyyy")
        }
    }

    /// "Cyrillic letters", for Settings' line: a phrase of its own, because other languages decline it.
    var lettersName: String {
        switch self {
        case .latin: String(localized: "Latin letters")
        case .vietnamese: String(localized: "Vietnamese letters")
        case .greek: String(localized: "Greek letters")
        case .cyrillic: String(localized: "Cyrillic letters")
        case .hebrew: String(localized: "Hebrew letters")
        case .arabic: String(localized: "Arabic letters")
        case .other("Hans"), .other("Hant"): String(localized: "Chinese letters")
        case .other(let script): String(format: String(localized: "%@ letters"), Locale.current.localizedString(forScriptCode: script) ?? script)
        }
    }
}

extension CaptionFont {
    /// Whether this lettering has the alphabet's letters. The bundled fonts' answers are checked against the font files
    /// by `CaptionAlphabetTests`; the system designs have every alphabet, their own or the device's matching one.
    public func has(_ alphabet: CaptionAlphabet) -> Bool {
        switch self {
        case .openDyslexic: [.latin, .vietnamese, .greek].contains(alphabet)
        case .atkinsonHyperlegible: alphabet == .latin
        case .system, .rounded, .serif, .monospaced: true
        }
    }

    /// The lettering a caption is really drawn in: this one, or Standard when it lacks the letters. `alphabet` is what
    /// the captions' language is written in; `text` catches a line in another alphabet (said before the language was
    /// changed). A whole line is always one lettering: a Latin name inside a Cyrillic line doesn't switch.
    public func drawn(in alphabet: CaptionAlphabet, text: String = "") -> CaptionFont {
        guard has(alphabet) else { return .system }
        if let own = CaptionAlphabet(firstLetterOf: text), !has(own) { return .system }
        return self
    }

    /// Settings' line under Lettering while this choice can't show the captions' alphabet; nil when it can.
    public func missingLettersNote(for alphabet: CaptionAlphabet) -> String? {
        guard !has(alphabet) else { return nil }
        // Atkinson Hyperlegible has a few of them (the ones other languages share), so "no" would be wrong.
        if alphabet == .vietnamese {
            return String(format: String(localized: "%@ is missing some Vietnamese letters, so these captions use Standard."), label)
        }
        return String(format: String(localized: "%1$@ has no %2$@, so these captions use Standard."), label, alphabet.lettersName)
    }
}
