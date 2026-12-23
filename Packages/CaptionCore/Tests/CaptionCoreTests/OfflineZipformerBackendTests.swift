import XCTest
@testable import CaptionCore

/// The live path (#368): audio in at speaking pace, words out while it plays, nothing lost or doubled when the
/// same speech is re-decoded or cut at a forced commit. The network writes one word at each burst of sound, so its
/// words are tied to the audio and every re-decode of the same audio agrees, as a real model's mostly do.
final class OfflineZipformerBackendTests: XCTestCase {
    /// One "▁xin" at each onset: an encoder frame whose fbank row is loud after a quiet one.
    final class OnsetNetwork: OfflineZipformerNetwork, @unchecked Sendable {
        let window: Int
        private let lock = NSLock()
        private var _largest = 0
        private var _calls = 0
        var failing = false
        var largest: Int { lock.withLock { _largest } }
        var calls: Int { lock.withLock { _calls } }

        init(window: Int = 3000) { self.window = window }

        func encode(_ frames: [Float], count: Int) throws -> OfflineEncoding {
            lock.withLock { _largest = max(_largest, count); _calls += 1 }
            if lock.withLock({ failing }) { throw ZipformerError.badEncoderOutput(0) }
            let total = max(0, (window - 7) / 4), valid = max(0, (count - 7) / 4)
            func loud(_ row: Int) -> Bool {
                guard row >= 0, row < count else { return false }
                let r = frames[(row * 80)..<((row + 1) * 80)]
                return r.reduce(0, +) / 80 > -5
            }
            var out = [Float](repeating: 0, count: total)
            for t in 0..<valid where loud(4 * t) && !loud(4 * t - 4) { out[t] = 1 }
            return OfflineEncoding(output: out, frames: total, valid: valid)
        }
        func decode(_ context: [Int32]) throws -> [Float] { [0] }
        func join(_ e: ArraySlice<Float>, _ d: [Float]) throws -> [Float] { e[e.startIndex] > 0 ? [0, 1] : [1, 0] }
    }

    private let table = OfflineZipformerWords.table(from: "<blk> 0\n▁xin 1\n")

    /// `bursts` of 0.25 s of hiss, each followed by `gap` seconds of silence.
    private func speech(bursts: Int, gap: Double) -> [Float] {
        var out: [Float] = []
        for _ in 0..<bursts {
            // A hiss, not a tone: a tone lights one mel bin, and its clicking edges read as extra bursts.
            var seed: UInt32 = 12_345
            out += (0..<4_000).map { _ in seed = seed &* 1_664_525 &+ 1_013_904_223; return (Float(seed >> 8) / Float(1 << 24) - 0.5) * 0.6 }
            out += [Float](repeating: 0, count: Int(gap * 16_000))
        }
        return out + [Float](repeating: 0, count: 16_000)
    }

    /// Feeds `samples` at `speed` times real time in 0.1 s pieces, collecting what the backend says.
    private func run(_ backend: OfflineZipformerBackend, _ samples: [Float], speed: Double) async throws -> [RecognizedPiece] {
        let stream = try await backend.start()
        let collected = Task { () -> [RecognizedPiece] in
            var out: [RecognizedPiece] = []
            for try await piece in stream { out.append(piece) }
            return out
        }
        let piece = 1_600
        for start in stride(from: 0, to: samples.count, by: piece) {
            backend.feed(samples16k: Array(samples[start..<min(start + piece, samples.count)]), level: -20)
            try await Task.sleep(for: .seconds(0.1 / speed))
        }
        await backend.finish()
        return try await collected.value
    }

    private func finalWords(_ pieces: [RecognizedPiece]) -> [String] {
        pieces.filter(\.isFinal).flatMap { $0.words.map(\.text) }
    }

    func testEveryWordOnceAndWordsArriveWhileSpeaking() async throws {
        let net = OnsetNetwork()
        let backend = OfflineZipformerBackend(network: net, table: table)
        let samples = speech(bursts: 6, gap: 0.5)  // 0.75 s per word: under the 0.8 s pause, one stretch of speech
        let all = try await run(backend, samples, speed: 2)
        XCTAssertEqual(finalWords(all), Array(repeating: "xin", count: 6))
        XCTAssertGreaterThan(net.calls, 2, "decoded more than once, while the audio was still coming in")
        XCTAssertFalse(all.filter { !$0.isFinal }.isEmpty, "open words were shown before they settled")
    }

    /// A monologue with no pause longer than 0.3 s, past the forced-commit point: no word lost or doubled at the
    /// cut, and the model is never handed more than its window.
    func testALongMonologueLosesAndDoublesNothing() async throws {
        let net = OnsetNetwork(window: 1_000)  // a 10 s encoder: the forced commits come sooner
        let backend = OfflineZipformerBackend(network: net, table: table)
        let samples = speech(bursts: 32, gap: 0.3)  // 17.6 s
        let all = try await run(backend, samples, speed: 2)
        XCTAssertEqual(finalWords(all).count, 32)
        XCTAssertLessThanOrEqual(net.largest, 1_000)
    }

    func testAFailingModelEndsCleanlyWithNoWords() async throws {
        let net = OnsetNetwork()
        net.failing = true
        let backend = OfflineZipformerBackend(network: net, table: table)
        let all = try await run(backend, speech(bursts: 3, gap: 0.5), speed: 4)
        XCTAssertTrue(finalWords(all).isEmpty)
    }

    func testSilenceCostsNoDecodes() async throws {
        let net = OnsetNetwork()
        let backend = OfflineZipformerBackend(network: net, table: table)
        let all = try await run(backend, [Float](repeating: 0, count: 48_000), speed: 2)
        XCTAssertTrue(all.isEmpty)
        XCTAssertLessThanOrEqual(net.calls, 1, "at most the final decode at finish")
    }

    func testTheWindowStaysUnderTheEncoders() {
        let thirty = OfflineZipformerBackend.config(window: 3_000)
        XCTAssertEqual(thirty.maxWindow, TailCommitter.Config().maxWindow, "a 30 s encoder keeps Parakeet's 14.5 s")
        let ten = OfflineZipformerBackend.config(window: 1_000)
        XCTAssertEqual(ten.maxWindow, 9.5, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(ten.maxUncommitted + ten.forceKeep, ten.maxWindow)
    }

    func testStartBeforePrepareFails() async {
        let backend = OfflineZipformerBackend(modelURL: URL(fileURLWithPath: "/nonexistent"))
        do { _ = try await backend.start(); XCTFail("started without a model") } catch {}
        do { try await backend.prepare(); XCTFail("prepared a missing model") } catch {}
    }
}
