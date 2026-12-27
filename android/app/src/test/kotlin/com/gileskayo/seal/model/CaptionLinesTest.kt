package com.gileskayo.seal.model

import com.gileskayo.seal.measure.CaptionWord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The iPhone's line rule (CaptionStream with audio times): one line until a pause of 1.2 s or more. */
class CaptionLinesTest {
    private fun w(text: String, start: Double, end: Double = start + 0.3) = CaptionWord(text, start, end)

    @Test fun wordsCloseTogetherShareALine() {
        val c = CaptionLines()
        c.apply(listOf(w("hello", 0.0), w("there", 0.5)), emptyList())
        assertEquals(listOf("hello there"), c.lines.map { it.text })
        assertTrue(c.lines.single().isFinal)
    }

    @Test fun aPauseOfExactlyTheThresholdBreaksTheLine() {
        val c = CaptionLines()
        c.apply(listOf(w("one", 0.0, 1.0), w("two", 2.2, 2.5)), emptyList())
        assertEquals(listOf("one", "two"), c.lines.map { it.text })
    }

    @Test fun justUnderThePauseDoesNotBreak() {
        val c = CaptionLines()
        c.apply(listOf(w("one", 0.0, 1.0), w("two", 2.19, 2.5)), emptyList())
        assertEquals(listOf("one two"), c.lines.map { it.text })
    }

    @Test fun wordsStillBeingHeardJoinTheOpenLineAndMakeItFaint() {
        val c = CaptionLines()
        c.apply(listOf(w("is", 0.0)), listOf(w("it", 0.4), w("on", 0.7)))
        assertEquals("is it on", c.lines.single().text)
        assertFalse(c.lines.single().isFinal)
        // The same words settle: the line is whole again, nothing doubled.
        c.apply(listOf(w("it", 0.4), w("on", 0.7)), emptyList())
        assertEquals("is it on", c.lines.single().text)
        assertTrue(c.lines.single().isFinal)
    }

    @Test fun wordsStillBeingHeardAfterAPauseGetTheirOwnLine() {
        val c = CaptionLines()
        c.apply(listOf(w("done", 0.0, 0.5)), listOf(w("next", 3.0)))
        assertEquals(listOf("done", "next"), c.lines.map { it.text })
        assertEquals(listOf(true, false), c.lines.map { it.isFinal })
    }

    @Test fun aRevisionReplacesTheTailInsteadOfAddingToIt() {
        val c = CaptionLines()
        c.apply(emptyList(), listOf(w("wreck", 0.0), w("a", 0.3)))
        c.apply(emptyList(), listOf(w("recognize", 0.0)))
        assertEquals(listOf("recognize"), c.lines.map { it.text })
    }

    @Test fun resumingStartsANewLineEvenIfTheClockRestarts() {
        val c = CaptionLines()
        c.apply(listOf(w("before", 10.0)), emptyList())
        c.breakLine()
        c.apply(listOf(w("after", 0.1)), emptyList())   // a new session's clock starts at zero
        assertEquals(listOf("before", "after"), c.lines.map { it.text })
    }

    @Test fun wordsOutOfOrderNeverCrashOrDropText() {
        val c = CaptionLines()
        c.apply(listOf(w("b", 5.0), w("a", 1.0), w("c", 5.1)), emptyList())
        assertEquals("b a c", c.lines.joinToString(" ") { it.text })
    }

    @Test fun lineIdsAreStableWhileALineGrows() {
        val c = CaptionLines()
        c.apply(listOf(w("one", 0.0)), emptyList()); val id = c.lines.single().id
        c.apply(listOf(w("two", 0.4)), listOf(w("three", 0.8)))
        assertEquals(id, c.lines.single().id)
    }

    @Test fun clearEmptiesEverything() {
        val c = CaptionLines()
        c.apply(listOf(w("x", 0.0)), listOf(w("y", 0.3)))
        c.clear()
        assertTrue(c.isEmpty)
    }

    @Test fun thirtyMinutesOfWordsStayFastAndComplete() {
        // ~4,700 words in 30 minutes on the emulator run: go well past it.
        val c = CaptionLines()
        val t0 = System.nanoTime()
        var t = 0.0
        repeat(20_000) { i -> c.apply(listOf(w("w$i", t)), listOf(w("v", t + 0.3))); t += if (i % 12 == 11) 2.0 else 0.35 }
        val ms = (System.nanoTime() - t0) / 1e6
        assertEquals(20_000, c.lines.sumOf { l -> l.text.split(' ').count { it.startsWith("w") } })
        assertTrue("took $ms ms", ms < 20_000)
    }
}
