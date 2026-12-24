package com.gileskayo.seal.testapp

import android.os.SystemClock
import android.util.Log
import com.gileskayo.seal.core.Committer
import com.gileskayo.seal.core.SealCore
import com.gileskayo.seal.core.ThermalMap
import com.gileskayo.seal.measure.CaptionWord
import com.gileskayo.seal.measure.ConversationMeter
import kotlin.math.abs
import kotlin.math.log10

/**
 * The live caption loop, the way ParakeetBackend.run does it on the iPhone: every hop, re-decode the open stretch
 * of audio from the committer's window start, let the shared TailCommitter decide what is final, and wait the
 * shared AdaptiveHop. A quiet stretch with nothing open costs no decode. Every step is reported to the meter.
 */
class LiveCaptioner(
    private val engine: ParakeetEngine,
    private val meter: ConversationMeter,
    private val thermalStatus: () -> Int,
    private val onCaptions: (final: List<CaptionWord>, volatile: List<CaptionWord>) -> Unit,
) {
    private val rate = ParakeetEngine.RATE
    private val lock = Object()
    /** Audio kept for the next window: samples from absolute index [bufferStart]. */
    private var buffer = FloatArray(rate * 30)
    private var bufferStart = 0L
    private var bufferLen = 0
    private var loudestSinceDecode = 0
    private val committer = Committer()
    private val decodeTimes = ArrayDeque<Double>()
    @Volatile private var running = false
    private var thread: Thread? = null

    fun feed(chunk: ShortArray) {
        meter.audio(chunk, rate)
        synchronized(lock) {
            if (bufferLen + chunk.size > buffer.size) buffer = buffer.copyOf(maxOf(buffer.size * 2, bufferLen + chunk.size))
            for (s in chunk) { buffer[bufferLen++] = s / 32768f; val a = abs(s.toInt()); if (a > loudestSinceDecode) loudestSinceDecode = a }
        }
    }

    private fun audioEnd(): Double = synchronized(lock) { (bufferStart + bufferLen).toDouble() / rate }

    private fun take(from: Double): Pair<Double, FloatArray> = synchronized(lock) {
        val startIdx = maxOf(bufferStart, (from * rate).toLong())
        val off = (startIdx - bufferStart).toInt().coerceIn(0, bufferLen)
        startIdx.toDouble() / rate to buffer.copyOfRange(off, bufferLen)
    }

    private fun trim(before: Double) = synchronized(lock) {
        val idx = (before * rate).toLong()
        val drop = (idx - bufferStart).toInt().coerceIn(0, bufferLen)
        if (drop > 0) { System.arraycopy(buffer, drop, buffer, 0, bufferLen - drop); bufferLen -= drop; bufferStart += drop }
    }

    private fun quietSinceLastDecode(): Boolean = synchronized(lock) {
        val peak = loudestSinceDecode; loudestSinceDecode = 0
        peak == 0 || 20 * log10(peak / 32768.0) < QUIET_DBFS
    }

    private fun decode(start: Double, samples: FloatArray): List<CaptionWord> {
        val t0 = SystemClock.elapsedRealtimeNanos()
        val words = engine.decode(samples)
        val secs = (SystemClock.elapsedRealtimeNanos() - t0) / 1e9
        meter.decoded(secs, samples.size.toDouble() / rate)
        decodeTimes.addLast(secs); while (decodeTimes.size > 5) decodeTimes.removeFirst()
        return words
    }

    fun start() {
        running = true
        thread = Thread({
            var hop = SealCore.adaptiveHop(DoubleArray(0), 0)
            try {
                while (running) {
                    Thread.sleep((hop * 1000).toLong())
                    if (!running) break
                    val end = audioEnd()
                    val (start, samples) = take(committer.windowStart(end))
                    val shotEnd = start + samples.size.toDouble() / rate
                    if (quietSinceLastDecode() && committer.isSettled) {
                        committer.ingest(emptyList(), start, shotEnd)
                    } else {
                        val (final, volatile) = committer.ingest(decode(start, samples), start, shotEnd)
                        meter.shown(final, volatile)
                        onCaptions(final, volatile)
                    }
                    trim(committer.windowStart(shotEnd))
                    hop = SealCore.adaptiveHop(decodeTimes.toDoubleArray(), ThermalMap.toThermalState(thermalStatus()))
                }
            } catch (_: InterruptedException) {
            } catch (t: Throwable) {
                Log.e(TAG, "caption loop failed", t); throw t
            }
        }, "seal-captions").apply { start() }
    }

    /** Stops the loop and settles the open words, as ParakeetBackend.finish does. */
    fun stop() {
        running = false
        thread?.interrupt(); thread?.join(10_000)
        val (start, samples) = take(committer.windowStart(audioEnd()))
        if (samples.isNotEmpty() && !committer.isSettled) {
            val final = committer.finish(decode(start, samples), start)
            meter.shown(final, emptyList())
            onCaptions(final, emptyList())
        }
        committer.close()
    }

    companion object {
        private const val TAG = "SealCaptions"
        /** Quieter than this since the last decode, with nothing open: skip the decode. */
        const val QUIET_DBFS = -45.0
    }
}
