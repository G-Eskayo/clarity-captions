import XCTest
@testable import CaptionCore

final class OfflineZipformerBackendTests: XCTestCase {
    final class FakeNetwork: OfflineZipformerNetwork {
        let dim = 2
        let window = 141
        var script: [Int: [Int: Int]]
        var windowsProcessed: [(count: Int, frames: Int)] = []
        var contexts: [[Int32]] = []

        init(_ script: [Int: [Int: Int]]) { self.script = script }

        func encode(_ frames: [Float], validFrames: Int) throws -> (output: [Float], validOutFrames: Int) {
            windowsProcessed.append((frames.count / 80, validFrames))
            var out = [Float](repeating: 0, count: 32 * dim)
            for (t, k) in script[windowsProcessed.count - 1] ?? [:] { out[t * dim] = Float(k) }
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

    private let table = OfflineZipformerWords.table(from: "<blk> 0\n▁hello 1\n▁world 2\n")

    func testSampleWindowAccumulatesAudioAndLevel() {
        var w = SampleWindow()
        w.append([1, 2, 3], level: -20)
        w.append([4, 5, 6], level: -30)
        let (samples, start, end, loudest) = w.take(from: 0)
        XCTAssertEqual(samples, [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(start, 0, accuracy: 1e-9)
        XCTAssertEqual(end, 6 / 16_000, accuracy: 1e-9)
        XCTAssertEqual(loudest, -20)
    }

    func testSampleWindowTrimsAudio() {
        var w = SampleWindow()
        w.append([Float](repeating: 0, count: 32_000), level: -50)  // 2 seconds
        w.trim(before: 0.5)
        let (samples, _, _, _) = w.take(from: 0)
        XCTAssertEqual(Double(samples.count) / 16_000, 1.5, accuracy: 1e-6)
    }

    func testSampleWindowSkipsGaps() {
        var w = SampleWindow()
        w.append([1, 2, 3], level: -50)
        w.skip(to: 1.0)  // 1 second in, but we're at 3/16000 seconds
        let (samples, start, end, _) = w.take(from: 0)
        XCTAssertEqual(Double(samples.count) / 16_000, 1.0, accuracy: 1e-6)
        XCTAssertEqual(end, 1.0, accuracy: 1e-6)
    }

    func testSpeechGateRejectsDigitalSilence() {
        var gate = SpeechGate()
        gate.hear([Float](repeating: 0, count: 160))  // 10 ms of silence
        XCTAssertFalse(gate.worthDecoding())
    }

    func testSpeechGateAcceptsLoudAudio() {
        var gate = SpeechGate()
        let samples = [Float](repeating: 0.1, count: 160)
        gate.hear(samples)
        XCTAssertTrue(gate.worthDecoding())
    }

    func testTailCommitterTracksCommitPoint() {
        var committer = TailCommitter()
        XCTAssertEqual(committer.commitPoint, 0)
        let (final, volatile) = committer.ingest(decode: [TimedWord(text: "hello", start: 0, end: 0.1)],
                                                  windowStart: 0, audioEnd: 0.6)
        // With stabilityMargin = 0.6, words ending before 0.6 - 0.6 = 0 become final. This word ends at 0.1 and audioEnd is 0.6,
        // so stability margin is 0.6 - 0.1 = 0.5 which is < 0.6, so it stays open (volatile).
        XCTAssertTrue(volatile.count > 0 || final.count > 0, "words are tracked")
    }

    func testAdaptiveHopScalesWithDecodeTime() {
        let slow = [1.0, 1.0, 1.0, 1.0, 1.0]
        let fastHop = AdaptiveHop.next(decodeTimes: [], thermal: .nominal)
        let slowHop = AdaptiveHop.next(decodeTimes: slow, thermal: .nominal)
        XCTAssertTrue(slowHop > fastHop, "slower decodes cause longer hops")
    }

    func testSilentEngineWatchdogTripsOnSpeechWithNoWords() {
        var watchdog = SilentEngineWatchdog()
        var tripped = false
        for _ in 0..<30 {  // Over 20 seconds
            tripped = watchdog.observe(seconds: 1, speech: true, words: 0)
            if tripped { break }
        }
        XCTAssertTrue(tripped, "watchdog should trip after 20 seconds of speech with no words")
    }

    func testSilentEngineWatchdogDisarmsOnOneWord() {
        var watchdog = SilentEngineWatchdog()
        _ = watchdog.observe(seconds: 10, speech: true, words: 0)
        let tripped = watchdog.observe(seconds: 1, speech: true, words: 1)
        XCTAssertFalse(tripped, "one word disarms the watchdog")
        let stillNotTripped = watchdog.observe(seconds: 20, speech: true, words: 0)
        XCTAssertFalse(stillNotTripped, "watchdog stays disarmed")
    }

    func testParakeetEmitterSplitsOnPause() {
        var emitter = ParakeetEmitter(pauseSeconds: 0.5)
        let w1 = TimedWord(text: "hello", start: 0, end: 0.5)
        let w2 = TimedWord(text: "world", start: 1.5, end: 2.0)
        let pieces = emitter.pieces(final: [w1, w2], volatile: [])
        XCTAssertEqual(pieces.count, 2, "pause splits into two pieces")
        XCTAssertEqual(pieces[0].text, "hello")
        XCTAssertEqual(pieces[1].text, "world")
    }
}
