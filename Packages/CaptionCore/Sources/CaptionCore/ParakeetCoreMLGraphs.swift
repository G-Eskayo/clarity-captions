import Accelerate
import CoreML
import Foundation

/// Parakeet's four Core ML graphs from a local folder (#340). It only ever opens the folder it is given: nothing here
/// can fetch a model (ADR 0014).
final class ParakeetCoreMLGraphs: ParakeetGraphs {
    static let encoderHidden = 1024
    static let textHidden = 640
    static let textLayers = 2

    private let frontEnd: MLModel
    private let encoder: MLModel
    private let text: MLModel
    private let joint: MLModel

    private let token: MLMultiArray
    private let one: MLMultiArray
    // The text state in and out. Two pairs, swapped after each run, so a graph never writes over what it is reading.
    private var hidden: (MLMultiArray, MLMultiArray)
    private var cell: (MLMultiArray, MLMultiArray)
    private let encoderStep: MLMultiArray
    private let textStep: MLMultiArray
    private let jointInput: MLDictionaryFeatureProvider

    init(folder: URL) throws {
        func model(_ name: String, _ units: MLComputeUnits) throws -> MLModel {
            let c = MLModelConfiguration()
            c.computeUnits = units
            c.allowLowPrecisionAccumulationOnGPU = true
            return try MLModel(contentsOf: folder.appendingPathComponent(name), configuration: c)
        }
        // The front end runs on the CPU whatever is asked. The rest stay off the GPU, which iOS refuses to an app in
        // the background.
        frontEnd = try model("Preprocessor.mlmodelc", .cpuOnly)
        encoder = try model("Encoder.mlmodelc", .cpuAndNeuralEngine)
        text = try model("Decoder.mlmodelc", .cpuAndNeuralEngine)
        joint = try model("JointDecisionv3.mlmodelc", .cpuAndNeuralEngine)

        token = try MLMultiArray(shape: [1, 1], dataType: .int32)
        one = try MLMultiArray(shape: [1], dataType: .int32)
        one[0] = 1
        func state() throws -> MLMultiArray {
            try MLMultiArray(shape: [NSNumber(value: Self.textLayers), 1, NSNumber(value: Self.textHidden)], dataType: .float32)
        }
        hidden = (try state(), try state())
        cell = (try state(), try state())
        encoderStep = try MLMultiArray(shape: [1, NSNumber(value: Self.encoderHidden), 1], dataType: .float32)
        textStep = try MLMultiArray(shape: [1, NSNumber(value: Self.textHidden), 1], dataType: .float32)
        jointInput = try MLDictionaryFeatureProvider(dictionary: ["encoder_step": encoderStep, "decoder_step": textStep])
    }

    /// `parakeet_vocab.json`: token id to text, for every id before the blank, with none left out.
    static func vocabulary(in folder: URL) throws -> [String] {
        let data = try Data(contentsOf: folder.appendingPathComponent("parakeet_vocab.json"))
        guard let map = try JSONSerialization.jsonObject(with: data) as? [String: String], !map.isEmpty else { throw ParakeetHostError.badVocabulary }
        return try (0..<map.count).map {
            guard let text = map[String($0)] else { throw ParakeetHostError.badVocabulary }
            return text
        }
    }

