import XCTest
@testable import CaptionCore
import SoundAnalysis

final class SoundLabelTests: XCTestCase {
    private let sounds = SoundLabelKind.allCases.filter { !$0.isStop }

    // MARK: - Names

    /// #370: the app matched "doorbell", a name Apple's classifier never produces, so a doorbell was never captioned.
    /// Ask the real classifier, not a list typed in a test, for every name we match.
    func testEveryNameWeMatchIsOneTheClassifierProduces() throws {
        let known = Set(try SNClassifySoundRequest(classifierIdentifier: .version1).knownClassifications)
        XCTAssertEqual(sounds.count, 13)
        for kind in sounds {
            XCTAssertEqual(kind.classifierIdentifiers.filter { !known.contains($0) }, [], "\(kind)")
        }
    }

    func testNoNameBelongsToTwoSounds() {
        let names = SoundLabelKind.allCases.flatMap(\.classifierIdentifiers)
        XCTAssertEqual(names.count, Set(names).count)
    }

    func testNamesMapToTheirSound() {
        let expected: [String: SoundLabelKind] = [
            "laughter": .laughter, "applause": .applause, "door_bell": .doorbell, "telephone_bell_ringing": .phoneRinging, "knock": .knock,
            "music": .music, "thunder": .thunder, "dog_bark": .dogBarking, "baby_crying": .crying, "crying_sobbing": .crying,
            "glass_breaking": .glassBreaking, "water_tap_faucet": .runningWater, "cough": .coughing, "sneeze": .sneezing,
        ]
        for (name, kind) in expected { XCTAssertEqual(SoundLabelKind(classifierIdentifier: name), kind, name) }
    }

    func testUnknownAndMadeUpNamesMatchNothing() {
        for name in ["", "unknown_sound", "doorbell", "Music", "speech", "silence", "musicStops"] {
            XCTAssertNil(SoundLabelKind(classifierIdentifier: name), name)
        }
    }

    /// ADR 0016: Seal must never be someone's only alarm, and these were missed too often to show (#388).
    func testAlarmsSirensAndHornsAreNotCaptioned() {
        for name in ["smoke_detector", "siren", "police_siren", "ambulance_siren", "fire_engine_siren", "civil_defense_siren",
                     "emergency_vehicle", "car_horn", "alarm_clock"] {
            XCTAssertNil(SoundLabelKind(classifierIdentifier: name), name)
        }
    }

    // MARK: - What it says

    func testCaptions() {
        XCTAssertEqual(SoundLabelKind.allCases.map(SoundLabelFormatter.caption(for:)),
                       ["[Laughter]", "[Applause]", "[Doorbell]", "[Phone ringing]", "[Knocking]",
                        "[Music]", "[Thunder]", "[Dog barking]", "[Crying]", "[Glass breaking]", "[Running water]", "[Coughing]", "[Sneezing]",
                        "[Music stops]", "[Crying stops]", "[Running water stops]"])
    }

    func testVoiceOverSaysItIsASound() {
        XCTAssertEqual(SoundLabelKind.laughter.accessibilityText, "Laughter sound")
        XCTAssertEqual(SoundLabelKind.musicStops.accessibilityText, "Sound: Music stops")
        XCTAssertEqual(Set(SoundLabelKind.allCases.map(\.accessibilityText)).count, SoundLabelKind.allCases.count)
    }

    /// Written into the conversation file on the phone: a changed name would lose the sound when it is opened again.
    func testSavedNamesNeverChange() {
        XCTAssertEqual(SoundLabelKind.allCases.map(\.rawValue),
                       ["laughter", "applause", "doorbell", "phoneRinging", "knock",
                        "music", "thunder", "dogBarking", "crying", "glassBreaking", "runningWater", "coughing", "sneezing",
                        "musicStops", "cryingStops", "runningWaterStops"])
    }

