import XCTest
@testable import CaptionCore

/// The FastConformer CTC engine (#428, Hindi): NeMo's mel front end against the Python scoring path's numbers, greedy
/// CTC, Devanagari-safe words, and the live backend at speaking pace. Tries to break each piece.
final class FastConformerCTCTests: XCTestCase {
    // MARK: front end

    private struct MelFixture: Decodable { let valid: Int; let features: [[Float]] }

    /// The fixture's signal (Fixtures/nemo-mel-80.json, written by scripts/engine-eval/fastconformer_coreml/frontend.py).
    private func fixtureSignal() -> [Float] {
        (0..<8037).map { i -> Float in
            let t = Double(Float(i)) / 16_000
            let x = 0.3 * sin(2 * Double.pi * 220 * t) * (1 + sin(2 * Double.pi * 3 * t)) + 0.1 * sin(2 * Double.pi * 1700 * t + 0.5)
                + 0.02 * sin(2 * Double.pi * 5300 * t)
            return Float(x)
        }
    }

    func testTheMelMatchesThePythonScoringPath() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "nemo-mel-80", withExtension: "json", subdirectory: "Fixtures"))
        let want = try JSONDecoder().decode(MelFixture.self, from: Data(contentsOf: url))
        let (got, frames) = FastConformerFeatures.features(fixtureSignal())
        XCTAssertEqual(frames, want.valid)
        XCTAssertEqual(got.count, 80 * frames)
        var worst: Float = 0
        for b in 0..<80 { for t in 0..<frames { worst = max(worst, abs(got[b * frames + t] - want.features[b][t])) } }
        // Normalised features are O(1); float32 sums over 400 samples and the 1e-5 rounding of the fixture.
        XCTAssertLessThan(worst, 2e-3, "largest difference from the Python front end")
    }

    func testFrameCountIsSamplesOver160AndTooShortGivesNothing() {
        XCTAssertEqual(FastConformerFeatures.features([]).frames, 0)
        XCTAssertEqual(FastConformerFeatures.features([Float](repeating: 0.1, count: 159)).frames, 0)
        XCTAssertEqual(FastConformerFeatures.features([Float](repeating: 0.1, count: 160)).frames, 1)
        XCTAssertEqual(FastConformerFeatures.features([Float](repeating: 0.1, count: 16_159)).frames, 100)
    }

    func testSilenceAndOneFrameStayFinite() {
        for n in [160, 320, 16_000] {
            let (v, _) = FastConformerFeatures.features([Float](repeating: 0, count: n))
            XCTAssertTrue(v.allSatisfy(\.isFinite), "\(n) samples of silence")
        }
        // Clipping-level noise must not overflow either.
        var seed: UInt32 = 7
        let loud = (0..<16_000).map { _ -> Float in seed = seed &* 1_664_525 &+ 1_013_904_223; return Float(seed >> 8) / Float(1 << 23) - 1 }
        XCTAssertTrue(FastConformerFeatures.features(loud).values.allSatisfy(\.isFinite))
    }

    func testOutputFramesFollowTheStrideTwoConvolutions() {
        // IndicConformer: 4x (two convolutions). 3,000 frames → 750 rows, as its Core ML output shape says.
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(3000, subsampling: 4), 750)
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(101, subsampling: 4), 26)
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(1, subsampling: 4), 1)
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(4, subsampling: 4), 1)
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(5, subsampling: 4), 2)
        // NVIDIA's FastConformers: 8x (three).
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(3000, subsampling: 8), 375)
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(101, subsampling: 8), 13)
        XCTAssertEqual(FastConformerCTCSearch.outputFrames(9, subsampling: 8), 2)
    }

    // MARK: vocabulary and words

    private let vocabText = "<unk> 0\n▁न 1\nम 2\nस्ते 3\n▁भा 4\nरत 5\n▁ 6\nा 7\n▁क 8\n़ 9\nि 10\n▁। 11\n<blk> 12\n"

    func testVocabFindsTheBlankAndRejectsGaps() throws {
        let v = try FastConformerVocab(text: vocabText)
        XCTAssertEqual(v.blank, 12)
        XCTAssertEqual(v.pieces.count, 13)
        XCTAssertThrowsError(try FastConformerVocab(text: "<unk> 0\n▁a 2\n"))
        XCTAssertThrowsError(try FastConformerVocab(text: ""))
        // No "<blk>" line: NeMo's blank is the id after the last piece.
        XCTAssertEqual(try FastConformerVocab(text: "<unk> 0\n▁a 1\n").blank, 2)
    }

    private func words(_ ids: [Int]) throws -> [String] {
        let v = try FastConformerVocab(text: vocabText)
        return FastConformerWords.words(from: ids.enumerated().map { ($0.element, Double($0.offset) * 0.04, 0.04) }, vocab: v,
                                        windowStart: 0).map(\.text)
    }

    func testPiecesJoinIntoDevanagariWords() throws {
        XCTAssertEqual(try words([1, 2, 3, 4, 5]), ["नमस्ते", "भारत"])
    }

    func testAWordNeverStartsWithAVowelSignOrNukta() throws {
        // "▁" alone, then a vowel sign: the sign belongs to the word before, never shown on a dotted circle.
        XCTAssertEqual(try words([4, 5, 6, 7]), ["भारता"])
        // A stray nukta or vowel sign first in the window, with no word before it: dropped.
        XCTAssertEqual(try words([6, 9, 4, 5]), ["भारत"])
        XCTAssertEqual(try words([6, 10]), [])
        // Mark then letters in one word: the mark joins the word before, the letters stay their own word.
        XCTAssertEqual(try words([1, 2, 6, 10, 2]).count, 2)
    }

    func testAViramaOnlyFollowsAConsonant() {
        // Seen on the break-it run: "अ्ठानवे" (a virama after the vowel letter अ) for अट्ठानवे.
        XCTAssertEqual(FastConformerWords.strayViramasDropped("अ्ठानवे"), "अठानवे")
        XCTAssertEqual(FastConformerWords.strayViramasDropped("नमस्ते"), "नमस्ते", "a real conjunct stays")
        XCTAssertEqual(FastConformerWords.strayViramasDropped("ज़्यादा"), "ज़्यादा", "after a nukta consonant stays")
        XCTAssertEqual(FastConformerWords.strayViramasDropped("का्"), "का", "after a vowel sign goes")
        XCTAssertEqual(FastConformerWords.strayViramasDropped("क््"), "क्", "a doubled virama keeps one")
        XCTAssertEqual(FastConformerWords.strayViramasDropped("्"), "")
    }

    func testNuktaComposesToOneCharacter() throws {
        // क + ़ is NFC क़ (U+0958 is a composition exclusion, so NFC keeps two scalars but one grapheme).
        let w = try words([8, 9])
        XCTAssertEqual(w.count, 1)
        XCTAssertEqual(w.first?.count, 1, "one character, not a letter and a floating dot")
    }

    func testControlPiecesAndOutOfRangeTokensAreDropped() throws {
        XCTAssertEqual(try words([0, 1, 2, 12, 99, -1]), ["नम"])
    }

    func testTheDandaIsItsOwnWord() throws {
        XCTAssertEqual(try words([4, 5, 11]), ["भारत", "।"])
    }

    func testWordTimesAreInSessionTime() throws {
        let v = try FastConformerVocab(text: vocabText)
        let w = FastConformerWords.words(from: [(1, 0.0, 0.04), (2, 0.04, 0.04), (4, 0.4, 0.04)], vocab: v, windowStart: 10)
        XCTAssertEqual(w.map(\.start), [10.0, 10.4])
        XCTAssertEqual(w[0].end, 10.08, accuracy: 1e-9)
    }

    // MARK: greedy search

    /// Emits fixed log-probabilities: a frame's best token is `path[t]`.
    final class PathNetwork: FastConformerCTCNetwork {
        let window: Int
        let path: [Int]
        let vocab: Int
        let subsampling: Int
        var calls = 0
        init(window: Int, path: [Int], vocab: Int, subsampling: Int = 4) {
            self.window = window; self.path = path; self.vocab = vocab; self.subsampling = subsampling
        }
        func logprobs(_ features: [Float], count: Int) throws -> CTCOutput {
            calls += 1
            let frames = FastConformerCTCSearch.outputFrames(window, subsampling: subsampling)
            var out = [Float](repeating: -10, count: frames * vocab)
            for t in 0..<frames { out[t * vocab + (t < path.count ? path[t] : vocab - 1)] = 0 }
            return CTCOutput(logprobs: out, frames: frames, vocab: vocab,
                             valid: FastConformerCTCSearch.outputFrames(count, subsampling: subsampling), subsampling: subsampling)
        }
    }

    func testGreedyMergesRepeatsButNotAcrossABlank() throws {
        let net = PathNetwork(window: 3000, path: [1, 1, 12, 1, 2, 2, 12, 12, 4, 5], vocab: 13)
        let tokens = try FastConformerCTCSearch.tokens([Float](repeating: 0.01, count: 16_000), network: net, blank: 12)
        XCTAssertEqual(tokens.map(\.token), [1, 1, 2, 4, 5])
        XCTAssertEqual(tokens.first?.seconds, 0)
        XCTAssertEqual(tokens[1].seconds, 0.12, accuracy: 1e-9, "40 ms rows at 4x")
        let eight = try FastConformerCTCSearch.tokens([Float](repeating: 0.01, count: 16_000),
                                                      network: PathNetwork(window: 3000, path: [12, 1], vocab: 13, subsampling: 8), blank: 12)
        XCTAssertEqual(eight.first?.seconds ?? -1, 0.08, accuracy: 1e-9, "80 ms rows at 8x")
    }

    func testOnlyTheRealFramesAreRead() throws {
        // 0.5 s of audio is 50 feature frames, 13 output rows at 4x: tokens past them are the window's padding.
        let net = PathNetwork(window: 3000, path: [1] + [12] * 12 + [4, 4, 4], vocab: 13)
        let tokens = try FastConformerCTCSearch.tokens([Float](repeating: 0.01, count: 8_000), network: net, blank: 12)
        XCTAssertEqual(tokens.map(\.token), [1])
    }

    func testAClipLongerThanTheWindowIsCutIntoWindows() throws {
        let net = PathNetwork(window: 100, path: [1], vocab: 13)   // 1 s windows
        let tokens = try FastConformerCTCSearch.tokens([Float](repeating: 0.01, count: 16_000 * 3 + 800), network: net, blank: 12)
        XCTAssertEqual(net.calls, 4)
        XCTAssertEqual(tokens.map(\.seconds), [0, 1, 2, 3])
    }

    func testAMalformedOutputThrows() {
        final class Bad: FastConformerCTCNetwork {
            let window = 3000
            func logprobs(_ features: [Float], count: Int) throws -> CTCOutput {
                CTCOutput(logprobs: [0, 0, 0], frames: 2, vocab: 13, valid: 2)
            }
        }
        XCTAssertThrowsError(try FastConformerCTCSearch.tokens([Float](repeating: 0.01, count: 16_000), network: Bad(), blank: 12))
    }
}

private func * (lhs: [Int], rhs: Int) -> [Int] { Array([[Int]](repeating: lhs, count: rhs).joined()) }
