import Foundation

/// #204: Serbian is written in Cyrillic and in Latin, and the owner wants both, chosen in Settings. Seal's Serbian
/// captions come out in one script (Parakeet writes Latin); this turns them into the one the user picked.
///
/// Deterministic, no dictionary. The table and rules are `Packages/CaptionCore/Tables/serbian-script.tsv`, the one
/// source for every platform: Android reads that file as is, the eval scorer (`edacc_eval/serbian.py`) reads it, and
/// a test checks the table here matches it row for row.
public enum SerbianScript: String, CaseIterable, Codable, Sendable {
    case cyrillic
    case latin

    /// What Serbian captions use until the user changes it in Settings (owner, 2026-12-19, PR #351).
    public static let standard: SerbianScript = .cyrillic

    /// The script for a saved setting; `standard` when nothing is saved or the value isn't one this build knows.
    public static func chosen(_ saved: String?) -> SerbianScript { saved.flatMap(SerbianScript.init(rawValue:)) ?? standard }

    /// The script a caption language is written in: nil for any language but Serbian; Cyrillic when the locale doesn't
    /// say (`sr-RS`).
    public init?(locale: Locale) {
        guard Self.isSerbian(locale) else { return nil }
        self = locale.language.script == .latin ? .latin : .cyrillic
    }

    public static func isSerbian(_ locale: Locale) -> Bool { locale.language.languageCode == .serbian }

    /// The caption language with this script written into it (`sr-RS` -> `sr-Latn-RS`), which is how an engine is told.
    /// Any other language comes back untouched. The language list has one Serbian; the script is a setting beside it.
    public func applied(to locale: Locale) -> Locale {
        guard Self.isSerbian(locale) else { return locale }
        let script: Locale.Script = self == .latin ? .latin : .cyrillic
        return Locale(languageCode: .serbian, script: script, languageRegion: locale.region ?? .serbia)
    }

    /// `text` in this script. Cyrillic -> Latin is exact; Latin -> Cyrillic follows the table's rule 2.
    public func render(_ text: String) -> String {
        switch self {
        case .latin: return Self.toLatin(text)
        case .cyrillic: return Self.toCyrillic(text)
        }
    }

    // MARK: The table (serbian-script.tsv; SerbianScriptTests checks they match)

    /// One Cyrillic letter = one Latin letter or digraph. Lowercase; case is applied by the rules.
    public static let letters: [(cyrillic: String, latin: String)] = [
        ("а", "a"), ("б", "b"), ("в", "v"), ("г", "g"), ("д", "d"), ("ђ", "đ"), ("е", "e"), ("ж", "ž"),
        ("з", "z"), ("и", "i"), ("ј", "j"), ("к", "k"), ("л", "l"), ("љ", "lj"), ("м", "m"), ("н", "n"),
        ("њ", "nj"), ("о", "o"), ("п", "p"), ("р", "r"), ("с", "s"), ("т", "t"), ("ћ", "ć"), ("у", "u"),
        ("ф", "f"), ("х", "h"), ("ц", "c"), ("ч", "č"), ("џ", "dž"), ("ш", "š"),
    ]

    /// Latin word starts where lj / nj / dž are two letters (prefix + root): "nadživeti" = надживети.
    public static let splits: [(cyrillic: String, latin: String)] = [
        ("наджив", "nadživ"), ("наджњ", "nadžnj"), ("поджуп", "podžup"), ("поджив", "podživ"),
        ("поджанр", "podžanr"), ("оджал", "odžal"), ("оджив", "odživ"), ("преджел", "predžel"),
        ("инјек", "injek"), ("конјуг", "konjug"), ("конјунк", "konjunk"), ("ванјез", "vanjez"),
    ]

    private static let cyrToLat: [Unicode.Scalar: [Unicode.Scalar]] = Dictionary(uniqueKeysWithValues:
        letters.map { ($0.cyrillic.unicodeScalars.first!, Array($0.latin.unicodeScalars)) })
    private static let latToCyr: [String: Unicode.Scalar] = Dictionary(uniqueKeysWithValues:
        letters.map { ($0.latin, $0.cyrillic.unicodeScalars.first!) })
    private static let latinLetters: Set<Unicode.Scalar> = Set(letters.flatMap { $0.latin.unicodeScalars })
    private static let splitsLongestFirst: [(latin: [Unicode.Scalar], cyrillic: [Unicode.Scalar])] = splits
        .map { (Array($0.latin.unicodeScalars), Array($0.cyrillic.unicodeScalars)) }
        .sorted { $0.0.count > $1.0.count }
    /// Unicode's one-code-point digraphs (DŽ Dž dž LJ Lj lj NJ Nj nj), read as the two letters they stand for.
    private static let ligatures: [Unicode.Scalar: String] = [
        "\u{01C4}": "DŽ", "\u{01C5}": "Dž", "\u{01C6}": "dž", "\u{01C7}": "LJ", "\u{01C8}": "Lj", "\u{01C9}": "lj",
        "\u{01CA}": "NJ", "\u{01CB}": "Nj", "\u{01CC}": "nj",
    ]

