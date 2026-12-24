package com.gileskayo.seal.measure

import org.junit.Assert.assertEquals
import org.junit.Test

class CaptionTapTest {
    private val ms = 1_000_000L

    /** Audio heard in real time from t=0 at clock 1000 ms: audio second s was captured at 1000 + 1000 s ms. */
    private fun recorder(): ConversationRecorder {
        val r = ConversationRecorder(startNanos = 1000 * ms)
        for (i in 1..100) r.audioCaptured(samples = 1600, sampleRate = 16000, atNanos = (1000 + 100 * i) * ms)
        return r
    }

    @Test fun delayIsShownTimeMinusWhenTheWordsLastSoundWasCaptured() {
        val r = recorder()
        val tap = CaptionTap(r)
        // "hello" ends at 2.0 s of audio (captured at clock 3000 ms) and is first shown at 3400 ms.
        tap.shown(final = emptyList(), volatile = listOf(CaptionWord("hello", 1.5, 2.0)), atNanos = 3400 * ms)
        assertEquals(400.0, r.captionDelays.median()!!, 1e-6)
    }

    @Test fun aWordShownAgainIsNotCountedAgainAndFinalDelayIsSeparate() {
        val r = recorder()
        val tap = CaptionTap(r)
        val w = CaptionWord("hello", 1.5, 2.0)
        tap.shown(emptyList(), listOf(w), 3400 * ms)
        tap.shown(emptyList(), listOf(w), 3900 * ms)
        tap.shown(listOf(w), emptyList(), 4500 * ms)
        assertEquals(1, r.captionDelays.count)
        assertEquals(400.0, r.captionDelays.median()!!, 1e-6)
        assertEquals(1, r.finalDelays.count)
        assertEquals(1500.0, r.finalDelays.median()!!, 1e-6)
    }

    @Test fun aRevisedWordOverAudioAlreadyShownIsNotNew() {
        val r = recorder()
        val tap = CaptionTap(r)
        tap.shown(emptyList(), listOf(CaptionWord("their", 1.5, 2.0)), 3400 * ms)
        tap.shown(emptyList(), listOf(CaptionWord("there", 1.5, 1.95), CaptionWord("now", 2.1, 2.4)), 3900 * ms)
        assertEquals(2, r.captionDelays.count)   // "now" is new; "there" re-spells audio already on screen
    }

    @Test fun wordTimesPastTheAudioHeardOrBeforeZeroAreIgnored() {
        val r = recorder()
        val tap = CaptionTap(r)
        tap.shown(emptyList(), listOf(CaptionWord("x", 50.0, 60.0), CaptionWord("y", -3.0, -1.0),
            CaptionWord("z", Double.NaN, Double.NaN)), 3400 * ms)
        assertEquals(0, r.captionDelays.count)
    }

    @Test fun captureClockIsInterpolatedBetweenChunks() {
        val r = ConversationRecorder(startNanos = 0)
        r.audioCaptured(16000, 16000, 1000 * ms)    // second 1.0 at 1000 ms
        r.audioCaptured(16000, 16000, 3000 * ms)    // second 2.0 at 3000 ms (a stall)
        // Samples in a chunk were recorded just before it arrived: 1.5 s is half a second before the 3000 ms chunk.
        assertEquals(2500.0, r.captureMillisOf(1.5)!!, 1e-6)
        assertEquals(500.0, r.captureMillisOf(0.5)!!, 1e-6)
        assertEquals(null, r.captureMillisOf(2.5))
    }
}
