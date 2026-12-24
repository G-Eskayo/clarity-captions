import Accelerate
import CoreML
import Foundation

/// NeMo's mel front end for the per-language FastConformers (#320, #428): the Swift twin of
/// `scripts/engine-eval/fastconformer_coreml/frontend.py`, which the scoring path uses and which was checked against
/// NeMo's own preprocessor export. 16 kHz in [-1, 1]; pre-emphasis 0.97; a symmetric 400-sample Hann window in a
/// 512-point FFT every 160 samples, centred (`torch.stft(center=True)`, zero padded); power spectrum; 80 Slaney mels
/// from 0 to 8 kHz; log(x + 2^-24); then each mel row normalised over the clip's frames (mean 0, unbiased std + 1e-5).
/// `samples / 160` frames (NeMo's `get_seq_len`). No dither.
///
/// One clip at a time: every frame's spectrum is one matrix product (frames × 400 by 400 × 514), O(frames) time and
/// memory. A 15 s window is 1,500 frames, about 0.3 G multiply-adds on Accelerate.
enum FastConformerFeatures {
    static let rate = 16_000
    static let hop = 160
    static let window = 400
    static let bins = 80
    private static let fft = 512
    private static let logGuard = Float(pow(2.0, -24.0))
    private static let stdEpsilon: Float = 1e-5

    /// Mel-major features: `bins` rows of `frames` values each (row r, frame t at r * frames + t), and the frame count.
    static func features(_ samples: [Float]) -> (values: [Float], frames: Int) {
        let frames = samples.count / hop
        guard frames > 0 else { return ([], 0) }
        // Pre-emphasis; the first sample is kept as it is (NeMo's).
        var y = [Float](repeating: 0, count: samples.count)
        y[0] = samples[0]
        for i in 1..<samples.count { y[i] = samples[i] - 0.97 * samples[i - 1] }
        // Frame t's window covers y[t * 160 - 200 ..< t * 160 + 200]; zero outside the clip. The window sits 56
        // samples into a 512-sample frame: a shift, which changes the phase of each bin but not its power.
        let lead = window / 2
        var framed = [Float](repeating: 0, count: frames * window)
        for t in 0..<frames {
            let first = t * hop - lead
            let lo = max(0, -first), hi = min(window, y.count - first)
            guard lo < hi else { continue }
            for i in lo..<hi { framed[t * window + i] = y[first + i] * hann[i] }
        }
        let n = fft / 2 + 1
        var spectrum = [Float](repeating: 0, count: frames * 2 * n)
        framed.withUnsafeBufferPointer { fp in
            basis.withUnsafeBufferPointer { bp in
                spectrum.withUnsafeMutableBufferPointer { sp in
                    vDSP_mmul(fp.baseAddress!, 1, bp.baseAddress!, 1, sp.baseAddress!, 1, vDSP_Length(frames),
                              vDSP_Length(2 * n), vDSP_Length(window))
                }
            }
        }
        var power = [Float](repeating: 0, count: frames * n)
        for t in 0..<frames {
            let row = t * 2 * n
            for k in 0..<n {
                let re = spectrum[row + k], im = spectrum[row + n + k]
                power[t * n + k] = re * re + im * im
            }
        }
        var mel = [Float](repeating: 0, count: frames * bins)   // frame-major
        power.withUnsafeBufferPointer { pp in
            melBanks.withUnsafeBufferPointer { mp in
                mel.withUnsafeMutableBufferPointer { op in
                    vDSP_mmul(pp.baseAddress!, 1, mp.baseAddress!, 1, op.baseAddress!, 1, vDSP_Length(frames),
                              vDSP_Length(bins), vDSP_Length(n))
                }
            }
        }
        var out = [Float](repeating: 0, count: bins * frames)   // mel-major
        for b in 0..<bins {
            var row = [Float](repeating: 0, count: frames)
            for t in 0..<frames { row[t] = log(mel[t * bins + b] + logGuard) }
            let mean = vDSP.mean(row)
            var std: Float = 0
            if frames > 1 {
                var ss: Float = 0
                for v in row { ss += (v - mean) * (v - mean) }
                std = (ss / Float(frames - 1)).squareRoot()
            }
            let scale = 1 / (std + stdEpsilon)
            for t in 0..<frames { out[b * frames + t] = (row[t] - mean) * scale }
        }
        return (out, frames)
    }

