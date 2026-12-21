import CoreML
import Foundation

/// Offline Zipformer: processes frames without streaming state, like Parakeet for window decoding.
/// Three networks: Encoder (stateless), Decoder, Joiner. Encoder takes `window` frames, outputs
/// `outFrames` frames with `dim` dimensions each; Decoder outputs `dim` per token pair; Joiner combines them.
protocol OfflineZipformerNetwork: AnyObject {
    /// One window of `window` fbank frames (row-major, 80 per frame) → encoder frames.
    /// Returns (output, validOutFrames): output is row-major, `validOutFrames * dim` elements.
    /// Used for content-based windowing: frame 0..validOutFrames-1 are real; rest are padding.
    func encode(_ frames: [Float], validFrames: Int) throws -> (output: [Float], validOutFrames: Int)
    /// The last two tokens (-1 for none) → decoder output (`dim`).
    func decode(_ context: [Int32]) throws -> [Float]
    /// One encoder frame and the decoder output → a logit per token.
    func join(_ encoderFrame: ArraySlice<Float>, _ decoderOut: [Float]) throws -> [Float]
    var dim: Int { get }
    /// Encoder input window size in frames.
    var window: Int { get }
}

/// Offline search: fbank frames in, one joiner call per valid encoder output frame, at most one token per frame.
/// Greedy: take the highest logit. No streaming state; each call is independent.
/// O(frames) per audio; memory one window + tokens list.
struct OfflineZipformerSearch {
    static let blank = 0
    static let frameSeconds = 0.04
    static let outFrames = 32  // Zipformer's standard output size per window

    /// Greedy search over one window of frames. Returns tokens with their encoder frames (from search start).
    /// - `frames`: fbank frames of any length.
    /// - `network`: the encoder, decoder, joiner.
    /// - `startFrame`: the encoder frame offset (for sessions with multiple windows).
    /// - Returns: tokens and their encoder frame times.
    static func greedy(_ frames: [Float], network: OfflineZipformerNetwork, startFrame: Int = 0) throws -> [(token: Int, frame: Int)] {
        guard !frames.isEmpty else { return [] }
        let frameCount = frames.count / 80
        guard frameCount > 0 else { return [] }

        var out: [(Int, Int)] = []
        var context: [Int32] = [-1, Int32(blank)]
        var decoderOut = try network.decode(context)

        let (enc, validOut) = try network.encode(frames, validFrames: frameCount)
        let d = network.dim

        guard enc.count == outFrames * d else { throw ZipformerError.badEncoderOutput(enc.count) }

        for t in 0..<validOut {
            let logits = try network.join(enc[(t * d)..<((t + 1) * d)], decoderOut)
            guard let k = logits.indices.max(by: { logits[$0] < logits[$1] }) else { continue }
            if k != blank {
                out.append((k, startFrame + t))
                context = [context[1], Int32(k)]
                decoderOut = try network.decode(context)
            }
        }
        return out
    }
}

/// Offline SentencePiece pieces to words (#220): same as ZipformerWords but can be used without streaming.
struct OfflineZipformerWords {
    let table: [Int: String]
    var settleAfter = 0.8
    private var open: [(text: String, start: Double, end: Double)] = []

    init(table: [Int: String]) { self.table = table }

    /// tokens.txt: "<piece> <id>" per line.
    static func table(from text: String) -> [Int: String] {
        var t: [Int: String] = [:]
        for line in text.split(separator: "\n") {
            guard let space = line.lastIndex(of: " "), let id = Int(line[line.index(after: space)...]) else { continue }
            t[id] = String(line[..<space])
        }
        return t
    }

    /// Tokens to words, shifted from search time to session time.
    /// - `tokens`: (token ID, encoder frame) pairs.
    /// - `sessionStartFrame`: encoder frame of the session start (for multi-window sessions).
    /// - `decodedSeconds`: session audio time of the last frame.
    /// - Returns: (final words, volatile open words).
    mutating func words(from tokens: [(token: Int, frame: Int)], sessionStartFrame: Int = 0, decodedSeconds: Double = 0) -> (final: [TimedWord], volatile: [TimedWord]) {
        var final: [TimedWord] = []
        for (token, frame) in tokens {
            guard let piece = table[token], !piece.hasPrefix("<") else { continue }
            let frameWithinSession = frame - sessionStartFrame
            let start = Double(frameWithinSession) * OfflineZipformerSearch.frameSeconds
            let end = start + OfflineZipformerSearch.frameSeconds
            if piece.hasPrefix("\u{2581}") || open.isEmpty {
                final += open.map { TimedWord(text: $0.text, start: $0.start, end: $0.end) }
                open = [(String(piece.drop(while: { $0 == "\u{2581}" })), start, end)]
            } else {
                open[open.count - 1].text += piece
                open[open.count - 1].end = end
            }
        }
        open.removeAll { $0.text.isEmpty }
        if let last = open.last, decodedSeconds - last.end >= settleAfter {
            final += open.map { TimedWord(text: $0.text, start: $0.start, end: $0.end) }
            open = []
        }
        return (final, open.map { TimedWord(text: $0.text, start: $0.start, end: $0.end) })
    }

