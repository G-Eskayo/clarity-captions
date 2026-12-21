import XCTest
@testable import CaptionCore

/// A scripted model: what it answers at each frame, in order; blank once a frame's answers run out.
private final class ScriptedGraphs: ParakeetGraphs {
    var answers: [Int: [ParakeetDecision]]
    var count: Int
    var emptyEncodes = 0            // the first N windows answer nothing
    private(set) var asked: [Int] = []
    private(set) var advanced: [Int] = []
    private(set) var encodes: [(declared: Int, whole: Bool, tail: Float)] = []
    private(set) var resets = 0
    init(_ answers: [Int: [ParakeetDecision]], count: Int) { self.answers = answers; self.count = count }

    func encode(_ samples: [Float], declared: Int, wholeWindow: Bool) async throws -> ParakeetEncoding {
        encodes.append((declared, wholeWindow, samples[47_999]))
        return ParakeetEncoding(values: (0..<count).map(Float.init), hidden: 1, count: count)
    }
    private var used: [Int: Int] = [:]
    func reset() { resets += 1; used = [:] }
    func advance(_ token: Int) { advanced.append(token) }
    func decide(_ frame: ArraySlice<Float>, candidates: Bool) -> ParakeetDecision {
        let f = Int(frame.first!)
        asked.append(f)
        let blank = ParakeetDecision(token: 8192, probability: 1, duration: 1)
        guard encodes.isEmpty || encodes.count > emptyEncodes else { return blank }
        defer { used[f, default: 0] += 1 }
        let list = answers[f] ?? []
        let i = used[f] ?? 0
        return i < list.count ? list[i] : blank
    }
}

private func say(_ token: Int, _ duration: Int, p: Float = 0.9) -> ParakeetDecision { ParakeetDecision(token: token, probability: p, duration: duration) }

final class ParakeetDecoderTests: XCTestCase {
    private let vocabulary = ["▁the", "ga", "▁да", "▁", "▁ναι", "."]
    private func decode(_ g: ScriptedGraphs, real: Int? = nil, alphabet: ParakeetAlphabet? = nil) throws -> [ParakeetToken] {
        try ParakeetDecoder.decode(ParakeetEncoding(values: (0..<max(g.count, 1)).map(Float.init), hidden: 1, count: g.count),
                                   realFrames: real ?? g.count, graphs: g, vocabulary: vocabulary, alphabet: alphabet)
    }

    func testTokensKeepTheirFrameAndTheJumpSkipsFrames() throws {
        let g = ScriptedGraphs([0: [say(0, 2)], 1: [say(5, 1)], 2: [say(1, 1)]], count: 10)
        XCTAssertEqual(try decode(g).map { [$0.id, $0.frame, $0.duration] }, [[0, 0, 2], [1, 2, 1]], "frame 1 was jumped over")
        XCTAssertEqual(g.advanced, [8192, 0, 1], "started with blank, then only real tokens")
    }

    func testABlankThatDoesNotMoveStillMovesOn() throws {
        let g = ScriptedGraphs([0: [say(8192, 0), say(1, 1)], 1: [say(0, 1)]], count: 6)
        XCTAssertEqual(try decode(g).map(\.id), [0], "one blank per frame, never an endless loop")
    }

    func testTwoTokensMayShareAFrameButNotThree() throws {
        let g = ScriptedGraphs([2: [say(0, 0), say(1, 0), say(5, 0)]], count: 8)
        let got = try decode(g)
        XCTAssertEqual(got.map(\.id), [0, 1])
        XCTAssertEqual(got.map(\.frame), [2, 2])
        XCTAssertEqual(got.map(\.duration), [0, 1], "the second is made to move on")
    }

    func testATokenThatJumpsPastTheEndIsReadAgainNotLostAndNotDoubled() throws {
        let g = ScriptedGraphs([4: [say(0, 4), say(0, 4)]], count: 5)
        XCTAssertEqual(try decode(g).map { [$0.id, $0.frame] }, [[0, 4]])
    }

    func testTheEndIsReadUntilFiveBlanks() throws {
        let g = ScriptedGraphs([:], count: 4)
        XCTAssertEqual(try decode(g), [])
        XCTAssertEqual(g.asked, [0, 1, 2, 3, 3, 3, 2, 3, 3], "the last frame, the last, the one before, and round")
    }

