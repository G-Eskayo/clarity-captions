import CaptionCore
import XCTest

final class UnifiedLanguageRowTests: XCTestCase {
    private let english = Locale(identifier: "en-US")
    private let spanish = Locale(identifier: "es-ES")
    private let hebrew = Locale(identifier: "he-IL")

    private func makeReadiness(speech: LanguageReadinessDimension = .installed,
                               translation: LanguageReadinessDimension = .notOffered,
                               inEarVoice: LanguageReadinessDimension = .notOffered,
                               sealEngine: LanguageReadinessDimension = .notOffered) -> LanguageReadiness {
        LanguageReadiness(speech: speech, translation: translation, inEarVoice: inEarVoice, sealEngine: sealEngine)
    }

    // MARK: Test 24: readiness info summary
    func testReadinessSummaryWhenSpeechOnly() {
        let readiness = makeReadiness(speech: .installed)
        let info = UnifiedLanguageRow.ReadinessInfo(
            speech: readiness.speech,
            translation: readiness.translation,
            inEarVoice: readiness.inEarVoice,
            sealEngine: readiness.sealEngine
        )
        let summary = info.summary()
        XCTAssertTrue(summary.contains("Speech ready"))
        XCTAssertFalse(summary.isEmpty)
    }

    func testReadinessSummaryWithTranslationDownloading() {
        let readiness = makeReadiness(
            speech: .installed,
            translation: .downloading(progress: 0.5)
        )
        let info = UnifiedLanguageRow.ReadinessInfo(
            speech: readiness.speech,
            translation: readiness.translation,
            inEarVoice: readiness.inEarVoice,
            sealEngine: readiness.sealEngine
        )
        let summary = info.summary()
        XCTAssertTrue(summary.contains("Speech ready"))
        XCTAssertTrue(summary.contains("Translation 50%"))
    }

    func testReadinessSummaryNotOffered() {
        let readiness = makeReadiness(speech: .notOffered, translation: .notOffered, inEarVoice: .notOffered, sealEngine: .notOffered)
        let info = UnifiedLanguageRow.ReadinessInfo(
            speech: readiness.speech,
            translation: readiness.translation,
            inEarVoice: readiness.inEarVoice,
            sealEngine: readiness.sealEngine
        )
        // All dimensions not offered should show the standard message
        XCTAssertEqual(info.summary(), "Not offered on this device")
    }

    func testIsFaceToFaceReady() {
        let ready = UnifiedLanguageRow.ReadinessInfo(
            speech: .installed,
            translation: .installed,
            inEarVoice: .notOffered,
            sealEngine: .notOffered
        )
        XCTAssertTrue(ready.isFaceToFaceReady)

        let notReady = UnifiedLanguageRow.ReadinessInfo(
            speech: .installed,
            translation: .downloadable(size: 1000),
            inEarVoice: .notOffered,
            sealEngine: .notOffered
        )
        XCTAssertFalse(notReady.isFaceToFaceReady)
    }

    func testCanCaption() {
        let can = UnifiedLanguageRow.ReadinessInfo(
            speech: .installed,
            translation: .notOffered,
            inEarVoice: .notOffered,
            sealEngine: .notOffered
        )
        XCTAssertTrue(can.canCaption)

        let cannot = UnifiedLanguageRow.ReadinessInfo(
            speech: .downloadable(size: 1000),
            translation: .notOffered,
            inEarVoice: .notOffered,
            sealEngine: .notOffered
        )
        XCTAssertFalse(cannot.canCaption)
    }

    func testReadinessSummaryShowsFailedState() {
        let readiness = makeReadiness(
            speech: .installed,
            translation: .failed(.offline)
        )
        let info = UnifiedLanguageRow.ReadinessInfo(
            speech: readiness.speech,
            translation: readiness.translation,
            inEarVoice: readiness.inEarVoice,
            sealEngine: readiness.sealEngine
        )
        let summary = info.summary()
        XCTAssertTrue(summary.contains("Speech ready"))
        XCTAssertTrue(summary.contains("Translation failed"))
    }

    func testReadinessSummaryAllFailedShowsProblem() {
        let readiness = makeReadiness(
            speech: .failed(.offline),
            translation: .failed(.offline),
            inEarVoice: .notOffered,
            sealEngine: .notOffered
        )
        let info = UnifiedLanguageRow.ReadinessInfo(
            speech: readiness.speech,
            translation: readiness.translation,
            inEarVoice: readiness.inEarVoice,
            sealEngine: readiness.sealEngine
        )
        let summary = info.summary()
        XCTAssertTrue(summary.contains("failed"))
        XCTAssertFalse(summary.contains("Not offered"))
    }

    func testCaptionLanguageRowEquatable() {
        let row1 = UnifiedLanguageRow.CaptionLanguageRow(
            locale: english,
            isCurrent: true,
            onDevice: true,
            translationStatus: .off,
            supported: true,
            readiness: UnifiedLanguageRow.ReadinessInfo(
                speech: .installed,
                translation: .notOffered,
                inEarVoice: .notOffered,
                sealEngine: .notOffered
            )
        )
        let row2 = UnifiedLanguageRow.CaptionLanguageRow(
            locale: english,
            isCurrent: true,
            onDevice: true,
            translationStatus: .off,
            supported: true,
            readiness: UnifiedLanguageRow.ReadinessInfo(
                speech: .installed,
                translation: .notOffered,
                inEarVoice: .notOffered,
                sealEngine: .notOffered
            )
        )
        XCTAssertEqual(row1, row2)
    }

    func testTranslationTargetRowIdentifiable() {
        let row = UnifiedLanguageRow.TranslationTargetRow(
            locale: english,
            isCurrent: true,
            readiness: UnifiedLanguageRow.ReadinessInfo(
                speech: .installed,
                translation: .installed,
                inEarVoice: .notOffered,
                sealEngine: .notOffered
            )
        )
        XCTAssertEqual(row.id, "en-US")
    }

    func testCaptionLanguageRowsDerivedTranslationStatus() {
        let rows = UnifiedLanguageRow.captionLanguageRows(
            speech: [english, spanish, hebrew],
            installed: [english],
            current: english,
            readiness: { locale in
                if CaptionLanguage.bcp47(locale) == "es-ES" {
                    return UnifiedLanguageRow.ReadinessInfo(
                        speech: .installed,
                        translation: .installed,
                        inEarVoice: .notOffered,
                        sealEngine: .notOffered
                    )
                } else {
                    return UnifiedLanguageRow.ReadinessInfo(
                        speech: .installed,
                        translation: .notOffered,
                        inEarVoice: .notOffered,
                        sealEngine: .notOffered
                    )
                }
            }
        )

        let englishRow = rows.first { CaptionLanguage.bcp47($0.locale) == "en-US" }
        XCTAssertEqual(englishRow?.translationStatus, .off, "English should have .off translation status")

        let spanishRow = rows.first { CaptionLanguage.bcp47($0.locale) == "es-ES" }
        XCTAssertEqual(spanishRow?.translationStatus, .translates, "Spanish should have .translates translation status")
    }
}
