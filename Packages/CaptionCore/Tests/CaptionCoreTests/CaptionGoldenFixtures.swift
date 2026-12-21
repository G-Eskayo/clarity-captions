import AVFoundation
import CryptoKit
import Foundation
@testable import CaptionCore

/// Helper to ensure caption golden fixture files are in place.
/// WAV files must be generated via scripts/generate-caption-goldens-audio.sh and committed to git.
enum CaptionGoldenFixtures {
    static func ensureFixturesExist() throws {
        // Path from this file to repo root: up 5 levels from CaptionCoreTests/ to .
        let captions = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("fixtures/golden/captions")

        let audioDir = captions.appendingPathComponent("audio")
        let zipformerPath = audioDir.appendingPathComponent("zipformer-he-speech.wav")
        let parakeetPath = audioDir.appendingPathComponent("parakeet-en-speech.wav")

        // Verify required fixture files exist (they should be committed to git)
        guard FileManager.default.fileExists(atPath: zipformerPath.path) else {
            throw NSError(domain: "CaptionGoldenFixtures", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Missing zipformer-he-speech.wav. Run: scripts/generate-caption-goldens-audio.sh && git add fixtures/golden/captions/audio/"])
        }
        guard FileManager.default.fileExists(atPath: parakeetPath.path) else {
            throw NSError(domain: "CaptionGoldenFixtures", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Missing parakeet-en-speech.wav. Run: scripts/generate-caption-goldens-audio.sh && git add fixtures/golden/captions/audio/"])
        }
    }
}