    func testPaddingIsNeverRead() throws {
        let g = ScriptedGraphs([4: [say(0, 1)]], count: 188)
        XCTAssertEqual(try decode(g, real: 3), [])
        // The flush's first look may land on the frame just past the audio, as the old library's did.
        XCTAssertTrue(g.asked.allSatisfy { $0 <= 3 }, "\(g.asked)")
    }

    func testARunawayModelStopsAtTheTokenLimit() throws {
        let g = ScriptedGraphs(Dictionary(uniqueKeysWithValues: (0..<188).map { ($0, [say(0, 0), say(1, 0)]) }), count: 188)
        XCTAssertLessThanOrEqual(try decode(g).count, ParakeetDecoder.maxTokens + ParakeetDecoder.flushSteps)
    }

    func testTooShortAnEncodingGivesNothingAndRunsNothing() throws {
        for n in [0, 1] {
            let g = ScriptedGraphs([0: [say(0, 1)]], count: n)
            XCTAssertEqual(try decode(g), [])
            XCTAssertEqual(g.asked, [])
        }
        XCTAssertEqual(try decode(ScriptedGraphs([0: [say(0, 1)]], count: 5), real: 0), [])
    }

    func testABadProbabilityIsNotPassedOn() throws {
        let g = ScriptedGraphs([0: [say(0, 1, p: .nan)], 1: [say(1, 1, p: 3)]], count: 5)
        XCTAssertEqual(try decode(g).map(\.probability), [0, 1])
    }

    // MARK: alphabets

    func testTheWrongAlphabetIsSwappedForTheBestRightOne() throws {
        var d = say(0, 1)
        d.candidates = [(0, 5), (4, 4.5), (2, 1), (8192, 4.9)]
        let g = ScriptedGraphs([1: [d]], count: 6)
        XCTAssertEqual(try decode(g, alphabet: .cyrillic).map(\.id), [2])
    }

    func testNothingInTheRightAlphabetKeepsTheWinner() {
        var d = say(0, 1)
        d.candidates = [(0, 5), (8192, 4), (99_999, 9)]
        XCTAssertEqual(ParakeetDecoder.kept(d, to: .greek, vocabulary: vocabulary).token, 0)
        XCTAssertEqual(ParakeetDecoder.kept(say(8192, 1), to: .greek, vocabulary: vocabulary).token, 8192, "silence stays silence")
    }

    /// Greek captions lost every final sigma: the alphabet filter threw away the "unknown" that stands for `ς`.
    func testKeepingToGreekKeepsTheFinalSigma() throws {
        let words = ["▁τι", "<unk>", "α", "▁the"]
        var d = say(1, 1); d.candidates = [(1, 9), (2, 5)]
        let g = ScriptedGraphs([0: [say(0, 1)], 1: [d]], count: 6)
        let got = try ParakeetDecoder.decode(ParakeetEncoding(values: (0..<6).map(Float.init), hidden: 1, count: 6), realFrames: 6,
                                             graphs: g, vocabulary: words, alphabet: .greek)
        XCTAssertEqual(ParakeetWords.words(from: got, vocabulary: words, windowStart: 0).map(\.text), ["τις"])
        XCTAssertFalse(ParakeetAlphabet.cyrillic.holds("<unk>"), "elsewhere an unknown is still replaced")
        XCTAssertFalse(ParakeetAlphabet.greek.holds("▁the"))
    }

    func testAlphabetsShareDigitsAndPunctuationButNotLetters() {
        for a in [ParakeetAlphabet.latin, .cyrillic, .greek] { XCTAssertTrue(a.holds("▁12.")); XCTAssertTrue(a.holds("▁")); XCTAssertTrue(a.holds("")) }
        XCTAssertTrue(ParakeetAlphabet.latin.holds("▁șțăž")); XCTAssertTrue(ParakeetAlphabet.greek.holds("▁ἀέ"))
        XCTAssertFalse(ParakeetAlphabet.latin.holds("да")); XCTAssertFalse(ParakeetAlphabet.cyrillic.holds("a")); XCTAssertFalse(ParakeetAlphabet.greek.holds("Z"))
        XCTAssertNil(ParakeetAlphabet(languageCode: "he")); XCTAssertEqual(ParakeetAlphabet(languageCode: "sr"), .latin, "#204: Parakeet writes Serbian in Latin; SerbianScript makes it Cyrillic")
    }

