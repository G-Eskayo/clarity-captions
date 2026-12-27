package com.gileskayo.seal.model

import com.gileskayo.seal.measure.CaptionWord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DelayWindowsTest {
    private fun w(t: String, end: Double) = CaptionWord(t, end - 0.3, end)

    @Test fun aWordCountsOnceTheFirstTimeItShows() {
        val d = DelayWindows(10.0)
        d.shown(listOf(w("hi", 1.0)), 1.5)      // seen at 500 ms
        d.shown(listOf(w("hi", 1.0)), 3.0)      // shown again: not counted again
        d.shown(listOf(w("hi", 1.05)), 3.5)     // a revision moving it 50 ms: same word
        val win = d.finish()!!
        assertEquals(1, win.words); assertEquals(500.0, win.medianMs, 1e-6)
    }

    @Test fun stretchesCloseOnTimeAndKeepTheirOwnNumbers() {
        val d = DelayWindows(10.0)
        d.shown(listOf(w("a", 1.0)), 2.0)                       // 1000 ms, window 0
        val closed = d.shown(listOf(w("b", 11.0)), 14.0)        // 3000 ms, window 1
        assertEquals(1, closed.size); assertEquals(1000.0, closed[0].medianMs, 1e-6)
        assertEquals(3000.0, d.finish()!!.medianMs, 1e-6)
    }

    @Test fun aSilentStretchStillCloses() {
        val d = DelayWindows(10.0)
        d.shown(listOf(w("a", 1.0)), 2.0)
        val closed = d.shown(emptyList(), 35.0)
        assertEquals(3, closed.size)
        assertEquals(0, closed[2].words)
        assertTrue(closed[2].medianMs.isNaN())
    }

    @Test fun wordsFromTheFutureAreIgnored() {
        val d = DelayWindows(10.0)
        d.shown(listOf(w("x", 5.0)), 4.0)
        assertEquals(null, d.finish())
    }
}
