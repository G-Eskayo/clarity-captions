import AVFoundation
import XCTest
@testable import CaptionCore

/// A memory warning gives up speaker labels first, Apple's engine only on a further one, never silently (#284).
final class MemoryPressureLadderTests: XCTestCase {
    private func warn(_ l: inout MemoryPressureLadder, _ t: Double, labels: Bool, apple: Bool = true,
                      running: CaptionEngineChoice = .parakeet) -> MemoryPressureLadder.Decision {
        l.warning(at: t, running: running, appleAvailable: apple, labelsLoaded: labels)
    }

    func testLabelsThenApple() {
        var l = MemoryPressureLadder()
        XCTAssertEqual(warn(&l, 100, labels: true), .pauseLabels)
        XCTAssertEqual(warn(&l, 700, labels: false), .switchToApple)
    }

    func testWithLabelsAlreadyOffTheFirstWarningNeverSwitches() {
        var l = MemoryPressureLadder()
        XCTAssertEqual(warn(&l, 0, labels: false), .stay)
        XCTAssertEqual(warn(&l, 60, labels: false), .switchToApple)
    }

    func testTwoWarningsASecondApartWaitToSeeIfTheLabelsWereEnough() {
        var l = MemoryPressureLadder()
        XCTAssertEqual(warn(&l, 10, labels: true), .pauseLabels)
        XCTAssertEqual(warn(&l, 11, labels: false), .recheck(after: 2))
        XCTAssertEqual(warn(&l, 11.5, labels: false), .nothing, "one check is already on its way")
        l.eased()
        XCTAssertEqual(l.recheck(at: 13, running: .parakeet, appleAvailable: true, labelsLoaded: false), .nothing)
        // Pressure back later in the session: that is the second warning.
        XCTAssertEqual(warn(&l, 400, labels: false), .switchToApple)
    }

    func testStillShortAfterTheWaitSwitches() {
        var l = MemoryPressureLadder()
        _ = warn(&l, 10, labels: true)
        _ = warn(&l, 11, labels: false)
        XCTAssertEqual(l.recheck(at: 13, running: .parakeet, appleAvailable: true, labelsLoaded: false), .switchToApple)
    }

    func testOneWarningAloneNeverSwitchesHoweverLongItLasts() {
        var l = MemoryPressureLadder()
        _ = warn(&l, 10, labels: true)
        XCTAssertEqual(l.recheck(at: 1_000, running: .parakeet, appleAvailable: true, labelsLoaded: false), .nothing)
    }

    func testALanguageAppleCantCaptionStaysForever() {
        var l = MemoryPressureLadder()
        XCTAssertEqual(warn(&l, 0, labels: true, apple: false), .pauseLabels)
        for i in 1...50 { XCTAssertEqual(warn(&l, Double(i) * 10, labels: false, apple: false), .stay) }
    }

    func testOnAppleNothingHappensEvenForACheckAlreadyWaiting() {
        var l = MemoryPressureLadder()
        XCTAssertEqual(warn(&l, 0, labels: true, running: .apple), .nothing)
        _ = warn(&l, 1, labels: true)
        _ = warn(&l, 2, labels: false)
        XCTAssertEqual(l.recheck(at: 4, running: .apple, appleAvailable: true, labelsLoaded: false), .nothing)
    }

    func testTheSystemsNoticesBecomeTriggers() {
        XCTAssertEqual(MemoryPressureWatch.trigger(for: .critical), .memoryWarning)
        XCTAssertEqual(MemoryPressureWatch.trigger(for: .normal), .memoryEased)
        XCTAssertEqual(MemoryPressureWatch.trigger(for: [.critical, .normal]), .memoryWarning)
        #if os(macOS)
        XCTAssertNil(MemoryPressureWatch.trigger(for: .warning), "routine on a Mac (#380)")
        #endif
    }

    func testTheNoteShowsForEveryDowngradeAndOnlyThose() {
        XCTAssertNil(CaptionNote.current(fallback: nil, labelsPaused: false))
        XCTAssertNil(CaptionNote.current(fallback: .locale, labelsPaused: false), "Apple's is that language's best")
        XCTAssertNil(CaptionNote.current(fallback: .modelMissing, labelsPaused: false), "still downloading: Settings says so")
        XCTAssertEqual(CaptionNote.current(fallback: nil, labelsPaused: true), .namesPaused)
        for r: FallbackReason in [.loadFailed, .lowMemory, .repeatedFallbacks, .noWordsFromSpeech, .memoryWarning, .thermalCritical] {
            XCTAssertEqual(CaptionNote.current(fallback: r, labelsPaused: true), .backupEngine(r), "the bigger loss is the one named")
        }
    }

