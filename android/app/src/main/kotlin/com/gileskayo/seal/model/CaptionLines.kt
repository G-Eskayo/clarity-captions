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
    /** The sound a sound line names (#438), so TalkBack reads it as a sound. */
    val sound: SoundLabelKind? = null,
)

/**
 * The live speaker path for one conversation (#438): the session's [SpeakerLabelSmoother] over what the speaker engine
 * has said so far. [label] is what the screen shows for a caption covering start..end; [wordSpeaker] is the plain
 * overlap's shown number for a few words, used to find where one person stopped and the next began.
 */
class LineLabeler(private val segments: SpeakerSegments, private val smoother: SpeakerLabelSmoother = SpeakerLabelSmoother()) {
    private val numbering = HashMap<Int, Int>()

    fun label(start: Double, end: Double, isFinal: Boolean): Int? = smoother.label(start, end, segments.segments(), isFinal, numbering)

    fun wordSpeaker(start: Double, end: Double): Int? = wordSlot(start, end)?.let { numbering[it] }

    /** The diarizer's raw slot for a few words, or null where it has said nothing yet. Blips (under 0.25 s, the
     *  smoother's own bar) don't count when longer segments also cover the words. */
    fun wordSlot(start: Double, end: Double): Int? {
        val covering = segments.segments().filter { minOf(end, it.end) - maxOf(start, it.start) > 0 }
        if (covering.isEmpty()) return null
        val long = covering.filter { it.end - it.start >= BLIP_SECONDS }
        return SpeakerAligner.speaker(start, end, long.ifEmpty { covering })
    }

    /** The share of start..end in which the diarizer hears [slot] (0 to 1). */
    fun coverage(slot: Int, start: Double, end: Double): Double {
        if (end <= start) return 0.0
        val spans = segments.segments().filter { it.speaker == slot && it.end > start && it.start < end }
            .map { maxOf(start, it.start) to minOf(end, it.end) }.sortedBy { it.first }
        var heard = 0.0; var reach = start
        for ((a, b) in spans) { val from = maxOf(a, reach); if (b > from) { heard += b - from; reach = b } }
        return heard / (end - start)
    }

    /** The raw slot shown as [speaker], if any. */
    fun slotOf(speaker: Int): Int? = numbering.entries.firstOrNull { it.value == speaker }?.key

    private companion object { const val BLIP_SECONDS = 0.25 }

    /** How many people have been shown this conversation. */
    val speakersShown: Int get() = numbering.size
}

/**
 * The lines on screen, from what the caption loop reports: words the shared TailCommitter has settled, plus the words
 * still being heard. The iPhone's rule (CaptionStream.apply, with audio times): speech flows into one line and breaks
 * only at a pause of [pauseSeconds] or more (CaptionStream.defaultPauseSeconds), or when someone else starts talking
 * (#438: when the speaker labels say so). A line with words still being heard is drawn faint as a whole, as on the
 * iPhone (CaptionLine.isFinal is per line there too).
 *
 * Sounds (#394, #438): a sound heard in a quiet moment shows at once; while somebody talks it waits for the next break,
 * so it never cuts a sentence (CaptionStream.hearSound / settleSounds / releaseSounds, the same waits).
 *
 * Not thread-safe: the screen calls it on the main thread.
 */
class CaptionLines(private val pauseSeconds: Double = DEFAULT_PAUSE_SECONDS) {
    private class Open(val id: Long, val words: ArrayList<CaptionWord>, var speaker: Int?) {
        val start: Double get() = words.first().start
        val end: Double get() = words.maxOf { it.end }
        val text: String get() = words.joinToString(" ") { it.text }
    }

    private val closed = ArrayList<CaptionLine>()
    private var open: Open? = null
    private var tail: List<CaptionWord> = emptyList()
    /** The label of the words still being heard, when it isn't the open line's (they are someone else's, or on a
     *  line of their own after a pause). */
    private var tailSpeaker: Int? = null
    private var nextId = 1L
    /** Set by [breakLine]: the next words start a new line whatever their time (a new engine session's clock). */
    private var mustBreak = false

    /** The words still being heard are drawn as a line of their own (not joined to the line being spoken). */
    private var tailShownAlone = false

    /** The speaker path while one runs (#438); null: no speaker labels in this conversation. */
    var labeler: LineLabeler? = null