    func testOnlySoundsThatGoOnHaveAStop() {
        XCTAssertEqual(sounds.filter { $0.stopLabel != nil }, [.music, .crying, .runningWater])
        XCTAssertEqual(sounds.compactMap(\.stopLabel), SoundLabelKind.allCases.filter(\.isStop), "every stop belongs to a sound")
    }

    // MARK: - When it says it

    /// Feeds one-sound windows 1.5 s apart, like the classifier's, and returns what was written and when.
    private func play(_ name: String, _ confidences: [Double]) -> [String] {
        var detector = SoundLabelDetector()
        return confidences.enumerated().flatMap { i, c in
            let t = 3 + Double(i) * 1.5
            return detector.heard([(name, c)], at: t).map { "\($0) \(t)" }
        }
    }
    private func loud(_ n: Int, _ c: Double = 0.9) -> [Double] { Array(repeating: c, count: n) }
    private func quiet(_ n: Int) -> [Double] { Array(repeating: 0, count: n) }

    func testThresholdIsInclusive() {
        XCTAssertEqual(play("laughter", [0.649]), [])
        XCTAssertEqual(play("laughter", [0.65]), ["laughter 3.0"])
    }

    func testAMinuteOfBarkingIsOneLine() {
        XCTAssertEqual(play("dog_bark", loud(40)), ["dogBarking 3.0"])
        XCTAssertEqual(play("dog_bark", (0..<60).map { $0 % 4 == 0 ? 0.9 : 0.5 }), ["dogBarking 3.0"])
    }

    /// Today's rule showed a lasting sound again every 3 s: applause filled the screen.
    func testLongApplauseIsOneLine() {
        XCTAssertEqual(play("applause", loud(20)), ["applause 3.0"])
    }

    func testSoundsWithNoStopLineNeverWriteOne() {
        for kind in sounds where kind.stopLabel == nil {
            let got = play(kind.classifierIdentifiers[0], loud(20) + quiet(100))
            XCTAssertEqual(got.count, 1, "\(kind)")
        }
    }

    func testMusicStartsAfterThreeWindowsAndStopsAfterNineQuietSeconds() {
        XCTAssertEqual(play("music", [0.9, 0.9] + quiet(40)), [], "not long enough to be music")
        XCTAssertEqual(play("music", loud(10) + quiet(40)), ["music 6.0", "musicStops 25.5"])
        XCTAssertEqual(play("music", (0..<30).map { $0 % 3 == 2 ? 0.1 : 0.9 }), [], "never three in a row")
    }

    func testABriefDipInMusicWritesNothing() {
        XCTAssertEqual(play("music", loud(5) + quiet(4) + loud(5) + quiet(4) + loud(5)), ["music 6.0"])
    }

    /// Talk over music hides it from the 0.65 bar for minutes, but a trace is left: it hasn't stopped.
    func testMusicUnderTalkHasNotStopped() {
        XCTAssertEqual(play("music", loud(5) + loud(200, 0.2)), ["music 6.0"])
        XCTAssertEqual(play("music", loud(5) + loud(200, 0.149)).last, "musicStops 18.0")
    }

    func testAStopIsNeverWrittenWithoutItsStart() {
        for name in ["music", "crying_sobbing", "water_tap_faucet"] {
            XCTAssertEqual(play(name, loud(20, 0.6) + quiet(40)), [], name)
        }
    }

    func testAShortCryHasNoStopLine() {
        XCTAssertEqual(play("baby_crying", loud(2) + quiet(40)), ["crying 3.0"])
    }

    func testStartAndStopTakeTurnsHoweverItFlickers() {
        var rng = SplitMix(seed: 394)
        for name in ["music", "crying_sobbing", "water_tap_faucet"] {
            for _ in 0..<200 {
                var c: [Double] = []
                while c.count < 200 { c += Array(repeating: Double(rng.next() % 100) / 100, count: Int(rng.next() % 15) + 1) }
                let got = play(name, c).map { $0.contains("Stops") }
                // A short cry may show again with no stop between; a stop always follows a start.
                XCTAssertNotEqual(got.first, true)
                XCTAssertFalse(zip(got, got.dropFirst()).contains { $0 && $1 }, "two stops in a row")
            }
        }
    }