    func testTheReportListsEveryStepAndStaysBounded() throws {
        var r = ConversationRecorder(id: UUID())
        r.startPressed(at: Date(timeIntervalSince1970: 0), sinceLaunch: nil, launch: nil)
        XCTAssertEqual(r.entry(now: Date(timeIntervalSince1970: 1)).memorySteps, [])
        r.memoryStep(MemoryStep(action: .speakerLabelsPaused, atSeconds: 12.345))
        r.memoryStep(MemoryStep(action: .switchedToApple, atSeconds: 80))
        for _ in 0..<500 { r.memoryStep(MemoryStep(action: .stayed, atSeconds: 90)) }
        let back = try JSONDecoder().decode(ConversationRecorder.self, from: JSONEncoder().encode(r))
        let steps = try XCTUnwrap(back.entry(now: Date(timeIntervalSince1970: 1)).memorySteps)
        XCTAssertEqual(steps.count, 20)
        XCTAssertEqual(steps[0], MemoryStep(action: .speakerLabelsPaused, reason: "memoryWarning", atSeconds: 12.3))
        XCTAssertEqual(steps[1].action, .switchedToApple)
    }

    func testARecorderSavedBeforeMemoryStepsStillLoads() throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ConversationRecorder(id: UUID()))) as? [String: Any])
        XCTAssertNil(json["memorySteps"])
        XCTAssertNoThrow(try JSONDecoder().decode(ConversationRecorder.self, from: JSONSerialization.data(withJSONObject: json)))
    }
}

/// Lines while the labels are paused: nobody's words land under someone else's name.
final class PausedLabelLinesTests: XCTestCase {
    func testNewWordsNeverJoinANamedPersonsLine() {
        var s = CaptionStream()
        s.apply(text: "I was saying", isFinal: true, speaker: 0, range: 0...1)
        s.apply(text: "that the train", isFinal: false, speaker: 0, range: 1...2)
        s.pauseLabels()
        s.apply(text: "that the train left.", isFinal: true, speaker: nil, range: 1...2.4)
        XCTAssertEqual(s.lines.map(\.text), ["I was saying that the train left."], "words already on the line stay, once")
        XCTAssertEqual(s.lines[0].speaker, 0)
        s.apply(text: "Which train?", isFinal: false, speaker: nil, range: 2.5...3)
        s.apply(text: "Which train?", isFinal: true, speaker: nil, range: 2.5...3)
        XCTAssertEqual(s.lines.map(\.text), ["I was saying that the train left.", "Which train?"])
        XCTAssertNil(s.lines[1].speaker)
        XCTAssertTrue(s.offersLabel(s.lines[0]))
        XCTAssertFalse(s.offersLabel(s.lines[1]))
        s.apply(text: "The early one.", isFinal: true, speaker: nil, range: 3.2...4)
        XCTAssertEqual(s.lines.count, 2, "unnamed speech flows on as usual")
    }

    func testLabelsComeBackAtTheNextStartAndTheGapStaysUnlabelled() {
        var s = CaptionStream()
        s.apply(text: "One.", isFinal: true, speaker: 0, range: 0...1)
        s.pauseLabels(); s.pauseLabels()
        s.apply(text: "Two.", isFinal: true, speaker: nil, range: 1.1...2)
        s.breakLine(); s.resumeLabels(); s.resumeLabels()
        s.apply(text: "Three.", isFinal: true, speaker: 0, range: 0...1)
        XCTAssertEqual(s.lines.map { s.offersLabel($0) }, [true, false, true])
        XCTAssertEqual(SpeakerLabeling.state(for: s.lines[1], available: s.offersLabel(s.lines[1])), .none)
    }

    func testAPauseWithNothingSaidLeavesNoGap() {
        var s = CaptionStream()
        s.pauseLabels(); s.resumeLabels()
        s.apply(text: "Hello", isFinal: false, speaker: nil, range: 0...1)
        XCTAssertTrue(s.offersLabel(s.lines[0]))
    }

