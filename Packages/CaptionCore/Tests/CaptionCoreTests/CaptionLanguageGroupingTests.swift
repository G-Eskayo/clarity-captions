import XCTest
@testable import CaptionCore

/// #419: one row per language, not one per Apple region. Only regional versions of the same language collapse; a
/// language is never dropped or merged into another (owner, 2026-12-23: reach as many people as possible, keep it simple).
final class CaptionLanguageGroupingTests: XCTestCase {
    private func l(_ id: String) -> Locale { Locale(identifier: id) }
    private func ids(_ ls: [Locale]) -> [String] { ls.map(CaptionLanguage.bcp47) }

    /// What Apple's engine reported on the Mac mini (2026-10-28), plus every language Seal captions itself.
    private let apple = ["de-AT", "de-CH", "de-DE", "en-AU", "en-CA", "en-GB", "en-IE", "en-IN", "en-NZ", "en-SG", "en-US",
                         "en-ZA", "es-CL", "es-ES", "es-MX", "es-US", "fr-BE", "fr-CA", "fr-CH", "fr-FR", "it-CH", "it-IT",
                         "ja-JP", "ko-KR", "pt-BR", "pt-PT", "yue-CN", "zh-CN", "zh-HK", "zh-TW"]
    private var everything: [Locale] {
        CaptionLanguage.adding(CaptionEngineRouting.sealOnlyLocales + [l("he-IL"), l("el-GR")], to: apple.map(l))
    }

    // MARK: the rows

    func testFortyFiveListedLanguagesBecomeTwentyEightRows() {
        XCTAssertEqual(everything.count, 45)
        XCTAssertEqual(CaptionLanguageGrouping.collapse(everything, region: "US").count, 28)
    }

    func testTheAppleRegionsBecomeTheOwnersThirteenRows() {
        XCTAssertEqual(Set(ids(CaptionLanguageGrouping.collapse(apple.map(l), region: "US"))),
                       ["en-US", "en-GB", "zh-CN", "zh-TW", "zh-HK", "pt-BR", "pt-PT", "de-DE", "es-US", "fr-FR", "it-IT", "ja-JP", "ko-KR"])
    }

    /// The owner's rule: no language code in the engine's list disappears from the rows; only extra regions collapse.
    /// Cantonese is kept as Cantonese (zh-HK is Apple's Cantonese), never folded into Mandarin.
    func testNoLanguageInTheEnginesListDisappears() {
        let lists: [[Locale]] = [
            everything,
            everything + ["hi-IN", "ur-PK", "ur-IN", "ta-IN", "te-IN", "bn-IN", "bn-BD", "mr-IN", "gu-IN", "pa-IN", "ar-SA",
                          "ar-AE", "ar-EG", "fa-IR", "tr-TR", "vi-VN", "th-TH", "id-ID", "ms-MY", "fil-PH", "sw-KE", "nb-NO",
                          "ca-ES", "eu-ES", "gl-ES", "cy-GB", "ga-IE"].map(l),
            ["sr-RS", "sr-Latn-RS", "hr-HR", "bs-BA"].map(l),
            ["yue-CN"].map(l), ["zh-HK"].map(l), ["en-AU"].map(l), ["pt-PT"].map(l),
        ]
        for list in lists {
            for region in [nil, "US", "GB", "IN", "DE", "HK", "BR"] {
                let rows = CaptionLanguageGrouping.collapse(list, region: region)
                let listed = Set(list.map { $0.language.languageCode!.identifier })
                let kept = Set(rows.map { $0.language.languageCode!.identifier })
                // Every language is still there; yue may be shown by Apple's zh-HK, which is Cantonese too.
                XCTAssertEqual(listed.subtracting(kept).subtracting(kept.contains("zh") ? ["yue"] : []), [], "\(ids(list)) in \(region ?? "nil")")
                XCTAssertEqual(Set(rows.map { CaptionLanguageGrouping.label($0) }).count, rows.count, "one row per label")
                XCTAssertEqual(Set(list.map { CaptionLanguageGrouping.label($0) }).count, rows.count, "one row for every label")
            }
        }
    }

    func testHindiAndUrduAreTwoLanguages() {
        let rows = CaptionLanguageGrouping.collapse(["hi-IN", "ur-IN", "ur-PK", "en-IN", "en-US"].map(l), region: "IN")
        XCTAssertEqual(Set(ids(rows)), ["hi-IN", "ur-IN", "en-IN", "en-US"])
    }

    func testSerbianStaysOneRowAndCroatianStaysItsOwn() {
        let rows = CaptionLanguageGrouping.collapse(["sr-RS", "sr-Latn-RS", "hr-HR"].map(l), region: "RS")
        XCTAssertEqual(rows.count, 2)
    }

    // MARK: region picks the Apple version behind a row

