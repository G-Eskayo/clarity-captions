import AVFoundation
import CoreMedia
import Foundation
import Speech

public struct CaptionUpdate: Sendable {
    public let text: String
    public let isFinal: Bool
    /// Seconds of audio already fed in minus the audio time this result covers up to --
    /// i.e. how far behind live speech this caption is. Nil if the result carried no time range.
    public let lagSeconds: Double?
    /// 0-based speaker slot for this caption, nil if the diarizer has no overlap with it yet.
    public let speaker: Int?
    /// Audio-time span this caption covers, in seconds; nil if the result carried no time range.
    public let startSeconds: Double?
    public let endSeconds: Double?
    /// Spike-only: live diarizer health line.
    public let diagnostics: String
    /// Emphasis level per word in the text (split on whitespace), empty if unavailable.
    public let wordEmphasis: [EmphasisLevel]
    /// The recognizer behind this caption, and why it left Parakeet if it did (beta report, ADR 0025).
    public var engine = ""
    public var engineFallback: FallbackReason?
    /// Face to face (#60): which half's language engine wrote this, and every voice's language after it. Nil one-way.
    public var lane: FaceToFaceHalf?
    public var languages: SpeakerLanguages?
}

/// Audio seconds fed to the analyzer so far; written on the audio thread, read on the results task.
final class FedAudioClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0.0
    func add(_ seconds: Double) { lock.lock(); value += seconds; lock.unlock() }
    var seconds: Double { lock.lock(); defer { lock.unlock() }; return value }
}

/// Wall-clock reference for latency measurement. Set once when feeding begins;
/// provides elapsed wall-clock time since that moment.
final class FedWallTime: @unchecked Sendable {
    private let lock = NSLock()
    private var startTime: Date?

    func set(_ time: Date) {
        lock.lock(); defer { lock.unlock() }
        if startTime == nil { startTime = time }
    }

    func elapsedSinceStart() -> Double? {
        lock.lock(); defer { lock.unlock() }
        return startTime.map { Date().timeIntervalSince($0) }
    }
}

/// How the phone treats the microphone signal. Spike experiment: which one hears a person 5 ft away
/// over room noise, and which gives the diarizer separable voices?
public enum MicMode: String, CaseIterable, Sendable {
    /// `.measurement`: the system turns OFF its noise/gain processing. Raw, quiet.
    case raw
    /// Default recording processing.
    case standard
    /// Voice-processing I/O: noise suppression, echo cancel, gain control. Enables the system Voice Isolation picker.
    case voiceProcessing
}

public enum TranscriptionError: Error {
    case noCompatibleAudioFormat
    case converterUnavailable
    /// #245: the split's language has no speech model on the device, and the split never downloads one.
    case speechModelNotOnDevice
}

/// #245: whether an engine may fetch Apple's speech model when it starts. One-way captions may (the caption language's
/// model downloads at first run, #37, so it's there already); the face-to-face split may not: its languages are set
/// up in Settings first, and a download hidden in the start hung Stop on the owner's iPad.
public enum SpeechModelPolicy: Sendable, Equatable {
    case downloadIfNeeded
    case mustBeOnDevice
}

/// Which recognizer a TranscriptionEngine starts with (ADR 0025). The app picks it with EngineFallbackPolicy.
public enum SpeechRecognizerSetup: Sendable, Equatable {
    case apple
    /// Parakeet from this bundled folder; Apple's engine takes over if it can't load or has to stop.
    case parakeet(modelURL: URL)
    /// Hebrew on Seal's own streaming zipformer (#220) from this bundled folder; the same fallback to Apple's engine.
    case zipformer(modelURL: URL)
    /// Offline zipformer (re-decoding windows like Parakeet, #368) from this bundled folder; the same fallback to Apple's engine.
    case offlineZipformer(modelURL: URL)
    /// A FastConformer CTC model (Hindi's IndicConformer, #428), re-decoded the same way, from this folder.
    case fastConformerCTC(modelURL: URL)
}

