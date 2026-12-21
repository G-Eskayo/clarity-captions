import XCTest
@testable import CaptionCore

final class OfflineZipformerDecoderTests: XCTestCase {
    final class FakeNetwork: OfflineZipformerNetwork {
        let dim = 2
        let window = 141
        var script: [Int: [Int: Int]]
        var windowsEncoded: [Int] = []
        var contexts: [[Int32]] = []

        init(_ script: [Int: [Int: Int]]) { self.script = script }

        func encode(_ frames: [Float], validFrames: Int) throws -> (output: [Float], validOutFrames: Int) {
            windowsEncoded.append(validFrames)
            var out = [Float](repeating: 0, count: 32 * dim)
            for (t, k) in script[windowsEncoded.count - 1] ?? [:] { out[t * dim] = Float(k) }
            let validOut = min(32, (validFrames * 32 + 140) / 141)
            return (out, validOut)
        }

        func decode(_ context: [Int32]) throws -> [Float] {
            contexts.append(context)
            return [0, 0]
        }

        func join(_ e: ArraySlice<Float>, _ d: [Float]) throws -> [Float] {
            var l = [Float](repeating: 0, count: 10)
            l[Int(e[e.startIndex])] = 1
            return l
        }
    }

    private let table = OfflineZipformerWords.table(from: "<blk> 0\n▁של 1\nום 2\n▁מה 3\n▁ 4\nנש 5\nמע 6\n<unk> 7\n")

    func testGreedySearchTakesHighestLogitsPerFrame() throws {
        let net = FakeNetwork([0: [3: 5, 10: 7]])
        let frames = [Float](repeating: 0, count: 141 * 80)
        let result = try OfflineZipformerSearch.greedy(frames, network: net, startFrame: 0)
        XCTAssertEqual(result.map(\.token), [5, 7])
        XCTAssertEqual(result.map(\.frame), [3, 10])
    }

    func testGreedySearchSkipsBlankTokens() throws {
        let net = FakeNetwork([0: [0: 0, 1: 1, 5: 0]])
        let frames = [Float](repeating: 0, count: 141 * 80)
        let result = try OfflineZipformerSearch.greedy(frames, network: net, startFrame: 0)
        XCTAssertEqual(result.map(\.token), [1])
        XCTAssertEqual(result.map(\.frame), [1])
    }

    func testGreedySearchRespectValidFramesFromEncoder() throws {
        let net = FakeNetwork([0: [0: 5, 15: 7, 31: 9]])
        let frames = [Float](repeating: 0, count: 50 * 80)
        let result = try OfflineZipformerSearch.greedy(frames, network: net, startFrame: 0)
        XCTAssertEqual(result.map(\.token), [5, 7], "frame 31 is beyond validFrames 32, but only 50 frames input means max 50 valid out")
    }

    func testGreedySearchOffsetsByStartFrame() throws {
        let net = FakeNetwork([0: [3: 5]])
        let frames = [Float](repeating: 0, count: 141 * 80)
        let result = try OfflineZipformerSearch.greedy(frames, network: net, startFrame: 100)
        XCTAssertEqual(result.map(\.frame), [103], "frame is offset by startFrame")
    }

    func testPiecesToWordsWithoutStreamingState() throws {
        var w = OfflineZipformerWords(table: table)
        var r = w.words(from: [(1, 0), (2, 1)], sessionStartFrame: 0, decodedSeconds: 0.5)
        XCTAssertEqual(r.final, [])
        XCTAssertEqual(r.volatile, [TimedWord(text: "שלום", start: 0, end: 0.08)])

        r = w.words(from: [(3, 10), (4, 11), (5, 12), (6, 13), (7, 14)], sessionStartFrame: 0, decodedSeconds: 0.6)
        XCTAssertEqual(r.final.map(\.text), ["שלום", "מה"])
        XCTAssertEqual(r.volatile.map(\.text), ["נשמע"])
    }

    func testPiecesRespectSessionStartFrame() throws {
        var w = OfflineZipformerWords(table: table)
        let result = w.words(from: [(1, 100), (2, 101)], sessionStartFrame: 100, decodedSeconds: 10)
        XCTAssertEqual(result.volatile.first?.start ?? 0, 0, accuracy: 1e-9, "frame 100 - sessionStartFrame 100 = 0")
    }

    func testAPauseSettlesTheLastWord() throws {
        var w = OfflineZipformerWords(table: table)
        _ = w.words(from: [(1, 0)], decodedSeconds: 0.5)
        let r = w.words(from: [], decodedSeconds: 0.04 + 0.8)
        XCTAssertEqual(r.final.map(\.text), ["של"])
        XCTAssertEqual(r.volatile, [])
    }

    func testFlushFinalisesTheOpenWord() throws {
        var w = OfflineZipformerWords(table: table)
        _ = w.words(from: [(3, 0)], decodedSeconds: 0.1)
        XCTAssertEqual(w.flush().map(\.text), ["מה"])
    }

    func testTokensTableReadsSherpaFormat() throws {
        XCTAssertEqual(table[4], "▁")
        XCTAssertEqual(table[1], "▁של")
    }

    func testBadEncoderOutputThrows() throws {
        final class BadEncoder: OfflineZipformerNetwork {
            let dim = 2
            let window = 141
            func encode(_ frames: [Float], validFrames: Int) throws -> (output: [Float], validOutFrames: Int) {
                return ([0], 32)
            }
            func decode(_ c: [Int32]) throws -> [Float] { [0, 0] }
            func join(_ e: ArraySlice<Float>, _ d: [Float]) throws -> [Float] { [1] }
        }
        let frames = [Float](repeating: 0, count: 141 * 80)
        XCTAssertThrowsError(try OfflineZipformerSearch.greedy(frames, network: BadEncoder()))
    }
}