    func testThePhonesRegionPicksTheAppleVersionWhenAppleHasIt() {
        func row(_ label: CaptionLanguageGrouping.Label, _ region: String?) -> String? {
            CaptionLanguageGrouping.collapse(apple.map(l), region: region).first { CaptionLanguageGrouping.label($0) == label }.map(CaptionLanguage.bcp47)
        }
        XCTAssertEqual(row(.language("es"), "US"), "es-US")
        XCTAssertEqual(row(.language("es"), "MX"), "es-MX")
        XCTAssertEqual(row(.language("es"), "DE"), "es-ES")
        XCTAssertEqual(row(.language("es"), nil), "es-ES")
        XCTAssertEqual(row(.language("fr"), "CA"), "fr-CA")
        XCTAssertEqual(row(.language("fr"), "US"), "fr-FR")
        XCTAssertEqual(row(.language("de"), "CH"), "de-CH")
        XCTAssertEqual(row(.language("de"), "US"), "de-DE")
        XCTAssertEqual(row(.language("it"), "CH"), "it-CH")
        XCTAssertEqual(row(.language("it"), "GB"), "it-IT")
        XCTAssertEqual(row(.english(british: true), "AU"), "en-AU")
        XCTAssertEqual(row(.english(british: true), "US"), "en-GB")
        XCTAssertEqual(row(.english(british: true), "DE"), "en-GB", "English in Germany: a region Apple doesn't have")
        XCTAssertEqual(row(.english(british: false), "CA"), "en-CA")
        XCTAssertEqual(row(.english(british: false), "AU"), "en-US")
        XCTAssertEqual(row(.english(british: false), "DE"), "en-US")
    }

    func testTheChineseRowsAreFixedWhateverTheRegion() {
        for region in [nil, "CN", "HK", "TW", "US"] {
            let rows = Set(ids(CaptionLanguageGrouping.collapse(apple.map(l), region: region)))
            XCTAssertTrue(rows.isSuperset(of: ["zh-CN", "zh-TW", "zh-HK"]), "\(region ?? "nil")")
            XCTAssertFalse(rows.contains("yue-CN"), "Cantonese is shown by zh-HK")
        }
        XCTAssertEqual(ids(CaptionLanguageGrouping.collapse([l("yue-CN")], region: "US")), ["yue-CN"], "Cantonese with only yue-CN")
    }

    // MARK: labels

    func testTheLabels() {
        typealias G = CaptionLanguageGrouping
        XCTAssertEqual(G.label(l("en-US")), .english(british: false))
        XCTAssertEqual(G.label(l("en-CA")), .english(british: false))
        for id in ["en-GB", "en-AU", "en-IE", "en-NZ", "en-IN", "en-ZA", "en-SG"] { XCTAssertEqual(G.label(l(id)), .english(british: true), id) }
        XCTAssertEqual(G.label(l("zh-CN")), .mandarin(traditional: false))
        XCTAssertEqual(G.label(l("zh-Hans-CN")), .mandarin(traditional: false))
        XCTAssertEqual(G.label(l("zh-TW")), .mandarin(traditional: true))
        XCTAssertEqual(G.label(l("zh-Hant-TW")), .mandarin(traditional: true))
        XCTAssertEqual(G.label(l("zh-HK")), .cantonese)
        XCTAssertEqual(G.label(l("zh-Hant-HK")), .cantonese)
        XCTAssertEqual(G.label(l("yue-CN")), .cantonese)
        XCTAssertEqual(G.label(l("yue-Hant-HK")), .cantonese)
        XCTAssertEqual(G.label(l("pt-BR")), .portuguese(portugal: false))
        XCTAssertEqual(G.label(l("pt-PT")), .portuguese(portugal: true))
        XCTAssertEqual(G.label(l("pt")), .portuguese(portugal: false))
        XCTAssertEqual(G.label(l("de-AT")), .language("de"))
        XCTAssertEqual(G.label(l("sr-Latn-RS")), .language("sr"))
        XCTAssertEqual(G.label(l("he-IL")), .language("he"))
    }

    // MARK: the default with nothing saved (the ticket's break-it cases)

    func testAPhoneWithNoSavedChoice() {
        func pick(_ preferred: [String], region: String?) -> String? {
            CaptionLanguage.defaultChoice(preferred: preferred, supported: everything, region: region).locale.map(CaptionLanguage.bcp47)
        }
        XCTAssertEqual(pick(["en-AU"], region: "AU"), "en-AU", "the British spelling row, Apple's Australian version")
        XCTAssertEqual(pick(["es-MX"], region: "MX"), "es-MX")
        XCTAssertEqual(pick(["de-CH"], region: "CH"), "de-CH")
        XCTAssertEqual(pick(["en-DE"], region: "DE"), "en-US", "English in Germany: American spelling")
        XCTAssertEqual(pick(["en"], region: "IE"), "en-IE", "a bare English on an Irish phone")
        XCTAssertEqual(pick(["en"], region: "NZ"), "en-NZ")
        XCTAssertEqual(pick(["en"], region: "DE"), "en-US")
        XCTAssertEqual(pick(["en-IE"], region: "US"), "en-IE")
        XCTAssertEqual(pick(["fr"], region: "BE"), "fr-BE")
        XCTAssertEqual(pick(["fr"], region: nil), "fr-FR")
        XCTAssertEqual(pick(["es"], region: "US"), "es-US")
        XCTAssertEqual(pick(["es"], region: "AR"), "es-ES")
        XCTAssertEqual(pick(["zh-Hant-HK"], region: "HK"), "zh-HK", "Cantonese")
        XCTAssertEqual(pick(["zh-Hant-TW"], region: "TW"), "zh-TW")
        XCTAssertEqual(pick(["zh-Hans-CN"], region: "CN"), "zh-CN")
        XCTAssertEqual(pick(["pt-PT"], region: "PT"), "pt-PT")
        XCTAssertEqual(pick(["pt-BR"], region: "BR"), "pt-BR")
        XCTAssertEqual(pick(["hi-IN", "en-IN"], region: "IN"), "en-IN", "Hindi not listed here: the next language")
    }

