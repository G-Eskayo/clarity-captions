import CoreML
import Foundation

/// The Core ML side of the ModelRunner seam (#340): runs the shipped Sortformer graph
/// (`Sortformer_v2.1.mlmodelc`, pal6 or fp16) with fixed input shapes, zero-padded past each valid length, exactly as
/// FluidAudio's SortformerModels.runMainModel fed it. Android runs the same graph's ONNX build behind the same seam.
final class SortformerCoreMLStep: SortformerStep {
    private let model: MLModel
    private let config: SortformerStreamConfig
    private let chunk: MLMultiArray, spkcache: MLMultiArray, fifo: MLMultiArray
    private let chunkLength: MLMultiArray, spkcacheLength: MLMultiArray, fifoLength: MLMultiArray
    private let inputs: MLDictionaryFeatureProvider

    init(model: MLModel, config: SortformerStreamConfig) throws {
        self.model = model
        self.config = config
        func floats(_ rows: Int, _ cols: Int) throws -> MLMultiArray {
            try MLMultiArray(shape: [1, NSNumber(value: rows), NSNumber(value: cols)], dataType: .float32)
        }
        chunk = try floats(config.chunkMelFrames, SortformerMel.mels)
        spkcache = try floats(config.spkcacheLen, config.embDim)
        fifo = try floats(config.fifoLen, config.embDim)
        chunkLength = try MLMultiArray(shape: [1], dataType: .int32)
        spkcacheLength = try MLMultiArray(shape: [1], dataType: .int32)
        fifoLength = try MLMultiArray(shape: [1], dataType: .int32)
        inputs = try MLDictionaryFeatureProvider(dictionary: [
            "chunk": MLFeatureValue(multiArray: chunk), "chunk_lengths": MLFeatureValue(multiArray: chunkLength),
            "spkcache": MLFeatureValue(multiArray: spkcache),
            "spkcache_lengths": MLFeatureValue(multiArray: spkcacheLength),
            "fifo": MLFeatureValue(multiArray: fifo), "fifo_lengths": MLFeatureValue(multiArray: fifoLength),
        ])
    }

    private static func fill(_ array: MLMultiArray, with values: [Float]) {
        let p = array.dataPointer.bindMemory(to: Float.self, capacity: array.count)
        let n = min(values.count, array.count)
        values.withUnsafeBufferPointer { p.update(from: $0.baseAddress!, count: n) }
        if n < array.count { (p + n).initialize(repeating: 0, count: array.count - n) }
    }

    static func floats(_ value: MLFeatureValue?) -> [Float]? {
        guard let array = value?.multiArrayValue else { return nil }
        return MLShapedArray<Float>(converting: array).scalars
    }

    func run(chunk: [Float], chunkFrames: Int, spkcache: [Float], spkcacheFrames: Int,
             fifo: [Float], fifoFrames: Int) throws -> SortformerStepOutput {
        Self.fill(self.chunk, with: chunk)
        Self.fill(self.spkcache, with: spkcache)
        Self.fill(self.fifo, with: fifo)
        chunkLength[0] = NSNumber(value: Int32(chunkFrames))
        spkcacheLength[0] = NSNumber(value: Int32(spkcacheFrames))
        fifoLength[0] = NSNumber(value: Int32(fifoFrames))
        let out = try model.prediction(from: inputs)
        // Output names carry `_out` (macOS 26 refuses an output named like an input); older exports don't.
        func value(_ name: String) -> MLFeatureValue? { out.featureValue(for: name + "_out") ?? out.featureValue(for: name) }
        guard let preds = Self.floats(value("speaker_preds")),
              let embs = Self.floats(value("chunk_pre_encoder_embs")),
              let length = value("chunk_pre_encoder_lengths")?.multiArrayValue, length.count > 0 else {
            throw SortformerModelError.missingOutputs(out.featureNames.sorted())
        }
        let frames = length[0].intValue
        return SortformerStepOutput(predictions: preds, embeddings: Array(embs.prefix(frames * config.embDim)),
                                    embeddingFrames: frames)
    }
}

enum SortformerModelError: Error, Equatable {
    case missingOutputs([String])
}
