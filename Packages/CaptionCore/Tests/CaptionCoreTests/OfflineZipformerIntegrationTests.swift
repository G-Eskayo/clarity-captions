import XCTest
@testable import CaptionCore

final class OfflineZipformerIntegrationTests: XCTestCase {
    /// Opt-in integration test, gated on CAPTION_OFFLINE_ZIPFORMER env var.
    /// Requires the Hebrew model pack in a known location.
    /// Checks: footprint (memory, thermal), accuracy vs Apple's engine (scoring tools separate).
    func testOfflineZipformerLoadsPrepareAndDecodes() throws {
        guard ProcessInfo.processInfo.environment["CAPTION_OFFLINE_ZIPFORMER"] != nil else {
            throw XCTSkip("CAPTION_OFFLINE_ZIPFORMER not set")
        }
        // Real test would load model, prepare, feed audio, check for words.
        // For now, skip to avoid missing model in CI.
        throw XCTSkip("Real offline zipformer test deferred until model is bundled (#368)")
    }
}
