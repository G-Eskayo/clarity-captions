import XCTest
@testable import CaptionCore

/// The Mac's caption language when none is chosen (#378). It follows the Mac's own languages like the iPhone, but the
/// iPhone asks on first run when they don't settle it and the Mac has no first run, so it settles them itself.
final class MacCaptionLanguageTests: XCTestCase {
    private let english = ["en-AU", "en-CA", "en-GB", "en-US"].map(Locale.init(identifier:))
    private let french = ["fr-BE", "fr-CA", "fr-CH", "fr-FR"].map(Locale.init(identifier:))
    private let german = ["de-AT", "de-CH", "de-DE"].map(Locale.init(identifier:))
    private let hebrew = Locale(identifier: "he-IL")

    private func settled(_ preferred: [String], _ supported: [Locale]) -> String {
        CaptionLanguage.bcp47(MacCaptionLanguage.settle(CaptionLanguage.defaultChoice(preferred: preferred, supported: supported)))
    }

    func testAnExactMatchIsUsed() {
        XCTAssertEqual(settled(["fr-CA"], english + french), "fr-CA")
        XCTAssertEqual(settled(["en-GB"], english + french), "en-GB")
    }

    func testARegionAppleDoesNotHaveUsesTheLanguagesMainRegion() {
        XCTAssertEqual(settled(["en-DE"], english + german), "en-US")
        XCTAssertEqual(settled(["fr-LU"], english + french), "fr-FR")   // not fr-BE, the first in the list
        XCTAssertEqual(settled(["de-LI"], english + german), "de-DE")   // not de-AT, the first in the list
    }

    func testTheMainRegionMissingUsesOneOfThatLanguageNotEnglish() {
        XCTAssertEqual(settled(["fr-LU"], english + french.filter { $0.region?.identifier != "FR" }), "fr-BE")
    }

    func testALanguageTheEngineDoesNotHaveMovesToTheNextOneThenToUSEnglish() {
        XCTAssertEqual(settled(["cy-GB", "fr-FR"], english + french), "fr-FR")
        XCTAssertEqual(settled(["cy-GB"], english + french), "en-US")
        XCTAssertEqual(settled([], english), "en-US")
        XCTAssertEqual(settled(["fr-FR"], []), "en-US")   // the engine's list didn't come back
    }

    func testHebrewIsUsedOnlyWhenItsEngineIsListed() {
        XCTAssertEqual(settled(["he-IL", "en-US"], english + [hebrew]), "he-IL")
        XCTAssertEqual(settled(["he-IL", "en-US"], english), "en-US")
    }

    /// Until the engine's list is read, a Start must still get a language it can caption: one whose engine is in the
    /// app, or US English. Never another bundled language just because something is bundled (#380).
    func testBeforeTheListIsReadItIsABundledLanguageOrUSEnglish() {
        func before(_ preferred: [String], _ bundled: [Locale]) -> String {
            CaptionLanguage.bcp47(MacCaptionLanguage.beforeListed(preferred: preferred, bundled: bundled))
        }
        let parakeet = CaptionEngineRouting.sealOnlyLocales
        XCTAssertEqual(before(["he-IL"], [hebrew]), "he-IL")
        XCTAssertEqual(before(["he-IL"], []), "en-US")
        XCTAssertEqual(before(["he-IL"], parakeet), "en-US")   // Parakeet is there, Hebrew's engine isn't
        XCTAssertEqual(before(["nl-BE"], [hebrew] + parakeet), "nl-NL")
        XCTAssertEqual(before(["en-DE", "nl-NL"], [hebrew] + parakeet), "en-US")
        XCTAssertEqual(before([], [hebrew] + parakeet), "en-US")
    }
}
