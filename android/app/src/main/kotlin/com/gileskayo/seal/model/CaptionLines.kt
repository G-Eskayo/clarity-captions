package com.gileskayo.seal.model

import com.gileskayo.seal.measure.CaptionWord

/** One caption line as the screen draws it. [isFinal] false: some words are still being heard (drawn faint). */
data class CaptionLine(
    val id: Long,
    val text: String,
    val isFinal: Boolean,
    val speaker: Int? = null,
    val isSound: Boolean = false,
    /** In the face-to-face split with both languages picked: the engine (the half's language) that wrote it (#443). */
    val lane: FaceToFaceHalf? = null,
)

/**
 * The lines on screen, from what the caption loop reports: words the shared TailCommitter has settled, plus the words
 * still being heard. The iPhone's rule (CaptionStream.apply, with audio times): speech flows into one line and breaks
 * only at a pause of [pauseSeconds] or more (CaptionStream.defaultPauseSeconds). A line with words still being heard
 * is drawn faint as a whole, as on the iPhone (CaptionLine.isFinal is per line there too).
 *
 * Not thread-safe: the screen calls it on the main thread.
 */
class CaptionLines(private val pauseSeconds: Double = DEFAULT_PAUSE_SECONDS) {
    private class Open(val id: Long, val words: StringBuilder, var end: Double, val speaker: Int?, val isSound: Boolean)

    private val closed = ArrayList<CaptionLine>()
    private var open: Open? = null
    private var tail: List<CaptionWord> = emptyList()
    private var nextId = 1L
    /** Set by [breakLine]: the next words start a new line whatever their time (a new engine session's clock). */
    private var mustBreak = false

    /** The lines to draw, oldest first. */
    var lines: List<CaptionLine> = emptyList()
        private set

    val isEmpty: Boolean get() = lines.isEmpty()

    /** Settled words (new since the last call) and the words still being heard (the whole open stretch). */
    fun apply(final: List<CaptionWord>, volatile: List<CaptionWord>) {
        for (w in final) add(w)
        tail = volatile
        rebuild()
    }

    /** Ends the current line: the next words start a new one (resume after a pause, as CaptionStream.breakLine). */
    fun breakLine() {
        settleTail()
        closeOpen()
        mustBreak = true
        rebuild()
    }

    /** A line of its own, e.g. a sound label from the demo conversation. */
    fun addLine(text: String, isFinal: Boolean, speaker: Int? = null, isSound: Boolean = false, lane: FaceToFaceHalf? = null) {
        settleTail(); closeOpen()
        closed += CaptionLine(nextId++, text, isFinal, speaker, isSound, lane)
        rebuild()
    }

    /** The newest line's words, as a live engine's update grows it (the face-to-face demo); a new line when there is
     *  none or the newest is settled. */
    fun updateLast(text: String, isFinal: Boolean, speaker: Int? = null, lane: FaceToFaceHalf? = null) {
        val last = closed.lastOrNull()
        if (last == null || last.isFinal || last.speaker != speaker || last.lane != lane || open != null || tail.isNotEmpty()) return addLine(text, isFinal, speaker, lane = lane)
        closed[closed.size - 1] = last.copy(text = text, isFinal = isFinal)
        rebuild()
    }

    /** Takes lines out by id (the face-to-face split: the other engine's try at the same words, #443). */
    fun remove(ids: Set<Long>) {
        if (ids.isEmpty()) return
        closed.removeAll { it.id in ids }
        rebuild()
    }

    fun clear() {
        closed.clear(); open = null; tail = emptyList(); mustBreak = false; rebuild()
    }

    private fun add(w: CaptionWord) {
        val o = open
        if (o == null || mustBreak || o.isSound || w.start - o.end >= pauseSeconds) {
            closeOpen()
            open = Open(nextId++, StringBuilder(w.text), w.end, null, false)
            mustBreak = false
        } else {
            o.words.append(' ').append(w.text); o.end = maxOf(o.end, w.end)
        }
    }

    private fun settleTail() { tail = emptyList() }

    private fun closeOpen() {
        val o = open ?: return
        closed += CaptionLine(o.id, o.words.toString(), true, o.speaker, o.isSound)
        open = null
    }

    private fun rebuild() {
        val out = ArrayList<CaptionLine>(closed.size + 2)
        out.addAll(closed)
        val o = open
        val t = tail
        val tailText = t.joinToString(" ") { it.text }
        if (o != null) {
            val joins = t.isNotEmpty() && !mustBreak && t.first().start - o.end < pauseSeconds
            if (joins) out += CaptionLine(o.id, "${o.words} $tailText", false)
            else {
                out += CaptionLine(o.id, o.words.toString(), true)
                if (t.isNotEmpty()) out += CaptionLine(TAIL_ID, tailText, false)
            }
        } else if (t.isNotEmpty()) out += CaptionLine(TAIL_ID, tailText, false)
        lines = out
    }

    companion object {
        const val DEFAULT_PAUSE_SECONDS = 1.2
        /** The id of a line made only of words still being heard; it takes a real id once a word settles. */
        const val TAIL_ID = -1L
    }
}