    func testTheDefaultNeverAsksWhenTheLanguageHasARow() {
        let c = CaptionLanguage.defaultChoice(preferred: ["en-NZ"], supported: ["en-US", "en-GB", "en-AU", "fr-FR"].map(l))
        XCTAssertEqual(c, .use(l("en-GB")))
        let f = CaptionLanguage.defaultChoice(preferred: ["fr"], supported: ["fr-FR", "fr-CA", "en-US"].map(l))
        XCTAssertEqual(f, .use(l("fr-FR")))
    }

    func testCantoneseNeverBecomesMandarinAndTraditionalNeverBecomesSimplified() {
        XCTAssertEqual(CaptionLanguage.defaultChoice(preferred: ["zh-Hant-HK"], supported: ["zh-TW", "zh-CN"].map(l), region: "HK"),
                       .ask(suggested: []))
        XCTAssertEqual(CaptionLanguage.defaultChoice(preferred: ["zh-Hant-TW"], supported: ["zh-CN", "zh-HK"].map(l), region: "TW"),
                       .ask(suggested: []))
        XCTAssertEqual(CaptionLanguage.defaultChoice(preferred: ["yue-Hant-HK"], supported: ["yue-CN", "zh-CN"].map(l), region: "HK"),
                       .use(l("yue-CN")))
    }

    func testEnglishAndPortugueseFallBackToTheOtherRowWhenOnlyOneIsListed() {
        XCTAssertEqual(CaptionLanguage.defaultChoice(preferred: ["en-AU"], supported: ["en-US", "fr-FR"].map(l), region: "AU"), .use(l("en-US")))
        XCTAssertEqual(CaptionLanguage.defaultChoice(preferred: ["pt-PT"], supported: ["pt-BR"].map(l), region: "PT"), .use(l("pt-BR")))
    }

    // MARK: a saved choice whose row went away

    func testASavedRegionMovesToItsRowWithoutAsking() {
        func resolved(_ saved: String, region: String?, supported: [Locale]? = nil) -> String? {
            CaptionLanguage.resolve(saved: l(saved), preferred: ["en-US"], supported: supported ?? everything, region: region)
                .locale.map(CaptionLanguage.bcp47)
        }
        XCTAssertEqual(resolved("en-AU", region: "US"), "en-AU", "still Apple's, now shown as the British spelling row")
        XCTAssertEqual(CaptionLanguageGrouping.label(l(resolved("en-AU", region: "US")!)), .english(british: true))
        XCTAssertEqual(resolved("yue-CN", region: "US"), "yue-CN", "Cantonese stays Cantonese")
        XCTAssertEqual(CaptionLanguageGrouping.label(l("yue-CN")), .cantonese)
        // Gone from the engine: to its row, never to another language.
        XCTAssertEqual(resolved("en-AU", region: "US", supported: ["en-US", "en-GB"].map(l)), "en-GB")
        XCTAssertEqual(resolved("yue-CN", region: "US", supported: ["zh-HK", "zh-CN", "en-US"].map(l)), "zh-HK")
        XCTAssertEqual(resolved("es-CL", region: "CL", supported: ["es-ES", "es-US", "en-US"].map(l)), "es-ES")
        XCTAssertEqual(resolved("de-AT", region: "AT", supported: ["de-DE", "en-US"].map(l)), "de-DE")
        XCTAssertEqual(resolved("ko-KR", region: "US", supported: ["en-US"].map(l)), "en-US", "no row of it left: the device's default")
    }

    // MARK: the list

    func testTheListShowsOneRowPerLanguageWithTheChosenOneFirst() {
        let rows = CaptionLanguageList.rows(speech: everything, installed: [l("en-US")], current: l("en-AU"), translation: nil, region: "US")
        XCTAssertEqual(rows.count, 28)
        XCTAssertEqual(rows.first?.id, "en-AU")
        XCTAssertEqual(rows.first?.isCurrent, true)
        XCTAssertEqual(rows.first?.supported, true)
        XCTAssertEqual(rows.filter { $0.label == .english(british: true) }.count, 1, "the chosen version replaces the row's own")
        XCTAssertEqual(rows.filter(\.isCurrent).count, 1)
        XCTAssertEqual(Set(rows.map(\.label)).count, rows.count)
    }
}
