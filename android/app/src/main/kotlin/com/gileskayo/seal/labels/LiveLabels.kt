package com.gileskayo.seal.labels

import com.gileskayo.seal.model.SoundClassifierNames
import com.gileskayo.seal.model.SoundLabelDetector
import com.gileskayo.seal.model.SoundLabelKind
import com.gileskayo.seal.model.SoundWindows
import com.gileskayo.seal.model.SpeakerSegment
import com.gileskayo.seal.model.SpeakerSegments
import org.json.JSONObject
import java.io.File

/**
 * The engines behind the live labels (#438). Each is fed the same 16 kHz audio chunks as the caption loop, on the
 * audio thread, and must never block it: a real engine runs its model on its own thread (the iPhone's LiveDiarizer and
 * SoundLabeler each have a serial queue).
 *
 * Speaker labels: Sortformer v2 ONNX (#160's option A) or our own v2.1 export (option B). Sound labels: YAMNet (#161).
 * Neither model is on this build machine and neither may be downloaded without the owner's OK, so [LabelEngines]
 * finds none on a real phone today and the captions show no label rows, exactly as the iPhone does before its
 * speaker model has downloaded (#387). Debug builds can replay the iPhone's own segments ([ScriptedSpeakers]) to run
 * the whole Android label path on real captions.
 */
interface SpeakerEngine : SpeakerSegments {
    /** 16 kHz mono PCM, in the order heard. */
    fun feed(chunk: ShortArray)
    fun close()
}

/** A frame classifier: one frame of 16 kHz audio in, a score per class name out (YAMNet: 15 600 samples). */
interface SoundClassifier {
    val frameSamples: Int
    val hopSamples: Int
    fun classify(frame: FloatArray): Map<String, Double>
    fun close()
}

/**
 * Sound labels from a [SoundClassifier]: frames cut from the audio, pooled into Apple-like 1.5 s windows
 * ([SoundWindows]) and turned into captions by the iPhone's rules ([SoundLabelDetector]). [feed] returns the captions due.
 * Runs the classifier on the calling thread: the controller calls it off the audio thread.
 */
class SoundLabels(private val classifier: SoundClassifier, names: SoundClassifierNames = SoundClassifierNames.YAMNET) {
    private val detector = SoundLabelDetector(names)
    private val windows = SoundWindows()
    private val buffer = FloatArray(classifier.frameSamples)
    private var filled = 0
    private var fed = 0L

    fun feed(chunk: ShortArray): List<SoundLabelKind> {
        val out = ArrayList<SoundLabelKind>()
        for (s in chunk) {
            buffer[filled++] = s / 32768f
            fed++
            if (filled == buffer.size) {
                val scores = classifier.classify(buffer.copyOf())
                for ((end, window) in windows.frame(fed / RATE, scores)) out += detector.heard(window, end)
                val keep = buffer.size - classifier.hopSamples
                System.arraycopy(buffer, classifier.hopSamples, buffer, 0, keep)
                filled = keep
            }
        }
        return out
    }

    fun close() = classifier.close()

    private companion object { const val RATE = 16_000.0 }
}

/** Finds the label engines on this phone. Today: none (the models wait on the owner's OK to download). */
object LabelEngines {
    /** The speaker model's pack folder name, when it ships (the iPhone's diarizer-sortformer-pal6-v1 is Core ML). */
    const val SPEAKER_PACK = "diarizer-sortformer-onnx-v1"
    const val SOUND_PACK = "sounds-yamnet-v1"

    fun speaker(packs: File?): SpeakerEngine? = null.also { _ ->
        android.util.Log.i("SealSpeak", "SPEAKER_ENGINE none (${SPEAKER_PACK} not on this phone: ${packs?.let { File(it, SPEAKER_PACK).exists() }})")
    }

    fun sound(packs: File?): SoundClassifier? = null.also { _ ->
        android.util.Log.i("SealSpeak", "SOUND_ENGINE none (${SOUND_PACK} not on this phone: ${packs?.let { File(it, SOUND_PACK).exists() }})")
    }
}

/**
 * Debug only: replays a speaker engine's recorded segments as the audio arrives, so the Android label path (smoother,
 * line splits, the label rows) runs on real captions without a speaker model. Reads a golden speakers file
 * (a `seal-golden-speakers/1` file from fixtures/golden/speakers): the iPhone engine's segments for the same recording.
 * A segment shows once the audio has passed its end plus [latencySeconds] (Sortformer's chunk and look-ahead), the
 * one being heard grows as it would. The recording loops, as the fixture source loops it.
 */
class ScriptedSpeakers(private val script: List<SpeakerSegment>, private val loopSeconds: Double,
                       private val latencySeconds: Double = 1.04) : SpeakerEngine {
    init { require(loopSeconds > 0) { "loopSeconds must be positive" } }
    @Volatile private var fedSamples = 0L
    private var cacheAt = -1L
    private var cache: List<SpeakerSegment> = emptyList()

    override fun feed(chunk: ShortArray) { fedSamples += chunk.size }

    @Synchronized override fun segments(): List<SpeakerSegment> {
        val fed = fedSamples
        if (fed == cacheAt) return cache
        val known = fed / 16_000.0 - latencySeconds
        val out = ArrayList<SpeakerSegment>()
        var loop = 0
        while (known > loop * loopSeconds) {
            val shift = loop * loopSeconds
            for (s in script) {
                if (s.start >= loopSeconds) break
                val start = s.start + shift
                if (start >= known) break
                out += SpeakerSegment(s.speaker, start, minOf(minOf(s.end, loopSeconds) + shift, known))
            }
            loop++
        }
        cache = out; cacheAt = fed
        return out
    }

    override fun close() {}

    companion object {
        /** `seal-golden-speakers/1`: segments are [slot, startFrame, endFrame) in 0.08 s frames, on a timeline that
         *  starts with the case's leading silence; the fixture plays the recording alone, [loopSeconds] long. */
        fun fromGolden(text: String, loopSeconds: Double, build: String = "fp16"): ScriptedSpeakers {
            val j = JSONObject(text)
            require(j.getString("format") == "seal-golden-speakers/1") { "not a golden speakers file" }
            val segs = j.getJSONObject("expected").getJSONObject(build).getJSONArray("segments")
            val lead = j.getJSONObject("input").optDouble("leading_silence_s", 0.0)
            val list = (0 until segs.length()).map { i ->
                val s = segs.getJSONArray(i)
                SpeakerSegment(s.getInt(0), s.getInt(1) * FRAME - lead, s.getInt(2) * FRAME - lead)
            }.filter { it.end > 0 }.map { if (it.start < 0) it.copy(start = 0.0) else it }.sortedBy { it.start }
            return ScriptedSpeakers(list, loopSeconds)
        }

        const val FRAME = 0.08
    }
}
