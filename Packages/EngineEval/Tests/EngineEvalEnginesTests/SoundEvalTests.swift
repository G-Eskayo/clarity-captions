import XCTest
import CaptionCore
@testable import EngineEvalEngines

final class SoundEvalTests: XCTestCase {
    /// Test that ClassificationEvent round-trips through Codable.
    func testClassificationEventCodable() throws {
        let event = SoundEval.ClassificationEvent(
            clip_id: "test-clip-1",
            engine: "apple",
            model: "apple-soundanalysis-v1",
            sound_id: "laughter",
            confidence: 0.87,
            threshold: 0.65,
            window_seconds: 1.0,
            hop_seconds: 1.0,
            window_start_s: 0.0,
            window_end_s: 1.0
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(event)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(SoundEval.ClassificationEvent.self, from: data)

        XCTAssertEqual(decoded.clip_id, "test-clip-1")
        XCTAssertEqual(decoded.engine, "apple")
        XCTAssertEqual(decoded.sound_id, "laughter")
        XCTAssertEqual(decoded.confidence, 0.87, accuracy: 0.0001)
        XCTAssertEqual(decoded.window_start_s, 0.0, accuracy: 0.0001)
        XCTAssertEqual(decoded.window_end_s, 1.0, accuracy: 0.0001)
    }

    /// Test that SoundLabelKind mapping works (unknown identifiers return nil).
    func testSoundLabelKindMapping() throws {
        // Known identifiers should map.
        XCTAssertEqual(SoundLabelKind(classifierIdentifier: "laughter"), .laughter)
        XCTAssertEqual(SoundLabelKind(classifierIdentifier: "applause"), .applause)
        XCTAssertEqual(SoundLabelKind(classifierIdentifier: "doorbell"), .doorbell)
        XCTAssertEqual(SoundLabelKind(classifierIdentifier: "telephone_bell_ringing"), .phoneRinging)
        XCTAssertEqual(SoundLabelKind(classifierIdentifier: "knock"), .knock)

        // Unknown identifiers should return nil (filtered out).
        XCTAssertNil(SoundLabelKind(classifierIdentifier: "unknown_sound"))
        XCTAssertNil(SoundLabelKind(classifierIdentifier: ""))
        XCTAssertNil(SoundLabelKind(classifierIdentifier: "speech"))
    }

    /// Test that JSON parsing with unknown sound_id doesn't crash.
    func testUnknownSoundIdHandled() throws {
        let jsonData = """
        {
            "clip_id": "test-1",
            "engine": "apple",
            "model": "apple-soundanalysis-v1",
            "sound_id": "unknown_category",
            "confidence": 0.75,
            "threshold": 0.65,
            "window_seconds": 1.0,
            "hop_seconds": 1.0,
            "window_start_s": 0.0,
            "window_end_s": 1.0
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        let event = try decoder.decode(SoundEval.ClassificationEvent.self, from: jsonData)

        XCTAssertEqual(event.sound_id, "unknown_category")
        XCTAssertEqual(event.window_start_s, 0.0, accuracy: 0.0001)
    }

    /// Test that clip_id can be mutated after initialization.
    func testClipIdMutable() throws {
        var event = SoundEval.ClassificationEvent(
            clip_id: "original",
            engine: "apple",
            model: "apple-soundanalysis-v1",
            sound_id: "laughter",
            confidence: 0.75,
            threshold: 0.65,
            window_seconds: 1.0,
            hop_seconds: 1.0,
            window_start_s: 0.0,
            window_end_s: 1.0
        )

        event.clip_id = "updated"
        XCTAssertEqual(event.clip_id, "updated")
    }
}
