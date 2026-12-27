import CaptionCore
import XCTest

final class LanguageReadinessDimensionBuilderTests: XCTestCase {
    // MARK: Test: Installed takes precedence over stale transition state
    func testInstalledTakesPrecedenceOverStaleFailed() {
        var transition = LanguageReadinessTransition()
        transition.startDownload(for: "translation")
        transition.failDownload(.offline, for: "translation")

        let result = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: true,
            transition: transition,
            dimension: "translation"
        )

        XCTAssertEqual(result, .installed, "Installed should take precedence over stale failed state")
    }

    // MARK: Test: Installed takes precedence over stale in-progress
    func testInstalledTakesPrecedenceOverStaleInProgress() {
        var transition = LanguageReadinessTransition()
        transition.startDownload(for: "speech")
        transition.updateProgress(0.5, for: "speech")

        let result = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: true,
            transition: transition,
            dimension: "speech"
        )

        XCTAssertEqual(result, .installed, "Installed should take precedence over stale in-progress state")
    }

    // MARK: Test: Not available takes precedence over everything
    func testNotAvailableReturnsNotOffered() {
        let result = LanguageReadinessDimensionBuilder.build(
            isAvailable: false,
            isInstalled: true,
            transition: nil,
            dimension: "translation"
        )

        XCTAssertEqual(result, .notOffered, "Not available should return not offered")
    }

    // MARK: Test: Transition downloading when not installed
    func testTransitionDownloadingWhenNotInstalled() {
        var transition = LanguageReadinessTransition()
        transition.startDownload(for: "translation")
        transition.updateProgress(0.3, for: "translation")

        let result = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: false,
            transition: transition,
            dimension: "translation"
        )

        XCTAssertEqual(result, .downloading(progress: 0.3))
    }

    // MARK: Test: Transition failed when not installed
    func testTransitionFailedWhenNotInstalled() {
        var transition = LanguageReadinessTransition()
        transition.startDownload(for: "sealEngine")
        transition.failDownload(.stalled, for: "sealEngine")

        let result = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: false,
            transition: transition,
            dimension: "sealEngine"
        )

        XCTAssertEqual(result, .failed(.stalled))
    }

    // MARK: Test: Downloadable when available but not installed and no transition
    func testDownloadableWhenAvailableButNotInstalledNoTransition() {
        let result = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: false,
            transition: nil,
            dimension: "translation",
            downloadSize: 1024 * 1024
        )

        XCTAssertEqual(result, .downloadable(size: 1024 * 1024))
    }

    // MARK: Test: Installed when transition is nil
    func testInstalledWhenTransitionIsNil() {
        let result = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: true,
            transition: nil,
            dimension: "speech"
        )

        XCTAssertEqual(result, .installed)
    }

    // MARK: Test: Transition state for different dimensions are independent
    func testTransitionStatesAreIndependentPerDimension() {
        var transition = LanguageReadinessTransition()
        transition.startDownload(for: "translation")
        transition.failDownload(.offline, for: "translation")
        transition.startDownload(for: "speech")
        transition.updateProgress(0.6, for: "speech")

        let translationResult = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: false,
            transition: transition,
            dimension: "translation"
        )

        let speechResult = LanguageReadinessDimensionBuilder.build(
            isAvailable: true,
            isInstalled: false,
            transition: transition,
            dimension: "speech"
        )

        XCTAssertEqual(translationResult, .failed(.offline))
        XCTAssertEqual(speechResult, .downloading(progress: 0.6))
    }
}