    /// A sound can split a line in two after the labels stop: the second half is still that person's.
    func testALineWhoseSpeakerIsKnownKeepsTheNameWhateverItsNumber() {
        var s = CaptionStream()
        s.apply(text: "I was saying", isFinal: true, speaker: 0, range: 0...1)
        s.apply(text: "that the train", isFinal: false, speaker: 0, range: 1...2)
        s.pauseLabels()
        s.insertSoundLabel(.laughter)
        s.apply(text: "that the train left.", isFinal: true, speaker: nil, range: 1...2.4)
        for line in s.lines where line.speaker != nil { XCTAssertTrue(s.offersLabel(line), line.text) }
        s.apply(text: "Mine.", isFinal: true, speaker: 1, range: 9...10)
        XCTAssertTrue(s.offersLabel(s.lines.last!))
    }

    func testWithoutAPauseAnUnplacedPieceStillJoinsAsBefore() {
        var s = CaptionStream()
        s.apply(text: "One", isFinal: true, speaker: 0, range: 0...1)
        s.apply(text: "two", isFinal: false, speaker: nil, range: 1.1...2)
        XCTAssertEqual(s.lines.count, 1)
    }
}

/// The engine carrying it out, with pretend recognizers and a pretend speaker model: no microphone, no Core ML.
final class MemoryPressureEngineTests: XCTestCase {
    private final class Source: AudioSource, @unchecked Sendable {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        private let lock = NSLock()
        private var sink: ((AVAudioPCMBuffer) -> Void)?
        func open() throws -> AVAudioFormat { format }
        func start(onBuffer: @escaping (AVAudioPCMBuffer) -> Void) throws { lock.withLock { sink = onBuffer } }
        func stop() { lock.withLock { sink = nil } }
        func play(seconds: Double) {
            let n = AVAudioFrameCount(seconds * 16_000)
            let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
            b.frameLength = n
            for i in 0..<Int(n) { b.floatChannelData![0][i] = 0.1 * sin(Float(i) * 0.2) }
            lock.withLock { sink }?(b)
        }
    }

    private final class Recognizer: SpeechRecognizerBackend, @unchecked Sendable {
        let name: String
        let choice: CaptionEngineChoice
        let analyzerFormat: AVAudioFormat?
        var onTrigger: (@Sendable (FallbackTrigger) -> Void)?
        private let lock = NSLock()
        private var out: AsyncThrowingStream<RecognizedPiece, Error>.Continuation?
        private var fed = 0
        var buffersFed: Int { lock.withLock { fed } }
        init(_ choice: CaptionEngineChoice, format: AVAudioFormat?) { self.choice = choice; name = "fake-\(choice)"; analyzerFormat = format }
        /// Stands in for Apple's speech service refusing (seen in the replay under real memory pressure), or being slow.
        var failsToPrepare = false, failsToStart = false
        var warmUp: Duration = .zero
        /// While true, prepare() doesn't finish: the test, not the machine's speed, decides how long the warm-up lasts.
        private var held = false
        var holdWarmUp: Bool { get { lock.withLock { held } } set { lock.withLock { held = newValue } } }
        struct Refused: Error {}
        func prepare() async throws {
            try await Task.sleep(for: warmUp)
            while holdWarmUp { try await Task.sleep(for: .milliseconds(5)) }
            if failsToPrepare { throw Refused() }
        }
        func start() async throws -> AsyncThrowingStream<RecognizedPiece, Error> {
            if failsToStart { throw Refused() }
            return AsyncThrowingStream { c in self.lock.withLock { self.out = c } }
        }
        func feed(buffer: AVAudioPCMBuffer) { lock.withLock { fed += 1 } }
        func feed(samples16k: [Float], level: Double) { lock.withLock { fed += 1 } }
        func skip(to seconds: Double) {}
        func settle() {}
        func finish() async { lock.withLock { out }?.finish() }
        func cancel() async { lock.withLock { out }?.finish() }
        func say(_ text: String) {
            lock.withLock { out }?.yield(RecognizedPiece(text: text, isFinal: true, words: [RecognizedWord(text: text, range: 0...1)]))
        }
    }

