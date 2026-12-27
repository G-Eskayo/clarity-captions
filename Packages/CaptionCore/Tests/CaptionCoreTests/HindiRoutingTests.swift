import XCTest
@testable import CaptionCore

/// Hindi on Seal's IndicConformer (#428). Routing is on only while ours beats or ties Apple on the app's live path
/// (docs/perf/hindi-live-vs-apple.json, scripts/system-replay): if a later run puts Apple ahead (the interval of
/// ours minus Apple above zero), this fails until `hindiOnSeal` goes off. Apple's live engine has no Hindi, so Hindi is
/// treated like Hebrew: its own row, a pack to wait for, never a switch to Apple mid-session.
final class HindiRoutingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func plan(_ id: String, modelPresent: Bool = true, memory: UInt64 = 4_000_000_000, fallbacks: [Date] = []) -> CaptionEnginePlan {
        CaptionEnginePlan.make(captionLanguage: Locale(identifier: id), choice: .parakeet, now: now, recentFallbacks: fallbacks,
                               availableMemory: memory, modelPresent: modelPresent)
    }

    func testRoutingMatchesTheLivePathScore() throws {
        let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
        let data = try Data(contentsOf: repo.appendingPathComponent("docs/perf/hindi-live-vs-apple.json"))
        let doc = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let diff = try XCTUnwrap(doc["ours_live_minus_apple"] as? [Double])
        XCTAssertEqual(diff.count, 3)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(doc["clips"] as? Int), 300, "the full FLEURS hi_in test split's digit-free clips")
        if CaptionEngineRouting.hindiOnSeal {
            XCTAssertLessThanOrEqual(diff[1], 0, "Apple is ahead on the live path: turn hindiOnSeal off")
        }
    }

    func testHindiRunsOurEngineInEveryRegionAndScript() {
        for id in ["hi-IN", "hi", "hi-Deva-IN"] {
            XCTAssertEqual(SealModel.forLanguage(Locale(identifier: id)), .hindiFastConformer, id)
            XCTAssertEqual(plan(id).sealModel, .hindiFastConformer, id)
            XCTAssertEqual(plan(id).selection, EngineSelection(engine: .parakeet, reason: nil), id)
            XCTAssertEqual(ModelPackID.forLanguage(Locale(identifier: id)), .hindi, id)
        }
        XCTAssertNil(SealModel.forLanguage(Locale(identifier: "ur-PK")), "Urdu is its own language and pack")
        XCTAssertEqual(SealModel.forLanguage(Locale(identifier: "en-IN")), .parakeetUltra, "Indian English stays on Parakeet")
        XCTAssertFalse(SealModel.hindiFastConformer.isParakeet)
    }

    func testHindiIsLikeHebrewAppleNeverTakesOver() {
        let hi = Locale(identifier: "hi-IN")
        XCTAssertFalse(CaptionEngineRouting.appleCaptionsLive(hi))
        let tired = [now.addingTimeInterval(-60), now.addingTimeInterval(-30)]
        XCTAssertEqual(plan("hi-IN", memory: 1).selection, EngineSelection(engine: .parakeet, reason: nil))
        XCTAssertEqual(plan("hi-IN", fallbacks: tired).selection, EngineSelection(engine: .parakeet, reason: nil))
        for t in [FallbackTrigger.memoryWarning, .thermal(.critical), .noWordsFromSpeech] {
            XCTAssertNotEqual(EngineFallbackPolicy.action(for: t, running: .parakeet, appleAvailable: false), .switchToApple)
        }
        // Memory warnings: the ladder pauses labels and stays; it never switches a Hindi session to Apple.
        var ladder = MemoryPressureLadder()
        for s in stride(from: 0.0, to: 60, by: 4) {
            XCTAssertNotEqual(ladder.warning(at: s, running: .parakeet, appleAvailable: false, labelsLoaded: true), .switchToApple)
        }
    }

    func testWithoutItsPackHindiSaysTheModelIsMissing() {
        let p = plan("hi-IN", modelPresent: false)
        XCTAssertEqual(p.selection.reason, .modelMissing)
        XCTAssertNil(p.sealModel)
    }

    func testHindiIsOneRowItsPackRunsTheCTCRecognizer() {
        XCTAssertEqual(ModelPackID.hindi.languages, ["hi-IN"])
        XCTAssertEqual(ModelPackID.all.filter { $0.languages.contains("hi-IN") }, [.hindi])
        XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: "hi-IN")), [.speakerLabels, .hindi])
        let url = URL(fileURLWithPath: "/packs/hi")
        XCTAssertEqual(SealModel.hindiFastConformer.recognizer(modelURL: url), .fastConformerCTC(modelURL: url))
        XCTAssertEqual(SealModel.hebrewZipformer.recognizer(modelURL: url), .zipformer(modelURL: url))
        XCTAssertEqual(SealModel.parakeetGreek.recognizer(modelURL: url), .parakeet(modelURL: url))
        XCTAssertEqual(ModelPackID.hindi.expectedBytes > 50_000_000, true, "a big pack: waits for Wi-Fi on mobile data")
    }

    func testTheHindiEngineIsCreditedUnderMIT() throws {
        let notice = try XCTUnwrap(ThirdPartyNotice.all.first { $0.id == "hindiindicconformer" })
        XCTAssertEqual(notice.licenseName, "MIT")
        XCTAssertEqual(notice.sourceURL?.host, "huggingface.co")
        for credit in ["AI4Bharat", "OpenVoiceOS", "Core ML", "4 bits"] { XCTAssertTrue(notice.note.contains(credit), credit) }
        XCTAssertTrue(CreditsEntry.coveredByFullLicenseTexts.contains("hindiindicconformer"))
        let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
        let notices = try String(contentsOf: repo.appendingPathComponent("NOTICE.md"), encoding: .utf8)
        let start = try XCTUnwrap(notices.range(of: "## Hindi speech model (IndicConformer, AI4Bharat)\n"))
        let section = notices[start.upperBound...].prefix { _ in true }.components(separatedBy: "\n## ").first ?? ""
        XCTAssertTrue(section.contains("Permission is hereby granted"), "the MIT text travels with the model")
        XCTAssertTrue(section.contains("Copyright (c) AI4Bharat"))
    }
}