    func testMusicStoppingAndStartingAgainSaysSo() {
        XCTAssertEqual(play("music", loud(5) + quiet(10) + loud(5)).map { $0.split(separator: " ")[0] }, ["music", "musicStops", "music"])
    }

    func testALastingSoundWithNoStopShowsAgainAfterItsQuietGap() {
        var d = SoundLabelDetector()
        XCTAssertEqual(d.heard([("dog", 0.9)], at: 3), [.dogBarking])
        XCTAssertEqual(d.heard([("dog", 0.9)], at: 32.9), [], "still the same dog")
        XCTAssertEqual(d.heard([("dog", 0.9)], at: 63), [.dogBarking], "30 s after it was last heard")
    }

    /// A visitor who rings, waits and rings again must not be missed because the first ring was shown.
    func testASecondDoorbellOrKnockIsNew() {
        for name in ["door_bell", "knock"] {
            var d = SoundLabelDetector()
            XCTAssertEqual(d.heard([(name, 0.9)], at: 3).count, 1)
            XCTAssertEqual(d.heard([(name, 0.9)], at: 4.5), [], "the same ring, in the next overlapping window")
            XCTAssertEqual(d.heard([(name, 0.9)], at: 10.5).count, 1, name)
        }
    }

    /// Two sounds taking turns used to clear each other's memory, so both repeated with no limit.
    func testAlternatingSoundsShowOnceEach() {
        var d = SoundLabelDetector(), got: [SoundLabelKind] = []
        for i in 0..<40 { got += d.heard([(i % 2 == 0 ? "dog" : "applause", 0.9)], at: Double(i) * 1.5) }
        XCTAssertEqual(got, [.dogBarking, .applause])
    }

    func testTwoSoundsInOneWindowBothShowAndTwoNamesOfOneShowOnce() {
        var d = SoundLabelDetector()
        XCTAssertEqual(Set(d.heard([("laughter", 0.7), ("applause", 0.8), ("speech", 0.99)], at: 3)), [.laughter, .applause])
        XCTAssertEqual(d.heard([("dog", 0.9), ("dog_bark", 0.9)], at: 4.5), [.dogBarking])
    }

    func testAClockThatRestartsNeverSilencesASoundOrInventsAStop() {
        var d = SoundLabelDetector()
        for i in 0..<5 { _ = d.heard([("water_tap_faucet", 0.9)], at: 500 + Double(i) * 1.5) }
        XCTAssertEqual(d.heard([], at: 3), [], "a new session doesn't know when the water stopped")
        XCTAssertEqual(d.heard([("water_tap_faucet", 0.9)], at: 4.5), [.runningWater])
    }

    func testANotANumberConfidenceIsIgnored() {
        XCTAssertEqual(play("knock", [.nan]), [])
    }

    // MARK: - The real classifier, fed as the app feeds it

    /// Every buffer used to be fed at frame position 0, so every window claimed to end at zero seconds and no rule about
    /// time could work. Scores were the same either way.
    func testTheLabelersClockFollowsTheAudio() throws {
        let labeler = SoundLabeler()
        try labeler.prepare()
        for _ in 0..<130 { labeler.feed([Float](repeating: 0, count: 1365)) }   // 11.1 s, in microphone-sized pieces
        labeler.finish()
        XCTAssertEqual(labeler.diagnostics, "sound: heard to 10.5s")
    }

    func testFinishTwiceAndFeedingAfterwardsAreSafe() async throws {
        let labeler = SoundLabeler()
        try labeler.prepare()
        let stream = labeler.stream()
        labeler.feed([]); labeler.feed([0.1])
        labeler.finish(); labeler.finish(); labeler.feed([Float](repeating: 0.1, count: 100_000))
        for await _ in stream { XCTFail("nothing was heard") }
    }
}
