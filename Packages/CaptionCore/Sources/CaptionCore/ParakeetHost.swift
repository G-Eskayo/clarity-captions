import CoreML
import Foundation

// Seal's own Parakeet host (#340, docs/design/cross-device-backend.md): the logic FluidAudio 0.17.5's AsrManager and
// TdtDecoderV3 ran around the four Core ML graphs for one window of up to 15 s, ported from it (Apache-2.0). The plain
// algorithm is `scripts/engine-eval/parakeet_tdt/tdt.py`; what this adds to it is marked "beyond the plain decoder".
// `ParakeetGraphs` is the ModelRunner seam: Core ML here, ONNX Runtime on Android. The audio front end (mel) is itself
// one of the graphs in the pack, so there is no second one to keep in step.

/// The encoder's output for one window: `count` frames of `hidden` values, row-major, one frame per 80 ms.
struct ParakeetEncoding: Sendable {
    let values: [Float]
    let hidden: Int
    /// Frames the encoder says are real (the rest of the window is padding).
    let count: Int
    func frame(_ i: Int) -> ArraySlice<Float> { values[(i * hidden)..<((i + 1) * hidden)] }
}

/// One answer of the joint: the best token, how sure it is, and how many frames to move on (0 to 4).
struct ParakeetDecision: Equatable, Sendable {
    var token: Int
    var probability: Float
    var duration: Int
    /// The next-best tokens and their scores, only when asked for.
    var candidates: [(id: Int, logit: Float)] = []
    static func == (a: Self, b: Self) -> Bool {
        a.token == b.token && a.probability == b.probability && a.duration == b.duration
            && a.candidates.map(\.id) == b.candidates.map(\.id) && a.candidates.map(\.logit) == b.candidates.map(\.logit)
    }
}

/// The four graphs. The text state (what was written so far) lives behind `reset` and `advance`, so a graph can keep
/// it in whatever memory suits it. Used by one decode at a time.
protocol ParakeetGraphs: AnyObject {
    /// `samples` is a full window (`ParakeetHost.windowSamples`); `declared` is how much of it is real.
    /// `wholeWindow` tells the encoder the padding is real too.
    func encode(_ samples: [Float], declared: Int, wholeWindow: Bool) async throws -> ParakeetEncoding
    func reset() throws
    func advance(_ token: Int) throws
    func decide(_ frame: ArraySlice<Float>, candidates: Bool) throws -> ParakeetDecision
}

enum ParakeetHostError: Error, Equatable {
    case tooLong(samples: Int)
    case badOutput(String)
    case badVocabulary
}

/// The alphabet a session's words are kept to (#332).
enum ParakeetAlphabet: Sendable, Equatable {
    case latin, cyrillic, greek

    /// The languages Parakeet reads. Nil for any other.
    init?(languageCode: String) {
        switch languageCode {
        case "en", "es", "fr", "de", "it", "pt", "ro", "nl", "da", "sv", "fi", "hu", "et", "lv", "lt", "mt",
             "pl", "cs", "sk", "sl", "hr", "bs": self = .latin
        // Parakeet hears Serbian as Croatian and writes it in Latin (#204); `SerbianScript` turns it into Cyrillic after.
        case "sr": self = .latin
        case "ru", "uk", "be", "bg": self = .cyrillic
        case "el": self = .greek
        default: return nil
        }
    }

    /// Whether a sub-word token can be written in this alphabet. Digits, spaces and punctuation belong to all three;
    /// A-Z does not belong to Cyrillic or Greek.
    /// - unknownIsSigma: the model has no `ς` and writes "unknown" for it (`ParakeetWords.lacksFinalSigma`), which
    ///   `GreekFinalSigma` turns back: there, in Greek, it's a letter. From a model that has `ς`, unknown is unknown.
    func holds(_ token: String, unknownIsSigma: Bool = true) -> Bool {
        if self == .greek, unknownIsSigma, token.hasSuffix("<unk>") { return true }
        return token.unicodeScalars.allSatisfy { s in
            let v = s.value
            if v == 0x2581 { return true }   // ▁, the word-start mark
            let ascii = (0x20...0x7F).contains(v)
            let latinLetter = (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v)
            switch self {
            case .latin: return ascii || (0xA0...0x24F).contains(v) || (0x300...0x36F).contains(v) || (0x1E00...0x1EFF).contains(v)
            case .cyrillic: return (0x400...0x4FF).contains(v) || (ascii && !latinLetter)
            case .greek: return (0x370...0x3FF).contains(v) || (0x1F00...0x1FFF).contains(v) || (0x300...0x36F).contains(v)
                || (ascii && !latinLetter)
            }
        }
    }
}

