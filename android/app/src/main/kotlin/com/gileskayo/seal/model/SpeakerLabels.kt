package com.gileskayo.seal.model

import kotlin.math.abs

/**
 * Live speaker labels (#438), ported line for line from the iPhone's Packages/CaptionCore/Sources/CaptionCore/
 * SpeakerAligner.swift, SpeakerLabelSmoother.swift, SpeakerLabelState.swift and CaptionStyle.swift's SpeakerPalette.
 * Pure Kotlin: no model, no audio. The engine that makes [SpeakerSegment]s is behind [SpeakerSegments].
 */

/** One stretch of audio given to one speaker slot. Slot numbers mean something only within a session. */
data class SpeakerSegment(val speaker: Int, val start: Double, val end: Double)

/** Which speaker a caption belongs to, by overlap; ties: current, then lowest display number, then lowest slot (#275). */
object SpeakerAligner {
    fun bestSlot(overlap: Map<Int, Double>, current: Int? = null, numbering: Map<Int, Int> = emptyMap()): Int? {
        val max = overlap.values.maxOrNull() ?: return null
        val tied = overlap.filterValues { it == max }.keys
        if (current != null && current in tied) return current
        tied.filter { it in numbering }.minByOrNull { numbering.getValue(it) }?.let { return it }
        return tied.min()
    }

    fun speaker(start: Double, end: Double, segments: List<SpeakerSegment>): Int? {
        val overlap = HashMap<Int, Double>()
        for (s in segments) {
            val o = minOf(end, s.end) - maxOf(start, s.start)
            if (o > 0) overlap[s.speaker] = (overlap[s.speaker] ?: 0.0) + o
        }
        bestSlot(overlap)?.let { return it }
        if (end <= start) return segments.lastOrNull { it.start <= start && start < it.end }?.speaker
        return null
    }
}

/**
 * Turns the diarizer's raw slots into the labels on screen (#91): ignores sub-0.25 s blips when longer segments also
 * cover the caption; keeps a live utterance on its speaker until another slot holds [switchSeconds] of it; numbers
 * speakers in order of first appearance; won't let a live scrap of an unseen slot take a number; won't let an unsure
 * line make a "ghost" new person until that slot has [newSpeakerSeconds] of speech. One instance per session.
 */
class SpeakerLabelSmoother(
    val minSegmentSeconds: Double = 0.25,
    val switchSeconds: Double = 1.0,
    val newSpeakerSeconds: Double = 4.0,
    val unsureShare: Double = 0.3,
) {
    private var current: Int? = null
    private var currentStart: Double? = null
    private val displayBySlot = HashMap<Int, Int>()

    /** The display label (0-based, order of appearance) for the caption covering start..end; null until there is one. */
    fun label(start: Double, end: Double, segments: List<SpeakerSegment>, isFinal: Boolean): Int? =
        label(start, end, segments, isFinal, displayBySlot)

    /** The same, numbering slots in [numbering] (face to face shares one numbering between two smoothers). */
    fun label(start: Double, end: Double, segments: List<SpeakerSegment>, isFinal: Boolean, numbering: MutableMap<Int, Int>): Int? {
        val slot = chooseSlot(start, end, segments, isFinal, numbering) ?: return null
        current = slot
        currentStart = start
        numbering[slot]?.let { return it }
        val shown = numbering.size
        numbering[slot] = shown
        return shown
    }

    /** How many people have been shown this session. */
    val speakersShown: Int get() = displayBySlot.size

    private fun chooseSlot(start: Double, end: Double, segments: List<SpeakerSegment>, isFinal: Boolean, numbering: Map<Int, Int>): Int? {
        val slot = overlapSlot(start, end, segments, isFinal, numbering)
        if (slot == null || numbering[slot] != null || numbering.isEmpty()) return slot
        // A slot nobody has been shown as: a new person, unless the line is unsure and the slot is still new.
        val overlap = HashMap<Int, Double>()
        var spoken = 0.0
        for (s in segments) {
            if (s.speaker == slot && s.start < end) spoken += minOf(s.end, end) - s.start
            val o = minOf(end, s.end) - maxOf(start, s.start)
            if (o > 0) overlap[s.speaker] = (overlap[s.speaker] ?: 0.0) + o
        }
        val shown = overlap.filterKeys { numbering[it] != null }
        val most = shown.values.maxOrNull()
        if (spoken >= newSpeakerSeconds || most == null || most < unsureShare * (overlap[slot] ?: 0.0)) return slot
        return SpeakerAligner.bestSlot(shown, current, numbering)
    }

    private fun overlapSlot(start: Double, end: Double, segments: List<SpeakerSegment>, isFinal: Boolean, numbering: Map<Int, Int>): Int? {
        val covering = segments.filter { minOf(end, it.end) - maxOf(start, it.start) > 0 }
        if (covering.isEmpty()) {
            if (end > start) return null
            return segments.lastOrNull { it.start <= start && start < it.end }?.speaker
        }
        val long = covering.filter { it.end - it.start >= minSegmentSeconds }
        val evidence = long.ifEmpty { covering }
        val overlap = HashMap<Int, Double>()
        for (s in evidence) overlap[s.speaker] = (overlap[s.speaker] ?: 0.0) + (minOf(end, s.end) - maxOf(start, s.start))
        val bestKey = SpeakerAligner.bestSlot(overlap, current, numbering) ?: return current
        // A live scrap of a slot nobody has been shown as can't create a person; wait for more, or the final result.
        if (long.isEmpty() && !isFinal && numbering[bestKey] == null) return null
        val cur = current ?: return bestKey
        if (bestKey == cur) return bestKey
        val sameUtterance = currentStart?.let { abs(it - start) < 0.05 } ?: false
        if (!isFinal && sameUtterance && overlap.getValue(bestKey) < switchSeconds) return cur
        return bestKey
    }
}

