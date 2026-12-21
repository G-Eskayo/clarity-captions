import AVFoundation
import Foundation

/// Offline Zipformer: re-decoding windows like Parakeet, but on a Zipformer architecture.
/// Uses committed tail-window decoding (design §2).
final class OfflineZipformerBackend: SpeechRecognizerBackend, @unchecked Sendable {
    static let variant = "offline-pal6"
    let name = "offline-zipformer-" + OfflineZipformerBackend.variant
    let choice = CaptionEngineChoice.parakeet
    let analyzerFormat: AVAudioFormat? = nil
    var onTrigger: (@Sendable (FallbackTrigger) -> Void)?
    var onDecode: (@Sendable (Double) -> Void)?

    private let modelURL: URL
    private let lock = NSLock()
    private var network: OfflineZipformerNetwork?
    private var window = SampleWindow()
    private var gate = SpeechGate()
    private var loop: Task<Void, Never>?
    private var continuation: AsyncThrowingStream<RecognizedPiece, Error>.Continuation?
    private var memorySource: DispatchSourceMemoryPressure?
    // Touched only by the decode loop, then by `finish` after the loop has ended.
    private var committer = TailCommitter(config: TailCommitter.Config())
    private var emitter = ParakeetEmitter()
    private var watchdog = SilentEngineWatchdog()
    private var words = OfflineZipformerWords(table: [:])
    private var decodeTimes: [Double] = []
    private var settleRequested = false

    init(modelURL: URL) { self.modelURL = modelURL }

    func prepare() async throws {
        if lock.withLock({ self.network != nil }) { return }
        guard FileManager.default.fileExists(atPath: modelURL.path) else { throw SpeechModelError.modelMissing(modelURL) }
        let url = modelURL
        let network = try await Task.detached(priority: .userInitiated) { () throws -> OfflineZipformerNetwork in
            let n = try CoreMLOfflineZipformer(folder: url)
            return n
        }.value
        lock.withLock { self.network = network }
    }

    func start() async throws -> AsyncThrowingStream<RecognizedPiece, Error> {
        guard let network = lock.withLock({ self.network }) else { throw SpeechModelError.modelMissing(modelURL) }
        let (out, continuation) = AsyncThrowingStream.makeStream(of: RecognizedPiece.self)
        let source = DispatchSource.makeMemoryPressureSource(eventMask: EngineFallbackPolicy.memoryPressureEvents, queue: .global(qos: .utility))
        source.setEventHandler { [weak self] in self?.onTrigger?(.memoryWarning) }
        source.resume()
        let tokens = (network as? CoreMLOfflineZipformer)?.tokens ?? [:]
        let windowSeconds = Double(network.window) * OfflineZipformerSearch.frameSeconds + 0.5
        lock.withLock {
            self.continuation = continuation
            self.memorySource = source
            self.words = OfflineZipformerWords(table: tokens)
            var config = TailCommitter.Config()
            config.maxWindow = windowSeconds
            self.committer = TailCommitter(config: config)
            self.window = SampleWindow()
            self.gate = SpeechGate()
            self.loop = Task.detached(priority: .userInitiated) { [weak self] in await self?.run(network) }
        }
        return out
    }

    func feed(buffer: AVAudioPCMBuffer) {}

    func feed(samples16k: [Float], level: Double) {
        lock.withLock { window.append(samples16k, level: level); gate.hear(samples16k) }
    }

    func skip(to seconds: Double) { lock.withLock { window.skip(to: seconds) } }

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
                let words = await decode(shot.samples, start: shot.start, network: network) ?? []
                let final = committer.finish(decode: words.map { TimedWord(text: $0.text, start: $0.start - shot.start, end: $0.end - shot.start) },
                                             windowStart: shot.start)
                for piece in emitter.pieces(final: final, volatile: []) { yield(piece) }
                continue
            }
            var heard = 0
            var failed = false
            if !lock.withLock({ gate.worthDecoding() }) && committer.isSettled {
                _ = committer.ingest(decode: [], windowStart: shot.start, audioEnd: shot.end)
            } else if let words = await decode(shot.samples, start: shot.start, network: network) {
                let out = committer.ingest(decode: words.map { TimedWord(text: $0.text, start: $0.start - shot.start, end: $0.end - shot.start) },
                                           windowStart: shot.start, audioEnd: shot.end)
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

    /// Decode one window, returning words in session time, or nil if the decode failed.
    private func decode(_ samples: [Float], start: Double, network: OfflineZipformerNetwork) async -> [TimedWord]? {
        guard !samples.isEmpty else { return [] }
        let began = ContinuousClock.now
        do {
            let result = try OfflineZipformerSearch.greedy(samples, network: network)
            let (final, volatile) = lock.withLock { () -> ([TimedWord], [TimedWord]) in
                let (final, volatile) = self.words.words(from: result, sessionStartFrame: 0, decodedSeconds: Double(samples.count) / 16_000)
                return (final, volatile)
            }
            let d = ContinuousClock.now - began
            let seconds = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
            lock.withLock { decodeTimes.append(seconds); if decodeTimes.count > 5 { decodeTimes.removeFirst(decodeTimes.count - 5) } }
            onDecode?(seconds)
            let end = start + Double(samples.count) / SampleWindow.rate
            let allWords = final + volatile
            return allWords.filter { $0.start < end }.map { TimedWord(text: $0.text, start: start + $0.start, end: min(start + $0.end, end)) }
        } catch {
            return nil
        }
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
            let words = await decode(shot.samples, start: shot.start, network: network) ?? []
            let final = committer.finish(decode: words.map { TimedWord(text: $0.text, start: $0.start - shot.start, end: $0.end - shot.start) },
                                         windowStart: shot.start)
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