/// One sub-word token with its place in the window, in 80 ms frames.
struct ParakeetToken: Equatable, Sendable, Codable {
    var id: Int
    var frame: Int
    var duration: Int
    var probability: Float
}

/// Greedy token-and-duration decoding over one window. Pure apart from the graphs.
/// Time O(frames + tokens) joint runs, space O(tokens).
enum ParakeetDecoder {
    static let maxTokens = 150
    static let flushSteps = 10
    static let flushBlanks = 5

    /// - realFrames: frames the audio itself covers; the encoder may claim more.
    /// - vocabulary: every token before the blank, so the blank's id is their number (8,192 for Ultra, 8,225 for Greek).
    static func decode(_ e: ParakeetEncoding, realFrames: Int, graphs: ParakeetGraphs, vocabulary: [String],
                       alphabet: ParakeetAlphabet?, unknownIsSigma: Bool = true) throws -> [ParakeetToken] {
        let blank = vocabulary.count
        // A model and a vocabulary that don't belong together: refuse, rather than write the wrong words.
        func checked(_ d: ParakeetDecision) throws -> ParakeetDecision {
            guard (0...blank).contains(d.token) else { throw ParakeetHostError.badOutput("token \(d.token) of \(blank)") }
            return d
        }
        guard e.count > 1 else { return [] }
        let limit = min(e.count, realFrames)
        guard limit > 0 else { return [] }
        var out: [ParakeetToken] = []
        try graphs.reset()
        try graphs.advance(blank)   // blank is also the start mark

        var t = 0
        var lastFrame = -1          // where the last token was written
        while t < limit {
            try Task.checkCancellation()
            var d = try checked(graphs.decide(e.frame(t), candidates: alphabet != nil))
            if let alphabet { d = kept(d, to: alphabet, vocabulary: vocabulary, unknownIsSigma: unknownIsSigma) }
            // A blank always moves on, and so does a second token on one frame (beyond the plain decoder, which
            // allows ten): that is what stops a model that is stuck on a frame.
            var step = d.duration
            if step == 0, d.token == blank || t == lastFrame { step = 1 }
            let at = t
            t += step
            // A token that jumps past the end is not taken here: the flush below reads those frames again.
            guard t < limit else { break }
            guard d.token != blank else { continue }
            guard out.count < maxTokens else { break }
            out.append(ParakeetToken(id: d.token, frame: at, duration: step, probability: clamp(d.probability)))
            try graphs.advance(d.token)
            lastFrame = at
        }

        // Beyond the plain decoder: the last word often sits on the last frames, so they are read a few more times.
        var blanks = 0
        for step in 0..<flushSteps where blanks < flushBlanks {
            try Task.checkCancellation()
            let i = [min(t, e.count - 1), limit - 1, max(0, limit - 2)][step % 3]
            let d = try checked(graphs.decide(e.frame(i), candidates: false))
            if d.token == blank {
                blanks += 1
            } else {
                blanks = 0
                out.append(ParakeetToken(id: d.token, frame: min(t, limit - 1), duration: d.duration, probability: clamp(d.probability)))
                try graphs.advance(d.token)
            }
            t = min(t + max(1, d.duration), limit)
        }
        return out
    }

    /// The best candidate in the right alphabet, when the winner is in another one. Silence is never replaced: that
    /// would invent speech.
    static func kept(_ d: ParakeetDecision, to alphabet: ParakeetAlphabet, vocabulary: [String],
                     unknownIsSigma: Bool = true) -> ParakeetDecision {
        func holds(_ id: Int) -> Bool { alphabet.holds(vocabulary[id], unknownIsSigma: unknownIsSigma) }
        // The blank is past the vocabulary's end, so it is never replaced and never a replacement.
        guard vocabulary.indices.contains(d.token), !holds(d.token) else { return d }
        var best: (id: Int, logit: Float)?
        for c in d.candidates where vocabulary.indices.contains(c.id) && holds(c.id) {
            if best == nil || c.logit > best!.logit { best = c }
        }
        guard let best else { return d }
        let top = d.candidates.map(\.logit).max() ?? 0
        let sum = d.candidates.reduce(Float(0)) { $0 + expf($1.logit - top) }
        return ParakeetDecision(token: best.id, probability: top.isFinite && sum > 0 ? expf(best.logit - top) / sum : 0, duration: d.duration)
    }

