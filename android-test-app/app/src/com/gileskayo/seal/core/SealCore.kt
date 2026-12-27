package com.gileskayo.seal.core

import com.gileskayo.seal.measure.CaptionWord

/** The Swift side (android-test-app/swift, libSealCore.so): CaptionCore's TailCommitter and AdaptiveHop. */
object SealCore {
    init { System.loadLibrary("SealCore") }

    @JvmStatic external fun committerNew(): Long
    @JvmStatic external fun committerFree(handle: Long)
    @JvmStatic external fun committerWindowStart(handle: Long, audioEnd: Double): Double
    @JvmStatic external fun committerIsSettled(handle: Long): Boolean
    @JvmStatic external fun committerIngest(handle: Long, texts: ByteArray, times: DoubleArray, windowStart: Double, audioEnd: Double, outTimes: DoubleArray): ByteArray?
    @JvmStatic external fun committerFinish(handle: Long, texts: ByteArray, times: DoubleArray, windowStart: Double, outTimes: DoubleArray): ByteArray?
    @JvmStatic external fun adaptiveHop(decodeTimes: DoubleArray, thermal: Int): Double
}

/** One TailCommitter, owned by one caption loop. Word times in: relative to the window. Out: session time. */
class Committer : AutoCloseable {
    private var handle = SealCore.committerNew()

    fun windowStart(audioEnd: Double) = SealCore.committerWindowStart(handle, audioEnd)
    val isSettled: Boolean get() = SealCore.committerIsSettled(handle)

    fun ingest(words: List<CaptionWord>, windowStart: Double, audioEnd: Double): Pair<List<CaptionWord>, List<CaptionWord>> {
        val (b, t) = WordBytes.encode(words)
        val out = DoubleArray(t.size)
        val r = SealCore.committerIngest(handle, b, t, windowStart, audioEnd, out) ?: error("committer refused the decode")
        return WordBytes.decodeResult(r, out)
    }

    fun finish(words: List<CaptionWord>, windowStart: Double): List<CaptionWord> {
        val (b, t) = WordBytes.encode(words)
        val out = DoubleArray(t.size)
        val r = SealCore.committerFinish(handle, b, t, windowStart, out) ?: error("committer refused the decode")
        return WordBytes.decodeResult(r, out).first
    }

    override fun close() { if (handle != 0L) { SealCore.committerFree(handle); handle = 0 } }
}