    /** Sounds heard while somebody was talking, in the order heard, and since when the first has waited. */
    private val waiting = ArrayList<SoundLabelKind>()
    private var waitingSinceMs = 0L
    private var lastSpokeMs: Long? = null

    /** The lines to draw, oldest first. */
    var lines: List<CaptionLine> = emptyList()
        private set

    val isEmpty: Boolean get() = lines.isEmpty()

    /** Settled words (new since the last call) and the words still being heard (the whole open stretch). */
    fun apply(final: List<CaptionWord>, volatile: List<CaptionWord>, nowMs: Long = System.nanoTime() / 1_000_000) {
        if (final.any { it.text.isNotBlank() } || volatile.any { it.text.isNotBlank() }) lastSpokeMs = nowMs
        for (w in final) add(w)
        tail = volatile
        val wasAlone = tailShownAlone
        relabel()
        rebuild()
        // Words still being heard that start a new line are a break in the talk: waiting sounds go above them.
        if (tailShownAlone && !wasAlone && waiting.isNotEmpty()) releaseSounds()
    }

    /** The speaker engine said more: the line being spoken may now have its speaker (call it a few times a second). */
    fun refreshSpeakers() {
        if (labeler == null) return
        relabel()
        rebuild()
    }

    /** Ends the current line: the next words start a new one (resume after a pause, as CaptionStream.breakLine). */
    fun breakLine() {
        settleTail()
        closeOpen()
        mustBreak = true
        releaseSounds()
        rebuild()
    }

    /** A line of its own, e.g. a sound label from the demo conversation. */
    fun addLine(text: String, isFinal: Boolean, speaker: Int? = null, isSound: Boolean = false, lane: FaceToFaceHalf? = null,
                sound: SoundLabelKind? = null) {
        settleTail(); closeOpen()
        closed += CaptionLine(nextId++, text, isFinal, speaker, isSound || sound != null, lane, sound)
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
        closed.clear(); open = null; tail = emptyList(); tailSpeaker = null; mustBreak = false
        waiting.clear(); lastSpokeMs = null; rebuild()
    }

    // Sounds (ADR 0016, #394)

    /** A sound was heard. In a quiet moment it shows at once; while somebody is talking it waits for the next break. */
    fun hearSound(kind: SoundLabelKind, nowMs: Long) {
        if (waiting.isEmpty() && !isTalking(nowMs)) { insertSound(kind); rebuild(); return }
        if (waiting.isEmpty()) waitingSinceMs = nowMs
        waiting += kind
    }

    /** True while a heard sound isn't on screen yet: call [settleSounds] until it is. */
    val hasWaitingSounds: Boolean get() = waiting.isNotEmpty()

    /** Shows waiting sounds if the talk has paused, or they have waited long enough. Call it a few times a second. */
    fun settleSounds(nowMs: Long) {
        if (waiting.isEmpty()) return
        // A clock set back mustn't hold them.
        waitingSinceMs = minOf(waitingSinceMs, nowMs)
        lastSpokeMs = lastSpokeMs?.let { minOf(it, nowMs) }
        val waited = (nowMs - waitingSinceMs) / 1000.0
        if (!isTalking(nowMs) || waited >= SOUND_CAP_SECONDS || (waited >= SOUND_SENTENCE_SECONDS && atSentenceEnd())) releaseSounds()
    }

    /** Shows waiting sounds now: captions stopped, or the conversation is about to be saved or left. */
    fun releaseSounds() {
        if (waiting.isEmpty()) return
        val labels = waiting.toList()
        waiting.clear()
        for (k in labels) insertSound(k)
        rebuild()
    }

    /** A finished sound line at the end. Settled words above it stay; words still being heard move below it. */
    private fun insertSound(kind: SoundLabelKind) {
        closeOpen()
        closed += soundLine(kind)
    }

    private fun soundLine(kind: SoundLabelKind) = CaptionLine(nextId++, kind.caption, true, null, true, null, kind)

    private fun isTalking(nowMs: Long): Boolean {
        val spoke = lastSpokeMs
        if (spoke != null && (nowMs - spoke) / 1000.0 < SOUND_QUIET_SECONDS) return true
        return tail.isNotEmpty()
    }

