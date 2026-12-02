import XCTest
@testable import CaptionCore

final class SpeechLocaleReportTests: XCTestCase {
    private let testDate = "2026-11-13T10:30:00Z"
    private let testOS = "iOS 27.0"
    private let testSpeechTranscriberSupported = ["en-US", "es-ES", "fr-FR"]
    private let testSpeechTranscriberInstalled = ["en-US", "es-ES"]
    private let testDictationTranscriberSupported = ["en-US", "es-ES", "de-DE"]
    private let testDictationTranscriberInstalled = ["en-US"]
    private let testSFSpeechRecognizerSupported = ["en-US", "es-ES", "de-DE", "it-IT"]
    private let testMaximumReservedLocales = 5

    func testBasicConstruction() {
        let report = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: testSpeechTranscriberSupported,
            speechTranscriberInstalled: testSpeechTranscriberInstalled,
            dictationTranscriberSupported: testDictationTranscriberSupported,
            dictationTranscriberInstalled: testDictationTranscriberInstalled,
            sfSpeechRecognizerSupported: testSFSpeechRecognizerSupported,
            maximumReservedLocales: testMaximumReservedLocales
        )
        XCTAssertEqual(report.date, testDate)
        XCTAssertEqual(report.os, testOS)
        XCTAssertEqual(report.maximumReservedLocales, 5)
    }

    func testBuildDeduplicatesAndSorts() {
        let report = SpeechLocaleReport.build(
            os: testOS,
            date: testDate,
            speechTranscriberSupported: ["es-ES", "en-US", "es-ES", "fr-FR"],
            speechTranscriberInstalled: ["en-US", "en-US"],
            dictationTranscriberSupported: ["de-DE", "en-US"],
            dictationTranscriberInstalled: ["en-US"],
            sfSpeechRecognizerSupported: ["it-IT", "en-US", "de-DE"],
            maximumReservedLocales: 5
        )
        XCTAssertEqual(report.speechTranscriberSupported, ["en-US", "es-ES", "fr-FR"])
        XCTAssertEqual(report.speechTranscriberInstalled, ["en-US"])
        XCTAssertEqual(report.dictationTranscriberSupported, ["de-DE", "en-US"])
        XCTAssertEqual(report.sfSpeechRecognizerSupported, ["de-DE", "en-US", "it-IT"])
    }

    func testCodableRoundtrip() throws {
        let report = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: testSpeechTranscriberSupported,
            speechTranscriberInstalled: testSpeechTranscriberInstalled,
            dictationTranscriberSupported: testDictationTranscriberSupported,
            dictationTranscriberInstalled: testDictationTranscriberInstalled,
            sfSpeechRecognizerSupported: testSFSpeechRecognizerSupported,
            maximumReservedLocales: testMaximumReservedLocales
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(report)
        let decoder = JSONDecoder()
        let decoded = try decoder.decode(SpeechLocaleReport.self, from: data)

        XCTAssertEqual(report, decoded)
    }

    func testCodingKeysMatchDottedFormat() throws {
        let report = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: ["en-US"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: ["es-ES"],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: ["fr-FR"],
            maximumReservedLocales: 5
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(report)
        let jsonString = String(decoding: data, as: UTF8.self)

        XCTAssertTrue(jsonString.contains("\"SpeechTranscriber.supportedLocales\""))
        XCTAssertTrue(jsonString.contains("\"DictationTranscriber.supportedLocales\""))
        XCTAssertTrue(jsonString.contains("\"SFSpeechRecognizer.supportedLocales\""))
        XCTAssertTrue(jsonString.contains("\"AssetInventory.maximumReservedLocales\""))
    }

    func testSpeechDifferencesAdded() {
        let baseline = SpeechLocaleReport(
            date: "2026-11-01T00:00:00Z",
            os: testOS,
            speechTranscriberSupported: ["en-US"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let updated = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: ["en-US", "es-ES"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let diff = updated.speechDifferences(from: baseline)
        XCTAssertEqual(diff.speechTranscriberSupportedAdded, ["es-ES"])
        XCTAssertEqual(diff.speechTranscriberSupportedRemoved, [])
        XCTAssertFalse(diff.maximumReservedLocalesChanged)
    }

    func testSpeechDifferencesRemoved() {
        let baseline = SpeechLocaleReport(
            date: "2026-11-01T00:00:00Z",
            os: testOS,
            speechTranscriberSupported: ["en-US", "es-ES"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let updated = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: ["en-US"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let diff = updated.speechDifferences(from: baseline)
        XCTAssertEqual(diff.speechTranscriberSupportedAdded, [])
        XCTAssertEqual(diff.speechTranscriberSupportedRemoved, ["es-ES"])
        XCTAssertFalse(diff.maximumReservedLocalesChanged)
    }

    func testSpeechDifferencesMultipleSources() {
        let baseline = SpeechLocaleReport(
            date: "2026-11-01T00:00:00Z",
            os: testOS,
            speechTranscriberSupported: ["en-US"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: ["en-US"],
            maximumReservedLocales: 5
        )

        let updated = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: ["en-US", "es-ES"],
            speechTranscriberInstalled: ["en-US"],
            dictationTranscriberSupported: ["de-DE"],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: ["en-US", "fr-FR"],
            maximumReservedLocales: 5
        )

        let diff = updated.speechDifferences(from: baseline)
        XCTAssertEqual(diff.speechTranscriberSupportedAdded, ["es-ES"])
        XCTAssertEqual(diff.speechTranscriberInstalledAdded, ["en-US"])
        XCTAssertEqual(diff.dictationTranscriberSupportedAdded, ["de-DE"])
        XCTAssertEqual(diff.sfSpeechRecognizerSupportedAdded, ["fr-FR"])
        XCTAssertTrue(diff.hasAnyChange)
    }

    func testSpeechDifferencesMaximumReservedLocalesChanged() {
        let baseline = SpeechLocaleReport(
            date: "2026-11-01T00:00:00Z",
            os: testOS,
            speechTranscriberSupported: [],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let updated = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: [],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 10
        )

        let diff = updated.speechDifferences(from: baseline)
        XCTAssertTrue(diff.maximumReservedLocalesChanged)
        XCTAssertTrue(diff.hasAnyChange)
    }

    func testExportFileName() {
        let report = SpeechLocaleReport(
            date: "2026-11-13T10:30:00Z",
            os: "iOS 27.0",
            speechTranscriberSupported: [],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let fileName = SpeechLocaleReportExport.fileName(for: report)
        XCTAssertTrue(fileName.contains("2026-11-13"))
        XCTAssertTrue(fileName.contains("iOS-27.0"))
        XCTAssertTrue(fileName.hasSuffix(".json"))
    }

    func testExportJSON() throws {
        let report = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: ["en-US"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let json = try SpeechLocaleReportExport.json(report)
        XCTAssertTrue(json.contains("\"date\""))
        XCTAssertTrue(json.contains("\"os\""))
        XCTAssertTrue(json.contains(testDate))
        XCTAssertTrue(json.contains(testOS))
    }

    func testExportData() throws {
        let report = SpeechLocaleReport(
            date: testDate,
            os: testOS,
            speechTranscriberSupported: ["en-US"],
            speechTranscriberInstalled: [],
            dictationTranscriberSupported: [],
            dictationTranscriberInstalled: [],
            sfSpeechRecognizerSupported: [],
            maximumReservedLocales: 5
        )

        let data = try SpeechLocaleReportExport.data(report)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains(testDate))
    }
}
