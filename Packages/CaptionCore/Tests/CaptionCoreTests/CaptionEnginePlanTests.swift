@testable import CaptionCore
import XCTest

/// #37 with Parakeet on main (#155), then #234: the engine is made for the caption language she chose, and that
/// language picks it. Parakeet for every language where it matched or beat Apple's engine on FLEURS
/// (docs/perf/language-accuracy-comparison.md), Apple's engine in that language for the rest, and Apple's fallback
/// keeps her language too. Before #37, the app made every engine for en-US, so Spanish captions came out as English.
final class CaptionEnginePlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private let plenty: UInt64 = 2_000_000_000

    private func plan(_ id: String, choice: CaptionEngineChoice = .parakeet, modelPresent: Bool = true,
                      memory: UInt64? = nil, fallbacks: [Date] = []) -> CaptionEnginePlan {
        CaptionEnginePlan.make(captionLanguage: Locale(identifier: id), choice: choice, now: now,
                               recentFallbacks: fallbacks, availableMemory: memory ?? plenty, modelPresent: modelPresent)
    }

    func testEnglishRunsParakeetAndAppleFallbackStaysInThatEnglish() {
        let p = plan("en-GB")
        XCTAssertEqual(p.selection.engine, .parakeet)
        XCTAssertEqual(p.locale.identifier(.bcp47), "en-GB")
    }

    func testEveryRegionOfAWonLanguageRunsParakeetInItsOwnLocale() {
        // Parakeet takes no language (it hears it), so every region of a won language goes to it; the locale is kept
        // for Apple's fallback and the language checks.
        for id in ["es-ES", "es-MX", "es-US", "es-CL", "fr-FR", "fr-CA", "fr-BE", "fr-CH", "de-DE", "de-AT", "de-CH"]
            + CaptionEngineRoutingExpectations.extraWon {
            let p = plan(id)
            XCTAssertEqual(p.selection, EngineSelection(engine: .parakeet, reason: nil), id)
            XCTAssertEqual(p.locale.identifier(.bcp47), id)
        }
    }

    func testALostOrUncoveredLanguageRunsAppleInThatLanguage() {
        // zh-CN: on Seal's X-ASR while it holds its live-path result (#417, MandarinRoutingTests).
        for id in ["ja-JP", "ko-KR", "zh-TW", "zh-HK", "yue-CN"] + (CaptionEngineRouting.mandarinOnSeal ? [] : ["zh-CN"])
            + CaptionEngineRoutingExpectations.lost {
            let p = plan(id)
            XCTAssertEqual(p.selection, EngineSelection(engine: .apple, reason: .locale), id)
            XCTAssertEqual(p.locale.identifier(.bcp47), id)
        }
    }

    func testTheTableIsExactlyTheMeasuredWins() throws {
        // One line per win (ADR 0029): adding a language without its measurement should fail here.
        XCTAssertEqual(CaptionEngineRouting.parakeetLanguages,
                       Set(["en", "es", "fr", "de"] + CaptionEngineRoutingExpectations.extraWon.map { String($0.prefix(2)) }
                           + Array(try gapWins().keys)
                           + ["sr"]))   // #204: measured on its own (SerbianCaptionsTests)
    }

    // MARK: #332: the European languages Parakeet won in #318

    /// Language -> Parakeet's WER, for every language whose whole 95% interval against Apple is a Parakeet win, read from
    /// the published results file. The table can't drift from the measurement.
    private func gapWins() throws -> [String: Double] {
        let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
        // Python writes NaN where Apple has no model; JSONSerialization refuses it.
        let text = try String(contentsOf: repo.appendingPathComponent("docs/perf/europe-gap-languages-results.json"), encoding: .utf8)
            .replacingOccurrences(of: "NaN", with: "null")
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: [String: Any]])
        return all.filter { $0.value["winner"] as? String == "Parakeet" }
            .compactMapValues { ($0["parakeet_wer"] as? [String: Any])?["wer"] as? Double }
    }

    func testEveryMeasuredGapWinIsRoutedAndListed() throws {
        let wins = try gapWins()
        XCTAssertEqual(wins.count, 12)
        XCTAssertEqual(Set(CaptionEngineRouting.sealOnlyLocales.compactMap { $0.language.languageCode?.identifier }), Set(wins.keys).union(["sr"]))
        for locale in CaptionEngineRouting.sealOnlyLocales {
            let p = plan(locale.identifier)
            XCTAssertEqual(p.selection, EngineSelection(engine: .parakeet, reason: nil), locale.identifier)
            XCTAssertEqual(p.sealModel, .parakeetUltra, locale.identifier)
        }
    }

    /// #331: Greek has a Parakeet of its own; Ultra lost to Apple on it, so Ultra must never caption it.
    func testGreekRunsItsOwnModelAndOnlyThatOne() throws {
        for id in ["el-GR", "el-CY", "el"] {
            XCTAssertEqual(plan(id).selection, EngineSelection(engine: .parakeet, reason: nil), id)
            XCTAssertEqual(plan(id).sealModel, .parakeetGreek, id)
            XCTAssertFalse(CaptionEngineRouting.parakeetWins(Locale(identifier: id)), id)
            XCTAssertEqual(ParakeetBackend.alphabet(for: Locale(identifier: id)), .greek, id)
            XCTAssertEqual(ParakeetBackend(modelURL: URL(fileURLWithPath: "/none"), locale: Locale(identifier: id)).name, "parakeet-greek-pal6")
            XCTAssertEqual(ModelPackID.forLanguage(Locale(identifier: id)), .greek, id)
        }
        XCTAssertFalse(ModelPackID.parakeet.languages.contains("el-GR"))
        XCTAssertEqual(ParakeetBackend(modelURL: URL(fileURLWithPath: "/none"), locale: Locale(identifier: "ru-RU")).name, "parakeet-ultra-pal6")
        XCTAssertEqual(ParakeetBackend(modelURL: URL(fileURLWithPath: "/none")).name, "parakeet-ultra-pal6")
        XCTAssertTrue(SealModel.parakeetGreek.isParakeet && SealModel.parakeetUltra.isParakeet && !SealModel.hebrewZipformer.isParakeet)
        // Without its model there is no engine to start: the app offers the download instead.
        XCTAssertEqual(plan("el-GR", modelPresent: false).selection, EngineSelection(engine: .apple, reason: .modelMissing))
        // One engine at a time: Greek's phone holds Greek's, not Ultra's.
        XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: "el-GR")), [.speakerLabels, .greek])
        // The published measurement: the 6-bit build's whole interval is under Apple's.
        let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: repo.appendingPathComponent("docs/perf/greek-vs-apple.json"))) as? [[String: Any]])
        let ours = try XCTUnwrap(rows.first { $0["model"] as? String == "myned-greek-coreml-pal6" })
        XCTAssertLessThan(try XCTUnwrap(ours["minus_apple"] as? [Double])[2], 0)
    }

    func testLanguagesWithNoComparisonStayOut() {
        for id in ["bg-BG", "lt-LT", "sl-SI", "lv-LV", "et-EE", "mt-MT"] {
            XCTAssertNil(plan(id).sealModel, id)
        }
    }

    func testALanguageAppleCantCaptionLiveNeverFallsBackToApple() {
        // SpeechTranscriber has none of these, so a switch to Apple would end the captions.
        let tired = [now.addingTimeInterval(-60), now.addingTimeInterval(-30)]
        for id in ["ru-RU", "uk-UA", "nl-BE", "he-IL", "el-GR", "el-CY"] {
            XCTAssertEqual(plan(id, memory: 1).selection, EngineSelection(engine: .parakeet, reason: nil), id)
            XCTAssertEqual(plan(id, fallbacks: tired).selection, EngineSelection(engine: .parakeet, reason: nil), id)
            let apple = CaptionEngineRouting.appleCaptionsLive(Locale(identifier: id))
            XCTAssertFalse(apple, id)
            for t in [FallbackTrigger.memoryWarning, .thermal(.critical), .noWordsFromSpeech] {
                XCTAssertNotEqual(EngineFallbackPolicy.action(for: t, running: .parakeet, appleAvailable: apple), .switchToApple, id)
            }
            XCTAssertEqual(EngineFallbackPolicy.action(for: .thermal(.critical), running: .parakeet, appleAvailable: apple), .doubleHop)
        }
        XCTAssertTrue(CaptionEngineRouting.appleCaptionsLive(Locale(identifier: "es-MX")))
        XCTAssertTrue(CaptionEngineRouting.appleCaptionsLive(Locale(identifier: "ja-JP")))
    }

    func testOnlyTheNewLanguagesAreKeptToTheirAlphabet() {
        for locale in CaptionEngineRouting.sealOnlyLocales {
            XCTAssertNotNil(ParakeetBackend.alphabet(for: locale), locale.identifier)
        }
        XCTAssertEqual(ParakeetBackend.alphabet(for: Locale(identifier: "nl-BE")), .latin)
        for id in ["en-US", "es-MX", "fr-FR", "de-DE", "it-IT", "pt-BR", "he-IL", "ja-JP"] {
            XCTAssertNil(ParakeetBackend.alphabet(for: Locale(identifier: id)), id)
        }
    }

    func testACriticallyHotPhoneSlowsDownWhenItCantSwitch() {
        XCTAssertEqual(AdaptiveHop.next(decodeTimes: [], thermal: .critical), AdaptiveHop.next(decodeTimes: [], thermal: .serious))
        XCTAssertGreaterThan(AdaptiveHop.next(decodeTimes: [], thermal: .critical), AdaptiveHop.next(decodeTimes: [], thermal: .fair))
    }

    func testSealOnlyMatchesApplesPublishedList() throws {
        // docs/research/apple-speech-locales-macos-26.5.1.json: when Apple adds one of these, this list is out of date.
        let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
        let data = try Data(contentsOf: repo.appendingPathComponent("docs/research/apple-speech-locales-macos-26.5.1.json"))
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let live = Set(try XCTUnwrap(all["SpeechTranscriber.supportedLocales"] as? [String]).map { String($0.prefix { $0 != "-" }) })
        for locale in CaptionEngineRouting.sealOnlyLocales {
            XCTAssertFalse(live.contains(locale.language.languageCode!.identifier), locale.identifier)
        }
    }

    func testAWonLanguageFallsBackToAppleInItsOwnLanguage() {
        for id in ["es-MX", "fr-CA", "de-DE"] {
            XCTAssertEqual(plan(id, modelPresent: false).selection.reason, .modelMissing, id)
            XCTAssertEqual(plan(id, modelPresent: false).locale.identifier(.bcp47), id)
            XCTAssertEqual(plan(id, memory: 1).selection, EngineSelection(engine: .apple, reason: .lowMemory), id)
            XCTAssertEqual(plan(id, fallbacks: [now.addingTimeInterval(-60), now.addingTimeInterval(-30)]).selection.reason,
                           .repeatedFallbacks, id)
        }
        // Mid-session, critical heat moves any Parakeet session to Apple, whatever the language. Memory warnings step
        // down one at a time instead (MemoryPressureLadder, #284).
        XCTAssertEqual(EngineFallbackPolicy.action(for: .thermal(.critical), running: .parakeet), .switchToApple)
    }

    func testAnApplePickStillUsesHerLanguage() {
        XCTAssertEqual(plan("es-MX", choice: .apple).selection, EngineSelection(engine: .apple, reason: nil))
        XCTAssertEqual(plan("es-MX", choice: .apple).locale.identifier(.bcp47), "es-MX")
    }

    // MARK: Hebrew on Seal's own engine (#220, owner 2026-10-30)

    func testHebrewRunsSealsZipformerWhenItIsBundled() {
        let p = plan("he-IL")
        XCTAssertEqual(p.selection, EngineSelection(engine: .parakeet, reason: nil))
        XCTAssertEqual(p.sealModel, .hebrewZipformer)
        XCTAssertEqual(p.locale.identifier(.bcp47), "he-IL")
    }

    func testAWonLanguageNamesParakeetAsItsModelAndOtherLanguagesNone() {
        XCTAssertEqual(plan("en-US").sealModel, .parakeetUltra)
        XCTAssertEqual(plan("es-ES").sealModel, .parakeetUltra, "#234: Spanish won on FLEURS")
        XCTAssertNil(plan("ja-JP").sealModel, "Parakeet doesn't cover Japanese")
        XCTAssertNil(plan("he-IL", choice: .apple).sealModel, "the developer panel's Apple pick wins")
    }

    func testHebrewWithoutItsModelSaysTheModelIsMissing() {
        let p = plan("he-IL", modelPresent: false)
        XCTAssertEqual(p.selection, EngineSelection(engine: .apple, reason: .modelMissing))
        XCTAssertNil(p.sealModel)
    }

    func testEachLanguageMapsToItsOwnModel() {
        XCTAssertEqual(SealModel.forLanguage(Locale(identifier: "he")), .hebrewZipformer)
        XCTAssertEqual(SealModel.forLanguage(Locale(identifier: "iw-IL")), .hebrewZipformer, "the old code for Hebrew")
        XCTAssertEqual(SealModel.forLanguage(Locale(identifier: "en-IN")), .parakeetUltra)
        XCTAssertEqual(SealModel.forLanguage(Locale(identifier: "pt-BR")), .parakeetUltra, "#234's wins run Parakeet")
        XCTAssertNil(SealModel.forLanguage(Locale(identifier: "ar-SA")))
    }
}

/// Italian and Portuguese, from the #234 measurement. Both won, so the only languages left on Apple are the ones
/// Parakeet doesn't cover.
enum CaptionEngineRoutingExpectations {
    // #234 on FLEURS: Italian 2.2% (1.8–2.5) vs Apple 3.6% (3.1–4.1); Portuguese 3.9% (3.3–4.5) vs 5.3% (4.7–6.0).
    static let extraWon = ["it-IT", "it-CH", "pt-BR", "pt-PT"]
    static let lost: [String] = []
}