    private final class Step: SortformerStep {
        let d = SortformerStreamConfig.fastV2_1
        func run(chunk: [Float], chunkFrames: Int, spkcache: [Float], spkcacheFrames: Int, fifo: [Float], fifoFrames: Int) throws -> SortformerStepOutput {
            let t = chunkFrames / d.subsampling, n = spkcacheFrames + fifoFrames + t
            var preds = [Float](repeating: 0, count: n * d.numSpeakers)
            for r in 0..<n { preds[r * d.numSpeakers] = 0.99 }
            return SortformerStepOutput(predictions: preds, embeddings: [Float](repeating: 0.1, count: t * d.embDim), embeddingFrames: t)
        }
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var steps: [MemoryStep] = []
        private var count = 0
        func add(_ s: MemoryStep) { lock.withLock { steps.append(s) } }
        func fellBack() { lock.withLock { count += 1 } }
        var actions: [MemoryStep.Action] { lock.withLock { steps.map(\.action) } }
        var all: [MemoryStep] { lock.withLock { steps } }
        var fallbacks: Int { lock.withLock { count } }
    }

    private struct Rig {
        let engine: TranscriptionEngine, source: Source, seal: Recognizer, apple: Recognizer, log: Log
        let clock: Clock
    }
    private final class Clock: @unchecked Sendable { var now = 1_000.0 }

    private func rig(_ language: String = "en-US", labels: Bool = true, appleReady: Bool = true) async throws -> (Rig, Task<[CaptionUpdate], Error>) {
        let source = Source(), log = Log(), clock = Clock()
        let seal = Recognizer(.parakeet, format: nil), apple = Recognizer(.apple, format: source.format)
        let engine = TranscriptionEngine(locale: Locale(identifier: language), diarizerModelURL: labels ? URL(fileURLWithPath: "/none") : nil,
                                         audioSource: source)
        engine.makeSealBackend = { seal }
        engine.makeAppleBackend = { apple }
        engine.appleModelReady = { _ in appleReady }
        engine.uptime = { clock.now }
        engine.diarizer?.makeStep = { Step() }
        engine.onMemoryStep = { log.add($0) }
        engine.onFallback = { _ in log.fellBack() }
        let updates = try await engine.start()
        let reader = Task { () throws -> [CaptionUpdate] in
            var all: [CaptionUpdate] = []
            for try await u in updates { all.append(u) }
            return all
        }
        return (Rig(engine: engine, source: source, seal: seal, apple: apple, log: log, clock: clock), reader)
    }

    private func wait(_ what: String, until done: () -> Bool) async throws {
        for _ in 0..<500 { if done() { return }; try await Task.sleep(for: .milliseconds(10)) }
        XCTFail("never happened: \(what)")
    }

    func testOneWarningPausesLabelsFreesTheModelAndKeepsSealsEngine() async throws {
        let (r, reader) = try await rig()
        r.source.play(seconds: 3)
        let before = r.engine.diarizer!.holdsModel
        XCTAssertTrue(before)
        let said = r.engine.diarizer!.segments
        XCTAssertFalse(said.isEmpty)
        r.seal.onTrigger?(.memoryWarning)
        XCTAssertFalse(r.engine.diarizer!.holdsModel, "the model is let go, not just ignored")
        XCTAssertEqual(r.engine.note, .namesPaused)
        r.source.play(seconds: 2)
        XCTAssertEqual(r.engine.diarizer!.segments, said, "who spoke before is kept; audio after is ignored")
        XCTAssertNil(r.engine.diarizer!.lastError)
        r.seal.say("still here")
        XCTAssertEqual(r.engine.engineName, "fake-parakeet")
        XCTAssertNil(r.engine.fallbackReason)
        XCTAssertEqual(r.log.all, [MemoryStep(action: .speakerLabelsPaused, atSeconds: 3)])
        XCTAssertEqual(r.log.fallbacks, 0, "nothing counts toward the day on Apple")
        await r.engine.stop()
        let updates = try await reader.value
        XCTAssertEqual(updates.map(\.text), ["still here"])
    }

    func testASecondWarningSwitchesOnceAndCaptionsGoOn() async throws {
        let (r, reader) = try await rig()
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 60
        r.seal.say("before")
        r.seal.onTrigger?(.memoryWarning)
        r.seal.onTrigger?(.memoryWarning)
        try await wait("Apple takes over") { r.log.actions.last == .switchedToApple }
        r.source.play(seconds: 0.5)
        XCTAssertGreaterThan(r.apple.buffersFed, 0)
        r.apple.say("after")
        XCTAssertEqual(r.engine.note, .backupEngine(.memoryWarning))
        r.engine.handle(.memoryWarning)
        XCTAssertEqual(r.log.actions, [.speakerLabelsPaused, .switchedToApple])
        XCTAssertEqual(r.log.fallbacks, 1)
        await r.engine.stop()
        let texts = try await reader.value.map(\.text)
        XCTAssertEqual(texts, ["before", "after"])
    }

