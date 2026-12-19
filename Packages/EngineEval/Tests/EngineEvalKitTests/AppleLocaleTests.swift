import XCTest
@testable import EngineEvalKit

/// `--locale` for the Apple engine (#158). en-US stays the default so #145's model names are unchanged.
final class AppleLocaleTests: XCTestCase {
    func testDefaultIsEnglishUS() {
        XCTAssertEqual(AppleLocale.parse(nil), "en-US")
        XCTAssertEqual(AppleLocale.modelName("en-US"), "SpeechTranscriber en-US")
    }

    func testAcceptsLanguageRegion() {
        for id in ["es-MX", "es-US", "es-ES", "fr-FR", "de-DE", " de-CH "] {
            XCTAssertEqual(AppleLocale.parse(id), id.trimmingCharacters(in: .whitespaces))
        }
        XCTAssertEqual(AppleLocale.modelName("es-MX"), "SpeechTranscriber es-MX")
    }

    func testRejectsMalformed() {
        for bad in ["", "es", "es_MX", "ES-mx", "es-MXX", "../x", "es-MX,fr-FR", "e-MX"] {
            XCTAssertNil(AppleLocale.parse(bad), bad)
        }
    }

    /// Hebrew (#201): SpeechTranscriber has no he-IL, so Apple's engine there is DictationTranscriber, and its result
    /// lines must say so (the Hebrew report keys on this name).
    func testDictationModelNameForHebrew() {
        XCTAssertEqual(AppleLocale.parse("he-IL"), "he-IL")
        XCTAssertEqual(AppleLocale.dictationModelName("he-IL"), "DictationTranscriber he-IL")
    }

    /// #318: Speech keeps at most `maximum` reserved locales per process ("Too many allocated locales, 5 maximum."), so
    /// running 13 dictation languages in a row has to release earlier ones first. Never the wanted one; oldest first.
    func testReservationsToReleaseMakeRoomForTheWantedLocale() {
        let five = ["he-IL", "ru-RU", "uk-UA", "pl-PL", "nl-NL"]
        XCTAssertEqual(AppleLocale.reservationsToRelease(reserved: five, wanted: "nl-BE", maximum: 5), ["he-IL"])
        XCTAssertEqual(AppleLocale.reservationsToRelease(reserved: five, wanted: "ru-RU", maximum: 5), [])
        XCTAssertEqual(AppleLocale.reservationsToRelease(reserved: ["a-AA"], wanted: "b-BB", maximum: 5), [])
        XCTAssertEqual(AppleLocale.reservationsToRelease(reserved: five + ["x-XX"], wanted: "nl-BE", maximum: 5),
                       ["he-IL", "ru-RU"])
        XCTAssertEqual(AppleLocale.reservationsToRelease(reserved: five, wanted: "nl-BE", maximum: 0), five)
    }
}
