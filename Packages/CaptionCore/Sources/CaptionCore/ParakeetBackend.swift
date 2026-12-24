import AVFoundation
import Foundation

/// Turns the committer's output into pieces CaptionStream already understands (design §2 "Mapping"). Pure.
/// - Newly final words: one final piece, split where they span a pause of `pauseSeconds` or more, so a new line starts
///   in the same place it would with Apple's engine.
/// - Still-open words: one volatile piece.
/// - While a tail is on screen, the first piece's start is widened to the tail's start, so it always replaces the
///   tail instead of committing a stale one beside it.
struct ParakeetEmitter: Sendable {
    let pauseSeconds: Double
    /// 0 (Parakeet): a word ends where the model says. The offline zipformer (#417) marks a word at one frame, so for line
    /// breaks each word reaches to the next one's start, at most this long after its own (`OfflineZipformerWords.spanned`).
    /// Word times inside the pieces (lag, speaker labels) stay the model's.
    let characterSpan: Double
    private var openTail: [TimedWord] = []

    init(pauseSeconds: Double = CaptionStream.defaultPauseSeconds, characterSpan: Double = 0) {
        self.pauseSeconds = pauseSeconds
        self.characterSpan = characterSpan
    }

    mutating func pieces(final: [TimedWord], volatile: [TimedWord]) -> [RecognizedPiece] {
        var out: [RecognizedPiece] = []
        let reach = reaches(final)
        var groups: [Range<Int>] = []
        for i in final.indices {
            if let last = groups.last, final[i].start - reach[i - 1] < pauseSeconds {
                groups[groups.count - 1] = last.lowerBound..<(i + 1)
            } else {
                groups.append(i..<(i + 1))
            }
        }
        var tailStart = openTail.first?.start
        for group in groups {
            out.append(Self.piece(Array(final[group]), isFinal: true, widenTo: tailStart, end: reach[group].max()))
            tailStart = nil
        }
        if !final.isEmpty { openTail = [] }
        if !volatile.isEmpty, volatile != openTail {
            out.append(Self.piece(volatile, isFinal: false, widenTo: tailStart, end: reaches(volatile).max()))
            openTail = volatile
        }
        return out
    }

    /// Where each word reaches for line breaks: its own end, or with `characterSpan` the next word's start.
    private func reaches(_ words: [TimedWord]) -> [Double] {
        characterSpan > 0 ? OfflineZipformerWords.spanned(words, span: characterSpan).map(\.end) : words.map(\.end)
    }

    private static func piece(_ words: [TimedWord], isFinal: Bool, widenTo tailStart: Double?, end: Double?) -> RecognizedPiece {
        let start = min(words[0].start, tailStart ?? .infinity)
        return RecognizedPiece(text: CaptionSpacing.join(words.map(\.text)), isFinal: isFinal,
                               words: words.map { RecognizedWord(text: $0.text, range: min($0.start, $0.end)...max($0.start, $0.end)) },
                               start: start, end: end)
    }
}

/// The 16 kHz audio Parakeet still needs: from the window start to now. Bounded: never more than `maxSeconds`.
struct SampleWindow: Sendable {
    static let rate = 16_000.0
    let maxSeconds: Double
    private(set) var samples: [Float] = []
    /// Session time of `samples[0]`.
    private(set) var startTime = 0.0
    /// The loudest buffer fed since the last `take`, in dBFS.
    private var loudestSinceTake = -Double.infinity

    init(maxSeconds: Double = 20) { self.maxSeconds = maxSeconds }

    var endTime: Double { startTime + Double(samples.count) / Self.rate }

    mutating func append(_ more: [Float], level: Double) {
        samples.append(contentsOf: more)
        loudestSinceTake = max(loudestSinceTake, level)
        let excess = samples.count - Int(maxSeconds * Self.rate)
        if excess > 0 { drop(excess) }
    }

    /// Face to face (#60): this engine didn't hear the audio up to `time` (another voice's turn). The gap is silence,
    /// so word times stay on the session clock; a gap longer than the window just starts it afresh. Never backwards.
    mutating func skip(to time: Double) {
        let gap = time - endTime
        guard gap > 0 else { return }
        if gap >= maxSeconds {
            samples = []
            startTime = time
        } else {
            append([Float](repeating: 0, count: Int((gap * Self.rate).rounded())), level: -.infinity)
        }
    }

    /// Drops audio before `time` (session seconds).
    mutating func trim(before time: Double) {
        let n = Int(((time - startTime) * Self.rate).rounded(.down))
        if n > 0 { drop(min(n, samples.count)) }
    }

