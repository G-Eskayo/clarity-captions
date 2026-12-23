import CaptionCore
import XCTest

final class LanguageReadinessTests: XCTestCase {
    private let english = Locale(identifier: "en-US")
    private let spanish = Locale(identifier: "es-ES")
    private let hebrew = Locale(identifier: "he-IL")

    // MARK: Test 1: speech model installed
    func testSpeechInstalledWhenFacesArePresent() {
        let facts = LanguageReadinessFacts(
            speechLocale: english,
            speechInstalled: true
        )
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.speech, .installed)
    }

    // MARK: Test 2: speech model not offered
    func testSpeechNotOfferedWhenNoLocaleAvailable() {
        let facts = LanguageReadinessFacts(speechLocale: nil)
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.speech, .notOffered)
    }

    // MARK: Test 3: speech model downloadable
    func testSpeechDownloadableWhenLocaleAvailableButNotInstalled() {
        let facts = LanguageReadinessFacts(
            speechLocale: english,
            speechInstalled: false
        )
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.speech, .downloadable(size: 0))
    }

    // MARK: Test 4: translation downloaded
    func testTranslationInstalledWhenDownloaded() {
        let facts = LanguageReadinessFacts(
            translationTarget: english,
            translationDownloaded: true
        )
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.translation, .installed)
    }

    // MARK: Test 5: translation downloading with progress
    func testTranslationDownloadingWithProgress() {
        let facts = LanguageReadinessFacts(
            translationTarget: english,
            translationProgress: 0.5
        )
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.translation, .downloading(progress: 0.5))
    }

    // MARK: Test 6: translation failed
    func testTranslationFailedWhenProblemSet() {
        let facts = LanguageReadinessFacts(
            translationTarget: english,
            translationProblem: .offline
        )
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.translation, .failed(.offline))
    }

    // MARK: Test 7: translation not offered
    func testTranslationNotOfferedWhenNoTarget() {
        let facts = LanguageReadinessFacts(translationTarget: nil)
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.translation, .notOffered)
    }

    // MARK: Test 8: in-ear voice available
    func testInEarVoiceInstalledWhenAvailable() {
        let facts = LanguageReadinessFacts(inEarVoiceAvailable: true)
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.inEarVoice, .installed)
    }

    // MARK: Test 9: in-ear voice not available
    func testInEarVoiceNotOfferedWhenUnavailable() {
        let facts = LanguageReadinessFacts(inEarVoiceAvailable: false)
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.inEarVoice, .notOffered)
    }

    // MARK: Test 10: Seal engine installed
    func testSealEngineInstalledWhenVerified() {
        let seal = SealLanguagePack(id: "speech-he-custom-v1", languages: ["he-IL"], kind: .speech)
        let facts = LanguageReadinessFacts(
            sealEngine: seal,
            sealEngineVerified: true
        )
        let readiness = LanguageReadiness.build(locale: hebrew, facts: facts)
        XCTAssertEqual(readiness.sealEngine, .installed)
    }

    // MARK: Test 11: Seal engine downloading
    func testSealEngineDownloadingWithProgress() {
        let seal = SealLanguagePack(id: "speech-he-custom-v1", languages: ["he-IL"], kind: .speech)
        let facts = LanguageReadinessFacts(
            sealEngine: seal,
            sealEngineProgress: 0.75
        )
        let readiness = LanguageReadiness.build(locale: hebrew, facts: facts)
        XCTAssertEqual(readiness.sealEngine, .downloading(progress: 0.75))
    }

    // MARK: Test 12: Seal engine not offered
    func testSealEngineNotOfferedWhenNil() {
        let facts = LanguageReadinessFacts(sealEngine: nil)
        let readiness = LanguageReadiness.build(locale: hebrew, facts: facts)
        XCTAssertEqual(readiness.sealEngine, .notOffered)
    }

    // MARK: Test 13: download problem messages
    func testTranslationDownloadProblemMessages() {
        XCTAssertFalse(TranslationDownloadProblem.offline.message.isEmpty)
        XCTAssertFalse(TranslationDownloadProblem.stalled.message.isEmpty)
        XCTAssertFalse(TranslationDownloadProblem.failed.message.isEmpty)
    }

    // MARK: Test 14: Seal language pack reference
    func testSealLanguagePackReference() {
        let pack = SealLanguagePack(
            id: "translation-sr-custom-v1",
            languages: ["sr-Latn", "sr-Cyrl"],
            kind: .translation
        )
        XCTAssertEqual(pack.id, "translation-sr-custom-v1")
        XCTAssertEqual(pack.languages, ["sr-Latn", "sr-Cyrl"])
        XCTAssertEqual(pack.kind, .translation)
    }

    // MARK: Test 15: Seal engine failed
    func testSealEngineFailedWhenProblemSet() {
        let seal = SealLanguagePack(id: "speech-he-custom-v1", languages: ["he-IL"], kind: .speech)
        let facts = LanguageReadinessFacts(
            sealEngine: seal,
            sealEngineProblem: .stalled
        )
        let readiness = LanguageReadiness.build(locale: hebrew, facts: facts)
        XCTAssertEqual(readiness.sealEngine, .failed(.stalled))
    }

    // MARK: Test 16: all dimensions at once
    func testAllDimensionsReadyEnglish() {
        let facts = LanguageReadinessFacts(
            speechLocale: english,
            speechInstalled: true,
            translationTarget: spanish,
            translationDownloaded: true,
            inEarVoiceAvailable: true,
            sealEngine: nil
        )
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.speech, .installed)
        XCTAssertEqual(readiness.translation, .installed)
        XCTAssertEqual(readiness.inEarVoice, .installed)
        XCTAssertEqual(readiness.sealEngine, .notOffered)
    }

    // MARK: Test 17: mixed readiness states
    func testMixedReadinessStates() {
        let seal = SealLanguagePack(id: "speech-he-custom-v1", languages: ["he-IL"], kind: .speech)
        let facts = LanguageReadinessFacts(
            speechLocale: hebrew,
            speechInstalled: false,
            translationTarget: english,
            translationProgress: 0.3,
            inEarVoiceAvailable: false,
            sealEngine: seal,
            sealEngineVerified: true
        )
        let readiness = LanguageReadiness.build(locale: hebrew, facts: facts)
        XCTAssertEqual(readiness.speech, .downloadable(size: 0))
        XCTAssertEqual(readiness.translation, .downloading(progress: 0.3))
        XCTAssertEqual(readiness.inEarVoice, .notOffered)
        XCTAssertEqual(readiness.sealEngine, .installed)
    }

    // MARK: Test 18: empty facts (all nil/false)
    func testEmptyFactsAllNotOffered() {
        let facts = LanguageReadinessFacts()
        let readiness = LanguageReadiness.build(locale: english, facts: facts)
        XCTAssertEqual(readiness.speech, .notOffered)
        XCTAssertEqual(readiness.translation, .notOffered)
        XCTAssertEqual(readiness.inEarVoice, .notOffered)
        XCTAssertEqual(readiness.sealEngine, .notOffered)
    }

    // MARK: Test 19: Sendable conformance
    func testLanguageReadinessIsSendable() {
        let facts = LanguageReadinessFacts(
            speechLocale: english,
            speechInstalled: true
        )
        let readiness = LanguageReadiness.build(locale: english, facts: facts)

        // This would compile-fail if Sendable weren't correctly conformed
        Task {
            let _ = readiness
        }
    }
}