    func testTwoWarningsASecondApartWithMemoryFineAgainStayOnSeal() async throws {
        let (r, reader) = try await rig()
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 2.9
        r.seal.onTrigger?(.memoryWarning)
        r.seal.onTrigger?(.memoryEased)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(r.engine.engineName, "fake-parakeet")
        XCTAssertEqual(r.log.actions, [.speakerLabelsPaused])
        await r.engine.stop()
        _ = try await reader.value
    }

    func testTwoWarningsASecondApartStillShortSwitch() async throws {
        let (r, reader) = try await rig()
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 2.9
        r.seal.onTrigger?(.memoryWarning)
        try await wait("Apple takes over") { r.log.actions.last == .switchedToApple }
        XCTAssertEqual(r.log.actions, [.speakerLabelsPaused, .switchedToApple])
        await r.engine.stop()
        _ = try await reader.value
    }

    /// A phone call or Siri has the microphone: no audio arrives at all, before or after.
    func testAWarningWhileNoAudioArrivesStillStepsDownAndCarriesOn() async throws {
        let (r, reader) = try await rig()
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 60
        r.seal.onTrigger?(.memoryWarning)
        try await wait("Apple takes over") { r.log.actions.last == .switchedToApple }
        r.source.play(seconds: 0.5)
        XCTAssertGreaterThan(r.apple.buffersFed, 0, "captions go on when the microphone is back")
        await r.engine.stop()
        _ = try await reader.value
    }

    func testARussianOrHebrewSessionNeverLeavesSealsEngine() async throws {
        for language in ["ru-RU", "he-IL"] {
            let (r, reader) = try await rig(language)
            for _ in 0..<4 { r.seal.onTrigger?(.memoryWarning); r.clock.now += 60 }
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertEqual(r.engine.engineName, "fake-parakeet", language)
            XCTAssertEqual(r.log.actions, [.speakerLabelsPaused, .stayed, .stayed, .stayed])
            XCTAssertEqual(r.engine.note, .namesPaused)
            await r.engine.stop()
            _ = try await reader.value
        }
    }

    func testWithoutApplesModelOnThePhoneItStaysInsteadOfDownloading() async throws {
        let (r, reader) = try await rig(appleReady: false)
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 60
        r.seal.onTrigger?(.memoryWarning)
        try await wait("the step is noted") { r.log.actions.count == 2 }
        XCTAssertEqual(r.log.actions, [.speakerLabelsPaused, .stayed])
        XCTAssertEqual(r.engine.engineName, "fake-parakeet")
        await r.engine.stop()
        _ = try await reader.value
    }

    func testIfApplesEngineWontStartCaptionsGoOnWithSeals() async throws {
        for atStart in [false, true] {
            let (r, reader) = try await rig()
            r.apple.failsToPrepare = !atStart
            r.apple.failsToStart = atStart
            r.seal.onTrigger?(.memoryWarning)
            r.clock.now += 60
            r.seal.onTrigger?(.memoryWarning)
            try await wait("the step is noted") { r.log.actions.count == 2 }
            XCTAssertEqual(r.log.actions, [.speakerLabelsPaused, .stayed])
            XCTAssertEqual(r.engine.engineName, "fake-parakeet")
            XCTAssertEqual(r.engine.note, .namesPaused)
            XCTAssertEqual(r.log.fallbacks, 0)
            let fed = r.seal.buffersFed
            r.source.play(seconds: 0.5)
            XCTAssertGreaterThan(r.seal.buffersFed, fed)
            r.seal.say("still going")
            // The service is back by the next warning.
            r.apple.failsToPrepare = false
            r.apple.failsToStart = false
            r.clock.now += 60
            r.seal.onTrigger?(.memoryWarning)
            try await wait("Apple takes over") { r.log.actions.last == .switchedToApple }
            r.apple.say("and on")
            await r.engine.stop()
            let texts = try await reader.value.map(\.text)
            XCTAssertEqual(texts, ["still going", "and on"])
        }
    }

