package com.gileskayo.seal.measure

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class StatsTest {
    @Test fun medianOfOddAndEvenCounts() {
        assertEquals(3.0, Samples().apply { listOf(5.0, 1.0, 3.0).forEach(::add) }.median()!!, 0.0)
        assertEquals(2.5, Samples().apply { listOf(4.0, 1.0, 3.0, 2.0).forEach(::add) }.median()!!, 0.0)
    }

    @Test fun p95IsNearestRank() {
        val s = Samples(); (1..100).forEach { s.add(it.toDouble()) }
        assertEquals(95.0, s.percentile(95.0)!!, 0.0)
        assertEquals(100.0, s.percentile(100.0)!!, 0.0)
        assertEquals(1.0, s.percentile(0.0)!!, 0.0)
        val one = Samples().apply { add(7.0) }
        assertEquals(7.0, one.percentile(95.0)!!, 0.0)
    }

    @Test fun emptyHasNoNumbersRatherThanZero() {
        assertNull(Samples().median())
        assertNull(Samples().percentile(95.0))
        assertNull(Samples().max())
        assertEquals(0, Samples().count)
    }

    @Test fun notFiniteValuesAreDroppedNotAveragedIn() {
        val s = Samples(); listOf(Double.NaN, Double.POSITIVE_INFINITY, 2.0, Double.NEGATIVE_INFINITY).forEach(s::add)
        assertEquals(1, s.count)
        assertEquals(2.0, s.median()!!, 0.0)
    }

    @Test fun capKeepsMemoryBoundedAndThePercentilesClose() {
        val s = Samples(cap = 1000)
        val rng = java.util.Random(1)
        val all = DoubleArray(200_000) { rng.nextDouble() * 1000 }
        all.forEach(s::add)
        assert(s.stored <= 1000) { "stored ${s.stored}" }
        assertEquals(200_000L, s.seen)
        val sorted = all.sorted()
        assertEquals(sorted[sorted.size / 2], s.median()!!, 25.0)
        assertEquals(sorted[(sorted.size * 95) / 100], s.percentile(95.0)!!, 25.0)
        assertEquals(sorted.last(), s.max()!!, 0.0)   // max is tracked exactly, not sampled
    }
}
