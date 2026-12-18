import XCTest
@testable import CaptionCore

/// #289: caption language mismatch warning, covering exact matches, regions, scripts, and absent device languages.
final class CaptionLanguageMatchTests: XCTestCase {
    private let english = Locale(identifier: "en-US")
    private let spanish = Locale(identifier: "es-ES")
    private let hebrew = Locale(identifier: "he-IL")
    private let chineseSimplified = Locale(identifier: "zh-Hans-CN")
    private let chineseTraditional = Locale(identifier: "zh-Hant-TW")

    func testExactMatchReturnsMatches() {
        let result = CaptionLanguageMatch.check(captions: english, devicePreferred: ["en-US"])
        XCTAssertEqual(result, .matches)
        XCTAssertNil(result.warning(deviceWord: "iPhone"))
    }

    func testSameLanguageDifferentRegionReturnsMatches() {
        let result = CaptionLanguageMatch.check(captions: english, devicePreferred: ["en-GB"])
        XCTAssertEqual(result, .matches)
        XCTAssertNil(result.warning(deviceWord: "iPhone"))
    }

    func testNoMatchInPreferredLanguagesReturnsMismatched() {
        let result = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["en-US"])
        XCTAssertEqual(result, .mismatched)
        XCTAssertEqual(result.warning(deviceWord: "iPhone"), String(localized: "Not your iPhone's language"))
    }

    func testFirstPreferredLanguageMatchWinsEarly() {
        let result = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["es-MX", "en-US"])
        XCTAssertEqual(result, .matches)
    }

    func testLaterPreferredLanguageIgnoredWhenFirstDoesNot() {
        let result = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["en-US", "es-ES"])
        XCTAssertEqual(result, .mismatched)
    }

    func testEmptyPreferredLanguagesReturnsMatches() {
        let result = CaptionLanguageMatch.check(captions: english, devicePreferred: [])
        XCTAssertEqual(result, .matches)
        XCTAssertNil(result.warning(deviceWord: "iPhone"))
    }

    func testScriptsAreDifferentLanguages() {
        let simple = CaptionLanguageMatch.check(captions: chineseSimplified, devicePreferred: ["zh-Hant-TW"])
        XCTAssertEqual(simple, .mismatched)

        let traditional = CaptionLanguageMatch.check(captions: chineseTraditional, devicePreferred: ["zh-Hans-CN"])
        XCTAssertEqual(traditional, .mismatched)
    }

    func testMatchesHebrewWithHebrewPreferred() {
        let result = CaptionLanguageMatch.check(captions: hebrew, devicePreferred: ["he-IL"])
        XCTAssertEqual(result, .matches)
    }

    func testUnderscoreAndHyphenFormsAreTheSame() {
        let result = CaptionLanguageMatch.check(captions: english, devicePreferred: ["en_US"])
        XCTAssertEqual(result, .matches)
    }

    func testBareLanguageCodeMatches() {
        let result = CaptionLanguageMatch.check(captions: english, devicePreferred: ["en"])
        XCTAssertEqual(result, .matches)
    }

    func testMultipleLanguagesFirstMismatchSecondMatchIgnoresSecond() {
        let result = CaptionLanguageMatch.check(captions: english, devicePreferred: ["fr-FR", "en-US", "es-ES"])
        XCTAssertEqual(result, .mismatched)
    }

    func testMismatchedWarningMessageWithIPhone() {
        let result = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["en-US"])
        XCTAssertEqual(result.warning(deviceWord: "iPhone"), String(localized: "Not your iPhone's language"))
    }

    func testMismatchedWarningMessageWithIPad() {
        let result = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["en-US"])
        XCTAssertEqual(result.warning(deviceWord: "iPad"), String(localized: "Not your iPad's language"))
    }

    func testMismatchedWarningMessageWithMac() {
        let result = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["en-US"])
        XCTAssertEqual(result.warning(deviceWord: "Mac"), String(localized: "Not your Mac's language"))
    }

    func testMatchesWarningIsNil() {
        let result = CaptionLanguageMatch.check(captions: english, devicePreferred: ["en-US"])
        XCTAssertNil(result.warning(deviceWord: "iPhone"))
    }

    func testOnlyFirstPreferredLanguageMatters() {
        let result1 = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["en-US", "es-ES"])
        XCTAssertEqual(result1, .mismatched, "Spanish captions with English-first device should mismatch")

        let result2 = CaptionLanguageMatch.check(captions: spanish, devicePreferred: ["es-ES", "en-US"])
        XCTAssertEqual(result2, .matches, "Spanish captions with Spanish-first device should match")
    }
}
