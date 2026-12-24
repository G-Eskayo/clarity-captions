import Foundation

/// #419: the caption language list has one row per language, not one per Apple region (32 rows became 15 of Apple's,
/// 45 became 28 with Seal's own). The phone's region quietly picks the Apple version behind each row. Only regional
/// versions of the same language collapse: a language is never dropped or merged into another (owner, 2026-12-23).
///
/// The owner's rows (2026-12-23): English by spelling only (American, British); Chinese as Mandarin in simplified
/// characters (zh-CN), Mandarin in traditional characters (zh-TW) and Cantonese (zh-HK, which yue-CN folds into);
/// Portuguese as Brazil and Portugal; every other language one row. Pure: the region is passed in.
public enum CaptionLanguageGrouping {
    /// What a row is: its name comes from this, never from the Apple locale behind it.
    public enum Label: Hashable, Sendable {
        case english(british: Bool)
        case mandarin(traditional: Bool)
        case cantonese
        case portuguese(portugal: Bool)
        /// Any other language, by its code ("de", "he", "hi", "sr").
        case language(String)
    }

    /// Phones here default to British spelling; everywhere else to American (owner, 2026-12-23).
    public static let britishSpellingRegions: Set<String> = ["GB", "AU", "IE", "NZ", "IN", "ZA", "SG"]

    /// The row a locale belongs to. `region` stands in when the locale has none ("en" on an Irish phone).
    public static func label(_ locale: Locale, region: String? = nil) -> Label {
        let code = locale.language.languageCode?.identifier ?? ""
        let place = locale.region?.identifier ?? region
        switch code {
        case "en":
            return .english(british: place.map(britishSpellingRegions.contains) ?? false)
        case "yue":
            return .cantonese
        case "zh":
            let full = Locale.Language(identifier: locale.language.maximalIdentifier)
            if full.script?.identifier == "Hant" {
                let r = locale.region?.identifier ?? full.region?.identifier
                return r == "HK" || r == "MO" ? .cantonese : .mandarin(traditional: true)
            }
            return .mandarin(traditional: false)
        case "pt":
            let r = locale.region?.identifier ?? "BR"
            return .portuguese(portugal: r != "BR")
        default:
            // A language written in two scripts is two rows (Serbian excepted: its script is a setting, #204).
            guard !SerbianScript.isSerbian(locale), let script = locale.language.script?.identifier,
                  script != Locale.Language(identifier: Locale.Language(languageCode: locale.language.languageCode).maximalIdentifier).script?.identifier
            else { return .language(code) }
            return .language(code + "-" + script)
        }
    }

    /// One locale per row, in the order the rows first appear (by code). Each is the Apple version the phone's region
    /// picks: the one in that region when Apple has it, else the row's fixed default.
    public static func collapse(_ supported: [Locale], region: String?) -> [Locale] {
        var order: [Label] = []
        var members: [Label: [Locale]] = [:]
        for locale in supported.sorted(by: { CaptionLanguage.bcp47($0) < CaptionLanguage.bcp47($1) }) {
            let key = label(locale)
            if members[key] == nil { order.append(key) }
            if !(members[key] ?? []).contains(where: { CaptionLanguage.bcp47($0) == CaptionLanguage.bcp47(locale) }) {
                members[key, default: []].append(locale)
            }
        }
        return order.compactMap { pick(members[$0] ?? [], for: $0, region: region) }
    }

    /// The Apple version behind a row, from the engine's list, or nil when the engine has none of it.
    public static func representative(of row: Label, in supported: [Locale], region: String?) -> Locale? {
        pick(supported.filter { label($0) == row }.sorted { CaptionLanguage.bcp47($0) < CaptionLanguage.bcp47($1) }, for: row, region: region)
    }

    /// Chinese and Portuguese rows are one Apple locale each, whatever the region (Cantonese is zh-HK, yue-CN only
    /// when Apple has no zh-HK). The rest follow the region, else a fixed default.
    private static func pick(_ members: [Locale], for row: Label, region: String?) -> Locale? {
        guard !members.isEmpty else { return nil }
        func named(_ ids: [String]) -> Locale? {
            ids.lazy.compactMap { id in members.first { CaptionLanguage.bcp47($0) == id } }.first
        }
        switch row {
        case .mandarin(let traditional): return named(traditional ? ["zh-TW", "zh-Hant-TW"] : ["zh-CN", "zh-Hans-CN"]) ?? members[0]
        case .cantonese: return named(["zh-HK", "zh-Hant-HK", "yue-CN", "yue-Hant-HK", "yue-Hans-CN"]) ?? members[0]
        case .portuguese(let portugal): return named(portugal ? ["pt-PT"] : ["pt-BR"]) ?? members[0]
        case .english, .language: break
        }
        if let region, let local = members.first(where: { $0.region?.identifier == region }) { return local }
        let defaults: [String]
        switch row {
        case .english(let british): defaults = british ? ["en-GB"] : ["en-US"]
        case .language("es"): defaults = ["es-ES"]
        default: defaults = []
        }
        if let fixed = named(defaults) { return fixed }
        // The language's main region (fr-FR, de-DE, it-IT), else the first there is.
        return members.first { locale in
            guard let code = locale.language.languageCode else { return false }
            let main = Locale.Language(identifier: Locale.Language(languageCode: code, script: locale.language.script).maximalIdentifier)
            return locale.region == main.region
        } ?? members[0]
    }

    /// English and Portuguese rows differ only in spelling or accent, so a phone whose row the engine lacks uses the
    /// other one. Chinese never does: Cantonese never becomes Mandarin, traditional never simplified.
    static func neighbour(of row: Label) -> Label? {
        switch row {
        case .english(let british): .english(british: !british)
        case .portuguese(let portugal): .portuguese(portugal: !portugal)
        case .mandarin, .cantonese, .language: nil
        }
    }
}
