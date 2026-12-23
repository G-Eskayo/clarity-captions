import AVFoundation
import Foundation

/// Live captions from an offline zipformer (#368): Vietnamese (VietASR, #319) and Mandarin (X-ASR, #385) have no
/// streaming build, so this re-decodes the open stretch of speech about every half second, exactly as
/// `ParakeetBackend` does with Parakeet (also an offline model): `SampleWindow` holds the audio, `SpeechGate` skips
/// silence, `TailCommitter` settles words that two decodes agree on, `AdaptiveHop` slows down when decodes are slow
/// or the phone is hot, and `SilentEngineWatchdog` reports a model that hears speech but writes nothing.
///
/// Someone who talks for longer than `TailCommitter`'s 12 s without a pause gets a forced commit there, as with
/// Parakeet; the window handed to the model never passes `maxWindow`, which is kept under the encoder's own window.
final class OfflineZipformerBackend: SpeechRecognizerBackend, @unchecked Sendable {
    let name = "offline-zipformer"
    let choice = CaptionEngineChoice.parakeet
    let analyzerFormat: AVAudioFormat? = nil
    var onTrigger: (@Sendable (FallbackTrigger) -> Void)?
    var onDecode: (@Sendable (Double) -> Void)?

    private let modelURL: URL?
    private let lock = NSLock()
    private var network: OfflineZipformerNetwork?
    private var table: [Int: String] = [:]
    private var window = SampleWindow()
    private var gate = SpeechGate()
    private var loop: Task<Void, Never>?
    private var continuation: AsyncThrowingStream<RecognizedPiece, Error>.Continuation?
    private var memorySource: DispatchSourceMemoryPressure?
    // Touched only by the decode loop, then by `finish` after the loop has ended.
    private var committer = TailCommitter()
    /// Line breaks by each character's span, not its one frame (#417, `OfflineZipformerWords.characterSpan`).
    private var emitter = ParakeetEmitter(characterSpan: OfflineZipformerWords.characterSpan)
    private var watchdog = SilentEngineWatchdog()
    private var decodeTimes: [Double] = []
    private var settleRequested = false

    init(modelURL: URL) { self.modelURL = modelURL }

    /// Tests: a network already loaded, and its token table.
    init(network: OfflineZipformerNetwork, table: [Int: String]) {
        self.modelURL = nil
        self.network = network
        self.table = table
        self.committer = TailCommitter(config: Self.config(window: network.window))
    }

    /// TailCommitter's Parakeet settings (a 14.5 s window at most), kept a margin under the encoder's own window.
    static func config(window frames: Int) -> TailCommitter.Config {
        var config = TailCommitter.Config()
        let encoderSeconds = Double(frames) / OfflineZipformerSearch.fbankRate
        config.maxWindow = min(config.maxWindow, encoderSeconds - 0.5)
        config.maxUncommitted = min(config.maxUncommitted, config.maxWindow - config.forceKeep)
        return config
    }

    func prepare() async throws {
        if lock.withLock({ self.network != nil }) { return }
        guard let url = modelURL, FileManager.default.fileExists(atPath: url.path) else {
            throw SpeechModelError.modelMissing(modelURL ?? URL(fileURLWithPath: "/"))
        }
        let network = try await Task.detached(priority: .userInitiated) { () throws -> CoreMLOfflineZipformer in
            let n = try CoreMLOfflineZipformer(folder: url)
            // One warm decode, so the first real one is not the slow one.
            _ = try OfflineZipformerSearch.transcribe([Float](repeating: 0, count: Int(SampleWindow.rate)), network: n,
                                                      table: n.tokens, windowStart: 0)
            return n
        }.value
        lock.withLock {
            self.network = network
            self.table = network.tokens
            self.committer = TailCommitter(config: Self.config(window: network.window))
        }
    }

