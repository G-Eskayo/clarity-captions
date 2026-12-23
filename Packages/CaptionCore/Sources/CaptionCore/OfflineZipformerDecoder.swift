import CoreML
import Foundation

/// One encoder call's result: `frames` rows of `output.count / frames` values (row-major), of which the first
/// `valid` are real and the rest are the window's padding.
struct OfflineEncoding {
    let output: [Float]
    let frames: Int
    let valid: Int
}

/// An offline (non-streaming) zipformer export (#319, #368): Encoder (fbank window + its true length → encoder
/// frames + how many are real), Decoder (the last two tokens) and Joiner. No state survives between encoder calls.
protocol OfflineZipformerNetwork: AnyObject {
    /// Fbank frames the encoder takes per call (3,000 = 30 s for the Vietnamese and Mandarin builds), read from it.
    var window: Int { get }
    /// `count` fbank frames (row-major, 80 each), `count` ≤ `window`; the network pads the rest itself.
    func encode(_ frames: [Float], count: Int) throws -> OfflineEncoding
    /// The last two tokens (-1 for none) → decoder output.
    func decode(_ context: [Int32]) throws -> [Float]
    /// One encoder frame and the decoder output → a logit per token.
    func join(_ encoderFrame: ArraySlice<Float>, _ decoderOut: [Float]) throws -> [Float]
}

/// Audio → tokens for an offline zipformer, the same steps as the scoring path (`scripts/engine-eval/
/// zipformer_coreml/decode.py`: `fbank`, `offline_windows`, `greedy_offline`): Kaldi fbank over the whole clip, cut
/// into encoder windows, greedy search over each window's real frames with the decoder context carried on.
/// O(frames): one encoder call per window, one joiner call per real encoder frame, one decoder call per token.
enum OfflineZipformerSearch {
    static let blank = 0
    static let bins = ZipformerFeatures.bins
    /// Fbank frames per second, and seconds per encoder output frame (the encoder subsamples by four).
    static let fbankRate = 100.0
    static let frameSeconds = 0.04

    /// The whole clip's fbank, row-major: like Kaldi with snip_edges off, round(samples / 160) frames, the edges
    /// mirrored. The frames are the streaming front end's (`ZipformerFeatures`), so the two engines read audio alike.
    static func features(_ samples: [Float]) -> [Float] {
        let count = (samples.count + ZipformerFeatures.shift / 2) / ZipformerFeatures.shift
        guard count > 0, samples.count >= ZipformerFeatures.window / 2 else { return [] }
        var front = ZipformerFeatures()
        front.append(samples)
        front.append(Array(samples.suffix(ZipformerFeatures.window).reversed()))
        return Array(front.takeFrames().prefix(count).joined())
    }

    /// Tokens with their time in seconds from the start of `frames`.
    static func tokens(frames: [Float], network: OfflineZipformerNetwork) throws -> [(token: Int, seconds: Double)] {
        let total = frames.count / bins
        guard total > 0 else { return [] }
        var context: [Int32] = [-1, Int32(blank)]
        var decoderOut = try network.decode(context)
        var out: [(token: Int, seconds: Double)] = []
        for first in stride(from: 0, to: total, by: network.window) {
            let count = min(network.window, total - first)
            let enc = try network.encode(Array(frames[(first * bins)..<((first + count) * bins)]), count: count)
            guard enc.frames > 0, enc.output.count % enc.frames == 0, enc.valid <= enc.frames else {
                throw ZipformerError.badEncoderOutput(enc.output.count)
            }
            let dim = enc.output.count / enc.frames
            let windowStart = Double(first) / fbankRate
            for t in 0..<max(0, enc.valid) {
                let logits = try network.join(enc.output[(t * dim)..<((t + 1) * dim)], decoderOut)
                guard let k = logits.indices.max(by: { logits[$0] < logits[$1] }), k != blank else { continue }
                out.append((k, windowStart + Double(t) * frameSeconds))
                context = [context[1], Int32(k)]
                decoderOut = try network.decode(context)
            }
        }
        return out
    }