/// Live audio (the microphone, or call audio on the Mac, through `AudioSource`, #172) -> a speech recognizer behind
/// `SpeechRecognizerBackend` (ADR 0001, ADR 0025), with the 16 kHz side path for the diarizer, the sound labeler and
/// loudness.
public final class TranscriptionEngine {
    /// Where the sound comes from (#172): the microphone unless the app passes another source (call audio on the Mac).
    private let source: AudioSource
    private let locale: Locale
    private let micMode: MicMode
    private let setup: SpeechRecognizerSetup
    /// #245: the split's engines never download a speech model.
    private let speechModel: SpeechModelPolicy
    /// Nil when the speaker model isn't on this phone yet (#387): captions run without labels.
    let diarizer: LiveDiarizer?
    private let soundLabeler = SoundLabeler()
    private var soundLabelerStream: AsyncStream<SoundLabelKind>?
    private var audioLevelStreamValue: AsyncStream<Double>?
    private var audioLevelContinuation: AsyncStream<Double>.Continuation?
    /// Spike-only: how long each startup step took, for the developer panel. Measured, not guessed.
    public private(set) var startupReport = ""
    private var loudnessTracker = LoudnessWordTracker()
    private var loudnessBaseline = LoudnessBaseline()
    private var loudnessTimeSeries: [(audioTime: Double, level: Double)] = []
    private let loudnessLock = NSLock()
    private let prepareLock = NSLock()
    private var prepareTask: Task<SpeechRecognizerBackend?, Error>?
    /// Face to face (#60): two language engines routed by voice instead of the one recognizer. Nil one-way.
    private let faceToFace: FaceToFaceRouting?
    /// "Sound like the speaker" (#247, PR #254): each speaker's pitch and pace, from audio already converted for the
    /// diarizer. A no-op unless the ear has it on (`isRecording`); one-way captions only.
    var voiceRecorder = SpeakerVoiceRecorder.shared
    private var faceToFaceStarted = false
    private var preparedLaps: [String] = []
    /// Set by `stop()`: a load still running then frees what it made instead of keeping it.
    private var stopped = false

    /// The live recognizer and the converter that feeds it, swapped together on a mid-session fallback.
    private struct Route {
        var backend: SpeechRecognizerBackend?
        var converter: AVAudioConverter?
        var format: AVAudioFormat?
        var started = false
    }
    private let routeLock = NSLock()
    private var route = Route()
    private var inFormat: AVAudioFormat?
    /// The session's audio clock, so a recognizer switched in mid-session can be put on it.
    private var fed: FedAudioClock?
    /// Each backend's piece stream, in order: a fallback adds Apple's after Parakeet's has flushed.
    private var pieceStreams: AsyncStream<AsyncThrowingStream<RecognizedPiece, Error>>.Continuation?
    private var switching = false
    private var lastDecodeSeconds: Double?
    /// Parakeet decode times this session (check C2: p95 under 0.5 s). Fixed size whatever the session length.
    private var decodeTimes = PercentileHistogram(lower: 0, upper: 5, binWidth: 0.01)
    private let decodeLock = NSLock()
    /// Median and 95th-percentile Parakeet decode time so far; nil on Apple's engine.
    public var decodeSeconds: (p50: Double, p95: Double)? {
        decodeLock.withLock { decodeTimes.value(at: 0.5).flatMap { p50 in decodeTimes.value(at: 0.95).map { (p50, $0) } } }
    }

    /// The recognizer captions are on now ("parakeet-ultra-pal6" / "apple-speechanalyzer"): beta report, diagnostics.
    /// Stays set after Stop, so the report written at the end of a session still names it.
    public var engineName: String { faceToFace?.engineName ?? routeLock.withLock { lastEngineName } }
    /// Face to face: each voice's lock, check and correction so far (developer panel, integration test).
    public var faceToFaceEvents: [String] { faceToFace?.events ?? [] }
    private var lastEngineName = ""
    /// The error behind a load fallback, for the developer panel.
    public private(set) var fallbackDetail: String?
    /// Why this engine isn't on Parakeet, if it isn't: chosen so at the start (`startReason`) or fell back.
    public private(set) var fallbackReason: FallbackReason?
    /// Called once when Parakeet falls back to Apple, so the app can count it toward the daily pin.
    public var onFallback: (@Sendable (FallbackReason) -> Void)?
    private var fallbackCounted = false
    /// #284: what a memory warning does. Guarded by `memoryLock`, as is `labelsPaused`.
    private var memoryLadder = MemoryPressureLadder()
    private let memoryLock = NSLock()
    private var labelsPaused = false
    /// The line to show under the status, if this session isn't at its best (#284).
    public var note: CaptionNote? {
        CaptionNote.current(fallback: fallbackReason, labelsPaused: memoryLock.withLock { labelsPaused })
    }
    /// Each thing done about a memory warning, as it happens (beta report); `note` may have changed. Any thread.
    public var onMemoryStep: (@Sendable (MemoryStep) -> Void)?
    /// `note` changed for a reason other than memory (heat, no words). Any thread.
    public var onNoteChange: (@Sendable () -> Void)?
    /// Test seams: recognizers without models, a clock, and whether Apple's model is on the device.
    var makeSealBackend: (() -> SpeechRecognizerBackend)?
    var makeAppleBackend: (() -> SpeechRecognizerBackend)?
    var uptime: () -> Double = { ProcessInfo.processInfo.systemUptime }
    var appleModelReady: (Locale) async -> Bool = { await SpeechModelInstaller.isInstalled(locale: $0) }
    private var speakerLabelsFailed = false
    /// Whether this session can say who spoke: false without the speaker model (#387) or when it didn't load.
    public var labelsSpeakers: Bool { diarizer != nil && !speakerLabelsFailed }

