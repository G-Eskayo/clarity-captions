import CaptionCore
import XCTest

/// #37 / #53: the list behind "Caption language" and translation's "From". The inputs are what Apple reported on the
/// M4 Mac mini, macOS 26.5 (2026-10-28): `SpeechTranscriber.supportedLocales` and `LanguageAvailability`.
final class CaptionLanguageListTests: XCTestCase {
    private func l(_ id: String) -> Locale { Locale(identifier: id) }
    private let speech = ["de-DE", "en-GB", "en-US", "es-ES", "es-MX", "fr-FR", "ja-JP", "yue-CN", "zh-CN", "zh-TW"]
    /// Translation's languages, as `LanguageAvailability.supportedLanguages` names them (no Cantonese).
    private let translation = ["de-Latn-DE", "en-Latn-US", "es-Latn-ES", "fr-Latn-FR", "ja-Jpan-JP", "zh-Hans-CN", "zh-Hant-TW"]

    private func rows(current: String = "es-ES", into: String? = "en-US", installed: [String] = ["es-ES", "en-US"]) -> [CaptionLanguageList.Row] {
        CaptionLanguageList.rows(speech: speech.map(l), installed: installed.map(l), current: l(current),
                                 translation: into.map { (into: l($0), supported: translation.map(Locale.Language.init(identifier:))) })
    }

    private func row(_ id: String, in rows: [CaptionLanguageList.Row]) -> CaptionLanguageList.Row? {
        rows.first { $0.locale.identifier(.bcp47) == id }
    }

    func testEveryLanguageTheSpeechEngineHasIsListedOnce() {
        // #419: one row per language; Spanish's two regions are one row, Cantonese (yue-CN) is its own.
        let r = rows()
        XCTAssertEqual(Set(r.map { $0.locale.identifier(.bcp47) }), Set(speech).subtracting(["es-MX"]))
    }

    func testOnlyTheChosenLanguageIsTicked() {
        let r = rows(current: "es-MX")
        XCTAssertEqual(r.filter(\.isCurrent).map { $0.locale.identifier(.bcp47) }, ["es-MX"])
    }

    func testInstalledLanguagesNeedNoDownload() {
        let r = rows()
        XCTAssertTrue(row("es-ES", in: r)!.onDevice)
        XCTAssertNil(row("es-MX", in: r), "another region of a language is not a row of its own")
        XCTAssertFalse(row("fr-FR", in: r)!.onDevice)
    }

    func testWithTranslationOffNothingSaysAnythingAboutTranslation() {
        XCTAssertTrue(rows(into: nil).allSatisfy { $0.translation == .off })
    }

    func testLanguagesTranslationHasTranslateIntoYours() {
        let r = rows()
        XCTAssertEqual(row("es-ES", in: r)?.translation, .translates)
        XCTAssertEqual(row("es-MX", in: rows(current: "es-MX"))?.translation, .translates, "a region translation doesn't list still translates")
        XCTAssertEqual(row("ja-JP", in: r)?.translation, .translates)
    }

    func testCantoneseCanBeCaptionedButNotTranslated() {
        XCTAssertEqual(row("yue-CN", in: rows())?.translation, .captionsOnly)
    }

    func testChineseScriptsAreMatchedNotMerged() {
        let r = rows()
        XCTAssertEqual(row("zh-CN", in: r)?.translation, .translates)
        XCTAssertEqual(row("zh-TW", in: r)?.translation, .translates)
        let onlySimplified = CaptionLanguageList.rows(speech: [l("zh-TW")], installed: [], current: l("es-ES"),
                                                      translation: (into: l("en-US"), supported: [Locale.Language(identifier: "zh-Hans-CN")]))
        XCTAssertEqual(onlySimplified.first?.translation, .captionsOnly, "Traditional must not borrow Simplified's translation")
    }

    func testYourOwnLanguageIsMarkedAsNothingToTranslate() {
        let r = rows()
        XCTAssertEqual(row("en-US", in: r)?.translation, .yourLanguage)
        XCTAssertEqual(row("en-GB", in: r)?.translation, .yourLanguage, "any English, when translating into English")
    }

    func testTheListPutsTheChosenLanguageFirstThenTheRestInOrder() {
        let r = CaptionLanguageList.rows(speech: speech.map(l), installed: [], current: l("fr-FR"), translation: nil)
        XCTAssertEqual(r.first?.locale.identifier(.bcp47), "fr-FR")
        let rest = r.dropFirst().map { $0.locale.identifier(.bcp47) }
        XCTAssertEqual(rest, rest.sorted())
    }

