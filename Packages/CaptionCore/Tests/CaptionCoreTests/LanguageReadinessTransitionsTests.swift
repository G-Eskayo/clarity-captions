import CaptionCore
import XCTest

final class LanguageReadinessTransitionsTests: XCTestCase {
    private let english = Locale(identifier: "en-US")
    private let spanish = Locale(identifier: "es-ES")

    // MARK: Test 8: download starts
    func testDownloadStartsForADimension() {
        var t = LanguageReadinessTransition()
        XCTAssertTrue(t.startDownload(for: "translation"))
        XCTAssertEqual(t.downloadState(for: "translation"), .inProgress(progress: 0))
    }

    // MARK: Test 9: second download doesn't start over
    func testSecondDownloadDoesntStartWhenAlreadyRunning() {
        var t = LanguageReadinessTransition()
        XCTAssertTrue(t.startDownload(for: "translation"))
        XCTAssertFalse(t.startDownload(for: "translation"), "already running")
        XCTAssertEqual(t.downloadState(for: "translation"), .inProgress(progress: 0))
    }

    // MARK: Test 9b: retry after failure starts immediately
    func testRetryAfterFailureStarts() {
        var t = LanguageReadinessTransition()
        XCTAssertTrue(t.startDownload(for: "translation"))
        t.failDownload(.offline, for: "translation")
        XCTAssertTrue(t.isFailed(for: "translation"))
        XCTAssertTrue(t.startDownload(for: "translation"), "retry after failure should start")
        XCTAssertEqual(t.downloadState(for: "translation"), .inProgress(progress: 0))
    }

    // MARK: Test 10: progress updates
    func testProgressUpdatesForOngoingDownload() {
        var t = LanguageReadinessTransition()
        _ = t.startDownload(for: "translation")
        t.updateProgress(0.3, for: "translation")
        XCTAssertEqual(t.downloadState(for: "translation"), .inProgress(progress: 0.3))
        t.updateProgress(0.7, for: "translation")
        XCTAssertEqual(t.downloadState(for: "translation"), .inProgress(progress: 0.7))
    }

    // MARK: Test 11: progress never goes backwards
    func testProgressNeverGoesBackwards() {
        var t = LanguageReadinessTransition()
        _ = t.startDownload(for: "translation")
        t.updateProgress(0.6, for: "translation")
        t.updateProgress(0.3, for: "translation")
        XCTAssertEqual(t.downloadState(for: "translation"), .inProgress(progress: 0.6))
    }

    // MARK: Test 12: finish clears the download
    func testFinishDownloadClearsTheState() {
        var t = LanguageReadinessTransition()
        _ = t.startDownload(for: "translation")
        t.updateProgress(0.9, for: "translation")
        t.finishDownload(for: "translation")
        XCTAssertNil(t.downloadState(for: "translation"))
    }

    // MARK: Test 13: failure marks the state
    func testFailureMarksTheDimensionFailed() {
        var t = LanguageReadinessTransition()
        _ = t.startDownload(for: "translation")
        t.failDownload(.offline, for: "translation")
        XCTAssertEqual(t.downloadState(for: "translation"), .failed(.offline))
        XCTAssertTrue(t.isFailed(for: "translation"))
    }

    // MARK: Test 14: retry clears failures
    func testClearFailuresRemovesFailedStates() {
        var t = LanguageReadinessTransition()
        _ = t.startDownload(for: "translation")
        t.failDownload(.stalled, for: "translation")
        _ = t.startDownload(for: "sealEngine")
        t.failDownload(.failed, for: "sealEngine")
        t.clearFailures()
        XCTAssertNil(t.downloadState(for: "translation"))
        XCTAssertNil(t.downloadState(for: "sealEngine"))
    }

    // MARK: Test 15: independent dimensions
    func testMultipleDimensionsIndependently() {
        var t = LanguageReadinessTransition()
        _ = t.startDownload(for: "translation")
        _ = t.startDownload(for: "sealEngine")
        t.updateProgress(0.5, for: "translation")
        t.updateProgress(0.3, for: "sealEngine")
        XCTAssertEqual(t.downloadState(for: "translation"), .inProgress(progress: 0.5))
        XCTAssertEqual(t.downloadState(for: "sealEngine"), .inProgress(progress: 0.3))
    }

    // MARK: Test 16: cancel removes download
    func testCancelDownloadRemovesTheState() {
        var t = LanguageReadinessTransition()
        _ = t.startDownload(for: "translation")
        t.updateProgress(0.7, for: "translation")
        t.cancelDownload(for: "translation")
        XCTAssertNil(t.downloadState(for: "translation"))
    }

    // MARK: Test 20: thread-safe transitions collection
    func testLanguageReadinessTransitionsThreadSafe() {
        let transitions = LanguageReadinessTransitions()
        let queue = DispatchQueue(label: "concurrent", attributes: .concurrent)
        let group = DispatchGroup()

        for i in 0..<10 {
            group.enter()
            queue.async {
                let locale = i % 2 == 0 ? self.english : self.spanish
                transitions.startDownload(dimension: "translation", for: locale)
                usleep(10)
                transitions.updateProgress(Double(i) * 0.1, dimension: "translation", for: locale)
                usleep(10)
                transitions.finishDownload(dimension: "translation", for: locale)
                group.leave()
            }
        }
        group.wait()
        // If we got here without crashing, it passed.
        XCTAssertTrue(true)
    }

    // MARK: Test 21: per-language transitions
    func testPerLanguageTransitions() {
        let transitions = LanguageReadinessTransitions()
        transitions.startDownload(dimension: "translation", for: english)
        transitions.startDownload(dimension: "speech", for: spanish)

        transitions.updateProgress(0.5, dimension: "translation", for: english)
        transitions.updateProgress(0.3, dimension: "speech", for: spanish)

        let englishTransition = transitions.transition(for: english)
        let spanishTransition = transitions.transition(for: spanish)

        XCTAssertEqual(englishTransition.downloadState(for: "translation"), .inProgress(progress: 0.5))
        XCTAssertEqual(spanishTransition.downloadState(for: "speech"), .inProgress(progress: 0.3))
    }

    // MARK: Test 22: cancel all for a language
    func testCancelAllDownloadsForALanguage() {
        let transitions = LanguageReadinessTransitions()
        transitions.startDownload(dimension: "translation", for: english)
        transitions.startDownload(dimension: "speech", for: english)

        transitions.cancelAllDownloads(for: english)

        let after = transitions.transition(for: english)
        XCTAssertNil(after.downloadState(for: "translation"))
        XCTAssertNil(after.downloadState(for: "speech"))
    }

    // MARK: Test 23: multiple languages independent
    func testMultipleLanguagesIndependent() {
        let transitions = LanguageReadinessTransitions()
        transitions.startDownload(dimension: "translation", for: english)
        transitions.startDownload(dimension: "translation", for: spanish)

        transitions.failDownload(dimension: "translation", with: .offline, for: english)
        transitions.updateProgress(0.8, dimension: "translation", for: spanish)

        let englishT = transitions.transition(for: english)
        let spanishT = transitions.transition(for: spanish)

        XCTAssertTrue(englishT.isFailed(for: "translation"))
        XCTAssertEqual(spanishT.downloadState(for: "translation"), .inProgress(progress: 0.8))
    }
}
