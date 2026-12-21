@testable import CaptionCore
import XCTest

/// #346 / ADR 0034: 1.1 is base captions only. Every translation feature stays in the code for 1.2 and is hidden by
/// one build flag, `SEAL_TRANSLATION`. Off, nothing of translation shows or runs; on, all of it comes back.
final class SealFeaturesTests: XCTestCase {
    func testCaptionsOnlyOffersNoTranslationSurfaceAtAll() {
        for surface in SealFeatures.Surface.allCases {
            XCTAssertFalse(SealFeatures.captionsOnly.offers(surface), "\(surface) must be hidden in a 1.1 build")
        }
    }

    func testTurningTheFlagOnBringsEverySurfaceBack() {
        for surface in SealFeatures.Surface.allCases {
            XCTAssertTrue(SealFeatures.withTranslation.offers(surface), "\(surface) must come back when the flag is on")
        }
    }

    /// ADR 0034's list, so a feature can't be dropped from the gate (and left showing in 1.1) without a test failing.
    func testTheSurfacesAreExactlyADR0034sList() {
        XCTAssertEqual(Set(SealFeatures.Surface.allCases), [
            .translateCaptionsSettings, .translationPurchase, .liveTranslation, .faceToFace, .ear, .macCallTranslation,
        ])
    }

    /// A TestFlight build-10 tester who bought translation and left it on, or left the ear voice on, gets plain
    /// captions in 1.1: what was saved is kept for 1.2, never acted on.
    func testSavedChoicesFromAnEarlierBuildNeverTurnTranslationOnWhenHidden() {
        XCTAssertFalse(SealFeatures.captionsOnly.translates(owned: true, on: true))
        XCTAssertFalse(SealFeatures.captionsOnly.speaksIntoEar(savedOn: true, deviceOffers: true))
    }

    func testWithTheFlagOnSavedChoicesWorkAsBefore() {
        let on = SealFeatures.withTranslation
        XCTAssertTrue(on.translates(owned: true, on: true))
        XCTAssertFalse(on.translates(owned: false, on: true), "still a purchase")
        XCTAssertFalse(on.translates(owned: true, on: false))
        XCTAssertTrue(on.speaksIntoEar(savedOn: true, deviceOffers: true))
        XCTAssertFalse(on.speaksIntoEar(savedOn: true, deviceOffers: false), "the iPhone app on a Mac has no ear voice")
        XCTAssertFalse(on.speaksIntoEar(savedOn: false, deviceOffers: true))
    }

    func testOneFlagDecidesEverything() {
        XCTAssertEqual(SealFeatures(translation: false), .captionsOnly)
        XCTAssertEqual(SealFeatures(translation: true), .withTranslation)
    }
}

/// #346: the one flag is wired into both apps and every place translation shows or starts reads it. These read the
/// repo, like `BundledSpeechModelTests`, because the apps' targets have no test bundle of their own.
final class SealFeaturesWiringTests: XCTestCase {
    private var repo: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func read(_ path: String) throws -> String {
        try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8)
    }

    /// Lines that aren't `//` comments, so a commented-out setting doesn't count.
    private func settings(_ path: String) throws -> [String] {
        try read(path).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") }
    }

    func testThe1Point1FlagIsOffInItsOneHome() throws {
        let lines = try settings("Apps/Features.xcconfig")
        XCTAssertEqual(lines.filter { $0.hasPrefix("SEAL_TRANSLATION =") }, ["SEAL_TRANSLATION = NO"])
    }

    func testTheFlagBecomesTheSwiftConditionOnlyWhenYes() throws {
        let lines = try settings("Apps/Features.xcconfig")
        XCTAssertTrue(lines.contains("SEAL_TRANSLATION_CONDITION_YES = SEAL_TRANSLATION"))
        XCTAssertTrue(lines.contains("SEAL_TRANSLATION_CONDITION_NO ="))
        XCTAssertTrue(lines.contains("SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) $(SEAL_TRANSLATION_CONDITION_$(SEAL_TRANSLATION))"))
    }

    func testBothAppsReadTheOneFlag() throws {
        XCTAssertTrue(try settings("Apps/Spike/Beta.xcconfig").contains("#include \"../Features.xcconfig\""))
        let mac = try read("Apps/Mac/project.yml")
        XCTAssertTrue(mac.contains("Debug: ../Features.xcconfig"))
        XCTAssertTrue(mac.contains("Release: ../Features.xcconfig"))
        XCTAssertTrue(mac.contains("../Spike/Sources/SealFeatures+Build.swift"))
    }

    func testTheBuildsFeaturesComeFromTheCondition() throws {
        let source = try read("Apps/Spike/Sources/SealFeatures+Build.swift")
        XCTAssertTrue(source.contains("#if SEAL_TRANSLATION"))
        XCTAssertTrue(source.contains(".withTranslation"))
        XCTAssertTrue(source.contains(".captionsOnly"))
    }

    /// Each place a translation feature shows or starts asks the build's features.
    func testEveryGateReadsTheBuildsFeatures() throws {
        let gates: [(file: String, needle: String)] = [
            ("Apps/Spike/Sources/SettingsPage.swift", "SealFeatures.build.offers(.translateCaptionsSettings)"),
            ("Apps/Spike/Sources/TranslationCenter.swift", "SealFeatures.build.offers(.translationPurchase)"),
            ("Apps/Spike/Sources/TranslationCenter.swift", "SealFeatures.build.translates("),
            ("Apps/Spike/Sources/TranslationCenter.swift", "SealFeatures.build.offers(.liveTranslation)"),
            ("Apps/Spike/Sources/EarCenter.swift", "SealFeatures.build.speaksIntoEar("),
            ("Apps/Spike/Sources/ContentView.swift", "SealFeatures.build.offers(.faceToFace)"),
            ("Apps/Spike/Sources/SettingsPage.swift", "SealFeatures.build.offers(.macCallTranslation)"),
        ]
        for gate in gates {
            XCTAssertTrue(try read(gate.file).contains(gate.needle), "\(gate.file) must check \(gate.needle)")
        }
    }
}
