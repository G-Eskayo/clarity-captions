import XCTest
@testable import CaptionCore

final class SpeechGateTests: XCTestCase {
    /// 100 ms of noise at `db` dBFS.
    private func noise(_ db: Double) -> [Float] {
        let a = Float(pow(10, db / 20))
        return (0..<1600).map { $0 % 2 == 0 ? a : -a }
    }

    /// Feeds `levels` (one per 100 ms) and asks every 500 ms, like the decode loop. Returns the answers.
    private func ask(_ levels: [Double], _ gate: inout SpeechGate) -> [Bool] {
        var out: [Bool] = []
        for (i, l) in levels.enumerated() {
            gate.hear(noise(l))
            if i % 5 == 4 { out.append(gate.worthDecoding()) }
        }
        return out
    }

    func testASoftVoiceIsDecodedEvenFarBelowTheOldLine() {
        // Syllables around -58 dBFS with dips, pauses at the room's -72.
        var gate = SpeechGate()
        let speech = (0..<60).map { [-58.0, -61, -66, -59, -72][$0 % 5] }
        XCTAssertFalse(ask(speech, &gate).contains(false))
    }

    func testASoftFirstWordIsNotLost() {
        var gate = SpeechGate()
        XCTAssertEqual(ask(Array(repeating: -57, count: 5), &gate), [true])
    }

    func testASteadyRoomCostsNothingOnceKnown() {
        var gate = SpeechGate()
        let room = (0..<600).map { -60.0 + Double($0 % 4) }     // a fan: 3 dB of wobble for a minute
        XCTAssertFalse(ask(room, &gate).dropFirst(4).contains(true))
    }

    func testASoftVoiceInThatRoomIsHeard() {
        var gate = SpeechGate()
        _ = ask(Array(repeating: -68, count: 300), &gate)
        XCTAssertEqual(ask([-68, -56, -57, -60, -66], &gate), [true])
        XCTAssertEqual(ask(Array(repeating: -68, count: 5), &gate), [false])
    }

    func testSilenceAndAMutedMicAreNeverDecoded() {
        var gate = SpeechGate()
        for _ in 0..<50 { gate.hear([Float](repeating: 0, count: 1600)) }
        XCTAssertFalse(gate.worthDecoding())
        XCTAssertFalse(gate.worthDecoding(), "nothing new heard")
        // Unmuting into a steady hum must not read as speech because of the digital silence before it.
        _ = ask(Array(repeating: -60, count: 10), &gate)
        XCTAssertFalse(ask(Array(repeating: -60, count: 50), &gate).contains(true))
    }

    func testLoudAudioAlwaysCountsAndARoomThatGotLouderIsRelearned() {
        var gate = SpeechGate()
        XCTAssertFalse(ask(Array(repeating: -30, count: 100), &gate).contains(false))
        var other = SpeechGate()
        _ = ask(Array(repeating: -70, count: 100), &other)
        let louder = ask(Array(repeating: -55, count: 300), &other)     // the heating comes on
        XCTAssertEqual(louder.last, false)
    }

    func testEmptyBuffersAreHarmless() {
        var gate = SpeechGate()
        gate.hear([])
        XCTAssertFalse(gate.worthDecoding())
    }
}