    /// The audio from `from` to now, and the loudest buffer that arrived since the last take.
    mutating func take(from: Double) -> (samples: [Float], start: Double, end: Double, loudest: Double) {
        let first = max(0, min(samples.count, Int(((from - startTime) * Self.rate).rounded(.down))))
        let loudest = loudestSinceTake
        loudestSinceTake = -.infinity
        return (Array(samples[first...]), startTime + Double(first) / Self.rate, endTime, loudest)
    }

    private mutating func drop(_ n: Int) {
        samples.removeFirst(n)
        startTime += Double(n) / Self.rate
    }
}

/// Parakeet (Ultra, or the Greek fine-tune of the same model) on our own host (`ParakeetHost`, #340), decoded as a committed tail window (design §2). Loads only
/// from the folder it is given: the URL has no default and nothing here can download (ADR 0014).
final class ParakeetBackend: SpeechRecognizerBackend, @unchecked Sendable {
    static let variant = "ultra-pal6", greekVariant = "greek-pal6"
    let name: String
    let choice = CaptionEngineChoice.parakeet
    let analyzerFormat: AVAudioFormat? = nil
    var onTrigger: (@Sendable (FallbackTrigger) -> Void)?
    /// Each decode's seconds, for the developer panel. Called on the decode task.
    var onDecode: (@Sendable (Double) -> Void)?

    private let modelURL: URL
    private let lock = NSLock()
    private var host: ParakeetHost?
    private var window = SampleWindow()
    private var gate = SpeechGate()
    /// The language whose alphabet the words are kept to (#332), or nil to let the model choose.
    private let alphabet: ParakeetAlphabet?
    /// Serbian only (#204): the script its captions are written in. Applied to what goes out, after the words settle.
    private let script: SerbianScript?
    /// English · British spelling (#419): Parakeet writes American spelling, so what goes out is turned into British.
    private let britishSpelling: Bool
    private var loop: Task<Void, Never>?
    private var continuation: AsyncThrowingStream<RecognizedPiece, Error>.Continuation?
    private var memorySource: DispatchSourceMemoryPressure?
    // Touched only by the decode loop, then by `finish` after the loop has ended.
    private var committer = TailCommitter()
    private var emitter = ParakeetEmitter()
    private var watchdog = SilentEngineWatchdog()
    private var decodeTimes: [Double] = []

    init(modelURL: URL, locale: Locale? = nil) {
        self.modelURL = modelURL
        self.name = "parakeet-" + (locale.flatMap(SealModel.forLanguage) == .parakeetGreek ? Self.greekVariant : Self.variant)
        self.alphabet = locale.flatMap(Self.alphabet(for:))
        self.script = locale.flatMap(SerbianScript.init(locale:))
        self.britishSpelling = locale.map(BritishSpelling.applies) ?? false
    }

    /// Live windows are short, and on little audio the model sometimes starts in the wrong alphabet ("Energija" for
    /// "Энергия", "Смішай" in Polish). The decoder can keep it to one. Set only for the languages #332 added: the
    /// first six were measured without it, and an English session may hold Russian that today comes out as Russian.
    static func alphabet(for locale: Locale) -> ParakeetAlphabet? {
        let code = locale.language.languageCode
        guard code == .greek || CaptionEngineRouting.sealOnlyLocales.contains(where: { $0.language.languageCode == code }) else { return nil }
        return code.flatMap { ParakeetAlphabet(languageCode: $0.identifier) }
    }

    func prepare() async throws {
        if lock.withLock({ self.host != nil }) { return }
        guard FileManager.default.fileExists(atPath: modelURL.path) else { throw SpeechModelError.modelMissing(modelURL) }
        let url = modelURL
        let host = try await Task.detached(priority: .userInitiated) { try ParakeetHost(folder: url) }.value
        // One warm decode, so the first real one is not the slow one.
        _ = try await host.tokens([Float](repeating: 0, count: ParakeetHost.rate))
        lock.withLock { self.host = host }
    }