    /// Symmetric Hann (torch.hann_window(400, periodic=False)).
    private static let hann: [Float] = (0..<window).map {
        Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(window - 1)))
    }

    /// window × (cos for bins 0…256, then −sin for bins 0…256), row-major.
    private static let basis: [Float] = {
        let n = fft / 2 + 1
        var b = [Float](repeating: 0, count: window * 2 * n)
        for t in 0..<window {
            for k in 0..<n {
                let a = 2 * Double.pi * Double(k * t % fft) / Double(fft)
                b[t * 2 * n + k] = Float(cos(a))
                b[t * 2 * n + n + k] = Float(-sin(a))
            }
        }
        return b
    }()

    /// 257 × 80 Slaney-normalised triangular filters on librosa's Slaney mel scale, 0 to 8 kHz, row-major.
    private static let melBanks: [Float] = {
        let n = fft / 2 + 1
        let fsp = 200.0 / 3.0, minLogHz = 1000.0, minLogMel = minLogHz / fsp, logStep = log(6.4) / 27.0
        func toMel(_ hz: Double) -> Double { hz >= minLogHz ? minLogMel + log(hz / minLogHz) / logStep : hz / fsp }
        func toHz(_ m: Double) -> Double { m >= minLogMel ? minLogHz * exp(logStep * (m - minLogMel)) : fsp * m }
        let lo = toMel(0), hi = toMel(Double(rate) / 2)
        let points = (0..<(bins + 2)).map { toHz(lo + Double($0) * (hi - lo) / Double(bins + 1)) }
        var m = [Float](repeating: 0, count: n * bins)
        for b in 0..<bins {
            let left = points[b], centre = points[b + 1], right = points[b + 2]
            let norm = 2 / (right - left)
            for k in 0..<n {
                let f = Double(k) * Double(rate) / Double(fft)
                let w = max(0, min((f - left) / (centre - left), (right - f) / (right - centre)))
                m[k * bins + b] = Float(w * norm)
            }
        }
        return m
    }()
}

/// What one encoder call gives: `frames` rows of `vocab` log-probabilities (row-major), of which `valid` are real.
/// Each row is `subsampling` feature frames (10 ms each): 4 for IndicConformer, 8 for NVIDIA's FastConformers.
struct CTCOutput {
    let logprobs: [Float]
    let frames: Int
    let vocab: Int
    let valid: Int
    var subsampling = 4
}

/// A FastConformer CTC export (#320, #428): mel features of a fixed window plus their true length → per-frame
/// log-probabilities. Offline (full attention), so nothing survives between calls.
protocol FastConformerCTCNetwork: AnyObject {
    /// Feature frames per call (3,000 = 30 s for the Hindi build), read from the model.
    var window: Int { get }
    /// `count` ≤ `window` frames, mel-major (80 rows of `count`); the network pads the rest itself.
    func logprobs(_ features: [Float], count: Int) throws -> CTCOutput
}

enum FastConformerError: Error, Equatable {
    case missingPart(String)
    case badOutput(Int)
}

/// Audio → words for a FastConformer CTC model: the scoring path's steps (`fastconformer_coreml/shard.py`): the mel
/// over the clip, one encoder call per window, greedy CTC (best token per frame, repeats merged, blanks dropped).
/// O(frames × vocab) after the encoder.
enum FastConformerCTCSearch {
    /// Real output frames for `count` feature frames: one stride-2 convolution (kernel 3, padding 1) per halving,
    /// two for IndicConformer's 4× subsampling, three for 8×.
    static func outputFrames(_ count: Int, subsampling: Int = 4) -> Int {
        var n = count, s = subsampling
        while s > 1 { n = (n + 2 - 3) / 2 + 1; s /= 2 }
        return max(0, n)
    }

    /// (token, seconds from the start of `samples`, the frame's length) for every token the best path emits.
    static func tokens(_ samples: [Float], network: FastConformerCTCNetwork, blank: Int) throws -> [CTCToken] {
        var out: [CTCToken] = []
        let step = network.window * FastConformerFeatures.hop
        for first in stride(from: 0, to: samples.count, by: step) {
            let chunk = Array(samples[first..<min(first + step, samples.count)])
            let (features, count) = FastConformerFeatures.features(chunk)
            guard count > 0 else { continue }
            let r = try network.logprobs(features, count: count)
            guard r.vocab > blank, r.logprobs.count == r.frames * r.vocab, r.valid <= r.frames else {
                throw FastConformerError.badOutput(r.logprobs.count)
            }
            let start = Double(first) / Double(FastConformerFeatures.rate)
            let frameSeconds = Double(r.subsampling * FastConformerFeatures.hop) / Double(FastConformerFeatures.rate)
            var previous = -1
            for t in 0..<r.valid {
                var best = 0
                var bestValue = -Float.infinity
                for k in 0..<r.vocab where r.logprobs[t * r.vocab + k] > bestValue { bestValue = r.logprobs[t * r.vocab + k]; best = k }
                if best != previous && best != blank { out.append((best, start + Double(t) * frameSeconds, frameSeconds)) }
                previous = best
            }
        }
        return out
    }