    // MARK: Cyrillic -> Latin

    /// Letter by letter. Љ Њ Џ become "Lj Nj Dž", or "LJ NJ DŽ" when the next letter is uppercase, or when there is
    /// no next letter and the previous one is uppercase (an all-caps word). Everything else is copied. O(n).
    public static func toLatin(_ text: String) -> String {
        let s = prepared(text)
        var out = String.UnicodeScalarView()
        for i in s.indices {
            let ch = s[i]
            let low = lower(ch)
            guard let lat = cyrToLat[low] else { out.append(ch); continue }
            guard ch != low else { out.append(contentsOf: lat); continue }
            if lat.count == 1 {
                out.append(contentsOf: upper(lat[0]))
                continue
            }
            let next = i + 1 < s.count ? s[i + 1] : nil
            let prev = i > 0 ? s[i - 1] : nil
            let allCaps = next.map { isLetter($0) && isUpper($0) } == true
                || (next.map(isLetter) != true && prev.map { isLetter($0) && isUpper($0) } == true)
            out.append(contentsOf: upper(lat[0]))
            for rest in lat.dropFirst() { out.append(contentsOf: allCaps ? upper(rest) : [rest]) }
        }
        return String(out)
    }

    // MARK: Latin -> Cyrillic

    /// Per token (whitespace to whitespace): a token with a letter outside the Serbian Latin alphabet (q w x y, ä,
    /// another script), an email or a link stays Latin whole ("Wi-Fi", "New York"). Otherwise each word, longest
    /// match: lj nj dž -> љ њ џ except at a split row; "dj" is never ђ. O(n * splits).
    public static func toCyrillic(_ text: String) -> String {
        let s = prepared(text)
        var out = String.UnicodeScalarView()
        var i = 0
        while i < s.count {
            let space = s[i].properties.isWhitespace
            var j = i
            while j < s.count, s[j].properties.isWhitespace == space { j += 1 }
            let token = Array(s[i..<j])
            if space || keepsLatin(token) {
                out.append(contentsOf: token)
            } else {
                convertWords(token, into: &out)
            }
            i = j
        }
        return String(out)
    }

    private static func keepsLatin(_ token: [Unicode.Scalar]) -> Bool {
        let t = String(String.UnicodeScalarView(token)).lowercased()
        if t.contains("@") || t.contains("://") || t.hasPrefix("www.") { return true }
        return token.contains { isLetter($0) && !latinLetters.contains(lower($0)) }
    }

    private static func convertWords(_ token: [Unicode.Scalar], into out: inout String.UnicodeScalarView) {
        var i = 0
        while i < token.count {
            guard isLetter(token[i]) else { out.append(token[i]); i += 1; continue }
            var j = i
            while j < token.count, isLetter(token[j]) { j += 1 }
            out.append(contentsOf: wordToCyrillic(Array(token[i..<j])))
            i = j
        }
    }

    private static func wordToCyrillic(_ w: [Unicode.Scalar]) -> [Unicode.Scalar] {
        let low = w.map(lower)
        var out: [Unicode.Scalar] = []
        var i = 0
        if let split = splitsLongestFirst.first(where: { low.starts(with: $0.latin) }) {
            let src = w.prefix(split.latin.count)
            let allCaps = src.count > 1 && src.allSatisfy(isUpper)
            for (k, c) in split.cyrillic.enumerated() {
                out.append(contentsOf: allCaps || (k == 0 && isUpper(src.first!)) ? upper(c) : [c])
            }
            i = split.latin.count
        }
        while i < w.count {
            let n = i + 1 < w.count && latToCyr[String(String.UnicodeScalarView(low[i...i + 1]))] != nil ? 2 : 1
            let c = latToCyr[String(String.UnicodeScalarView(low[i..<i + n]))]!
            out.append(contentsOf: isUpper(w[i]) ? upper(c) : [c])
            i += n
        }
        return out
    }

    // MARK: Helpers

    private static func prepared(_ text: String) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        for ch in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            if let two = ligatures[ch] { out.append(contentsOf: two.unicodeScalars) } else { out.append(ch) }
        }
        return out
    }

    private static func lower(_ c: Unicode.Scalar) -> Unicode.Scalar {
        let m = c.properties.lowercaseMapping.unicodeScalars
        return m.count == 1 ? m.first! : c
    }

    private static func upper(_ c: Unicode.Scalar) -> [Unicode.Scalar] {
        Array(c.properties.uppercaseMapping.unicodeScalars)
    }

    private static func isUpper(_ c: Unicode.Scalar) -> Bool { c.properties.isUppercase }
    private static func isLetter(_ c: Unicode.Scalar) -> Bool { c.properties.isAlphabetic }
}
