import Foundation
import XCTest
@testable import CaptionCore

/// Seal's own Sortformer host (#340) against the Python port, which is the Android reference
/// (`scripts/engine-eval/speaker_onnx/swift_fixture.py` writes the fixture).
final class SortformerHostTests: XCTestCase {
    private struct Fixture: Decodable {
        struct Signal: Decodable { let seconds: Int; let feed_samples: Int }
        struct Fake: Decodable { let calls: Int; let segments: [[Int]]; let spkcache_rows: Int; let fifo_rows: Int }
        let signal: Signal
        let mel: [String: [Float]]
        let fake: Fake
    }

    private func fixture() throws -> Fixture {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "sortformer-host-parity", withExtension: "json",
                                                  subdirectory: "Fixtures"))
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    /// Same signal as `swift_fixture.signal`, computed in Double then rounded to Float as numpy does.
    private func signal(seconds: Int) -> [Float] {
        (0..<(seconds * 16000)).map { n in
            let tone = 0.3 * sin(2 * Double.pi * 440 * Double(n) / 16000) * Double((n / 8000) % 2)
            let noise = 0.01 * (Double((n * 7919) % 1000) / 1000 - 0.5)
            return Float(tone + noise)
        }
    }

    /// `swift_fixture.FakeStep`: outputs that are exact in Float, so the host's logic must match Python's to the frame.
    private final class FakeStep: SortformerStep {
        let config: SortformerStreamConfig
        var calls = 0
        init(_ config: SortformerStreamConfig) { self.config = config }

        func run(chunk: [Float], chunkFrames: Int, spkcache: [Float], spkcacheFrames: Int,
                 fifo: [Float], fifoFrames: Int) throws -> SortformerStepOutput {
            let d = config.embDim, s = config.numSpeakers, t = chunkFrames / config.subsampling
            var embs = [Float](repeating: 0, count: t * d)
            for r in 0..<t { for k in 0..<d { embs[r * d + k] = Float((calls * 13 + r * 7 + k * 3) % 97) / 97 } }
            calls += 1
            let rows = Array(spkcache.prefix(spkcacheFrames * d)) + Array(fifo.prefix(fifoFrames * d)) + embs
            let n = rows.count / d
            var preds = [Float](repeating: 0, count: n * s)
            for r in 0..<n {
                for j in 0..<s {
                    let k = Int((rows[r * d + j] * 97 + 0.5).rounded(.down))
                    preds[r * s + j] = (Float((k * 5 + j) % 16) + 0.5) / 16
                }
            }
            return SortformerStepOutput(predictions: preds, embeddings: embs, embeddingFrames: t)
        }
    }

    func testMelFramesMatchThePythonPort() throws {
        let f = try fixture()
        let x = signal(seconds: f.signal.seconds)
        let frames = SortformerMel().batch(x)
        XCTAssertFalse(f.mel.isEmpty)
        for (key, want) in f.mel {
            let j = try XCTUnwrap(Int(key))
            let got = Array(frames[(j * 128)..<((j + 1) * 128)])
            let worst = zip(got, want).map { abs($0 - $1) }.max() ?? .infinity
            XCTAssertLessThan(worst, 2e-3, "mel frame \(j) differs from numpy by \(worst)")
        }
    }

    func testStreamingMelDoesNotDependOnHowAudioIsBatched() {
        let x = signal(seconds: 3)
        var a = SortformerMelStream(), b = SortformerMelStream()
        a.append(x)
        var i = 0, sizes = [1, 7, 399, 1365, 160, 4000], k = 0
        while i < x.count { let n = min(sizes[k % sizes.count], x.count - i); b.append(Array(x[i..<(i + n)])); i += n; k += 1 }
        XCTAssertEqual(a.framesAvailable, b.framesAvailable)
        XCTAssertEqual(a.framesAvailable, SortformerMelStream.availableFrames(received: x.count))
        XCTAssertEqual(a.frames(from: 0, to: a.framesAvailable), b.frames(from: 0, to: b.framesAvailable))
    }

    func testStreamingMelMatchesTheBatchMelOnCoveredFrames() {
        let x = signal(seconds: 2)
        var s = SortformerMelStream()
        s.append(x)
        let batch = SortformerMel().batch(x)
        let n = s.framesAvailable * 128
        let worst = zip(s.frames(from: 0, to: s.framesAvailable), batch.prefix(n)).map { abs($0 - $1) }.max() ?? 1
        XCTAssertLessThan(worst, 1e-4)
    }

    func testTheWholeStreamingPathMatchesThePythonPortFrameForFrame() throws {
        let f = try fixture()
        let config = SortformerStreamConfig.fastV2_1
        let step = FakeStep(config)
        let host = SortformerStream(step: step, config: config)
        let x = signal(seconds: f.signal.seconds)
        var i = 0
        while i < x.count { try host.feed(Array(x[i..<min(i + f.signal.feed_samples, x.count)])); i += f.signal.feed_samples }
        XCTAssertEqual(step.calls, f.fake.calls)
        XCTAssertEqual(host.spkcacheFrames, f.fake.spkcache_rows, "speaker cache never compressed or compressed wrong")
        XCTAssertEqual(host.fifoFrames, f.fake.fifo_rows)
        let got = host.frameSegments.map { [$0.speaker, $0.startFrame, $0.endFrame] }
        XCTAssertEqual(got, f.fake.segments)
    }

    func testAChangedPredictionChangesTheSegments() throws {
        // The parity test must be able to fail: one flipped speaker probability changes what the host reports.
        final class Flipped: SortformerStep {
            let inner: FakeStep
            init(_ inner: FakeStep) { self.inner = inner }
            func run(chunk: [Float], chunkFrames: Int, spkcache: [Float], spkcacheFrames: Int,
                     fifo: [Float], fifoFrames: Int) throws -> SortformerStepOutput {
                let o = try inner.run(chunk: chunk, chunkFrames: chunkFrames, spkcache: spkcache,
                                      spkcacheFrames: spkcacheFrames, fifo: fifo, fifoFrames: fifoFrames)
                guard inner.calls == 3 else { return o }
                var p = o.predictions
                let row = (spkcacheFrames + fifoFrames + 1) * 4
                p[row] = p[row] > 0.5 ? 0.0 : 1.0
                return SortformerStepOutput(predictions: p, embeddings: o.embeddings, embeddingFrames: o.embeddingFrames)
            }
        }
        let f = try fixture()
        let config = SortformerStreamConfig.fastV2_1
        let host = SortformerStream(step: Flipped(FakeStep(config)), config: config)
        let x = signal(seconds: f.signal.seconds)
        var i = 0
        while i < x.count { try host.feed(Array(x[i..<min(i + f.signal.feed_samples, x.count)])); i += f.signal.feed_samples }
        XCTAssertNotEqual(host.frameSegments.map { [$0.speaker, $0.startFrame, $0.endFrame] }, f.fake.segments)
    }

    func testAStepThatReturnsTooFewPredictionsThrowsInsteadOfReadingPastTheEnd() {
        final class Short: SortformerStep {
            func run(chunk: [Float], chunkFrames: Int, spkcache: [Float], spkcacheFrames: Int,
                     fifo: [Float], fifoFrames: Int) throws -> SortformerStepOutput {
                SortformerStepOutput(predictions: [Float](repeating: 0.9, count: 8), embeddings: [Float](repeating: 0, count: 13 * 512),
                                     embeddingFrames: 13)
            }
        }
        let host = SortformerStream(step: Short(), config: .fastV2_1)
        XCTAssertThrowsError(try host.feed(signal(seconds: 2)))
    }

    func testNoAudioMeansNoModelCallsAndNoSegments() throws {
        let step = FakeStep(.fastV2_1)
        let host = SortformerStream(step: step, config: .fastV2_1)
        try host.feed([])
        try host.feed([Float](repeating: 0, count: 100))
        XCTAssertEqual(step.calls, 0)
        XCTAssertTrue(host.segments.isEmpty)
    }

    func testTheConfigClampsTheCacheUpdatePeriodAsFluidAudioDid() {
        XCTAssertEqual(SortformerStreamConfig(spkcacheUpdatePeriod: 500).spkcacheUpdatePeriod, 46)
        XCTAssertEqual(SortformerStreamConfig(spkcacheUpdatePeriod: 1).spkcacheUpdatePeriod, 6)
        XCTAssertEqual(SortformerStreamConfig.fastV2_1.chunkMelFrames, 112)
    }
}
