import XCTest
@testable import CaptionCore

/// #394: a sound never cuts a sentence, and is never lost.
final class SoundLabelTimingTests: XCTestCase {
    private var s = CaptionStream()
    private var shown: [String] { s.lines.map(\.text) }
    private func at(_ s: Double) -> Date { Date(timeIntervalSinceReferenceDate: s) }

    override func setUp() { s = CaptionStream() }

    private func say(_ text: String, _ a: Double, _ b: Double, final: Bool = false, speaker: Int? = 0, lane: FaceToFaceHalf? = nil) {
        s.apply(text: text, isFinal: final, speaker: speaker, range: a...b, lane: lane, at: at(b))
    }

    func testInAQuietRoomItShowsAtOnce() {
        s.hearSound(.doorbell, at: at(1))
        XCTAssertEqual(shown, ["[Doorbell]"])
    }

    func testMidSentenceItWaitsAndTheSentenceStaysWhole() {
        say("Did you want more", 0, 2)
        s.hearSound(.dogBarking, at: at(2.1))
        XCTAssertTrue(s.hasWaitingSounds)
        XCTAssertEqual(shown, ["Did you want more"])
        say("Did you want more coffee?", 0, 3, final: true)
        s.settleSounds(at: at(3.5))
        XCTAssertEqual(shown, ["Did you want more coffee?"], "too soon to call it a pause")
        s.settleSounds(at: at(5.1))
        XCTAssertEqual(shown, ["Did you want more coffee?", "[Dog barking]"])
        XCTAssertFalse(s.hasWaitingSounds)
    }

    /// Between two finished pieces of one sentence nothing is open, but the person is still talking.
    func testBetweenTwoPiecesOfASentenceItStillWaits() {
        say("Did you want more", 0, 2, final: true)
        s.hearSound(.knock, at: at(2.2))
        say("coffee, or tea", 2.2, 3, final: true)
        XCTAssertEqual(shown, ["Did you want more coffee, or tea"])
    }

    func testItGoesBetweenTwoSpeakers() {
        say("Are you all right for now?", 0, 2, final: true)
        s.hearSound(.dogBarking, at: at(2.1))
        say("Who's at", 2.3, 3, speaker: 1)
        XCTAssertEqual(shown, ["Are you all right for now?", "[Dog barking]", "Who's at"])
        say("Who's at the door?", 2.3, 4, final: true, speaker: 1)
        XCTAssertEqual(shown, ["Are you all right for now?", "[Dog barking]", "Who's at the door?"])
    }

    func testItGoesAtAPauseInOneVoice() {
        say("First thing.", 0, 2, final: true)
        s.hearSound(.laughter, at: at(2.5))
        say("Second thing", 3.5, 5)
        XCTAssertEqual(shown, ["First thing.", "[Laughter]", "Second thing"])
    }

    func testAfterFiveSecondsTheEndOfASentenceIsEnough() {
        say("I went to the shop.", 0, 2, final: true)
        s.hearSound(.music, at: at(2.1))
        say("Then I", 2.2, 3)
        s.settleSounds(at: at(4))
        XCTAssertEqual(shown, ["I went to the shop. Then I"], "not yet: a real pause may come")
        say("Then I came home and", 2.2, 7)
        s.settleSounds(at: at(7.2))
        XCTAssertEqual(shown, ["I went to the shop.", "[Music]", "Then I came home and"])
        say("Then I came home and slept.", 2.2, 8, final: true)
        XCTAssertEqual(shown, ["I went to the shop.", "[Music]", "Then I came home and slept."], "nothing said twice")
        XCTAssertEqual(s.lines.map(\.speaker), [0, nil, 0])
    }

    func testATitleOrInitialIsNotTheEndOfASentence() {
        say("I saw Dr.", 0, 2, final: true)
        s.hearSound(.knock, at: at(2))
        say("Smith and he", 2, 7.5)
        s.settleSounds(at: at(7.5))
        XCTAssertEqual(shown, ["I saw Dr. Smith and he"])
    }

    /// Someone who never pauses can't hide a doorbell.
    func testATalkerWhoNeverPausesCantHideItPastTheCap() {
        say("and then we went", 0, 1, final: true)
        s.hearSound(.doorbell, at: at(1))
        for i in 1..<24 {
            say("and on", Double(i) * 0.5, Double(i) * 0.5 + 0.5, final: true)
            s.settleSounds(at: at(Double(i) * 0.5 + 0.5))
        }
        XCTAssertEqual(s.lines.filter(\.isSoundLabel).count, 1)
        XCTAssertFalse(s.hasWaitingSounds)
        let words = s.lines.filter { !$0.isSoundLabel }.map(\.text).joined(separator: " ")
        XCTAssertEqual(words, "and then we went" + String(repeating: " and on", count: 23))
    }

    func testAtTheCapWordsStillBeingRevisedAreNeverSaidTwice() {
        say("One long sentence with", 0, 1)
        let id = s.lines[0].id
        s.hearSound(.doorbell, at: at(1))
        say("One long sentence with no end", 0, 12)
        s.settleSounds(at: at(12))
        XCTAssertEqual(shown, ["[Doorbell]", "One long sentence with no end"])
        say("One long sentence with no end at all.", 0, 13, final: true)
        XCTAssertEqual(shown, ["[Doorbell]", "One long sentence with no end at all."])
        XCTAssertEqual(s.lines[1].id, id)
    }

