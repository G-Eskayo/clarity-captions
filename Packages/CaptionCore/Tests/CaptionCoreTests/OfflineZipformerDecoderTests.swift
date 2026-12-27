import XCTest
@testable import CaptionCore

/// The offline zipformer's search, front end and word builder (#368), against a scripted network: no Core ML.
final class OfflineZipformerDecoderTests: XCTestCase {
    private func frames(_ n: Int) -> [Float] { [Float](repeating: 0, count: n * 80) }

    func testTokensAtTheirOutputFrames() throws {
        let net = ScriptedOfflineNetwork([0: [3: 5, 10: 7]])
        let result = try OfflineZipformerSearch.tokens(frames: frames(200), network: net)
        XCTAssertEqual(result.map(\.token), [5, 7])
        assertClose(result.map(\.seconds), [0.12, 0.40])
    }

    func testBlankIsNeverAToken() throws {
        let net = ScriptedOfflineNetwork([0: [1: 1, 4: 0]])
        let result = try OfflineZipformerSearch.tokens(frames: frames(200), network: net)
        XCTAssertEqual(result.map(\.token), [1])
    }

    /// The fixed version of the pipeline's failing test: 50 input frames give 10 real output frames, so tokens
    /// scripted at frames 15 and 31 sit in the padding and must not be read.
    func testOnlyTheRealFramesAreRead() throws {
        let net = ScriptedOfflineNetwork([0: [0: 5, 9: 7, 15: 8, 31: 9]])
        let result = try OfflineZipformerSearch.tokens(frames: frames(50), network: net)
        XCTAssertEqual(result.map(\.token), [5, 7])
    }

    /// The real exports give 748 output frames per call, not 32: a fixed count rejected every real decode.
    func testOutputFrameCountComesFromTheEncoder() throws {
        let net = ScriptedOfflineNetwork([0: [700: 6]])
        let result = try OfflineZipformerSearch.tokens(frames: frames(3000), network: net)
        XCTAssertEqual(result.map(\.token), [6])
        XCTAssertEqual(result[0].seconds, 28.0, accuracy: 1e-9)
    }

    func testAudioLongerThanTheWindowIsCutIntoWindowsWithTimesCarriedOn() throws {
        let net = ScriptedOfflineNetwork(window: 300, [0: [2: 5], 1: [2: 6]])
        let result = try OfflineZipformerSearch.tokens(frames: frames(450), network: net)
        XCTAssertEqual(net.encoded, [300, 150])
        XCTAssertEqual(result.map(\.token), [5, 6])
        assertClose(result.map(\.seconds), [0.08, 3.08])
    }

    func testDecoderContextCarriesAcrossWindows() throws {
        let net = ScriptedOfflineNetwork(window: 300, [0: [2: 5], 1: [2: 6]])
        _ = try OfflineZipformerSearch.tokens(frames: frames(450), network: net)
        XCTAssertEqual(net.contexts, [[-1, 0], [0, 5], [5, 6]])
    }

    func testEmptyAudioCallsNothing() throws {
        let net = ScriptedOfflineNetwork()
        XCTAssertEqual(try OfflineZipformerSearch.tokens(frames: [], network: net).count, 0)
        XCTAssertEqual(try OfflineZipformerSearch.transcribe([], network: net, table: [:], windowStart: 0).count, 0)
        XCTAssertTrue(net.encoded.isEmpty)
    }

    func testAnEncoderOutputOfTheWrongSizeThrows() throws {
        final class Broken: OfflineZipformerNetwork {
            let window = 3000
            func encode(_ frames: [Float], count: Int) throws -> OfflineEncoding {
                OfflineEncoding(output: [0, 0, 0], frames: 748, valid: 10)
            }
            func decode(_ context: [Int32]) throws -> [Float] { [0, 0] }
            func join(_ e: ArraySlice<Float>, _ d: [Float]) throws -> [Float] { [1] }
        }
        XCTAssertThrowsError(try OfflineZipformerSearch.tokens(frames: frames(100), network: Broken()))
    }

    func testMoreValidFramesThanTheEncoderGaveThrows() throws {
        final class Lying: OfflineZipformerNetwork {
            let window = 3000
            func encode(_ frames: [Float], count: Int) throws -> OfflineEncoding {
                OfflineEncoding(output: [Float](repeating: 0, count: 20), frames: 10, valid: 11)
            }
            func decode(_ context: [Int32]) throws -> [Float] { [0, 0] }
            func join(_ e: ArraySlice<Float>, _ d: [Float]) throws -> [Float] { [1] }
        }
        XCTAssertThrowsError(try OfflineZipformerSearch.tokens(frames: frames(100), network: Lying()))
    }

    // MARK: front end