    /// 16 kHz samples → words in session time (`windowStart` is where the samples begin).
    static func transcribe(_ samples: [Float], network: FastConformerCTCNetwork, vocab: FastConformerVocab,
                           windowStart: Double) throws -> [TimedWord] {
        FastConformerWords.words(from: try tokens(samples, network: network, blank: vocab.blank), vocab: vocab,
                                 windowStart: windowStart)
    }
}

typealias CTCToken = (token: Int, seconds: Double, frame: Double)

/// vocab.txt of a NeMo SentencePiece CTC model: "<piece> <id>" per line, ids 0…n-1, "<blk>" the blank (else the id
/// after the last piece, NeMo's convention).
struct FastConformerVocab: Sendable, Equatable {
    let pieces: [String]
    let blank: Int

    init(pieces: [String], blank: Int) {
        self.pieces = pieces
        self.blank = blank
    }

    init(text: String) throws {
        var pairs: [(Int, String)] = []
        for line in text.split(whereSeparator: \.isNewline) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let space = line.lastIndex(of: " "), let id = Int(line[line.index(after: space)...]) else {
                throw FastConformerError.missingPart("vocab.txt line \(line)")
            }
            pairs.append((id, String(line[..<space])))
        }
        pairs.sort { $0.0 < $1.0 }
        guard !pairs.isEmpty, pairs.enumerated().allSatisfy({ $0.offset == $0.element.0 }) else {
            throw FastConformerError.missingPart("vocab.txt ids 0…n-1")
        }
        pieces = pairs.map(\.1)
        blank = pieces.firstIndex(of: "<blk>") ?? pieces.count
    }
}

/// SentencePiece pieces → words, safe for Devanagari (#428). A piece starting with "▁" starts a word, others continue
/// it; control pieces ("<unk>", "<blk>") are dropped. Each word is NFC, so a nukta or a vowel sign is one character
/// with its consonant. A word may not start with a combining mark (a vowel sign, virama, nukta or candrabindu with no
/// letter before it would show as a dotted circle): the mark joins the word before, or is dropped if there is none.
/// Likewise a virama (halant) can only follow a consonant: one the model wrote after a vowel letter or a sign
/// ("अ्ठानवे" for अट्ठानवे, seen in #428's break-it run) is dropped.
enum FastConformerWords {
    static func words(from tokens: [CTCToken], vocab: FastConformerVocab, windowStart: Double) -> [TimedWord] {
        var out: [TimedWord] = []
        var current: (text: String, start: Double, end: Double)?
        func close() {
            guard let c = current else { return }
            current = nil
            let text = strayViramasDropped(c.text.precomposedStringWithCanonicalMapping)
            guard !text.isEmpty else { return }
            if let first = text.unicodeScalars.first, isMark(first) {
                let marks = String(String.UnicodeScalarView(text.unicodeScalars.prefix(while: isMark)))
                let rest = String(String.UnicodeScalarView(text.unicodeScalars.drop(while: isMark)))
                if let last = out.popLast() {
                    out.append(TimedWord(text: (last.text + marks).precomposedStringWithCanonicalMapping,
                                         start: last.start, end: rest.isEmpty ? c.end : last.end))
                }
                if !rest.isEmpty { out.append(TimedWord(text: rest, start: c.start, end: c.end)) }
                return
            }
            out.append(TimedWord(text: text, start: c.start, end: c.end))
        }
        for (token, seconds, frame) in tokens {
            guard token >= 0, token < vocab.pieces.count else { continue }
            let piece = vocab.pieces[token]
            if piece.hasPrefix("<") && piece.hasSuffix(">") { continue }
            let start = windowStart + seconds, end = start + frame
            let body = String(piece.drop(while: { $0 == "\u{2581}" }))
            if piece.hasPrefix("\u{2581}") || current == nil {
                close()
                current = (body, start, end)
            } else if var c = current {
                c.text += body
                c.end = end
                current = c
            }
        }
        close()
        return out
    }

    /// U+094D after anything but a Devanagari consonant (or the nukta that follows one) is removed. O(scalars).
    static func strayViramasDropped(_ text: String) -> String {
        guard text.unicodeScalars.contains("\u{094D}") else { return text }
        var out = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for s in text.unicodeScalars {
            if s == "\u{094D}", !(previous.map(isConsonantOrNukta) ?? false) { continue }
            out.append(s)
            previous = s
        }
        return String(out)
    }

    private static func isConsonantOrNukta(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x0915...0x0939, 0x0958...0x095F, 0x0978...0x097F, 0x093C: true
        default: false
        }
    }

    private static func isMark(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }
}

