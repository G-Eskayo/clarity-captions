package com.gileskayo.seal.model

import com.gileskayo.seal.measure.CaptionWord

/**
 * Caption delay per stretch of a conversation (default 5 minutes), so a long run shows whether delay grows, not only
 * its overall median (the ConversationMeter keeps one figure per conversation). The same definition as the meter and
 * the iPhone's latency check: from the end of a word's sound until the word first appears on screen. A word counts
 * once, the first time it shows (final or still being heard); a revision that moves it by less than 0.2 s is the
 * same word. Times: [nowSeconds] since the conversation's audio started, word times on the same clock.
 */
class DelayWindows(private val windowSeconds: Double = 300.0) {
    data class Window(val index: Int, val words: Int, val medianMs: Double, val p95Ms: Double)

    private val seen = HashSet<Long>()
    private var current = 0
    private val delays = ArrayList<Double>()
    private val closed = ArrayList<Window>()
    val windows: List<Window> get() = closed

    /** Returns the windows that closed with this call (usually none). */
    fun shown(words: List<CaptionWord>, nowSeconds: Double): List<Window> {
        val done = ArrayList<Window>()
        val idx = (nowSeconds / windowSeconds).toInt()
        while (current < idx) { done += close(); current++ }
        for (w in words) {
            val key = (w.end * 5).toLong() * 31 + w.text.lowercase().hashCode()
            if (!seen.add(key)) continue
            val d = (nowSeconds - w.end) * 1000
            if (d >= 0) delays += d
        }
        if (seen.size > 50_000) seen.clear()   // a long conversation: old keys can't come back
        return done
    }

    /** Closes the stretch in progress (end of the conversation). */
    fun finish(): Window? = if (delays.isEmpty()) null else close()

    private fun close(): Window {
        val s = delays.sorted()
        fun pct(p: Double) = if (s.isEmpty()) Double.NaN else s[minOf(s.size - 1, (p / 100 * (s.size - 1) + 0.5).toInt())]
        val w = Window(current, s.size, pct(50.0), pct(95.0))
        delays.clear(); closed += w
        return w
    }
}