    /// Everything open becomes final (finish, settle).
    mutating func flush() -> [TimedWord] {
        defer { open = [] }
        return open.map { TimedWord(text: $0.text, start: $0.start, end: $0.end) }
    }
}

/// Core ML offline Zipformer: Encoder, Decoder, Joiner (no state) + tokens.txt in one folder.
/// CPU and GPU only: the ANE compiler rejects this encoder.
final class CoreMLOfflineZipformer: OfflineZipformerNetwork {
    let dim: Int
    let window: Int
    let tokens: [Int: String]
    private let encoder: MLModel
    private let decoder: MLModel
    private let joiner: MLModel
    private let outFrames: Int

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
        let tokenURL = folder.appendingPathComponent("tokens.txt")
        guard let text = try? String(contentsOf: tokenURL, encoding: .utf8) else { throw ZipformerError.missingPart("tokens.txt") }
        tokens = OfflineZipformerWords.table(from: text)

        guard let encDesc = encoder.modelDescription.inputDescriptionsByName["x"],
              let shape = encDesc.multiArrayConstraint?.shape,
              shape.count >= 2 else {
            throw ZipformerError.missingPart("Encoder window")
        }
        window = shape[1].intValue

        dim = 512
        outFrames = OfflineZipformerSearch.outFrames
    }

    func encode(_ frames: [Float], validFrames: Int) throws -> (output: [Float], validOutFrames: Int) {
        guard frames.count % 80 == 0, frames.count / 80 <= window else { throw ZipformerError.badEncoderOutput(frames.count) }
        let padded = frames.count < window * 80 ? frames + [Float](repeating: 0, count: window * 80 - frames.count) : frames

        let x = try MLMultiArray(shape: [1, NSNumber(value: window), 80], dataType: .float32)
        padded.withUnsafeBufferPointer { src in
            x.withUnsafeMutableBytes { dst, _ in dst.copyMemory(from: UnsafeRawBufferPointer(src)) }
        }
        let out = try encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["x": MLFeatureValue(multiArray: x)]))
        guard let enc = out.featureValue(for: "encoder_out")?.multiArrayValue else { throw ZipformerError.missingPart("encoder_out") }
        let result = Self.floats(enc)
        return (result, validFrames)
    }

    func decode(_ context: [Int32]) throws -> [Float] {
        let y = try MLMultiArray(shape: [1, 2], dataType: .int32)
        y[0] = NSNumber(value: context[0]); y[1] = NSNumber(value: context[1])
        let out = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["y": MLFeatureValue(multiArray: y)]))
        guard let d = out.featureValue(for: "decoder_out")?.multiArrayValue else { throw ZipformerError.missingPart("decoder_out") }
        return Self.floats(d)
    }

    func join(_ encoderFrame: ArraySlice<Float>, _ decoderOut: [Float]) throws -> [Float] {
        let e = try MLMultiArray(shape: [1, NSNumber(value: dim)], dataType: .float32)
        let d = try MLMultiArray(shape: [1, NSNumber(value: dim)], dataType: .float32)
        for (i, v) in encoderFrame.enumerated() { e[i] = NSNumber(value: v) }
        for (i, v) in decoderOut.enumerated() { d[i] = NSNumber(value: v) }
        let out = try joiner.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "encoder_out": MLFeatureValue(multiArray: e), "decoder_out": MLFeatureValue(multiArray: d)]))
        guard let l = out.featureValue(for: "logit")?.multiArrayValue else { throw ZipformerError.missingPart("logit") }
        return Self.floats(l)
    }

    private static func floats(_ a: MLMultiArray) -> [Float] {
        if a.dataType == .float32, a.strides.last == 1 {
            return a.withUnsafeBufferPointer(ofType: Float.self) { Array($0.prefix(a.count)) }
        }
        return (0..<a.count).map { a[$0].floatValue }
    }
}