    // MARK: windows that come back empty

    private func host(_ g: ScriptedGraphs) -> ParakeetHost { ParakeetHost(graphs: g, vocabulary: vocabulary) }
    private let loud = [Float](repeating: 0.1, count: 48_000)   // 3 s

    func testAnEmptyLoudWindowIsTriedFiveOtherWaysInOrder() async throws {
        let g = ScriptedGraphs([:], count: 38)
        let got = try await host(g).tokens(loud)
        XCTAssertEqual(got, [])
        XCTAssertEqual(g.encodes.map(\.declared), [48_640, 48_640, 240_000, 44_800, 44_800, 240_000])
        XCTAssertEqual(g.encodes.map(\.whole), [false, true, false, false, true, false])
        XCTAssertEqual(g.encodes.map { $0.tail == 0 }, [false, false, false, true, true, true], "a trimmed end is silenced")
    }

    func testARetryIsTakenOnlyWhenItIsSure() async throws {
        let sure = ScriptedGraphs([1: [say(0, 1)], 3: [say(1, 1)]], count: 38); sure.emptyEncodes = 1
        let a = try await host(sure).tokens(loud)
        XCTAssertEqual(a.map(\.id), [0, 1])
        XCTAssertEqual(sure.encodes.count, 2, "stops at the first good one")
        let unsure = ScriptedGraphs([1: [say(0, 1, p: 0.5)], 3: [say(1, 1, p: 0.5)]], count: 38); unsure.emptyEncodes = 1
        let b = try await host(unsure).tokens(loud)
        XCTAssertEqual(b, [], "a guess from noise is not speech")
        let single = ScriptedGraphs([1: [say(0, 1)]], count: 38); single.emptyEncodes = 1
        let c = try await host(single).tokens(loud)
        XCTAssertEqual(c, [])
    }

    func testSilenceShortAudioAndRealAnswersAreNeverRetried() async throws {
        for audio in [[Float](repeating: 0.001, count: 48_000), [Float](repeating: 0.1, count: 16_000)] {
            let g = ScriptedGraphs([:], count: 38)
            _ = try await host(g).tokens(audio)
            XCTAssertEqual(g.encodes.count, 1)
        }
        let g = ScriptedGraphs([1: [say(0, 1, p: 0.1)]], count: 38)
        let got = try await host(g).tokens(loud)
        XCTAssertEqual(got.count, 1); XCTAssertEqual(g.encodes.count, 1)
    }

    func testAudioLongerThanTheWindowIsRefusedAndNoneIsNothing() async throws {
        let g = ScriptedGraphs([:], count: 188)
        do { _ = try await host(g).tokens([Float](repeating: 0, count: 240_001)); XCTFail("must refuse") }
        catch { XCTAssertEqual(error as? ParakeetHostError, .tooLong(samples: 240_001)) }
        let none = try await host(g).tokens([])
        XCTAssertEqual(none, []); XCTAssertEqual(g.encodes.count, 0)
        _ = try await host(g).tokens([Float](repeating: 0, count: 240_000))
        XCTAssertEqual(g.encodes.first?.declared, 240_000)
    }

    func testACancelledDecodeStops() async {
        let g = ScriptedGraphs([:], count: 38), h = host(g), audio = loud
        let task = Task { () -> Bool in
            while !Task.isCancelled { await Task.yield() }
            do { _ = try await h.tokens(audio); return false } catch { return error is CancellationError }
        }
        task.cancel()
        let stopped = await task.value
        XCTAssertTrue(stopped)
    }

    // MARK: times

    func testTokenTimesMoveBackAFrameAndNeverBelowZero() {
        let t = [ParakeetToken(id: 0, frame: 0, duration: 2, probability: 1), ParakeetToken(id: 1, frame: 5, duration: 0, probability: 1),
                 ParakeetToken(id: 5, frame: 9, duration: 0, probability: 1)]
        let s = ParakeetWords.spans(t, vocabulary: vocabulary)
        XCTAssertEqual(s.map(\.start), [0, 4 * 0.08, 8 * 0.08])
        XCTAssertEqual(s.map(\.end), [2 * 0.08, 8 * 0.08, 8 * 0.08 + 0.08], "no length given: up to the next token, or one frame")
    }
}
