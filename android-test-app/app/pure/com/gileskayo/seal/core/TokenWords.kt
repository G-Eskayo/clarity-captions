package com.gileskayo.seal.core

import com.gileskayo.seal.measure.CaptionWord

/**
 * sherpa-onnx's Parakeet tokens to words: a Kotlin port of CaptionCore's ParakeetWords.words (a leading space or
 * U+2581 starts a word; special <...> tokens are dropped; a token is written one 80 ms frame after its sound).
 * Times are relative to the decoded window. Words starting in zero padding after the real audio are cut.
 * TODO(#411): move this into the shared Swift target once ParakeetWords no longer needs ParakeetHost.
 */
object TokenWords {
    const val FRAME = 0.08
    private const val WRITING_DELAY = 1

    fun words(tokens: Array<String>, timestamps: FloatArray, durations: FloatArray, audioSeconds: Double): List<CaptionWord> {
        val n = minOf(tokens.size, timestamps.size)
        val starts = DoubleArray(n) { maxOf(0.0, timestamps[it] - WRITING_DELAY * FRAME) }
        val out = ArrayList<CaptionWord>()
        var word = StringBuilder(); var from = 0.0; var to = 0.0
        fun flush() {
            val text = word.toString().trim()
            if (text.isNotEmpty() && from < audioSeconds) out += CaptionWord(text, from, minOf(to, audioSeconds))
            word = StringBuilder()
        }
        for (i in 0 until n) {
            val t = tokens[i]
            if (t.isEmpty() || (t.startsWith("<") && t.endsWith(">"))) continue
            val start = starts[i]
            val d = if (i < durations.size) durations[i].toDouble() else 0.0
            val end = when {
                d > 0 -> start + maxOf(d, FRAME)
                i + 1 < n -> maxOf(starts[i + 1], start + FRAME)
                else -> start + FRAME
            }
            val marked = t.startsWith(" ") || t.startsWith("\u2581")
            if (marked || word.isEmpty()) {
                flush()
                word.append(if (marked) t.substring(1) else t)
                from = start
            } else word.append(t)
            to = end
        }
        flush()
        return out.map { CaptionWord(it.text.replace('\u2581', ' ').trim(), it.start, it.end) }.filter { it.text.isNotEmpty() }
    }
}

/** The byte format LiveCaptions.WordCodec uses on the Swift side. */
object WordBytes {
    private const val WORD: Byte = 0x1F
    private const val GROUP: Byte = 0x1E

    fun encode(words: List<CaptionWord>): Pair<ByteArray, DoubleArray> {
        val out = java.io.ByteArrayOutputStream()
        val times = DoubleArray(words.size * 2)
        words.forEachIndexed { i, w ->
            if (i > 0) out.write(WORD.toInt())
            out.write(w.text.toByteArray(Charsets.UTF_8))
            times[2 * i] = w.start; times[2 * i + 1] = w.end
        }
        return out.toByteArray() to times
    }

    private fun decode(bytes: ByteArray, from: Int, to: Int, times: DoubleArray, timeOffset: Int): List<CaptionWord> {
        if (to <= from) return emptyList()
        val out = ArrayList<CaptionWord>()
        var start = from; var k = 0
        for (i in from..to) {
            if (i == to || bytes[i] == WORD) {
                val ti = timeOffset + 2 * k
                if (ti + 1 >= times.size) break
                out += CaptionWord(String(bytes, start, i - start, Charsets.UTF_8), times[ti], times[ti + 1])
                start = i + 1; k++
            }
        }
        return out
    }

    /** (final, volatile) */
    fun decodeResult(bytes: ByteArray, times: DoubleArray): Pair<List<CaptionWord>, List<CaptionWord>> {
        val cut = bytes.indexOf(GROUP)
        if (cut < 0) return decode(bytes, 0, bytes.size, times, 0) to emptyList()
        val final = decode(bytes, 0, cut, times, 0)
        return final to decode(bytes, cut + 1, bytes.size, times, 2 * final.size)
    }
}

/** Android PowerManager.THERMAL_STATUS_* (0-6) to ProcessInfo.ThermalState's raw value (0-3) for AdaptiveHop. */
object ThermalMap {
    fun toThermalState(status: Int): Int = when {
        status <= 0 -> 0
        status <= 2 -> 1
        status == 3 -> 2
        else -> 3
    }
}