    /// `diarizerModelURL` has no default on purpose: the app must say where its bundled speaker model
    /// lives, so there is no accidental network path (ADR 0014). The same goes for Parakeet's folder. Nil: the model hasn't
    /// downloaded yet (#387), so captions run without speaker labels.
    public init(locale: Locale = Locale(identifier: "en-US"), micMode: MicMode = .standard, diarizerModelURL: URL?,
                recognizer: SpeechRecognizerSetup = .apple, startReason: FallbackReason? = nil, audioSource: AudioSource? = nil,
                faceToFace: FaceToFaceSetup? = nil, speechModel: SpeechModelPolicy = .downloadIfNeeded) {
        self.fallbackReason = startReason
        self.locale = locale
        self.micMode = micMode
        self.source = audioSource ?? MicAudioSource(micMode: micMode)
        self.setup = recognizer
        self.speechModel = speechModel
        self.diarizer = diarizerModelURL.map { LiveDiarizer(modelURL: $0) }
        self.faceToFace = faceToFace.map { FaceToFaceRouting(setup: $0) { setup, locale in
            switch setup {
            case .apple: return AppleSpeechBackend(locale: locale, model: speechModel)
            case .parakeet(let url): return ParakeetBackend(modelURL: url, locale: locale)
            case .zipformer(let url): return ZipformerBackend(modelURL: url)
            case .offlineZipformer(let url): return OfflineZipformerBackend(modelURL: url)
            case .fastConformerCTC(let url): return FastConformerCTCBackend(modelURL: url)
            }
        } }
    }

    /// Starts live captioning. If anything fails part-way, everything already opened is released before the
    /// error is thrown, so a failed start can never leave a speech recognizer or the microphone held.
    public func start() async throws -> AsyncThrowingStream<CaptionUpdate, Error> {
        do { return try await startSession() } catch {
            await stop()
            throw error
        }
    }

    /// Loads everything Start needs except the microphone (#119): runs during the launch animation, so Start is
    /// instant. Reports steps 1-3 (speech model, speaker model, sound classifier). Never opens the
    /// microphone or asks for permission. Safe to call more than once: every caller waits for the same load.
    public func prepare(onStep: @escaping @Sendable (Int) -> Void) async throws {
        _ = try await loadPrepared(onStep: onStep)
    }