    func start() async throws -> AsyncThrowingStream<RecognizedPiece, Error> {
        guard let host = lock.withLock({ self.host }) else { throw SpeechModelError.notPrepared }
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: RecognizedPiece.self)
        let source = MemoryPressureWatch.start { [weak self] in self?.onTrigger?($0) }
        lock.withLock {
            self.continuation = continuation
            self.memorySource = source
            self.loop = Task.detached(priority: .userInitiated) { [weak self] in await self?.run(host) }
        }
        return stream
    }

    func feed(buffer: AVAudioPCMBuffer) {}

    func feed(samples16k: [Float], level: Double) {
        lock.withLock { window.append(samples16k, level: level); gate.hear(samples16k) }
    }

    func skip(to seconds: Double) { lock.withLock { window.skip(to: seconds) } }

    /// Asked to settle: the next hop commits every open word, as `finish` does, and decoding carries on.
    private var settleRequested = false
    func settle() { lock.withLock { settleRequested = true } }

    /// Louder than this counts as someone talking for the watchdog: well above a quiet room.
    static let watchdogSpeechDBFS = -40.0

    private func run(_ host: ParakeetHost) async {
        var hop = AdaptiveHop.floor
        var reportedCritical = false
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(hop))
            if Task.isCancelled { break }
            let audioEnd = lock.withLock { window.endTime }
            let shot = lock.withLock { window.take(from: committer.windowStart(audioEnd: audioEnd)) }
            if lock.withLock({ () -> Bool in defer { settleRequested = false }; return settleRequested }), !committer.isSettled {
                let words = await decode(shot.samples, start: shot.start, host: host) ?? []
                let final = committer.finish(decode: words.map { TimedWord(text: $0.text, start: $0.start - shot.start, end: $0.end - shot.start) },
                                             windowStart: shot.start)
                for piece in emitter.pieces(final: final, volatile: []) { yield(piece) }
                continue
            }
            var heard = 0
            var failed = false
            if !lock.withLock({ gate.worthDecoding() }) && committer.isSettled {
                // Silence gate: a quiet table with nothing open costs no decode.
                _ = committer.ingest(decode: [], windowStart: shot.start, audioEnd: shot.end)
            } else if let words = await decode(shot.samples, start: shot.start, host: host) {
                let out = committer.ingest(decode: words.map { TimedWord(text: $0.text, start: $0.start - shot.start, end: $0.end - shot.start) },
                                           windowStart: shot.start, audioEnd: shot.end)
                heard = out.final.count + out.volatile.count
                for piece in emitter.pieces(final: out.final, volatile: out.volatile) { yield(piece) }
            } else {
                failed = true
            }
            let keep = committer.windowStart(audioEnd: shot.end)
            lock.withLock { window.trim(before: keep) }
            if watchdog.observe(seconds: hop, speech: shot.loudest > Self.watchdogSpeechDBFS, words: heard, failed: failed) {
                onTrigger?(.noWordsFromSpeech)
            }
            let thermal = ProcessInfo.processInfo.thermalState
            if thermal == .critical, !reportedCritical { reportedCritical = true; onTrigger?(.thermal(.critical)) }
            hop = AdaptiveHop.next(decodeTimes: decodeTimes, thermal: thermal)
        }
    }

    /// Words in session time, or nil if the decode failed (the next hop tries again).
    private func decode(_ samples: [Float], start: Double, host: ParakeetHost) async -> [TimedWord]? {
        guard !samples.isEmpty else { return [] }
        let minimum = ParakeetHost.minimumSamples
        let padded = samples.count >= minimum ? samples : samples + [Float](repeating: 0, count: minimum - samples.count)
        let began = ContinuousClock.now
        guard let tokens = try? await host.tokens(padded, alphabet: alphabet) else { return nil }
        let d = ContinuousClock.now - began
        let seconds = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        decodeTimes.append(seconds)
        if decodeTimes.count > 5 { decodeTimes.removeFirst(decodeTimes.count - 5) }
        onDecode?(seconds)
        let end = start + Double(samples.count) / SampleWindow.rate
        // Padding is silence after the real audio: anything placed there is cut off at the real end.
        return ParakeetWords.words(from: tokens, vocabulary: host.vocabulary, windowStart: start, restoresSigma: host.lacksFinalSigma)
            .filter { $0.start < end }
            .map { TimedWord(text: $0.text, start: $0.start, end: min($0.end, end)) }
    }

    private func yield(_ piece: RecognizedPiece) {
        let c = lock.withLock { continuation }
        let written = script.map { piece.rewritten($0.render) } ?? piece
        c?.yield(britishSpelling ? written.inBritishSpelling() : written)
    }

    func finish() async {
        let (loop, host) = lock.withLock { (self.loop, self.host) }
        loop?.cancel()
        await loop?.value
        lock.withLock { self.loop = nil; memorySource?.cancel(); memorySource = nil }
        if let host, lock.withLock({ continuation != nil }) {
            let audioEnd = lock.withLock { window.endTime }
            let shot = lock.withLock { window.take(from: committer.windowStart(audioEnd: audioEnd)) }
            let words = await decode(shot.samples, start: shot.start, host: host) ?? []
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

    private func release() { lock.withLock { self.host = nil } }
}

/// The bundled speech model is missing (ADR 0014): fail loudly, never download.
public enum SpeechModelError: Error, Equatable, CustomStringConvertible {
    case modelMissing(URL)
    case notPrepared
    public var description: String {
        switch self {
        case .modelMissing(let url): "The speech model is missing from the app (\(url.lastPathComponent))."
        case .notPrepared: "The speech model was started before it was loaded."
        }
    }
}