    func encode(_ samples: [Float], declared: Int, wholeWindow: Bool) async throws -> ParakeetEncoding {
        let audio = try MLMultiArray(shape: [1, NSNumber(value: samples.count)], dataType: .float32)
        samples.withUnsafeBufferPointer { audio.dataPointer.assumingMemoryBound(to: Float.self).update(from: $0.baseAddress!, count: samples.count) }
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = NSNumber(value: declared)
        let mel = try await frontEnd.prediction(from: MLDictionaryFeatureProvider(dictionary: ["audio_signal": audio, "audio_length": length]))
        let features = try Self.array(mel, "mel")
        var melLength = try Self.array(mel, "mel_length")
        if wholeWindow {
            melLength = try MLMultiArray(shape: [1], dataType: .int32)
            melLength[0] = features.shape[2]
        }
        try Task.checkCancellation()
        let out = try await encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["mel": features, "mel_length": melLength]))
        let count = try Self.array(out, "encoder_length")[0].intValue
        let (values, available) = try Self.rows(try Self.array(out, "encoder"), width: Self.encoderHidden)
        return ParakeetEncoding(values: values, hidden: Self.encoderHidden, count: min(count, available))
    }

    func reset() throws {
        for a in [hidden.0, cell.0] { vDSP_vclr(a.dataPointer.assumingMemoryBound(to: Float.self), 1, vDSP_Length(a.count)) }
    }

    func advance(_ id: Int) throws {
        token[0] = NSNumber(value: id)
        let options = MLPredictionOptions()
        options.outputBackings = ["h_out": hidden.1, "c_out": cell.1]
        let out = try text.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "targets": token, "target_length": one, "h_in": hidden.0, "c_in": cell.0]), options: options)
        // Core ML may answer in memory of its own; what it returns is the truth.
        hidden = (try Self.array(out, "h_out"), hidden.0)
        cell = (try Self.array(out, "c_out"), cell.0)
        let (values, n) = try Self.rows(try Self.array(out, "decoder"), width: Self.textHidden)
        guard n == 1 else { throw ParakeetHostError.badOutput("decoder gave \(n) steps") }
        Self.fill(textStep, values[...])
    }

    func decide(_ frame: ArraySlice<Float>, candidates: Bool) throws -> ParakeetDecision {
        guard frame.count == Self.encoderHidden else { throw ParakeetHostError.badOutput("frame of \(frame.count)") }
        Self.fill(encoderStep, frame)
        let out = try joint.prediction(from: jointInput)
        var d = ParakeetDecision(token: try Self.array(out, "token_id")[0].intValue,
                                 probability: try Self.array(out, "token_prob")[0].floatValue,
                                 duration: try Self.array(out, "duration")[0].intValue)
        guard (0...4).contains(d.duration) else { throw ParakeetHostError.badOutput("duration \(d.duration)") }
        if candidates {
            let ids = try Self.array(out, "top_k_ids"), logits = try Self.array(out, "top_k_logits")
            guard ids.count == logits.count else { throw ParakeetHostError.badOutput("candidates") }
            d.candidates = (0..<ids.count).map { (ids[$0].intValue, logits[$0].floatValue) }
        }
        return d
    }

    private static func array(_ out: MLFeatureProvider, _ name: String) throws -> MLMultiArray {
        guard let a = out.featureValue(for: name)?.multiArrayValue else { throw ParakeetHostError.badOutput("no \(name)") }
        return a
    }

    private static func copy(_ from: UnsafePointer<Float>, _ fromStride: Int, _ to: UnsafeMutablePointer<Float>, _ toStride: Int, _ n: Int) {
        // One "row" of width 1 per value: vDSP's strided copy.
        vDSP_mmov(from, to, 1, vDSP_Length(n), vDSP_Length(fromStride), vDSP_Length(toStride))
    }

    /// Writes one step into a `[1, n, 1]` input, whatever stride Core ML gave it.
    private static func fill(_ a: MLMultiArray, _ values: ArraySlice<Float>) {
        let stride = a.strides[1].intValue
        let to = a.dataPointer.assumingMemoryBound(to: Float.self)
        values.withUnsafeBufferPointer { copy($0.baseAddress!, 1, to, stride, $0.count) }
    }

    /// A `[1, width, n]` or `[1, n, width]` output as `n` packed rows of `width`. Outputs can be padded in memory.
    static func rows(_ a: MLMultiArray, width: Int) throws -> (values: [Float], count: Int) {
        let shape = a.shape.map(\.intValue), strides = a.strides.map(\.intValue)
        guard shape.count == 3, shape[0] == 1, a.dataType == .float32, let axis = [1, 2].first(where: { shape[$0] == width }) else {
            throw ParakeetHostError.badOutput("shape \(shape), type \(a.dataType.rawValue)")
        }
        let n = shape[3 - axis], from = a.dataPointer.assumingMemoryBound(to: Float.self)
        let values = [Float](unsafeUninitializedCapacity: n * width) { to, used in
            for i in 0..<n {
                copy(from + i * strides[3 - axis], strides[axis], to.baseAddress! + i * width, 1, width)
            }
            used = n * width
        }
        return (values, n)
    }
}

extension ParakeetHost {
    /// The model in `folder` (the bundled one, or a downloaded pack).
    convenience init(folder: URL) throws {
        self.init(graphs: try ParakeetCoreMLGraphs(folder: folder), vocabulary: try ParakeetCoreMLGraphs.vocabulary(in: folder))
    }
}