    private func loadPrepared(onStep: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> SpeechRecognizerBackend? {
        let task: Task<SpeechRecognizerBackend?, Error> = prepareLock.withLock {
            if let prepareTask { return prepareTask }
            let task = Task { try await self.load(onStep: onStep) }
            prepareTask = task
            return task
        }
        return try await task.value
    }

    private func appleBackend() -> SpeechRecognizerBackend {
        makeAppleBackend?() ?? AppleSpeechBackend(locale: locale, model: speechModel)
    }

    private func makeBackend() -> SpeechRecognizerBackend {
        if let makeSealBackend { return makeSealBackend() }
        switch setup {
        case .apple: return AppleSpeechBackend(locale: locale, model: speechModel)
        case .parakeet(let url):
            let backend = ParakeetBackend(modelURL: url, locale: locale)
            backend.onDecode = { [weak self] seconds in
                guard let self else { return }
                self.decodeLock.withLock { self.lastDecodeSeconds = seconds; self.decodeTimes.add(seconds) }
            }
            return backend
        case .zipformer(let url):
            let backend = ZipformerBackend(modelURL: url)
            backend.onDecode = { [weak self] seconds in
                guard let self else { return }
                self.decodeLock.withLock { self.lastDecodeSeconds = seconds; self.decodeTimes.add(seconds) }
            }
            return backend
        case .offlineZipformer(let url):
            let backend = OfflineZipformerBackend(modelURL: url)
            backend.onDecode = { [weak self] seconds in
                guard let self else { return }
                self.decodeLock.withLock { self.lastDecodeSeconds = seconds; self.decodeTimes.add(seconds) }
            }
            return backend
        case .fastConformerCTC(let url):
            let backend = FastConformerCTCBackend(modelURL: url)
            backend.onDecode = { [weak self] seconds in
                guard let self else { return }
                self.decodeLock.withLock { self.lastDecodeSeconds = seconds; self.decodeTimes.add(seconds) }
            }
            return backend
        }
    }

    private func load(onStep: @escaping @Sendable (Int) -> Void) async throws -> SpeechRecognizerBackend? {
        let clock = ContinuousClock()
        var mark = clock.now
        var laps: [String] = []
        func lap(_ name: String) {
            let now = clock.now
            let d = now - mark
            laps.append("\(name) \(String(format: "%.1f", Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18))s")
            mark = now
        }
        var backend: SpeechRecognizerBackend?
        if let faceToFace {
            do { try await faceToFace.prepare() } catch { await faceToFace.cancel(); throw error }
            lap(faceToFace.engineName); onStep(1)
        } else {
            var made = makeBackend()
            do {
                try await made.prepare()
            } catch where made.choice == .parakeet && CaptionEngineRouting.appleCaptionsLive(locale) {
                // Design §5: the model is missing or won't load. Apple's engine for this launch, captions keep flowing.
                await made.cancel()
                fallbackDetail = String(describing: error)
                NSLog("TranscriptionEngine: %@ failed to load, falling back to Apple's engine: %@", made.name, fallbackDetail ?? "")
                recordFallback(.loadFailed)
                made = appleBackend()
                try await made.prepare()
            }
            backend = made
            lap(made.name); onStep(1)
        }
        // Ready before the first audio, so both clocks start at the same first sample.
        do {
            // Captions matter more than labels: a speaker model that won't load (a downloaded one, #387) doesn't stop them.
            do { try await diarizer?.prepare() } catch {
                speakerLabelsFailed = true
                NSLog("TranscriptionEngine: no speaker labels, the speaker model didn't load: %@", String(describing: error))
            }
            lap("speaker model"); onStep(2)
            try await soundLabelerAsync { try self.soundLabeler.prepare() }
            lap("sound classifier")
        } catch {
            await backend?.cancel()
            await faceToFace?.cancel()
            throw error
        }
        soundLabelerStream = soundLabeler.stream()
        if prepareLock.withLock({ stopped }) {
            // Stopped while loading (released in the background, or a failed start): never keep a recognizer.
            await backend?.cancel()
            await faceToFace?.cancel()
            throw CancellationError()
        }
        if let backend { routeLock.withLock { route.backend = backend; lastEngineName = backend.name } }
        preparedLaps = laps
        onStep(3)
        return backend
    }

    private func recordFallback(_ reason: FallbackReason) {
        guard !fallbackCounted else { return }
        fallbackCounted = true
        fallbackReason = reason
        onFallback?(reason)
    }

    private func startSession() async throws -> AsyncThrowingStream<CaptionUpdate, Error> {
        let clock = ContinuousClock()
        var mark = clock.now
        let alreadyLoaded = prepareLock.withLock { prepareTask != nil }
        let backend = try await loadPrepared()
        var laps = preparedLaps
        if alreadyLoaded { laps = ["loaded before Start (\(laps.joined(separator: ", ")))"] }
        func lap(_ name: String) {
            let now = clock.now
            let d = now - mark
            laps.append("\(name) \(String(format: "%.1f", Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18))s")
            mark = now
        }
        lap(alreadyLoaded ? "waited for the load" : "load")

        let (alStream, alCont) = AsyncStream.makeStream(of: Double.self)
        self.audioLevelStreamValue = alStream
        self.audioLevelContinuation = alCont
        let fed = FedAudioClock()
        self.fed = fed

        let inFormat = try source.open()
        let wallTime = FedWallTime()
        if let faceToFace {
            self.inFormat = inFormat
            let lanes = try await faceToFace.start()
            routeLock.withLock { faceToFaceStarted = true }
            try source.start { buffer in
                self.processBuffer(buffer, inFormat: inFormat, fed: fed)
            }
            wallTime.set(Date())
            lap("audio start")
            startupReport = laps.joined(separator: " · ")
            return makeFaceToFaceStream(lanes: lanes, routing: faceToFace, wallTime: wallTime)
        }
        guard let backend else { throw TranscriptionError.converterUnavailable }
        voiceRecorder.begin(language: locale.identifier)
        let pieces = try await open(backend, inFormat: inFormat)
        try source.start { buffer in
            self.processBuffer(buffer, inFormat: inFormat, fed: fed)
        }
        wallTime.set(Date())
        lap("audio start")
        startupReport = laps.joined(separator: " · ")
        return makeResultStream(pieces: pieces, wallTime: wallTime)
    }

    /// Builds the converter for `backend`, starts it, and opens the stream of piece streams.
    private func open(_ backend: SpeechRecognizerBackend, inFormat: AVAudioFormat) async throws -> AsyncStream<AsyncThrowingStream<RecognizedPiece, Error>> {
        self.inFormat = inFormat
        guard AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) != nil else {
            throw TranscriptionError.converterUnavailable
        }
        var converter: AVAudioConverter?
        if let format = backend.analyzerFormat {
            guard let c = AVAudioConverter(from: inFormat, to: format) else { throw TranscriptionError.converterUnavailable }
            converter = c
        }
        backend.onTrigger = { [weak self] trigger in self?.handle(trigger) }
        let first = try await backend.start()
        let (streams, continuation) = AsyncStream.makeStream(of: AsyncThrowingStream<RecognizedPiece, Error>.self)
        continuation.yield(first)
        pieceStreams = continuation
        routeLock.withLock { route = Route(backend: backend, converter: converter, format: backend.analyzerFormat, started: true) }
        return streams
    }