    private static func clamp(_ p: Float) -> Float { p.isFinite ? max(0, min(1, p)) : 0 }
}

/// One window of audio to tokens, with the retries for a window that comes back empty.
final class ParakeetHost: @unchecked Sendable {
    static let rate = 16_000
    /// The encoder's input: 15 s.
    static let windowSamples = 240_000
    static let samplesPerFrame = 1280
    static let secondsPerFrame = Double(samplesPerFrame) / Double(rate)
    /// Shorter audio than this (0.3 s) is padded by the caller.
    static let minimumSamples = 4_800

    let vocabulary: [String]
    /// This model can't write `ς` (#331): `ParakeetWords` puts it back. The Greek model can, so there nothing is touched.
    let lacksFinalSigma: Bool
    private let graphs: ParakeetGraphs

    init(graphs: ParakeetGraphs, vocabulary: [String]) {
        self.graphs = graphs
        self.vocabulary = vocabulary
        self.lacksFinalSigma = ParakeetWords.lacksFinalSigma(vocabulary)
    }

    /// Ways to describe the same audio differently. On some cuts the model answers nothing at all although there is
    /// speech; one of these usually gets it going (found by FluidAudio, their #909). Tried in this order.
    enum Retry: CaseIterable { case encoderFull, frontEndFull, trimmed, trimmedEncoderFull, trimmedFrontEndFull
        var trims: Bool { self == .trimmed || self == .trimmedEncoderFull || self == .trimmedFrontEndFull }
        var fullEncoder: Bool { self == .encoderFull || self == .trimmedEncoderFull }
        var fullFrontEnd: Bool { self == .frontEndFull || self == .trimmedFrontEndFull }
    }
    static let retryMinimumSamples = 2 * rate
    static let retryMinimumRMS = 0.003       // about -50 dBFS: quieter is silence
    static let retryMinimumConfidence: Float = 0.7
    static let retryMinimumTokens = 2

    /// Tokens for up to 15 s of 16 kHz mono audio.
    func tokens(_ samples: [Float], alphabet: ParakeetAlphabet? = nil) async throws -> [ParakeetToken] {
        guard samples.count <= Self.windowSamples else { throw ParakeetHostError.tooLong(samples: samples.count) }
        guard !samples.isEmpty else { return [] }
        let frames = Self.frames(samples.count)
        let length = min(frames * Self.samplesPerFrame, Self.windowSamples)
        let padded = samples + [Float](repeating: 0, count: Self.windowSamples - samples.count)
        let first = try await run(padded, declared: length, wholeWindow: false, realFrames: Self.frames(length), alphabet)
        guard first.isEmpty, Self.hasSpeechLevel(padded, length) else { return first }
        for retry in Retry.allCases {
            var audio = padded, real = length
            if retry.trims {
                // The last 0.2 s is silenced as well as undeclared: its length alone doesn't change the answer.
                real = max(Self.retryMinimumSamples, length - Self.rate / 5) / Self.samplesPerFrame * Self.samplesPerFrame
                for i in real..<length { audio[i] = 0 }
            }
            let again = try await run(audio, declared: retry.fullFrontEnd ? Self.windowSamples : real,
                                      wholeWindow: retry.fullEncoder, realFrames: Self.frames(real), alphabet)
            // Noise can be coaxed into words too, so only a confident answer counts.
            if again.count >= Self.retryMinimumTokens,
               again.reduce(0, { $0 + $1.probability }) / Float(again.count) >= Self.retryMinimumConfidence { return again }
        }
        return first
    }

    private func run(_ audio: [Float], declared: Int, wholeWindow: Bool, realFrames: Int,
                     _ alphabet: ParakeetAlphabet?) async throws -> [ParakeetToken] {
        try Task.checkCancellation()
        let e = try await graphs.encode(audio, declared: declared, wholeWindow: wholeWindow)
        return try ParakeetDecoder.decode(e, realFrames: realFrames, graphs: graphs, vocabulary: vocabulary, alphabet: alphabet,
                                          unknownIsSigma: lacksFinalSigma)
    }

    static func frames(_ samples: Int) -> Int { (samples + samplesPerFrame - 1) / samplesPerFrame }

    static func hasSpeechLevel(_ samples: [Float], _ length: Int) -> Bool {
        guard length >= retryMinimumSamples else { return false }
        let energy = samples[..<length].reduce(0.0) { $0 + Double($1 * $1) }
        return (energy / Double(length)).squareRoot() >= retryMinimumRMS
    }
}
