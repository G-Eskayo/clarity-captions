package com.gileskayo.seal.measure

/**
 * Numbers for a median and a 95th percentile, in bounded memory. Keeps every value until [cap], then every second
 * one (and every second one after that, and so on), so hours of captions stay a few hundred KB. Max is exact.
 * Not-finite values are dropped: one NaN must not turn a whole conversation's number into nothing.
 */
class Samples(private val cap: Int = 50_000) {
    private var values = DoubleArray(minOf(cap, 1024))
    var stored = 0; private set
    var seen = 0L; private set
    private var stride = 1L
    private var max = Double.NEGATIVE_INFINITY

    val count: Long get() = seen

    fun add(v: Double) {
        if (!v.isFinite()) return
        if (v > max) max = v
        seen++
        if ((seen - 1) % stride != 0L) return
        if (stored == cap) {
            var j = 0
            for (i in 0 until stored step 2) values[j++] = values[i]
            stored = j
            stride *= 2
            if ((seen - 1) % stride != 0L) return
        }
        if (stored == values.size) values = values.copyOf(minOf(cap, values.size * 2))
        values[stored++] = v
    }

    fun max(): Double? = if (seen == 0L) null else max

    fun median(): Double? {
        if (stored == 0) return null
        val s = sorted()
        return if (s.size % 2 == 1) s[s.size / 2] else (s[s.size / 2 - 1] + s[s.size / 2]) / 2
    }

    /** Nearest rank: the smallest value with at least p% of values at or below it. */
    fun percentile(p: Double): Double? {
        if (stored == 0) return null
        val s = sorted()
        val rank = Math.ceil(p / 100.0 * s.size).toInt().coerceIn(1, s.size)
        return s[rank - 1]
    }

    private fun sorted(): DoubleArray = values.copyOf(stored).also { it.sort() }
}
