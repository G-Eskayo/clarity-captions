@testable import CaptionCore
import XCTest

/// #417: Mandarin (zh-CN) on Seal's own engine, X-ASR 6-bit on the offline zipformer (#368), only where it beat or tied
/// Apple on the app's live path (scripts/system-replay, docs/perf/mandarin-live-vs-apple.md), and Apple's engine
/// whenever the pack is missing or Seal's engine fails. Cantonese and Traditional-character Mandarin stay on Apple.
final class MandarinRoutingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func plan(_ id: String, modelPresent: Bool = true, memory: UInt64 = 2_000_000_000,
                      fallbacks: [Date] = [], choice: CaptionEngineChoice = .parakeet) -> CaptionEnginePlan {
        CaptionEnginePlan.make(captionLanguage: Locale(identifier: id), choice: choice, now: now, recentFallbacks: fallbacks,
                               availableMemory: memory, modelPresent: modelPresent)
    }

    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }

    /// The shipped-path measurement: [ours minus Apple, low, high] in CER points, a paired bootstrap over sentences.
    private func liveGap() throws -> [Double] {
        let url = Self.repo.appendingPathComponent("docs/perf/mandarin-live-vs-apple.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let gap = try XCTUnwrap(json["app_minus_apple"] as? [Double])
        XCTAssertEqual(gap.count, 3)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(json["clips"] as? Int), 300, "the same 300 FLEURS clips as #410")
        return gap
    }

    func testRoutingFollowsTheLivePathMeasurement() throws {
        // On when ours beat or tied Apple (the interval is not wholly above 0), off when Apple won. Changing the switch
        // without a new measurement fails here.
        XCTAssertEqual(CaptionEngineRouting.mandarinOnSeal, try liveGap()[1] <= 0)
    }

    func testOnlySimplifiedMandarinIsMandarin() {
        for id in ["zh-CN", "zh-Hans-CN", "zh-Hans", "zh", "zh_CN"] {
            XCTAssertTrue(CaptionEngineRouting.isSimplifiedMandarin(Locale(identifier: id)), id)
        }
        // Taiwan and Hong Kong write Traditional characters (X-ASR writes Simplified); zh-HK and yue are Cantonese.
        for id in ["zh-TW", "zh-Hant-TW", "zh-Hant", "zh-HK", "zh-MO", "yue-CN", "yue", "ja-JP", "ko-KR", "en-US", "vi-VN"] {
            XCTAssertFalse(CaptionEngineRouting.isSimplifiedMandarin(Locale(identifier: id)), id)
        }
    }

    func testMandarinRunsTheOfflineZipformerWhenItsPackIsHere() throws {
        try XCTSkipUnless(CaptionEngineRouting.mandarinOnSeal, "routing stays on Apple (the live path didn't win)")
        for id in ["zh-CN", "zh-Hans-CN"] {
            XCTAssertEqual(plan(id).selection, EngineSelection(engine: .parakeet, reason: nil), id)
            XCTAssertEqual(plan(id).sealModel, .mandarinZipformer, id)
            XCTAssertEqual(plan(id).locale.identifier(.bcp47), Locale(identifier: id).identifier(.bcp47), "Apple's fallback keeps it")
            XCTAssertEqual(ModelPackID.forLanguage(Locale(identifier: id)), .mandarin, id)
        }
        XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: "zh-CN")), [.speakerLabels, .mandarin])
        XCTAssertFalse(CaptionEngineRouting.parakeetWins(Locale(identifier: "zh-CN")), "Parakeet has no Chinese")
    }

    func testWithoutItsPackOrWhenSealsEngineFailsAppleCaptionsMandarin() throws {
        try XCTSkipUnless(CaptionEngineRouting.mandarinOnSeal, "routing stays on Apple (the live path didn't win)")
        XCTAssertEqual(plan("zh-CN", modelPresent: false).selection, EngineSelection(engine: .apple, reason: .modelMissing))
        // Apple's engine has Mandarin live, so every fallback can switch to it (unlike Hebrew or Greek).
        XCTAssertTrue(CaptionEngineRouting.appleCaptionsLive(Locale(identifier: "zh-CN")))
        for trigger in [FallbackTrigger.loadFailed, .noWordsFromSpeech, .thermal(.critical)] {
            XCTAssertEqual(EngineFallbackPolicy.action(for: trigger, running: .parakeet, appleAvailable: true), .switchToApple)
        }
        XCTAssertEqual(plan("zh-CN", memory: 1).selection, EngineSelection(engine: .apple, reason: .lowMemory))
        let twice = [now.addingTimeInterval(-60), now.addingTimeInterval(-30)]
        XCTAssertEqual(plan("zh-CN", fallbacks: twice).selection, EngineSelection(engine: .apple, reason: .repeatedFallbacks))
        XCTAssertEqual(plan("zh-CN", choice: .apple).selection, EngineSelection(engine: .apple, reason: nil), "the developer pick")
    }

    func testTraditionalMandarinAndCantoneseStayOnApple() {
        for id in ["zh-TW", "zh-HK", "yue-CN", "zh-Hant-TW"] {
            XCTAssertEqual(plan(id).selection, EngineSelection(engine: .apple, reason: .locale), id)
            XCTAssertNil(ModelPackID.forLanguage(Locale(identifier: id)), id)
            XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: id)), [.speakerLabels], id)
        }
    }

    func testWhenRoutingIsOffMandarinNeverAsksForThePack() throws {
        try XCTSkipIf(CaptionEngineRouting.mandarinOnSeal, "routing is on")
        XCTAssertEqual(plan("zh-CN").selection, EngineSelection(engine: .apple, reason: .locale))
        XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: "zh-CN")), [.speakerLabels])
    }

    func testTheModelIsTheOfflineZipformerAndNotParakeet() {
        XCTAssertFalse(SealModel.mandarinZipformer.isParakeet)
        XCTAssertFalse(SealModel.hebrewZipformer.isParakeet)
        XCTAssertTrue(SealModel.parakeetUltra.isParakeet && SealModel.parakeetGreek.isParakeet)
        let url = URL(fileURLWithPath: "/packs/x")
        XCTAssertEqual(SealModel.mandarinZipformer.recognizer(modelURL: url), .offlineZipformer(modelURL: url))
        XCTAssertEqual(SealModel.hebrewZipformer.recognizer(modelURL: url), .zipformer(modelURL: url))
        XCTAssertEqual(SealModel.parakeetGreek.recognizer(modelURL: url), .parakeet(modelURL: url))
        XCTAssertEqual(SealModel.parakeetUltra.recognizer(modelURL: url), .parakeet(modelURL: url))
    }

    func testThePackIsTheSixBitXASRBuild() {
        XCTAssertEqual(ModelPackID.mandarin.id, "speech-zh-xasr-pal6-v1")
        XCTAssertEqual(ModelPackID.mandarin.model, .mandarinZipformer)
        // Apple's engine captions Mandarin too, so the pack adds no language to the list, and Apple's own Mandarin speech
        // files are still set up (a "Seal language" skips them).
        XCTAssertEqual(ModelPackID.mandarin.languages, [])
        XCTAssertFalse(ModelPackID.all.flatMap(\.languages).contains { $0.hasPrefix("zh") })
        XCTAssertTrue(ModelPackID.all.contains(.mandarin), "listed, so the release step packs it")
        XCTAssertEqual(ModelPackID.forModel(.mandarinZipformer), .mandarin)
        XCTAssertLessThan(ModelPackID.mandarin.expectedBytes, ModelPacks.bigBytes * 3, "about 141 MB")
        XCTAssertGreaterThan(ModelPackID.mandarin.expectedBytes, ModelPacks.bigBytes, "big: waits for Wi-Fi")
    }

    func testItIsCreditedWithItsApacheLicence() throws {
        let notice = try XCTUnwrap(ThirdPartyNotice.all.first { $0.id == "mandarinxasr" })
        XCTAssertEqual(notice.licenseName, "Apache 2.0")
        XCTAssertEqual(notice.sourceURL?.absoluteString, "https://github.com/Gilgamesh-J/X-ASR")
        XCTAssertTrue(notice.note.contains("6 bits"))
        let text = try String(contentsOf: Self.repo.appendingPathComponent("NOTICE.md"), encoding: .utf8)
        XCTAssertTrue(text.contains("## Mandarin speech model (X-ASR zipformer)"))
        XCTAssertTrue(text.contains("Gilgamesh-J/X-ASR"))
        XCTAssertTrue(CreditsEntry.coveredByFullLicenseTexts.contains("mandarinxasr"))
    }
}
