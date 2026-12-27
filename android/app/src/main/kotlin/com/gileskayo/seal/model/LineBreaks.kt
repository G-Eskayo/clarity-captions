package com.gileskayo.seal.model

/**
 * Apple's text system breaks lines with `LineBreakStrategy.pushOut` (SwiftUI's Text uses it): a paragraph never ends
 * on one lone word; the word before it moves down to keep it company ("Here, at the machine. It / takes cards." where
 * a plain greedy break gives "Here, at the machine. It takes / cards."). Compose has no such strategy, so the split
 * (#443) applies it to the first, greedy layout: this says where to break instead.
 */
object LineBreaks {
    /**
     * [text] laid out greedily as lines [starts]..[ends] (end exclusive). The index of the space to break at instead,
     * so the last line has two words, or null when the last line already has more than one, there is one line, or the
     * line before it is a single word. [ignore]: characters that aren't words (an inline mark after the text).
     */
    fun pushOut(text: String, starts: List<Int>, ends: List<Int>, ignore: (Char) -> Boolean = { false }): Int? {
        val n = starts.size
        if (n < 2 || ends.size != n) return null
        val last = text.substring(starts[n - 1].coerceIn(0, text.length), ends[n - 1].coerceIn(0, text.length))
        val lastWords = last.filterNot(ignore).trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (lastWords.size != 1) return null
        val prevStart = starts[n - 2].coerceIn(0, text.length)
        val prev = text.substring(prevStart, ends[n - 2].coerceIn(prevStart, text.length)).trimEnd()
        val space = prev.lastIndexOf(' ')
        if (space <= 0 || prev.substring(0, space).isBlank()) return null
        return prevStart + space
    }
}