/// The Core ML build: `FastConformerCTC.mlmodelc` (or `.mlpackage`, compiled on load) and `vocab.txt` in one folder,
/// as `scripts/models/hi-indicconformer-pal*.sha256` packs ship them. Input `audio_signal` [1, 80, window] and
/// `length` [1]; output `logprobs` [1, window / subsampling, vocab].
final class CoreMLFastConformerCTC: FastConformerCTCNetwork, @unchecked Sendable {
    static let modelName = "FastConformerCTC"
    let window: Int
    let vocab: FastConformerVocab
    /// Feature frames per output frame, from the model's own shapes (750 rows for a 3,000-frame window: 4).
    let subsampling: Int
    private let outputName: String
    private let model: MLModel

    init(folder: URL, computeUnits: MLComputeUnits = .cpuAndGPU) throws {
        let config = MLModelConfiguration()
        config.computeUnits = computeUnits
        let compiled = folder.appendingPathComponent("\(Self.modelName).mlmodelc")
        let package = folder.appendingPathComponent("\(Self.modelName).mlpackage")
        if FileManager.default.fileExists(atPath: compiled.path) {
            model = try MLModel(contentsOf: compiled, configuration: config)
        } else if FileManager.default.fileExists(atPath: package.path) {
            model = try MLModel(contentsOf: try MLModel.compileModel(at: package), configuration: config)
        } else {
            throw FastConformerError.missingPart(Self.modelName)
        }
        guard let text = try? String(contentsOf: folder.appendingPathComponent("vocab.txt"), encoding: .utf8) else {
            throw FastConformerError.missingPart("vocab.txt")
        }
        vocab = try FastConformerVocab(text: text)
        let inputs = model.modelDescription.inputDescriptionsByName
        guard inputs["length"] != nil, let shape = inputs["audio_signal"]?.multiArrayConstraint?.shape, shape.count == 3,
              shape[1].intValue == FastConformerFeatures.bins else {
            throw FastConformerError.missingPart("a CTC encoder (audio_signal [1, 80, frames] and length)")
        }
        window = shape[2].intValue
        guard let name = model.modelDescription.outputDescriptionsByName.keys.sorted().first,
              let out = model.modelDescription.outputDescriptionsByName[name]?.multiArrayConstraint?.shape, out.count == 3,
              out[1].intValue > 0, window % out[1].intValue == 0 else {
            throw FastConformerError.missingPart("logprobs [1, frames, vocab]")
        }
        outputName = name
        subsampling = window / out[1].intValue
    }

    func logprobs(_ features: [Float], count: Int) throws -> CTCOutput {
        let bins = FastConformerFeatures.bins
        guard count > 0, count <= window, features.count == count * bins else { throw FastConformerError.badOutput(features.count) }
        let x = try MLMultiArray(shape: [1, NSNumber(value: bins), NSNumber(value: window)], dataType: .float32)
        x.withUnsafeMutableBytes { raw, strides in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            let dst = raw.bindMemory(to: Float.self)
            let rowStride = strides[1]
            features.withUnsafeBufferPointer { src in
                for b in 0..<bins {
                    (dst.baseAddress! + b * rowStride).update(from: src.baseAddress! + b * count, count: count)
                }
            }
        }
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = NSNumber(value: count)
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "audio_signal": MLFeatureValue(multiArray: x), "length": MLFeatureValue(multiArray: length)]))
        guard let l = out.featureValue(for: outputName)?.multiArrayValue, l.shape.count == 3 else {
            throw FastConformerError.missingPart("logprobs")
        }
        let frames = l.shape[1].intValue, v = l.shape[2].intValue
        return CTCOutput(logprobs: CoreMLArrays.floats(l), frames: frames, vocab: v,
                         valid: min(frames, FastConformerCTCSearch.outputFrames(count, subsampling: subsampling)),
                         subsampling: subsampling)
    }
}

/// Row-major floats from an MLMultiArray whatever its strides or element type (Core ML may hand back fp16 or padded rows).
enum CoreMLArrays {
    static func floats(_ a: MLMultiArray) -> [Float] {
        let shape = a.shape.map(\.intValue), strides = a.strides.map(\.intValue)
        var expected = 1, contiguous = true
        for d in shape.indices.reversed() { contiguous = contiguous && strides[d] == expected; expected *= shape[d] }
        if a.dataType == .float32, contiguous {
            return a.withUnsafeBufferPointer(ofType: Float.self) { Array($0.prefix(a.count)) }
        }
        var out = [Float](); out.reserveCapacity(a.count)
        var index = [Int](repeating: 0, count: shape.count)
        for _ in 0..<a.count {
            out.append(a[index.map { NSNumber(value: $0) }].floatValue)
            var d = shape.count - 1
            while d >= 0 { index[d] += 1; if index[d] < shape[d] { break }; index[d] = 0; d -= 1 }
        }
        return out
    }
}