    func testStopNewAndSaveNeverLoseIt() {
        say("Bye", 0, 1, final: true)
        s.hearSound(.knock, at: at(1.1))
        s.releaseSounds()
        XCTAssertEqual(shown, ["Bye", "[Knocking]"])
        s.releaseSounds()
        XCTAssertEqual(shown.count, 2, "only once")
    }

    func testResumingAfterAPauseReleasesItBeforeTheNewWords() {
        say("Bye", 0, 1, final: true)
        s.hearSound(.knock, at: at(1.1))
        s.breakLine()
        say("Hello again", 0, 1)
        XCTAssertEqual(shown, ["Bye", "[Knocking]", "Hello again"])
    }

    func testAStopWaitsTooAndStaysBehindItsStart() {
        say("Listen to me for a moment", 0, 1)
        s.hearSound(.music, at: at(1)); s.hearSound(.musicStops, at: at(2)); s.hearSound(.knock, at: at(2.5))
        s.settleSounds(at: at(2.6))
        XCTAssertEqual(shown, ["Listen to me for a moment"])
        say("Listen to me for a moment.", 0, 3, final: true)
        s.settleSounds(at: at(5.1))
        XCTAssertEqual(shown, ["Listen to me for a moment.", "[Music]", "[Music stops]", "[Knocking]"])
    }

    func testAClockSetBackDoesNotHoldASoundForever() {
        say("talking", 0, 100, final: true)
        s.hearSound(.knock, at: at(100))
        s.settleSounds(at: at(5))
        s.settleSounds(at: at(16))
        XCTAssertEqual(shown, ["talking", "[Knocking]"])
    }

    func testSettlingWithNothingWaitingChangesNothing() {
        say("talking", 0, 1)
        let before = s.lines
        s.settleSounds(at: at(60)); s.releaseSounds()
        XCTAssertEqual(s.lines, before)
    }

    // MARK: Face to face: two engines writing at once

    func testFaceToFaceNeitherHalfsSentenceIsCut() {
        say("Where is the", 0, 2, lane: .owner)
        say("Où est", 0, 2, speaker: 1, lane: .partner)
        s.hearSound(.dogBarking, at: at(2))
        say("Where is the station?", 0, 3, final: true, lane: .owner)
        say("It's close", 4.5, 5, lane: .owner)
        XCTAssertFalse(s.lines.contains(where: \.isSoundLabel), "the other half is still mid-sentence")
        say("Où est la gare ?", 0, 5, final: true, speaker: 1, lane: .partner)
        say("It's close by.", 4.5, 5.5, final: true, lane: .owner)
        s.settleSounds(at: at(8))
        XCTAssertEqual(shown, ["Where is the station?", "Où est la gare ?", "It's close by.", "[Dog barking]"])
    }

    func testFaceToFaceAtTheCapNothingIsSaidTwiceOrLost() {
        say("one two", 0, 1, lane: .owner); say("un deux", 0, 1, speaker: 1, lane: .partner)
        s.hearSound(.music, at: at(1))
        say("one two three", 0, 11.2, lane: .owner); say("un deux trois", 0, 11.2, speaker: 1, lane: .partner)
        s.settleSounds(at: at(11.2))
        say("one two three four", 0, 12, final: true, lane: .owner); say("un deux trois quatre", 0, 12, final: true, speaker: 1, lane: .partner)
        XCTAssertEqual(shown, ["[Music]", "one two three four", "un deux trois quatre"])
    }

    // MARK: Random sessions

    /// Whatever the order of words and sounds: every word once and in order, every sound once and in order.
    func testRandomSessionsLoseAndRepeatNothing() {
        var rng = SplitMix(seed: 394)
        for _ in 0..<300 {
            s = CaptionStream()
            var clock = 0.0, spoken: [String] = [], heard: [SoundLabelKind] = [], n = 0
            func hear() { let k = SoundLabelKind.allCases.randomElement(using: &rng)!; heard.append(k); s.hearSound(k, at: at(clock)) }
            for _ in 0..<30 {
                switch Int.random(in: 0..<4, using: &rng) {
                case 0: hear()
                case 1: clock += rng.double(in: 0...3); s.settleSounds(at: at(clock))
                default:
                    let start = clock, words = (0..<Int.random(in: 1...4, using: &rng)).map { i in "w\(n + i)" + (Bool.random(using: &rng) ? "." : "") }
                    n += words.count
                    for k in 1...words.count {
                        clock += rng.double(in: 0.2...4)
                        say(words.prefix(k).joined(separator: " "), start, clock, final: k == words.count)
                        if Bool.random(using: &rng) { s.settleSounds(at: at(clock)) }
                        if Int.random(in: 0..<4, using: &rng) == 0 { hear() }
                    }
                    spoken += words
                }
            }
            s.releaseSounds()
            XCTAssertEqual(s.lines.filter { !$0.isSoundLabel }.flatMap { $0.text.split(separator: " ").map(String.init) }, spoken)
            XCTAssertEqual(s.lines.compactMap(\.soundLabel), heard)
            XCTAssertEqual(Set(s.lines.map(\.id)).count, s.lines.count)
        }
    }
}