    /// Raw 16 kHz samples were handed to the encoder as if they were fbank rows. Kaldi with snip_edges off gives
    /// round(samples / 160) frames of 80 bins for a whole clip.
    func testFeaturesAreFbankFramesNotSamples() {
        let samples = (0..<16_000).map { Float(sin(Double($0) * 0.05)) * 0.1 }
        XCTAssertEqual(OfflineZipformerSearch.features(samples).count, 100 * 80)
        XCTAssertEqual(OfflineZipformerSearch.features([Float](repeating: 0.01, count: 1_000)).count, 6 * 80)
        XCTAssertEqual(OfflineZipformerSearch.features([]).count, 0)
        XCTAssertEqual(OfflineZipformerSearch.features([0.1, 0.2]).count, 0)
    }

    func testFeaturesMatchTheStreamingFrontEndWhereBothHaveFrames() {
        let samples = (0..<8_000).map { Float(sin(Double($0) * 0.031)) * 0.2 }
        var streaming = ZipformerFeatures()
        streaming.append(samples)
        let head = streaming.takeFrames().flatMap { $0 }
        XCTAssertFalse(head.isEmpty)
        XCTAssertEqual(Array(OfflineZipformerSearch.features(samples).prefix(head.count)), head)
    }

    // MARK: words

    private let table = OfflineZipformerWords.table(from: "<blk> 0\n▁xin 1\n▁chào 2\nng 3\n▁的 4\n▁我 5\n<unk> 6\n")

    func testPiecesBecomeWordsAtTheirTimes() {
        let words = OfflineZipformerWords.words(from: [(1, 0.4), (2, 0.8), (3, 0.92)], table: table, windowStart: 10)
        XCTAssertEqual(words.map(\.text), ["xin", "chàong"])
        assertClose(words.map(\.start), [10.4, 10.8])
        XCTAssertEqual(words[1].end, 10.96, accuracy: 1e-9)
    }

    func testEveryChineseCharacterIsItsOwnWord() {
        let words = OfflineZipformerWords.words(from: [(5, 0.1), (4, 0.2)], table: table, windowStart: 0)
        XCTAssertEqual(words.map(\.text), ["我", "的"])
    }

    func testControlPiecesAreSkipped() {
        let words = OfflineZipformerWords.words(from: [(6, 0.1), (1, 0.2), (0, 0.3)], table: table, windowStart: 0)
        XCTAssertEqual(words.map(\.text), ["xin"])
    }

    /// Each re-decode is read on its own: the pipeline's builder kept half-built words from the decode before.
    func testTheSameDecodeTwiceGivesTheSameWords() {
        let tokens: [(token: Int, seconds: Double)] = [(1, 0.4), (2, 0.8)]
        XCTAssertEqual(OfflineZipformerWords.words(from: tokens, table: table, windowStart: 0),
                       OfflineZipformerWords.words(from: tokens, table: table, windowStart: 0))
    }

    func testTranscribeRunsFrontEndSearchAndWords() throws {
        let net = ScriptedOfflineNetwork([0: [5: 1, 20: 2]])
        let words = try OfflineZipformerSearch.transcribe([Float](repeating: 0.01, count: 16_000), network: net,
                                                          table: table, windowStart: 2)
        XCTAssertEqual(net.encoded, [100])
        XCTAssertEqual(words.map(\.text), ["xin", "chào"])
        assertClose(words.map(\.start), [2.2, 2.8])
    }
}

/// A stand-in for the Core ML encoder, decoder and joiner, shaped like the real offline exports: the encoder pads
/// to its window and returns (window − 7) / 4 output frames (3,000 → 748), of which (count − 7) / 4 are real.
/// `script[call][frame] = token` makes that token win at that output frame of that encoder call.
final class ScriptedOfflineNetwork: OfflineZipformerNetwork, @unchecked Sendable {
    let window: Int
    let dim = 2
    var script: [Int: [Int: Int]]
    var encoded: [Int] = []
    var contexts: [[Int32]] = []
    var failEncode = false

    init(window: Int = 3000, _ script: [Int: [Int: Int]] = [:]) { self.window = window; self.script = script }

    static func outFrames(_ n: Int) -> Int { max(0, (n - 7) / 4) }

    func encode(_ frames: [Float], count: Int) throws -> OfflineEncoding {
        precondition(frames.count == count * 80, "exactly `count` rows of 80")
        precondition(count <= window, "never more than the encoder's window")
        if failEncode { throw ZipformerError.badEncoderOutput(0) }
        let call = encoded.count
        encoded.append(count)
        let total = Self.outFrames(window)
        var out = [Float](repeating: -1, count: total * dim)
        for (t, k) in script[call] ?? [:] where t < total { out[t * dim] = Float(k) }
        return OfflineEncoding(output: out, frames: total, valid: Self.outFrames(count))
    }

    func decode(_ context: [Int32]) throws -> [Float] { contexts.append(context); return [0, 0] }

    func join(_ e: ArraySlice<Float>, _ d: [Float]) throws -> [Float] {
        var l = [Float](repeating: 0, count: 10)
        let k = Int(e[e.startIndex])
        l[k >= 0 ? k : 0] = 1
        return l
    }
}

func assertClose(_ a: [Double], _ b: [Double], accuracy: Double = 1e-9, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
}