    /// 16 kHz samples → words in session time (`windowStart` is where the samples begin).
    static func transcribe(_ samples: [Float], network: OfflineZipformerNetwork, table: [Int: String],
                           windowStart: Double) throws -> [TimedWord] {
        let frames = features(samples)
        guard !frames.isEmpty else { return [] }
        return OfflineZipformerWords.words(from: try tokens(frames: frames, network: network), table: table,
                                           windowStart: windowStart)
    }
}

/// SentencePiece pieces → words, for one decode on its own: a piece starting with "▁" starts a word, the others
/// continue it, control pieces ("<blk>", "<unk>") are skipped. In the Mandarin build every character is its own
/// "▁" piece, so each is a word. Settling words is `TailCommitter`'s job, so nothing is kept between decodes.
enum OfflineZipformerWords {
    /// tokens.txt: "<piece> <id>" per line.
    static func table(from text: String) -> [Int: String] {
        var t: [Int: String] = [:]
        for line in text.split(separator: "\n") {
            guard let space = line.lastIndex(of: " "), let id = Int(line[line.index(after: space)...]) else { continue }
            t[id] = String(line[..<space])
        }
        return t
    }

    /// How long a word may be taken to last after the frame that marked it. A transducer marks each piece at one 40 ms
    /// frame, so a word's end is its start plus 40 ms, and the gap before a character the model wrote late read as a pause
    /// to the line breaker: the last character of a sentence got a line of its own (#417, simulator replay). A real
    /// pause still breaks the line: it needs this much more quiet (1.2 s + 0.6 s).
    static let characterSpan = 0.6

    /// The words with each end moved out to the next word's start, at most `span` after its own: for the line breaks only
    /// (`ParakeetEmitter`'s groups and piece ends), never for settling words or the words' own times. O(words).
    static func spanned(_ words: [TimedWord], span: Double = characterSpan) -> [TimedWord] {
        words.indices.map { i in
            let w = words[i]
            let reach = w.start + span
            let limit = i + 1 < words.count ? min(words[i + 1].start, reach) : reach
            return TimedWord(text: w.text, start: w.start, end: max(w.end, limit))
        }
    }

    static func words(from tokens: [(token: Int, seconds: Double)], table: [Int: String], windowStart: Double) -> [TimedWord] {
        var out: [TimedWord] = []
        for (token, seconds) in tokens {
            guard let piece = table[token], !piece.hasPrefix("<") else { continue }
            let start = windowStart + seconds
            let end = start + OfflineZipformerSearch.frameSeconds
            let text = String(piece.drop(while: { $0 == "\u{2581}" }))
            // A Latin piece straight after a Chinese character starts a word even without "▁": X-ASR sometimes writes
            // "Z" "OOM" after 个, which would glue ZOOM onto it (#417).
            let switchesScript = out.last.flatMap { $0.text.unicodeScalars.last }.map(CaptionSpacing.isUnspaced) == true
                && text.unicodeScalars.first.map { !CaptionSpacing.isUnspaced($0) && !CaptionSpacing.isFullWidthPunctuation($0) } == true
            if piece.hasPrefix("\u{2581}") || out.isEmpty || switchesScript {
                guard !text.isEmpty else { continue }
                out.append(TimedWord(text: text, start: start, end: end))
            } else if let last = out.last {
                out[out.count - 1] = TimedWord(text: last.text + text, start: last.start, end: end)
            }
        }
        return out
    }
}

/// The Core ML build: Encoder, Decoder, Joiner (`.mlmodelc`, or `.mlpackage` compiled on load) and tokens.txt in
/// one folder, as `scripts/models/*-pal*.sha256` packs ship them. CPU and GPU: the ANE compiler rejects this encoder.
final class CoreMLOfflineZipformer: OfflineZipformerNetwork, @unchecked Sendable {
    let window: Int
    let tokens: [Int: String]
    private let encoder: MLModel
    private let decoder: MLModel
    private let joiner: MLModel