    /// A trigger from the running backend or the app (design §5).
    public func handle(_ trigger: FallbackTrigger) {
        if trigger == .memoryWarning || trigger == .memoryEased { return handleMemory(trigger) }
        let running = routeLock.withLock { route.backend?.choice ?? .apple }
        guard EngineFallbackPolicy.action(for: trigger, running: running,
                                          appleAvailable: CaptionEngineRouting.appleCaptionsLive(locale)) == .switchToApple,
              let reason = EngineFallbackPolicy.reason(for: trigger) else { return }
        Task { await self.switchToApple(reason: reason) }
    }

    /// #284: labels go first, Apple's engine only on a further warning. The steps are `MemoryPressureLadder`'s.
    private func handleMemory(_ trigger: FallbackTrigger) {
        if trigger == .memoryEased { return memoryLock.withLock { memoryLadder.eased() } }
        carryOut { $0.warning(at: $1, running: $2, appleAvailable: $3, labelsLoaded: $4) }
    }

    private func carryOut(_ ask: (inout MemoryPressureLadder, Double, CaptionEngineChoice, Bool, Bool) -> MemoryPressureLadder.Decision) {
        guard !prepareLock.withLock({ stopped }) else { return }
        // No recognizer: not started, or already on its way to Apple. Nothing to do about memory here.
        let running = routeLock.withLock { route.started ? route.backend?.choice ?? .apple : .apple }
        let decision = memoryLock.withLock { () -> MemoryPressureLadder.Decision in
            let d = ask(&memoryLadder, uptime(), running, CaptionEngineRouting.appleCaptionsLive(locale),
                        labelsSpeakers && !labelsPaused)
            if d == .pauseLabels { labelsPaused = true }
            return d
        }
        switch decision {
        case .nothing: break
        case .pauseLabels:
            diarizer?.release()
            report(.speakerLabelsPaused)
        case .stay: report(.stayed)
        case .switchToApple:
            Task {
                // Apple's model may not be on the phone, and fetching it now would leave her without captions.
                guard await self.appleModelReady(self.locale) else { return self.report(.stayed) }
                await self.switchToApple(reason: .memoryWarning)
            }
        case .recheck(let after):
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(after))
                self?.carryOut { $0.recheck(at: $1, running: $2, appleAvailable: $3, labelsLoaded: $4) }
            }
        }
    }

    private func report(_ action: MemoryStep.Action) {
        onMemoryStep?(MemoryStep(action: action, atSeconds: fed?.seconds ?? 0))
    }

    /// Mid-session switch: the microphone, diarizer, sound labeler and clock stay up; only the recognizer changes.
    /// Seal's engine keeps captioning until Apple's is running, so nothing said during its warm-up is lost; then Seal's
    /// flushes its words as final, ahead of Apple's. If Apple's won't start (its speech service can refuse when memory is
    /// short), Seal's carries on (#284), unless it was hearing speech and writing nothing: then she is told.
    private func switchToApple(reason: FallbackReason) async {
        guard let inFormat, routeLock.withLock({ () -> Bool in
            guard !switching, route.started, route.backend?.choice == .parakeet, !prepareLock.withLock({ stopped }) else { return false }
            switching = true
            return true
        }) else { return }
        let apple = appleBackend()
        do {
            try await apple.prepare()
            guard let format = apple.analyzerFormat, let converter = AVAudioConverter(from: inFormat, to: format) else {
                throw TranscriptionError.converterUnavailable
            }
            let stream = try await apple.start()
            let old = routeLock.withLock { () -> SpeechRecognizerBackend? in
                switching = false
                guard !prepareLock.withLock({ stopped }), let old = route.backend else { return nil }
                // Apple's clock starts at its first buffer, which is the next one fed: put it on the session clock.
                let offset = fed?.seconds ?? 0
                route = Route(backend: apple, converter: converter, format: format, started: true)
                lastEngineName = apple.name
                pieceStreams?.yield(Self.shifted(stream, by: offset))   // read once the old one's has ended
                return old
            }
            guard let old else { return await apple.cancel() }
            recordFallback(reason)
            if reason == .memoryWarning { report(.switchedToApple) }
            onNoteChange?()
            await old.finish()
        } catch {
            NSLog("TranscriptionEngine: Apple's engine didn't start (%@): %@", reason.rawValue, String(describing: error))
            await apple.cancel()
            let silent = routeLock.withLock { () -> SpeechRecognizerBackend? in
                switching = false
                guard reason == .noWordsFromSpeech, !prepareLock.withLock({ stopped }) else { return nil }
                defer { route.backend = nil }
                return route.backend
            }
            if let silent {
                recordFallback(reason)
                await silent.finish()
                pieceStreams?.yield(AsyncThrowingStream { $0.finish(throwing: error) })
            } else if reason == .memoryWarning, !prepareLock.withLock({ stopped }) {
                report(.stayed)
            }
        }
    }

    /// The same pieces with every time moved by `offset` seconds.
    static func shifted(_ stream: AsyncThrowingStream<RecognizedPiece, Error>, by offset: Double) -> AsyncThrowingStream<RecognizedPiece, Error> {
        guard offset != 0 else { return stream }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await p in stream {
                        continuation.yield(RecognizedPiece(
                            text: p.text, isFinal: p.isFinal,
                            words: p.words.map { RecognizedWord(text: $0.text, range: $0.range.map { ($0.lowerBound + offset)...($0.upperBound + offset) }) },
                            start: p.start.map { $0 + offset }, end: p.end.map { $0 + offset }))
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Replays audio from a file at real-time pace for latency measurement.
    /// The same processing pipeline as live mic input: same resamplers, recognizer, diarizer, lag calculation.
    public func startReplaying(fileURL: URL) async throws -> AsyncThrowingStream<CaptionUpdate, Error> {
        let backend = try await loadPrepared()
        let fed = FedAudioClock()
        self.fed = fed
        let audioFile = try AVAudioFile(forReading: fileURL)
        let inFormat = audioFile.processingFormat
        let wallTime = FedWallTime()
        let results: AsyncThrowingStream<CaptionUpdate, Error>
        if let faceToFace {
            self.inFormat = inFormat
            let lanes = try await faceToFace.start()
            routeLock.withLock { faceToFaceStarted = true }
            results = makeFaceToFaceStream(lanes: lanes, routing: faceToFace, wallTime: wallTime)
        } else {
            guard let backend else { throw TranscriptionError.converterUnavailable }
            results = makeResultStream(pieces: try await open(backend, inFormat: inFormat), wallTime: wallTime)
        }

        return AsyncThrowingStream { (continuation: AsyncThrowingStream<CaptionUpdate, Error>.Continuation) in
            let task = Task {
                do {
                    wallTime.set(Date())
                    let resultTask = Task {
                        for try await update in results { continuation.yield(update) }
                    }
                    // Read the file in 4096-frame chunks and feed it at real-time pace.
                    let bufferSize = AVAudioFrameCount(4096)
                    while audioFile.framePosition < audioFile.length {
                        let buffer = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: bufferSize)!
                        try audioFile.read(into: buffer)
                        if buffer.frameLength == 0 { break }
                        self.processBuffer(buffer, inFormat: inFormat, fed: fed)
                        if let elapsedWall = wallTime.elapsedSinceStart(), fed.seconds > elapsedWall {
                            try await Task.sleep(nanoseconds: UInt64((fed.seconds - elapsedWall) * 1e9))
                        }
                    }
                    await self.finishRecognizer()
                    _ = try await resultTask.value
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func processBuffer(_ buffer: AVAudioPCMBuffer, inFormat: AVAudioFormat, fed: FedAudioClock) {
        let (backend, converter, format) = routeLock.withLock { (route.backend, route.converter, route.format) }
        // 16 kHz mono Float32 for the diarizer, the sound labeler, loudness, and Parakeet.
        if let diarFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
           let dOut = convert(buffer, with: diarConverter(from: inFormat, to: diarFormat), to: diarFormat),
           let ch = dOut.floatChannelData {
            let samples = Array(UnsafeBufferPointer(start: ch[0], count: Int(dOut.frameLength)))
            diarizer?.feed(samples)
            soundLabeler.feed(samples)
            let level = recordLoudness(samples: samples, atAudioTime: fed.seconds)
            if let faceToFace {
                faceToFace.feed(samples, at: fed.seconds, level: level, segments: diarizer?.segments ?? [])
            } else {
                voiceRecorder.feed(samples, at: fed.seconds)
                if format == nil { backend?.feed(samples16k: samples, level: level) }
            }
        }
        if let backend, let converter, let format, let out = convert(buffer, with: converter, to: format) {
            backend.feed(buffer: out)
        }
        fed.add(Double(buffer.frameLength) / inFormat.sampleRate)
    }

    private var diarConverterCache: AVAudioConverter?
    private func diarConverter(from inFormat: AVAudioFormat, to diarFormat: AVAudioFormat) -> AVAudioConverter? {
        if let c = diarConverterCache, c.inputFormat == inFormat { return c }
        diarConverterCache = AVAudioConverter(from: inFormat, to: diarFormat)
        return diarConverterCache
    }

    private func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter?, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let converter else { return nil }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }

    private func makeResultStream(pieces: AsyncStream<AsyncThrowingStream<RecognizedPiece, Error>>, wallTime: FedWallTime) -> AsyncThrowingStream<CaptionUpdate, Error> {
        return AsyncThrowingStream { [weak self] continuation in
            let task = Task {
                do {
                    var lagTracker = WordLagTracker()
                    var labels = SpeakerLabelSmoother()     // one per session (#91)
                    for await stream in pieces {
                        for try await piece in stream {
                            guard let self else { break }
                            let speaker = (piece.start.flatMap { st in piece.end.map { (st, $0) } })
                                .flatMap { labels.label(start: $0.0, end: $0.1, segments: self.diarizer?.segments ?? [], isFinal: piece.isFinal) }
                            let lag = wallTime.elapsedSinceStart().flatMap { lagTracker.sample(elapsed: $0, audioEnds: piece.wordEnds) }
                            var update = CaptionUpdate(text: piece.text, isFinal: piece.isFinal, lagSeconds: lag, speaker: speaker,
                                                       startSeconds: piece.start, endSeconds: piece.end,
                                                       diagnostics: self.diagnostics, wordEmphasis: self.wordEmphasis(piece.words))
                            update.engine = self.engineName
                            update.engineFallback = self.fallbackReason
                            continuation.yield(update)
                            // After the caption is out, so profiling the speaker never holds it back. A final
                            // piece's label is the settled one (#91), so a voice follows a settled label only.
                            if piece.isFinal {
                                self.voiceRecorder.lineFinished(speaker: speaker, text: piece.text, start: piece.start, end: piece.end)
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Face to face (#60): both engines' pieces, in arrival order, each tagged with its half and every voice's language.
    private func makeFaceToFaceStream(lanes: [(FaceToFaceHalf, AsyncThrowingStream<RecognizedPiece, Error>)],
                                      routing: FaceToFaceRouting, wallTime: FedWallTime) -> AsyncThrowingStream<CaptionUpdate, Error> {
        let (merged, input) = AsyncThrowingStream.makeStream(of: (FaceToFaceHalf, RecognizedPiece).self)
        let readers = lanes.map { half, stream in
            Task {
                for try await piece in stream { input.yield((half, piece)) }
            }
        }
        let all = Task {
            do {
                for reader in readers { try await reader.value }
                input.finish()
            } catch { input.finish(throwing: error) }
        }
        return AsyncThrowingStream { [weak self] continuation in
            let task = Task {
                do {
                    for try await (half, piece) in merged {
                        guard let self else { break }
                        let segments = self.diarizer?.segments ?? []
                        let r = routing.receive(piece, from: half, segments: segments, elapsed: wallTime.elapsedSinceStart())
                        var update = CaptionUpdate(text: r.piece.text, isFinal: r.piece.isFinal, lagSeconds: r.lag, speaker: r.speaker,
                                                   startSeconds: r.piece.start, endSeconds: r.piece.end,
                                                   diagnostics: self.diagnostics, wordEmphasis: self.wordEmphasis(r.piece.words))
                        update.engine = self.engineName
                        update.lane = half
                        update.languages = r.languages
                        continuation.yield(update)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel(); all.cancel(); readers.forEach { $0.cancel() } }
        }
    }

    private var diagnostics: String {
        var parts = [engineName]
        if let faceToFace { parts.append(faceToFace.diagnostics) }
        if let fallbackReason { parts.append("fallback: \(fallbackReason.rawValue)" + (fallbackDetail.map { " (\($0))" } ?? "")) }
        if let last = decodeLock.withLock({ lastDecodeSeconds }) { parts.append(String(format: "decode %.2fs", last)) }
        if memoryLock.withLock({ labelsPaused }) { parts.append("labels paused (memory)") }
        parts.append(diarizer?.diagnostics ?? "diarizer: not on this phone yet")
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Records the loudness level for a buffer of audio samples at a given audio time.
    @discardableResult
    private func recordLoudness(samples: [Float], atAudioTime audioTime: Double) -> Double {
        let level = AudioLevel.rmsDBFS(samples)
        loudnessLock.lock(); defer { loudnessLock.unlock() }
        loudnessTimeSeries.append((audioTime: audioTime, level: level))
        loudnessBaseline.update(level)
        audioLevelContinuation?.yield(level)
        return level
    }

    /// Computes the average loudness for a word's audio time range.
    /// Returns nil if no measurements exist for that range.
    private func averageLoudness(for range: ClosedRange<Double>) -> Double? {
        loudnessLock.lock(); defer { loudnessLock.unlock() }
        let overlapping = loudnessTimeSeries.filter { $0.audioTime >= range.lowerBound && $0.audioTime <= range.upperBound }
        guard !overlapping.isEmpty else { return nil }
        return overlapping.map(\.level).reduce(0, +) / Double(overlapping.count)
    }

    private func wordEmphasis(_ words: [RecognizedWord]) -> [EmphasisLevel] {
        let (baseline, fallback) = loudnessLock.withLock { (loudnessBaseline.median, loudnessTimeSeries.last?.level ?? -60) }
        return WordEmphasis.levels(for: words, baseline: baseline, loudness: averageLoudness(for:), fallback: fallback)
    }

    /// Flushes the live recognizer (its last words come out final) and closes the piece streams.
    private func finishRecognizer() async {
        let backend = routeLock.withLock { () -> SpeechRecognizerBackend? in
            defer { route = Route() }
            return route.started ? route.backend : nil
        }
        await backend?.finish()
        if let faceToFace {
            let started = routeLock.withLock { () -> Bool in defer { faceToFaceStarted = false }; return faceToFaceStarted }
            if started { await faceToFace.finish() } else { await faceToFace.cancel() }
        }
        pieceStreams?.finish()
        pieceStreams = nil
    }

    /// Releases the audio source, the recognizer and the helpers. Safe to call more than once.
    public func stop() async {
        prepareLock.withLock { stopped = true }
        source.stop()
        let unstarted = routeLock.withLock { route.started ? nil : route.backend }
        if let unstarted {
            routeLock.withLock { route = Route() }
            await unstarted.cancel()   // loaded ahead but never started (#119)
        }
        await finishRecognizer()
        diarizer?.finish()
        soundLabeler.finish()
        audioLevelContinuation?.finish()   // left open, it kept the session waiting after Stop (#89)
        audioLevelContinuation = nil
    }

    /// Loads the speaker model once and discards it, so Core ML's one-time Neural Engine preparation
    /// happens during first run instead of the first time someone taps Start.
    public static func warmUp(diarizerModelURL: URL) async throws {
        try await LiveDiarizer(modelURL: diarizerModelURL).prepare()
    }

    /// Loads Parakeet once and discards it, so Core ML's first compile for this phone (35 s on a Mac) happens
    /// during first run instead of behind the first Start (design §1, risk "first load").
    public static func warmUp(parakeetModelURL: URL) async throws {
        let backend = ParakeetBackend(modelURL: parakeetModelURL)
        try await backend.prepare()
        await backend.cancel()
    }

    /// Helper to run a throwing closure on a background task context.
    private func soundLabelerAsync(_ body: @escaping () throws -> Void) async throws {
        try await Task.detached(priority: .userInitiated) { try body() }.value
    }

    /// Returns the stream of recognized sound labels.
    public func soundLabelsStream() -> AsyncStream<SoundLabelKind> {
        soundLabelerStream ?? AsyncStream { $0.finish() }
    }

    /// Returns the stream of room audio levels (RMS dBFS) sampled at buffer boundaries.
    public func audioLevelStream() -> AsyncStream<Double> {
        audioLevelStreamValue ?? AsyncStream { $0.finish() }
    }
}
