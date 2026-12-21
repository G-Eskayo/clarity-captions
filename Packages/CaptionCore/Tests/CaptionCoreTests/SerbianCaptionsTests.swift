import XCTest
@testable import CaptionCore

/// #204: Serbian captions on Parakeet, written in the script picked in Settings.
final class SerbianCaptionsTests: XCTestCase {
    private func l(_ id: String) -> Locale { Locale(identifier: id) }

    private func plan(_ locale: Locale, modelPresent: Bool = true) -> CaptionEnginePlan {
        CaptionEnginePlan.make(captionLanguage: locale, choice: .parakeet, now: Date(), recentFallbacks: [],
                               availableMemory: 8 << 30, modelPresent: modelPresent)
    }

    // MARK: The script travels in the locale

    func testTheScriptIsWrittenIntoSerbianOnly() {
        XCTAssertEqual(SerbianScript.cyrillic.applied(to: l("sr-RS")).identifier(.bcp47), "sr-Cyrl-RS")
        XCTAssertEqual(SerbianScript.latin.applied(to: l("sr-RS")).identifier(.bcp47), "sr-Latn-RS")
        XCTAssertEqual(SerbianScript.latin.applied(to: l("sr-Cyrl-ME")).identifier(.bcp47), "sr-Latn-ME", "the setting wins over the locale")
        XCTAssertEqual(SerbianScript.latin.applied(to: l("sr")).identifier(.bcp47), "sr-Latn-RS")
        for id in ["hr-HR", "en-US", "ru-RU", "zh-Hant-TW", "bs-BA"] {
            for s in SerbianScript.allCases { XCTAssertEqual(s.applied(to: l(id)), l(id), id) }
        }
    }

    func testALocaleSaysItsScript() {
        XCTAssertEqual(SerbianScript(locale: l("sr-RS")), .cyrillic)
        XCTAssertEqual(SerbianScript(locale: l("sr")), .cyrillic)
        XCTAssertEqual(SerbianScript(locale: l("sr_Latn_RS")), .latin)
        XCTAssertEqual(SerbianScript(locale: l("sr-Cyrl-BA")), .cyrillic)
        for id in ["hr-HR", "ru-RU", "en-RS", "uz-Latn-UZ"] { XCTAssertNil(SerbianScript(locale: l(id)), id) }
        for s in SerbianScript.allCases { XCTAssertEqual(SerbianScript(locale: s.applied(to: l("sr-RS"))), s) }
    }

    // MARK: Routing

    func testSerbianRunsParakeetInEitherScriptAndNeverFallsToApple() {
        for id in ["sr-RS", "sr-Cyrl-RS", "sr-Latn-RS"] {
            XCTAssertEqual(plan(l(id)).selection, EngineSelection(engine: .parakeet, reason: nil), id)
            XCTAssertEqual(plan(l(id)).sealModel, .parakeetUltra, id)
            XCTAssertFalse(CaptionEngineRouting.appleCaptionsLive(l(id)), id)
            XCTAssertEqual(ModelPackID.forLanguage(l(id)), .parakeet, id)
            XCTAssertEqual(ParakeetBackend.alphabet(for: l(id)), .latin, "\(id): it writes Latin whatever is shown")
        }
        XCTAssertTrue(ModelPackID.parakeet.languages.contains("sr-RS"), "the list offers it before the pack is here")
        XCTAssertEqual(CaptionEngineRouting.sealOnlyLocales.filter { SerbianScript.isSerbian($0) }.count, 1, "one Serbian in the list")
    }

