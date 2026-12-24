package com.gileskayo.seal.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class TokenWordsTest {
    private fun texts(w: List<com.gileskayo.seal.measure.CaptionWord>) = w.map { it.text }

    @Test fun tokensWithALeadingSpaceStartWordsAndTheRestJoin() {
        // What sherpa-onnx gives for Parakeet v3 (checked on the Mac with the same pack).
        val tokens = arrayOf(" And", " ye", "ah", ",", " it", " do", "esn", "'", "t")
        val ts = floatArrayOf(1.04f, 1.36f, 1.44f, 1.52f, 1.60f, 1.68f, 1.76f, 1.84f, 1.92f)
        val dur = floatArrayOf(0.16f, 0.08f, 0.08f, 0.08f, 0.08f, 0.08f, 0.08f, 0.08f, 0f)
        val w = TokenWords.words(tokens, ts, dur, audioSeconds = 8.0)
        assertEquals(listOf("And", "yeah,", "it", "doesn't"), texts(w))
        // One frame earlier than written (ParakeetWords.writingDelay), and a zero duration still lasts a frame.
        assertEquals(0.96, w[0].start, 1e-6); assertEquals(1.12, w[0].end, 1e-6)
        assertEquals(1.92, w[3].end, 1e-6)   // last token, no duration: one frame
    }

    @Test fun sentencePieceMarkerWorksTooAndSpecialTokensAreDropped() {
        val w = TokenWords.words(arrayOf("▁hello", "<unk>", "▁wor", "ld", "<|en|>"), floatArrayOf(0.4f, 0.5f, 0.6f, 0.7f, 0.8f), FloatArray(0), 2.0)
        assertEquals(listOf("hello", "world"), texts(w))
        assertEquals(0.72, w[1].end, 1e-6)   // no durations: the next token's start (minus the frame)
    }

    @Test fun wordsInThePaddingAfterTheRealAudioAreCut() {
        val w = TokenWords.words(arrayOf(" real", " ghost"), floatArrayOf(0.4f, 1.2f), floatArrayOf(0.4f, 0.2f), audioSeconds = 1.0)
        assertEquals(listOf("real"), texts(w))
        assertEquals(0.72, w[0].end, 1e-6)
    }

    @Test fun mismatchedArraysNeverThrow() {
        assertEquals(listOf("a"), texts(TokenWords.words(arrayOf(" a", " b"), floatArrayOf(0.1f), FloatArray(0), 5.0)))
        assertEquals(emptyList<String>(), texts(TokenWords.words(emptyArray(), FloatArray(0), FloatArray(0), 5.0)))
        assertEquals(emptyList<String>(), texts(TokenWords.words(arrayOf(" ", ""), floatArrayOf(0.1f, 0.2f), FloatArray(0), 5.0)))
    }
}

class WordBytesTest {
    @Test fun encodesWordsForSwift() {
        val (b, t) = WordBytes.encode(listOf(com.gileskayo.seal.measure.CaptionWord("שָׁלוֹם", 0.1, 0.4), com.gileskayo.seal.measure.CaptionWord("👍𠜎", 0.5, 0.9)))
        assertArrayEquals("שָׁלוֹם\u001F👍𠜎".toByteArray(Charsets.UTF_8), b)
        assertArrayEquals(doubleArrayOf(0.1, 0.4, 0.5, 0.9), t, 0.0)
    }

    @Test fun decodesSwiftsResult() {
        val bytes = "one\u001Etwo\u001Fthree".toByteArray(Charsets.UTF_8)
        val r = WordBytes.decodeResult(bytes, doubleArrayOf(0.0, 0.3, 0.4, 0.6, 0.7, 0.9))
        assertEquals(listOf("one"), r.first.map { it.text })
        assertEquals(listOf("two", "three"), r.second.map { it.text })
        assertEquals(0.7, r.second[1].start, 0.0)
        val none = WordBytes.decodeResult(byteArrayOf(0x1E), DoubleArray(0))
        assertEquals(0, none.first.size + none.second.size)
        val onlyFinal = WordBytes.decodeResult("a\u001Fb\u001E".toByteArray(), doubleArrayOf(0.0, 1.0, 1.0, 2.0))
        assertEquals(listOf("a", "b"), onlyFinal.first.map { it.text })
        assertEquals(0, onlyFinal.second.size)
    }

    @Test fun shortTimesDropWordsInsteadOfInventingThem() {
        val r = WordBytes.decodeResult("a\u001Eb".toByteArray(), doubleArrayOf(0.0, 1.0))
        assertEquals(listOf("a"), r.first.map { it.text })
        assertEquals(0, r.second.size)
    }
}

class ThermalMapTest {
    @Test fun androidStatusToAppleThermalState() {
        // none, light, moderate, severe, critical, emergency, shutdown -> nominal, fair, fair, serious, critical x3
        assertEquals(listOf(0, 1, 1, 2, 3, 3, 3), (0..6).map { ThermalMap.toThermalState(it) })
        assertEquals(0, ThermalMap.toThermalState(-1))
        assertEquals(3, ThermalMap.toThermalState(42))
    }
}