    func start() async throws -> AsyncThrowingStream<RecognizedPiece, Error> {
        guard let network = lock.withLock({ self.network }) else { throw SpeechModelError.notPrepared }
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: RecognizedPiece.self)
        let source = MemoryPressureWatch.start { [weak self] in self?.onTrigger?($0) }
        lock.withLock {
            self.continuation = continuation
            self.memorySource = source
            self.loop = Task.detached(priority: .userInitiated) { [weak self] in await self?.run(network) }
        }
        return stream
    }

    func feed(buffer: AVAudioPCMBuffer) {}

    func feed(samples16k: [Float], level: Double) {
        lock.withLock { window.append(samples16k, level: level); gate.hear(samples16k) }
    }

    func skip(to seconds: Double) { lock.withLock { window.skip(to: seconds) } }

    /// Asked to settle: the next hop commits every open word, as `finish` does, and decoding carries on.
    func settle() { lock.withLock { settleRequested = true } }

    private func run(_ network: OfflineZipformerNetwork) async {
        var hop = AdaptiveHop.floor
        var reportedCritical = false
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(hop))
            if Task.isCancelled { break }
            let audioEnd = lock.withLock { window.endTime }
            let shot = lock.withLock { window.take(from: committer.windowStart(audioEnd: audioEnd)) }
            if lock.withLock({ () -> Bool in defer { settleRequested = false }; return settleRequested }), !committer.isSettled {
                let words = decode(shot.samples, start: shot.start, network: network) ?? []
                let final = committer.finish(decode: relative(words, to: shot.start), windowStart: shot.start)
                for piece in emitter.pieces(final: final, volatile: []) { yield(piece) }
                continue
            }
            var heard = 0
            var failed = false
            if !lock.withLock({ gate.worthDecoding() }) && committer.isSettled {
                // Silence gate: a quiet room with nothing open costs no decode.
                _ = committer.ingest(decode: [], windowStart: shot.start, audioEnd: shot.end)
            } else if let words = decode(shot.samples, start: shot.start, network: network) {
                let out = committer.ingest(decode: relative(words, to: shot.start), windowStart: shot.start, audioEnd: shot.end)
                heard = out.final.count + out.volatile.count
                for piece in emitter.pieces(final: out.final, volatile: out.volatile) { yield(piece) }
            } else {
                failed = true
            }
            let keep = committer.windowStart(audioEnd: shot.end)
            lock.withLock { window.trim(before: keep) }
            if watchdog.observe(seconds: hop, speech: shot.loudest > ParakeetBackend.watchdogSpeechDBFS, words: heard, failed: failed) {
                onTrigger?(.noWordsFromSpeech)
            }
            let thermal = ProcessInfo.processInfo.thermalState
            if thermal == .critical, !reportedCritical { reportedCritical = true; onTrigger?(.thermal(.critical)) }
            hop = AdaptiveHop.next(decodeTimes: decodeTimes, thermal: thermal)
        }
    }

    private func relative(_ words: [TimedWord], to start: Double) -> [TimedWord] {
        words.map { TimedWord(text: $0.text, start: $0.start - start, end: $0.end - start) }
    }

    /// Words in session time, or nil if the decode failed (the next hop tries again).
    private func decode(_ samples: [Float], start: Double, network: OfflineZipformerNetwork) -> [TimedWord]? {
        guard !samples.isEmpty else { return [] }
        let table = lock.withLock { self.table }
        let began = ContinuousClock.now
        guard let words = try? OfflineZipformerSearch.transcribe(samples, network: network, table: table, windowStart: start) else {
            return nil
        }
        let d = ContinuousClock.now - began
        let seconds = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        decodeTimes.append(seconds)
        if decodeTimes.count > 5 { decodeTimes.removeFirst(decodeTimes.count - 5) }
        onDecode?(seconds)
        let end = start + Double(samples.count) / SampleWindow.rate
        return words.filter { $0.start < end }.map { TimedWord(text: $0.text, start: $0.start, end: min($0.end, end)) }
    }

    private func yield(_ piece: RecognizedPiece) {
        let c = lock.withLock { continuation }
        c?.yield(piece)
    }

    func finish() async {
        let (loop, network) = lock.withLock { (self.loop, self.network) }
        loop?.cancel()
        await loop?.value
        lock.withLock { self.loop = nil; memorySource?.cancel(); memorySource = nil }
        if let network, lock.withLock({ continuation != nil }) {
            let audioEnd = lock.withLock { window.endTime }
            let shot = lock.withLock { window.take(from: committer.windowStart(audioEnd: audioEnd)) }
            let words = decode(shot.samples, start: shot.start, network: network) ?? []
            let final = committer.finish(decode: relative(words, to: shot.start), windowStart: shot.start)
            for piece in emitter.pieces(final: final, volatile: []) { yield(piece) }
        }
        let c = lock.withLock { () -> AsyncThrowingStream<RecognizedPiece, Error>.Continuation? in
            defer { continuation = nil }
            return continuation
        }
        c?.finish()
        release()
    }

    func cancel() async {
        let loop = lock.withLock { self.loop }
        loop?.cancel()
        await loop?.value
        let c = lock.withLock { () -> AsyncThrowingStream<RecognizedPiece, Error>.Continuation? in
            memorySource?.cancel(); memorySource = nil; self.loop = nil
            defer { continuation = nil }
            return continuation
        }
        c?.finish()
        release()
    }

    private func release() { lock.withLock { network = nil } }
}
