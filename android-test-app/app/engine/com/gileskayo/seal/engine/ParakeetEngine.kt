package com.gileskayo.seal.engine

import com.gileskayo.seal.core.TokenWords
import com.gileskayo.seal.measure.CaptionWord
import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineTransducerModelConfig
import java.io.File

/**
 * Parakeet v3 int8 (the sherpa-onnx export, the pack #375's fetch_models.py names) through sherpa-onnx's offline
 * recognizer: one decode of one window of audio, as words with times relative to the window.
 * The pack holds encoder.int8.onnx, decoder.int8.onnx, joiner.int8.onnx and tokens.txt, in a folder or (an install-time
 * Play asset pack, #437) inside the app's APKs.
 */
class ParakeetEngine(model: ModelFiles, val threads: Int = THREADS, val provider: String = "cpu") : AutoCloseable {
    constructor(packDir: File, threads: Int = THREADS, provider: String = "cpu") : this(ModelFiles.folder(packDir), threads, provider)

    private val recognizer: OfflineRecognizer

    init {
        val need = listOf("encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt")
        val missing = need.filterNot { model.has(it) }
        require(missing.isEmpty()) { "speech pack incomplete in $model: missing ${missing.joinToString()}" }
        recognizer = OfflineRecognizer(assetManager = model.assets, config = OfflineRecognizerConfig(
            featConfig = FeatureConfig(sampleRate = RATE, featureDim = 80),
            modelConfig = OfflineModelConfig(
                transducer = OfflineTransducerModelConfig(
                    encoder = model.path("encoder.int8.onnx"),
                    decoder = model.path("decoder.int8.onnx"),
                    joiner = model.path("joiner.int8.onnx"),
                ),
                tokens = model.path("tokens.txt"),
                modelType = "nemo_transducer", numThreads = threads, provider = provider,
            ),
        ))
    }

    /** Words in [samples] (16 kHz mono, -1..1). Short windows are padded with silence; nothing is placed in it. */
    fun decode(samples: FloatArray): List<CaptionWord> {
        if (samples.isEmpty()) return emptyList()
        val padded = if (samples.size >= MIN_SAMPLES) samples else samples.copyOf(MIN_SAMPLES)
        val stream = recognizer.createStream()
        try {
            stream.acceptWaveform(padded, RATE)
            recognizer.decode(stream)
            val r = recognizer.getResult(stream)
            return TokenWords.words(r.tokens, r.timestamps, r.durations, samples.size.toDouble() / RATE)
        } finally { stream.release() }
    }

    override fun close() = recognizer.release()

    companion object {
        const val PACK_ID = "parakeet-v3-int8"
        const val RATE = 16000
        const val MIN_SAMPLES = RATE
        const val THREADS = 2
    }
}