/** The label row over a caption line (SpeakerLabelState). */
sealed interface SpeakerLabelState {
    /** No row: a sound line, or no speaker model on this phone yet (#387). */
    data object None : SpeakerLabelState
    /** "Speaker", quiet: still being heard, not attributed yet. */
    data object Pending : SpeakerLabelState
    data class Resolved(val speaker: Int) : SpeakerLabelState
    /** "Speaker unknown": final, never attributed. */
    data object Unknown : SpeakerLabelState

    companion object {
        /** SpeakerLabeling.state: [available] is whether speaker labels run in this conversation. */
        fun of(line: CaptionLine, available: Boolean): SpeakerLabelState = when {
            line.isSound -> None
            line.speaker != null -> Resolved(line.speaker)
            !available -> None
            line.isFinal -> Unknown
            else -> Pending
        }
    }
}

/** The words of a label row: the same as the iPhone's. */
object SpeakerWords {
    const val PENDING = "Speaker"
    const val UNKNOWN = "Speaker unknown"
    fun resolved(speaker: Int) = "Speaker ${speaker + 1}"
}

/**
 * SpeakerPalette: four speaker colours on a look (its own two, then the generic palette's others), and the quieter
 * placeholder colour of "Speaker" and "Speaker unknown" (about 3:1).
 */
object SpeakerPalette {
    private val onDark = listOf(Rgba(0.45, 0.70, 1.0), Rgba(1.0, 0.65, 0.30), Rgba(0.80, 0.60, 1.0), Rgba(0.35, 0.85, 0.80))
    private val onLight = listOf(Rgba(0.05, 0.25, 0.65), Rgba(0.65, 0.25, 0.0), Rgba(0.40, 0.10, 0.60), Rgba(0.0, 0.40, 0.38))

    fun colors(look: Look): List<Rgba> {
        val generic = genericColors(look.background, look.text)
        val rest = generic.filter { it !in look.speakers }
        return (look.speakers + rest).take(4)
    }

    /** Speaker n's colour (n 0-based), cycling past four. */
    fun color(look: Look, speaker: Int): Rgba { val c = colors(look); return c[Math.floorMod(speaker, c.size)] }

    private fun genericColors(background: Rgba, text: Rgba): List<Rgba> {
        val candidates = if (background.isDark) onDark else onLight
        return candidates.mapIndexed { i, c ->
            if (Rgba.contrast(c, background) >= 4.5) c
            else {
                val d = i * 0.02 * (if (background.isDark) -1 else 1)
                Rgba((text.r + d).coerceIn(0.0, 1.0), (text.g + d).coerceIn(0.0, 1.0), (text.b + d).coerceIn(0.0, 1.0))
            }
        }
    }

    fun placeholder(look: Look): Rgba {
        val background = look.background; val text = look.text
        val mid = Rgba((text.r + background.r) / 2, (text.g + background.g) / 2, (text.b + background.b) / 2)
        if (Rgba.contrast(mid, background) >= 3.0) return mid
        var result = mid
        val step = 0.01
        while (Rgba.contrast(result, background) < 3.0) {
            result = if (background.isDark) Rgba(minOf(1.0, result.r + step), minOf(1.0, result.g + step), minOf(1.0, result.b + step))
            else Rgba(maxOf(0.0, result.r - step), maxOf(0.0, result.g - step), maxOf(0.0, result.b - step))
        }
        return result
    }
}

/** Where the live speaker segments come from: the speaker engine, or nothing on a phone without one. */
fun interface SpeakerSegments {
    /** Every segment the diarizer has produced so far this session, in audio seconds. */
    fun segments(): List<SpeakerSegment>
}
