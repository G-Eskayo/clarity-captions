import XCTest
@testable import CaptionCore

/// The live path for a FastConformer CTC model (#428): audio in at speaking pace, words out while it plays, nothing
/// lost or doubled when the same speech is re-decoded or cut at a forced commit. The network writes one word at each
/// burst of sound (a frame whose normalised mel is loud after a quiet one), so every re-decode of the same audio agrees.
final class FastConformerCTCBackendTests: XCTestCase {
    final class OnsetNetwork: FastConformerCTCNetwork, @unchecked Sendable {
        let window: Int
        private let lock = NSLock()
        private var _largest = 0
        private var _calls = 0
        var failing = false
        var largest: Int { lock.withLock { _largest } }
        var calls: Int { lock.withLock { _calls } }

        init(window: Int = 3000) { self.window = window }

        /// Token 1 ("▁नमस्ते") at each onset, blank (2) elsewhere.
        func logprobs(_ features: [Float], count: Int) throws -> CTCOutput {
            lock.withLock { _largest = max(_largest, count); _calls += 1 }
            if lock.withLock({ failing }) { throw FastConformerError.badOutput(0) }
            let frames = FastConformerCTCSearch.outputFrames(window), valid = FastConformerCTCSearch.outputFrames(count)
            // One row per 4 feature frames (IndicConformer's 4x).
            func loud(_ f: Int) -> Bool {
                guard f >= 0, f < count else { return false }
                var s: Float = 0
                for b in 0..<80 { s += features[b * count + f] }
                return s / 80 > 0
            }
            var out = [Float](repeating: -10, count: frames * 3)
            for t in 0..<frames {
                let onset = t < valid && loud(4 * t) && !loud(4 * t - 4)
                out[t * 3 + (onset ? 1 : 2)] = 0
            }
            return CTCOutput(logprobs: out, frames: frames, vocab: 3, valid: valid)
        }
    }

    private let vocab = try! FastConformerVocab(text: "<unk> 0\n▁नमस्ते 1\n<blk> 2\n")

    /// `bursts` of 0.25 s of hiss, each followed by `gap` seconds of silence.
    private func speech(bursts: Int, gap: Double) -> [Float] {
        var out: [Float] = []
        for _ in 0..<bursts {
            var seed: UInt32 = 12_345
            out += (0..<4_000).map { _ in seed = seed &* 1_664_525 &+ 1_013_904_223; return (Float(seed >> 8) / Float(1 << 24) - 0.5) * 0.6 }
            out += [Float](repeating: 0, count: Int(gap * 16_000))
        }
        return out + [Float](repeating: 0, count: 16_000)
    }

    private func run(_ backend: FastConformerCTCBackend, _ samples: [Float], speed: Double) async throws -> [RecognizedPiece] {
        let stream = try await backend.start()
        let collected = Task { () -> [RecognizedPiece] in
            var out: [RecognizedPiece] = []
            for try await piece in stream { out.append(piece) }
            return out
        }
        for start in stride(from: 0, to: samples.count, by: 1_600) {
            backend.feed(samples16k: Array(samples[start..<min(start + 1_600, samples.count)]), level: -20)
            try await Task.sleep(for: .seconds(0.1 / speed))
        }
        await backend.finish()
        return try await collected.value
    }

    private func finalWords(_ pieces: [RecognizedPiece]) -> [String] { pieces.filter(\.isFinal).flatMap { $0.words.map(\.text) } }

    func testEveryWordOnceAndWordsArriveWhileSpeaking() async throws {
        let net = OnsetNetwork()
        let backend = FastConformerCTCBackend(network: net, vocab: vocab)
        let all = try await run(backend, speech(bursts: 6, gap: 0.5), speed: 2)
        XCTAssertEqual(finalWords(all), Array(repeating: "नमस्ते", count: 6))
        XCTAssertGreaterThan(net.calls, 2, "decoded more than once, while the audio was still coming in")
        XCTAssertFalse(all.filter { !$0.isFinal }.isEmpty, "open words were shown before they settled")
    }

    func testALongMonologueLosesAndDoublesNothingAndStaysInTheWindow() async throws {
        let net = OnsetNetwork(window: 1_000)   // a 10 s encoder: forced commits come sooner
        let backend = FastConformerCTCBackend(network: net, vocab: vocab)
        let all = try await run(backend, speech(bursts: 32, gap: 0.3), speed: 2)   // 17.6 s, no pause over 0.3 s
        XCTAssertEqual(finalWords(all).count, 32)
        XCTAssertLessThanOrEqual(net.largest, 1_000)
    }

    func testAFailingModelEndsCleanlyWithNoWords() async throws {
        let net = OnsetNetwork()
        net.failing = true
        let backend = FastConformerCTCBackend(network: net, vocab: vocab)
        let all = try await run(backend, speech(bursts: 3, gap: 0.5), speed: 4)
        XCTAssertTrue(finalWords(all).isEmpty)
    }

    func testSilenceCostsNoDecodes() async throws {
        let net = OnsetNetwork()
        let backend = FastConformerCTCBackend(network: net, vocab: vocab)
        let all = try await run(backend, [Float](repeating: 0, count: 48_000), speed: 2)
        XCTAssertTrue(all.isEmpty)
        XCTAssertLessThanOrEqual(net.calls, 1, "at most the final decode at finish")
    }

    func testFinishTwiceAndCancelAfterFinishAreHarmless() async throws {
        let backend = FastConformerCTCBackend(network: OnsetNetwork(), vocab: vocab)
        _ = try await run(backend, speech(bursts: 2, gap: 0.5), speed: 4)
        await backend.finish()
        await backend.cancel()
    }

    func testTheWindowStaysUnderTheEncoders() {
        let thirty = FastConformerCTCBackend.config(window: 3_000)
        XCTAssertEqual(thirty.maxWindow, TailCommitter.Config().maxWindow, "a 30 s encoder keeps Parakeet's 14.5 s")
        let ten = FastConformerCTCBackend.config(window: 1_000)
        XCTAssertEqual(ten.maxWindow, 9.5, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(ten.maxUncommitted + ten.forceKeep, ten.maxWindow)
    }

    func testStartBeforePrepareFailsAndAMissingPackSaysSo() async {
        let backend = FastConformerCTCBackend(modelURL: URL(fileURLWithPath: "/nonexistent"))
        do { _ = try await backend.start(); XCTFail("started without a model") } catch {}
        do { try await backend.prepare(); XCTFail("prepared a missing model") } catch let e as SpeechModelError {
            if case .modelMissing = e {} else { XCTFail("\(e)") }
        } catch { XCTFail("\(error)") }
    }

    func testAFolderWithoutTheModelOrVocabFailsToLoad() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertThrowsError(try CoreMLFastConformerCTC(folder: dir))
        try "<blk> 0\n".write(to: dir.appendingPathComponent("vocab.txt"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try CoreMLFastConformerCTC(folder: dir))
    }
}