    func testAChosenLanguageTheEngineNoLongerHasIsStillShownSoSheCanSeeWhatsSet() {
        let r = CaptionLanguageList.rows(speech: [l("en-US")], installed: [], current: l("ko-KR"), translation: nil)
        XCTAssertEqual(r.first?.locale.identifier(.bcp47), "ko-KR")
        XCTAssertEqual(r.first?.isCurrent, true)
        XCTAssertEqual(r.first?.supported, false)
        XCTAssertEqual(r.last?.supported, true)
    }

    /// With translation on, what translates comes first; captions-only, then her own language, go to the end, so a
    /// dozen kinds of English don't push Spanish off the screen.
    func testWithTranslationOnTheLanguagesThatTranslateComeFirst() {
        let kinds = rows().dropFirst().map(\.translation)
        let order: [CaptionLanguageList.Translation] = [.translates, .captionsOnly, .yourLanguage]
        XCTAssertEqual(kinds, kinds.sorted { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! })
        XCTAssertEqual(rows().last?.translation, .yourLanguage)
    }

    // MARK: Into (#53): the languages captions can be translated into

    func testIntoListsEveryTranslationLanguageExceptTheOneBeingCaptioned() {
        let r = TranslationTargetList.rows(supported: translation.map(Locale.Language.init(identifier:)), from: l("es-ES"), current: l("en-US"))
        XCTAssertFalse(r.contains { $0.locale.language.languageCode?.identifier == "es" })
        XCTAssertEqual(r.count, translation.count - 1)
    }

    func testIntoTicksTheCurrentTargetAndPutsItFirst() {
        let r = TranslationTargetList.rows(supported: translation.map(Locale.Language.init(identifier:)), from: l("es-ES"), current: l("fr-FR"))
        XCTAssertEqual(r.first?.locale.language.languageCode?.identifier, "fr")
        XCTAssertEqual(r.filter(\.isCurrent).count, 1)
    }

    func testIntoNamesEachLanguageOnceEvenWhenTheFrameworkRepeatsIt() {
        let twice = ["en-Latn-US", "en-Latn-US", "de-Latn-DE"].map(Locale.Language.init(identifier:))
        XCTAssertEqual(TranslationTargetList.rows(supported: twice, from: l("es-ES"), current: nil).count, 2)
    }

    func testIntoKeepsBothChineseScripts() {
        let r = TranslationTargetList.rows(supported: translation.map(Locale.Language.init(identifier:)), from: l("en-US"), current: nil)
        XCTAssertEqual(r.filter { $0.locale.language.languageCode?.identifier == "zh" }.count, 2)
    }

    // MARK: Early languages (#204, owner 2026-12-21)

    func testOnlySerbianIsEarlyInAnyScriptOrRegion() {
        for id in ["sr", "sr-RS", "sr-Cyrl-RS", "sr-Latn-RS", "sr-Latn-ME", "sr_RS"] { XCTAssertTrue(CaptionLanguage.isEarly(l(id)), id) }
        for id in ["hr-HR", "bs-BA", "ru-RU", "he-IL", "en-US", "es-RS", ""] { XCTAssertFalse(CaptionLanguage.isEarly(l(id)), id) }
    }

    func testARowSaysItsLanguageIsEarlyWhereverItSits() {
        func early(current: String, installed: [String], into: String?) -> [String] {
            CaptionLanguageList.rows(speech: ["en-US", "hr-HR", "sr-RS"].map(l), installed: installed.map(l), current: l(current),
                                     translation: into.map { (into: l($0), supported: []) }).filter(\.isEarly).map(\.id)
        }
        XCTAssertEqual(early(current: "en-US", installed: [], into: nil), ["sr-RS"], "before it is downloaded")
        XCTAssertEqual(early(current: "sr-RS", installed: ["sr-RS"], into: "en-US"), ["sr-RS"], "chosen, on the device, translating")
        XCTAssertEqual(CaptionLanguageList.rows(speech: [l("en-US")], installed: [], current: l("sr-RS"), translation: nil).filter(\.isEarly).map(\.id),
                       ["sr-RS"], "chosen but no longer offered")
    }
}