    /** Whether the talk has just finished a sentence, so a line can end there. "Dr." and "J." are not an end. */
    private fun atSentenceEnd(): Boolean {
        val word = open?.words?.lastOrNull()?.text
            ?: closed.lastOrNull { !it.isSound }?.text?.split(' ')?.lastOrNull() ?: return false
        if (word.isEmpty()) return false
        val mark = word.last()
        if (mark in "?!…。？！؟") return true
        return mark == '.' && !(word.first().isUpperCase() && word.length <= 4)
    }

    // Words

    private fun add(w: CaptionWord) {
        val o = open
        val someoneElse = o != null && o.speaker != null && tailSpeaker != null && tailSpeaker != o.speaker
        if (o == null || mustBreak || someoneElse || w.start - o.end >= pauseSeconds) {
            val speaker = tailSpeaker
            closeOpen()
            // A new line of speech is a break in the talk: waiting sounds go above it (unless the line was already on
            // screen as words still being heard; then they wait for the next break).
            if (waiting.isNotEmpty() && !tailShownAlone) { val ks = waiting.toList(); waiting.clear(); for (k in ks) insertSound(k) }
            open = Open(nextId++, arrayListOf(w), speaker)
            mustBreak = false
        } else {
            o.words += w
        }
    }

    private fun settleTail() { tail = emptyList(); tailSpeaker = null }

    private fun closeOpen() {
        labeler?.let { turn(it) }
        val o = open ?: return
        labeler?.let { l ->
            // The final result goes to whoever holds most of the line; if that is someone else, the words they said
            // get their own line instead of relabelling the earlier words (#91).
            l.label(o.start, o.end, isFinal = true)?.let { label ->
                if (o.speaker == null) o.speaker = label else if (label != o.speaker) split(o, label, l)
            }
        }
        val last = open ?: return
        closed += CaptionLine(last.id, last.text, true, last.speaker)
        open = null
    }

    /** The line being spoken, and words still being heard, get their speaker; someone new taking over the line
     *  ([SpeakerLabelSmoother]'s switch rule) splits it where they began. */
    private fun relabel() {
        val l = labeler ?: return
        turn(l)
        val t = tail
        var newTail: Int? = null
        val o = open
        var joins = o != null && t.isNotEmpty() && !mustBreak && t.first().start - o.end < pauseSeconds
        // Words still being heard that someone else already holds are their own result, as the iPhone labels each
        // result on its own: they get their own line at once instead of joining the last speaker's.
        if (joins && o!!.speaker != null) {
            val ws = l.wordSpeaker(t.first().start, t.maxOf { it.end })
            if (ws != null && ws != o.speaker) joins = false
        }
        if (o != null) {
            val end = if (joins) maxOf(o.end, t.maxOf { it.end }) else o.end
            l.label(o.start, end, isFinal = false)?.let { label ->
                if (o.speaker == null) o.speaker = label
                else if (label != o.speaker && split(o, label, l)) newTail = label
            }
        }
        if (t.isNotEmpty() && !joins) newTail = l.label(t.first().start, t.maxOf { it.end }, isFinal = false) ?: tailSpeaker
        tailSpeaker = if (t.isEmpty()) null else newTail
    }

    /**
     * Someone else's turn at the end of the line being spoken: the diarizer puts its last words in another slot, for a
     * second or more, or after a breath (0.3 s) for 4 frames or more. Those words are a new result for the speaker path,
     * labelled on their own as the iPhone labels each result; if that gives someone else, they get their own line.
     * (The line rule alone breaks only at 1.2 s pauses, and turns are often quicker.)
     */
    private fun turn(l: LineLabeler) {
        val o = open ?: return
        if (o.words.size < 2) return
        val slots = o.words.map { l.wordSlot(it.start, it.end) }
        val lineSlot = o.speaker?.let { l.slotOf(it) } ?: slots.firstOrNull { it != null } ?: return
        var i = o.words.size
        var other: Int? = null
        var first = -1; var last = -1
        while (i > 0) {
            val s = slots[i - 1]
            if (s != null) {
                if (s == lineSlot) break
                if (other == null) other = s else if (s != other) break
                first = i - 1; if (last < 0) last = i - 1
            }
            i--
        }
        if (other == null || i == 0) return
        val known = o.words[last].end - o.words[first].start
        val breath = o.words[i].start - o.words[i - 1].end
        if (known < TURN_SECONDS && !(breath >= BREATH_SECONDS && known >= SHORT_TURN_SECONDS)) return
        val moved = o.words.subList(i, o.words.size)
        // The line's own speaker still heard over those words is overlap (someone joining in), not a turn: the iPhone
        // labels such a result by its majority and keeps it whole.
        if (l.coverage(lineSlot, moved.first().start, moved.maxOf { it.end }) >= OVERLAP_SHARE) return
        val label = l.label(moved.first().start, moved.maxOf { it.end }, isFinal = false) ?: return
        if (label == o.speaker) return
        val kept = Open(o.id, ArrayList(o.words.subList(0, i)), o.speaker)
        if (kept.speaker == null) kept.speaker = l.label(kept.start, kept.end, isFinal = true)
        closed += CaptionLine(kept.id, kept.text, true, kept.speaker)
        if (waiting.isNotEmpty()) { val ks = waiting.toList(); waiting.clear(); for (k in ks) closed += soundLine(k) }
        open = Open(nextId++, ArrayList(moved), label)
    }

