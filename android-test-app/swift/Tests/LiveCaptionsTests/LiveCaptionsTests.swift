import CaptionCoreSlice
import LiveCaptions
import XCTest

/// The byte format JNI uses must carry every word exactly (any script, any length) and the boxed committer must
/// decide exactly what a plain TailCommitter decides.
final class LiveCaptionsTests: XCTestCase {
    func testWordsRoundTripInAnyScript() {
        let words = [TimedWord(text: "שָׁלוֹם", start: 0.1, end: 0.4), TimedWord(text: "Tiếng", start: 0.5, end: 0.9),
                     TimedWord(text: "👍𠜎", start: 1.0, end: 1.2), TimedWord(text: "a", start: 1.3, end: 1.4)]
        let (bytes, times) = WordCodec.encode(words)
        XCTAssertEqual(WordCodec.decode(bytes, times: times), words)
    }

    func testNoWordsIsEmptyNotOneEmptyWord() {
        let (bytes, times) = WordCodec.encode([])
        XCTAssertTrue(bytes.isEmpty)
        XCTAssertTrue(times.isEmpty)
        XCTAssertEqual(WordCodec.decode([], times: []), [])
    }

    func testMoreTimesThanWordsOrFewerNeverCrashes() {
        XCTAssertEqual(WordCodec.decode(Array("a\u{1F}b".utf8), times: [0, 1]), [TimedWord(text: "a", start: 0, end: 1)])
        XCTAssertEqual(WordCodec.decode(Array("a".utf8), times: [0, 1, 2, 3, 4]), [TimedWord(text: "a", start: 0, end: 1)])
        XCTAssertEqual(WordCodec.decode(Array("a".utf8), times: [0.5]), [])
    }

    func testResultSplitsFinalFromVolatile() {
        let final = [TimedWord(text: "one", start: 0, end: 0.3)]
        let open = [TimedWord(text: "two", start: 0.4, end: 0.6), TimedWord(text: "three", start: 0.7, end: 0.9)]
        let (bytes, times) = WordCodec.encodeResult(final: final, volatile: open)
        let back = WordCodec.decodeResult(bytes, times: times)
        XCTAssertEqual(back.final, final)
        XCTAssertEqual(back.volatile, open)
        let empty = WordCodec.encodeResult(final: [], volatile: [])
        XCTAssertEqual(empty.bytes, [0x1E])
        XCTAssertEqual(WordCodec.decodeResult(empty.bytes, times: empty.times).final, [])
    }

    func testBoxDecidesWhatTailCommitterDecides() {
        var plain = TailCommitter()
        let box = LiveCommitterBox()
        var rng: UInt64 = 7
        func unit() -> Double { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return Double(rng >> 40) / Double(1 << 24) }
        var audioEnd = 0.0
        for _ in 0..<400 {
            audioEnd += 0.5
            let start = plain.windowStart(audioEnd: audioEnd)
            XCTAssertEqual(box.windowStart(audioEnd: audioEnd), start)
            var words: [TimedWord] = []
            var t = 0.05 + 0.05 * unit()
            while t + 0.3 < audioEnd - start {
                words.append(TimedWord(text: ["we", "need", "the", "remote", "control", "שלום"][Int(unit() * 6) % 6], start: t, end: t + 0.25))
                t += 0.3 + (unit() < 0.1 ? 1.0 : 0.05)
            }
            let expected = plain.ingest(decode: words, windowStart: start, audioEnd: audioEnd)
            let got = box.ingest(decode: words, windowStart: start, audioEnd: audioEnd)
            XCTAssertEqual(got.final, expected.final)
            XCTAssertEqual(got.volatile, expected.volatile)
            XCTAssertEqual(box.isSettled, plain.isSettled)
        }
        let last = [TimedWord(text: "end", start: 0.1, end: 0.3)]
        XCTAssertEqual(box.finish(decode: last, windowStart: 199), plain.finish(decode: last, windowStart: 199))
    }

    func testAdaptiveHopIsTheSharedOne() {
        XCTAssertEqual(LiveCommitterBox.hop(decodeTimes: [], thermal: 0), AdaptiveHop.floor)
        XCTAssertEqual(LiveCommitterBox.hop(decodeTimes: [0.8, 0.8, 0.8], thermal: 0),
                       AdaptiveHop.next(decodeTimes: [0.8, 0.8, 0.8], thermal: .nominal))
        XCTAssertEqual(LiveCommitterBox.hop(decodeTimes: [0.8], thermal: 2), AdaptiveHop.next(decodeTimes: [0.8], thermal: .serious))
        // Out-of-range thermal values clamp instead of trapping.
        XCTAssertEqual(LiveCommitterBox.hop(decodeTimes: [0.8], thermal: 99), AdaptiveHop.next(decodeTimes: [0.8], thermal: .critical))
        XCTAssertEqual(LiveCommitterBox.hop(decodeTimes: [0.8], thermal: -5), AdaptiveHop.next(decodeTimes: [0.8], thermal: .nominal))
    }
}