    func testNothingSaidWhileApplesEngineWarmsUpIsLost() async throws {
        let (r, reader) = try await rig()
        // Held, not timed: on a busy machine a 300 ms warm-up let through too few buffers to tell (the merge gate,
        // 2026-12-21). Twenty buffers are played while Apple's is still warming up, then it's let go.
        r.apple.holdWarmUp = true
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 60
        r.seal.onTrigger?(.memoryWarning)
        var played = 0
        for _ in 0..<20 {
            r.source.play(seconds: 0.1); played += 1
            await Task.yield()
        }
        XCTAssertEqual(r.engine.engineName, "fake-parakeet", "Seal's engine carries on while Apple's warms up")
        XCTAssertEqual(r.seal.buffersFed, played, "every buffer during the warm-up reached Seal's engine")
        r.apple.holdWarmUp = false
        while r.engine.engineName == "fake-parakeet", played < 2_000 {
            r.source.play(seconds: 0.1); played += 1
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(r.engine.engineName, "fake-apple", "Apple's takes over once it's ready")
        r.source.play(seconds: 0.1); played += 1
        XCTAssertEqual(r.seal.buffersFed + r.apple.buffersFed, played, "every buffer reached one engine or the other")
        XCTAssertGreaterThan(r.apple.buffersFed, 0)
        await r.engine.stop()
        _ = try await reader.value
    }

    func testStopWhileApplesEngineWarmsUpEndsCleanly() async throws {
        let (r, reader) = try await rig()
        r.apple.warmUp = .milliseconds(200)
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 60
        r.seal.onTrigger?(.memoryWarning)
        try await Task.sleep(for: .milliseconds(50))
        r.seal.say("last words")
        await r.engine.stop()
        let texts = try await reader.value.map(\.text)
        XCTAssertEqual(texts, ["last words"])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(r.log.actions, [.speakerLabelsPaused])
        XCTAssertEqual(r.log.fallbacks, 0)
    }

    /// Seal's engine hears speech and writes nothing: staying is no use, so if Apple's won't start she is told.
    func testASilentEngineWithNoBackupStillSaysSo() async throws {
        let (r, reader) = try await rig()
        r.apple.failsToPrepare = true
        r.engine.handle(.noWordsFromSpeech)
        do { _ = try await reader.value; XCTFail("no error shown") } catch {}
        await r.engine.stop()
    }

    func testNoLabelsLoadedTheFirstWarningChangesNothingAndTheSecondSwitches() async throws {
        let (r, reader) = try await rig(labels: false)
        r.seal.onTrigger?(.memoryWarning)
        XCTAssertNil(r.engine.note)
        r.clock.now += 60
        r.seal.onTrigger?(.memoryWarning)
        try await wait("Apple takes over") { r.log.actions.last == .switchedToApple }
        XCTAssertEqual(r.log.actions, [.stayed, .switchedToApple])
        await r.engine.stop()
        _ = try await reader.value
    }

    func testAWarningAfterStopOrBeforeStartDoesNothing() async throws {
        let (r, reader) = try await rig()
        r.seal.onTrigger?(.memoryWarning)
        r.clock.now += 2.9
        r.seal.onTrigger?(.memoryWarning)      // its check is still waiting when she taps Stop
        await r.engine.stop()
        _ = try await reader.value
        r.engine.handle(.memoryWarning)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(r.log.actions, [.speakerLabelsPaused])
        XCTAssertEqual(r.log.fallbacks, 0)
        let idle = TranscriptionEngine(diarizerModelURL: nil)
        idle.handle(.memoryWarning)
        XCTAssertNil(idle.note)
    }

    /// The parked attempt's crash: audio still being handed to the speaker model while it is let go.
    func testReleasingTheSpeakerModelWhileAudioPoursInIsSafe() async throws {
        for _ in 0..<20 {
            let d = LiveDiarizer(modelURL: URL(fileURLWithPath: "/none"))
            d.makeStep = { Step() }
            try await d.prepare()
            let feeding = Task.detached { for _ in 0..<200 { d.feed([Float](repeating: 0.1, count: 1_600)) } }
            d.release(); d.release(); d.finish()
            await feeding.value
            d.drain()
            XCTAssertFalse(d.holdsModel)
            XCTAssertNil(d.lastError, "late audio is not an error")
        }
    }
}