    /**
     * Moves the words [to] said at the end of [o] onto a new open line labelled [to]; [o] closes with its own speaker.
     * Returns true when none of the settled words are theirs: only the words still being heard are.
     */
    private fun split(o: Open, to: Int, l: LineLabeler): Boolean {
        var at = o.words.size
        while (at > 0 && l.wordSpeaker(o.words[at - 1].start, o.words[at - 1].end) == to) at--
        if (at == o.words.size) return true
        if (at == 0) { o.speaker = to; return false }   // all of it is theirs: the label was wrong, not the line
        val moved = ArrayList(o.words.subList(at, o.words.size))
        val kept = o.words.subList(0, at).joinToString(" ") { it.text }
        closed += CaptionLine(o.id, kept, true, o.speaker)
        // A new line of speech is a break in the talk: waiting sounds go above it.
        if (waiting.isNotEmpty()) { val ks = waiting.toList(); waiting.clear(); for (k in ks) closed += soundLine(k) }
        open = Open(nextId++, moved, to)
        // A new utterance for the smoother: asked once with its own start, so it is judged on its own.
        l.label(moved.first().start, moved.maxOf { it.end }, isFinal = false)
        return false
    }

    private fun rebuild() {
        val out = ArrayList<CaptionLine>(closed.size + 2)
        out.addAll(closed)
        val o = open
        val t = tail
        val tailText = t.joinToString(" ") { it.text }
        if (o != null) {
            val ts = tailSpeaker
            val joins = t.isNotEmpty() && !mustBreak && t.first().start - o.end < pauseSeconds && (ts == null || ts == o.speaker)
            tailShownAlone = t.isNotEmpty() && !joins
            if (joins) out += CaptionLine(o.id, "${o.text} $tailText", false, o.speaker)
            else {
                out += CaptionLine(o.id, o.text, true, o.speaker)
                if (t.isNotEmpty()) out += CaptionLine(TAIL_ID, tailText, false, ts)
            }
        } else {
            tailShownAlone = t.isNotEmpty()
            if (t.isNotEmpty()) out += CaptionLine(TAIL_ID, tailText, false, tailSpeaker)
        }
        lines = out
    }

    companion object {
        const val DEFAULT_PAUSE_SECONDS = 1.2
        /** The id of a line made only of words still being heard; it takes a real id once a word settles. */
        const val TAIL_ID = -1L
        /** How long nobody has said a word before a waiting sound shows (CaptionStream.soundQuietSeconds). */
        const val SOUND_QUIET_SECONDS = 2.0
        /** A sound that has waited this long takes the end of a sentence; past the cap it shows wherever the talk is. */
        const val SOUND_SENTENCE_SECONDS = 5.0
        const val SOUND_CAP_SECONDS = 10.0
        /** Another slot holding the end of a line this long is someone else's turn (the smoother's switchSeconds). */
        const val TURN_SECONDS = 1.0
        /** After a breath this long, 4 model frames of another slot are a turn (a short reply). */
        const val BREATH_SECONDS = 0.3
        const val SHORT_TURN_SECONDS = 0.32
        /** The line's own speaker heard over this share of the words at its end: overlap, not someone else's turn. */
        const val OVERLAP_SHARE = 0.25
    }
}