    func testTheMeasurementBeatsApplesNearestModel() throws {
        // The published result file: Parakeet's whole interval is under Apple's Croatian model on the same clips.
        let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: repo.appendingPathComponent("docs/perf/serbian-asr-results.json"))) as? [String: Any])
        let engines = try XCTUnwrap(all["engines"] as? [[String: Any]])
        func wer(_ label: String) throws -> [String: Double] {
            let row = try XCTUnwrap(engines.first { ($0["label"] as? String)?.hasPrefix(label) == true })
            return try XCTUnwrap(row["wer_cyrillic"] as? [String: Double])
        }
        let ours = try wer("parakeet-fluidaudio / ultra-pal6"), apple = try wer("apple-dictation")
        XCTAssertLessThan(try XCTUnwrap(ours["ci_high"]), try XCTUnwrap(apple["ci_low"]))
    }

    // MARK: The language choice

    func testAPhoneInEitherScriptGetsSerbianWithoutBeingAsked() {
        let list = ["en-US", "hr-HR", "sr-RS"].map(l)
        for id in ["sr-RS", "sr-Latn-RS", "sr-Cyrl-RS", "sr-Latn", "sr-Latn-ME"] {
            XCTAssertEqual(CaptionLanguage.defaultChoice(preferred: [id], supported: list).locale, l("sr-RS"), id)
        }
        XCTAssertEqual(CaptionLanguage.defaultChoice(preferred: ["hr-HR"], supported: list).locale, l("hr-HR"), "Croatian stays Croatian")
        XCTAssertFalse(CaptionLanguage.sameLanguage(l("zh-Hans-CN"), l("zh-Hant-TW")), "Chinese scripts stay two languages")
        XCTAssertFalse(CaptionLanguage.sameLanguage(l("sr-RS"), l("hr-HR")))
    }

    func testTheScriptIsRememberedAndSurvivesRubbish() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "serbian-\(UUID().uuidString)"))
        let store = CaptionLanguageStore(defaults: d)
        XCTAssertEqual(store.serbianScript, .cyrillic, "owner, PR #351")
        store.serbianScript = .latin
        store.captionLanguage = l("en-US")
        XCTAssertEqual(CaptionLanguageStore(defaults: d).serbianScript, .latin)
        d.set("glagolitic", forKey: CaptionLanguageStore.serbianScriptKey)
        XCTAssertEqual(store.serbianScript, .cyrillic)
        d.set(7, forKey: CaptionLanguageStore.serbianScriptKey)
        XCTAssertEqual(store.serbianScript, .cyrillic)
    }

    // MARK: What goes out

    private func word(_ s: String, _ a: Double) -> TimedWord { TimedWord(text: s, start: a, end: a + 0.3) }

    func testAPieceKeepsItsTimesAndWords() {
        let piece = RecognizedPiece(text: "Njegoš živi", isFinal: false, words: [.init(text: "Njegoš", range: 1...1.4), .init(text: "živi", range: nil)],
                                    start: 0.2, end: 2)
        let out = piece.rewritten(SerbianScript.cyrillic.render)
        XCTAssertEqual(out, RecognizedPiece(text: "Његош живи", isFinal: false,
                                            words: [.init(text: "Његош", range: 1...1.4), .init(text: "живи", range: nil)], start: 0.2, end: 2))
        XCTAssertEqual(piece.rewritten(SerbianScript.latin.render), piece)
    }

    /// Words change script only on the way out, so what has settled never changes, and a line and its words agree.
    func testTextStillChangingNeverRewritesWhatSettled() {
        var emitter = ParakeetEmitter()
        let decodes: [(final: [TimedWord], open: [TimedWord])] = [
            ([], [word("Nad", 0)]),
            ([], [word("Nadž", 0)]),
            ([], [word("Nadživeti", 0), word("New", 1)]),
            ([word("Nadživeti", 0)], [word("New", 1), word("York", 1.4)]),
            ([word("New", 1), word("York", 1.4), word("je", 1.8)], []),
        ]
        var settled: [String] = [], shown: [String] = []
        for d in decodes {
            for p in emitter.pieces(final: d.final, volatile: d.open).map({ $0.rewritten(SerbianScript.cyrillic.render) }) {
                XCTAssertEqual(p.text, p.words.map(\.text).joined(separator: " "))
                if p.isFinal { settled.append(p.text) } else { shown.append(p.text) }
            }
        }
        XCTAssertEqual(settled, ["Надживети", "New York је"])
        XCTAssertEqual(shown, ["Над", "Наџ", "Надживети New", "New York"])
    }

    func testThroughTheCaptionLinesSavedAndSharedTextIsInThePickedScript() {
        for (script, want) in [(SerbianScript.cyrillic, "Љубав је џеп."), (.latin, "Ljubav je džep.")] {
            var stream = CaptionStream()
            let open = RecognizedPiece(text: "Ljubav je", isFinal: false, words: [], start: 0, end: 1).rewritten(script.render)
            let final = RecognizedPiece(text: "Ljubav je džep.", isFinal: true, words: [], start: 0, end: 1.5).rewritten(script.render)
            stream.apply(text: open.text, isFinal: open.isFinal, speaker: 0, range: 0...1)
            stream.apply(text: final.text, isFinal: final.isFinal, speaker: 0, range: 0...1.5)
            XCTAssertEqual(stream.lines.count, 1)
            XCTAssertEqual(stream.lines.first?.text, want)
        }
    }
}