    init(folder: URL) throws {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndGPU
        func load(_ name: String) throws -> MLModel {
            let compiled = folder.appendingPathComponent("\(name).mlmodelc")
            if FileManager.default.fileExists(atPath: compiled.path) { return try MLModel(contentsOf: compiled, configuration: config) }
            let package = folder.appendingPathComponent("\(name).mlpackage")
            guard FileManager.default.fileExists(atPath: package.path) else { throw ZipformerError.missingPart(name) }
            return try MLModel(contentsOf: try MLModel.compileModel(at: package), configuration: config)
        }
        encoder = try load("Encoder")
        decoder = try load("Decoder")
        joiner = try load("Joiner")
        guard let text = try? String(contentsOf: folder.appendingPathComponent("tokens.txt"), encoding: .utf8) else {
            throw ZipformerError.missingPart("tokens.txt")
        }
        tokens = OfflineZipformerWords.table(from: text)
        let inputs = encoder.modelDescription.inputDescriptionsByName
        guard inputs["x_lens"] != nil, let shape = inputs["x"]?.multiArrayConstraint?.shape, shape.count == 3,
              shape[2].intValue == OfflineZipformerSearch.bins else {
            throw ZipformerError.missingPart("an offline encoder (x [1, frames, 80] and x_lens)")
        }
        window = shape[1].intValue
    }

    func encode(_ frames: [Float], count: Int) throws -> OfflineEncoding {
        guard count > 0, count <= window, frames.count == count * OfflineZipformerSearch.bins else {
            throw ZipformerError.badEncoderOutput(frames.count)
        }
        let x = try MLMultiArray(shape: [1, NSNumber(value: window), NSNumber(value: OfflineZipformerSearch.bins)], dataType: .float32)
        x.withUnsafeMutableBytes { dst, _ in
            dst.initializeMemory(as: UInt8.self, repeating: 0)
            frames.withUnsafeBytes { dst.copyMemory(from: $0) }
        }
        let lens = try MLMultiArray(shape: [1], dataType: .int32)
        lens[0] = NSNumber(value: count)
        let out = try encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "x": MLFeatureValue(multiArray: x), "x_lens": MLFeatureValue(multiArray: lens)]))
        guard let enc = out.featureValue(for: "encoder_out")?.multiArrayValue, enc.shape.count == 3,
              let n = out.featureValue(for: "encoder_out_lens")?.multiArrayValue else {
            throw ZipformerError.missingPart("encoder_out")
        }
        let frames = enc.shape[1].intValue
        return OfflineEncoding(output: Self.floats(enc), frames: frames, valid: min(frames, n[0].intValue))
    }

    func decode(_ context: [Int32]) throws -> [Float] {
        let y = try MLMultiArray(shape: [1, 2], dataType: .int32)
        y[0] = NSNumber(value: context[0]); y[1] = NSNumber(value: context[1])
        let out = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["y": MLFeatureValue(multiArray: y)]))
        guard let d = out.featureValue(for: "decoder_out")?.multiArrayValue else { throw ZipformerError.missingPart("decoder_out") }
        return Self.floats(d)
    }

    func join(_ encoderFrame: ArraySlice<Float>, _ decoderOut: [Float]) throws -> [Float] {
        let e = try MLMultiArray(shape: [1, NSNumber(value: encoderFrame.count)], dataType: .float32)
        let d = try MLMultiArray(shape: [1, NSNumber(value: decoderOut.count)], dataType: .float32)
        e.withUnsafeMutableBytes { dst, _ in Array(encoderFrame).withUnsafeBytes { dst.copyMemory(from: $0) } }
        d.withUnsafeMutableBytes { dst, _ in decoderOut.withUnsafeBytes { dst.copyMemory(from: $0) } }
        let out = try joiner.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "encoder_out": MLFeatureValue(multiArray: e), "decoder_out": MLFeatureValue(multiArray: d)]))
        guard let l = out.featureValue(for: "logit")?.multiArrayValue else { throw ZipformerError.missingPart("logit") }
        return Self.floats(l)
    }

    /// Row-major floats whatever the array's strides or element type (Core ML may hand back fp16 or padded rows).
    private static func floats(_ a: MLMultiArray) -> [Float] {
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
