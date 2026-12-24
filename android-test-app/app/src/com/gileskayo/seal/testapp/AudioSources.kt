package com.gileskayo.seal.testapp

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.SystemClock
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** 16 kHz mono 16-bit audio, delivered in chunks on its own thread until [stop]. */
interface AudioSource {
    fun start(onChunk: (ShortArray) -> Unit, onEnd: () -> Unit)
    fun stop()
}

/** The phone's microphone. */
class MicSource : AudioSource {
    @Volatile private var running = false
    private var thread: Thread? = null

    @SuppressLint("MissingPermission")   // MainActivity asks for RECORD_AUDIO before starting
    override fun start(onChunk: (ShortArray) -> Unit, onEnd: () -> Unit) {
        val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val rec = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT, maxOf(min, CHUNK * 4))
        check(rec.state == AudioRecord.STATE_INITIALIZED) { "microphone unavailable" }
        running = true
        thread = Thread({
            rec.startRecording()
            try {
                while (running) {
                    val buf = ShortArray(CHUNK)
                    var n = 0
                    while (running && n < CHUNK) { val r = rec.read(buf, n, CHUNK - n); if (r < 0) { running = false; break }; n += r }
                    if (n > 0) onChunk(if (n == CHUNK) buf else buf.copyOf(n))
                }
            } finally { rec.stop(); rec.release(); onEnd() }
        }, "seal-mic").apply { priority = Thread.MAX_PRIORITY; start() }
    }

    override fun stop() { running = false; thread?.join(2000) }

    companion object { const val RATE = 16000; const val CHUNK = 1600 }
}

/**
 * Recorded audio played in as if from the mic, for the emulator (no microphone there): raw 16 kHz mono s16le,
 * looped until [totalSeconds] of audio, paced at real time (or [speed] times faster, which the results mark).
 * Pacing follows an absolute schedule, so a slow chunk never makes the stream drift behind.
 */
class FixtureSource(private val pcm: File, private val totalSeconds: Double, private val speed: Double = 1.0) : AudioSource {
    @Volatile private var running = false
    private var thread: Thread? = null

    override fun start(onChunk: (ShortArray) -> Unit, onEnd: () -> Unit) {
        val bytes = pcm.readBytes()
        val all = ShortArray(bytes.size / 2).also { ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(it) }
        require(all.isNotEmpty()) { "fixture is empty: ${pcm.path}" }
        running = true
        thread = Thread({
            try {
                val chunkNanos = (MicSource.CHUNK * 1e9 / MicSource.RATE / speed).toLong()
                val t0 = SystemClock.elapsedRealtimeNanos()
                val chunks = (totalSeconds * MicSource.RATE / MicSource.CHUNK).toLong()
                var pos = 0
                for (k in 0 until chunks) {
                    if (!running) break
                    val due = t0 + (k + 1) * chunkNanos
                    val wait = due - SystemClock.elapsedRealtimeNanos()
                    if (wait > 0) Thread.sleep(wait / 1_000_000, (wait % 1_000_000).toInt())
                    val buf = ShortArray(MicSource.CHUNK) { val s = all[pos]; pos = (pos + 1) % all.size; s }
                    onChunk(buf)
                }
            } catch (_: InterruptedException) {
            } finally { onEnd() }
        }, "seal-fixture").apply { priority = Thread.MAX_PRIORITY; start() }
    }

    override fun stop() { running = false; thread?.interrupt(); thread?.join(2000) }
}
