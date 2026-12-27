package com.gileskayo.seal.model

import java.text.BreakIterator
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.ChronoUnit
import java.util.Locale
import java.util.UUID

/**
 * Saved conversations (#442), ported from the iPhone's CaptionCore: SavedConversation.swift, SavedConversationStore.swift
 * (RetentionPolicy), ConversationSession.swift, SavedConversationSearch.swift, SavedConversationExport.swift and
 * TranscriptExport.swift, plus SavedDates from Apps/Spike/Sources/SavedConversationsView.swift. Pure Kotlin, JVM-tested.
 * Saved text stays on the phone: nothing here talks to a network.
 */
data class SavedConversation(
    /** The iPhone's UUID string (upper case), also the file name. */
    val id: String,
    val startedAt: Instant,
    val savedAt: Instant,
    val transcript: String,
) {
    companion object {
        fun newId(): String = UUID.randomUUID().toString().uppercase(Locale.ROOT)

        /** A well-formed id: what may become a file name. Anything else (a path, "..") is refused. */
        fun isValidId(id: String): Boolean = ID.matches(id)
        private val ID = Regex("^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
    }
}

/** TranscriptFormatter.plainText: one line per caption, "Speaker 2: " before a line with a speaker, none before a sound. */
object SavedTranscript {
    fun speakerPrefix(line: CaptionLine): String = line.speaker?.let { "Speaker ${it + 1}: " } ?: ""

    fun plainText(lines: List<CaptionLine>): String = lines.joinToString("\n") { speakerPrefix(it) + it.text }

    fun hasContent(lines: List<CaptionLine>): Boolean = lines.any { it.text.isNotBlank() }
}

/** Kept 30 days, then deleted (RetentionPolicy): 30 calendar days in the phone's time zone, as Calendar.date(byAdding:). */
object RetentionPolicy {
    const val DAYS = 30L

    fun isExpired(savedAt: Instant, now: Instant, zone: ZoneId = ZoneId.systemDefault(), days: Long = DAYS): Boolean =
        !now.isBefore(ZonedDateTime.ofInstant(savedAt, zone).plusDays(days).toInstant())
}

/**
 * The conversation on screen, kept across pauses until [ New ] (ConversationSession, #102). Saved only when she taps
 * [ Save ]; saving again updates the same saved conversation (same id).
 */
data class ConversationSession(val id: String = SavedConversation.newId(), val startedAt: Instant? = null, val savedTranscript: String? = null) {
    enum class SaveButton { UNAVAILABLE, SAVE, SAVED }

    /** When the conversation began; resuming never moves it. */
    fun captioningStarted(at: Instant): ConversationSession = if (startedAt == null) copy(startedAt = at) else this

    fun saveButton(lines: List<CaptionLine>): SaveButton = when {
        !SavedTranscript.hasContent(lines) -> SaveButton.UNAVAILABLE
        SavedTranscript.plainText(lines) == savedTranscript -> SaveButton.SAVED
        else -> SaveButton.SAVE
    }

    /** Something on screen isn't saved as it stands: [ New ] asks first. */
    fun hasUnsavedChanges(lines: List<CaptionLine>): Boolean = saveButton(lines) == SaveButton.SAVE

    /** The conversation to write, and the session marked saved; null when there is nothing to save. */
    fun makeSaved(lines: List<CaptionLine>, now: Instant): Pair<SavedConversation, ConversationSession>? {
        if (!SavedTranscript.hasContent(lines)) return null
        val transcript = SavedTranscript.plainText(lines)
        val at = now.truncatedTo(ChronoUnit.SECONDS)   // the iPhone's ISO 8601 has whole seconds; round trips stay equal
        return SavedConversation(id, startedAt?.truncatedTo(ChronoUnit.SECONDS) ?: at, at, transcript) to copy(savedTranscript = transcript)
    }
}

/** The search line: case-insensitive, trimmed; an empty query shows everything. */
object SavedConversationSearch {
    fun filter(conversations: List<SavedConversation>, query: String): List<SavedConversation> {
        val q = query.trim()
        if (q.isEmpty()) return conversations
        return conversations.filter { it.transcript.contains(q, ignoreCase = true) }
    }
}

/** What [ Share ] hands out (#139): the text, and a .txt named for when the conversation started. */
object SavedConversationExport {
    fun canShare(c: SavedConversation): Boolean = c.transcript.isNotBlank()

    fun text(c: SavedConversation): String = c.transcript.trim() + "\n"

    /** The words as the page shows them: blank lines dropped (SavedConversationExport.lines). */
    fun shownLines(transcript: String): List<String> = transcript.split("\r\n", "\n", "\r").filter { it.isNotBlank() }

    /** "Seal Speak 2026-10-18 09.02.txt": fixed digits whatever the locale, sorts by date, no "/" or ":". */
    fun fileName(c: SavedConversation, zone: ZoneId = ZoneId.systemDefault()): String {
        val t = ZonedDateTime.ofInstant(c.startedAt, zone)
        return "Seal Speak %04d-%02d-%02d %02d.%02d.txt".format(Locale.ROOT, t.year, t.monthValue, t.dayOfMonth, t.hour, t.minute)
    }
}

/**
 * A saved conversation opens like a paused one (#139): dimmed, with [ Share ] over [ Delete ]. A tap clears the dim to
 * read and copy; a press-and-hold on empty space brings it back. The hint about that shows once, ever.
 */
data class SavedConversationVeil(val isVisible: Boolean = true) {
    /** Clears the dim; [Pair.second] is true when this is the first clear ever, so the page shows its hint. */
    fun tap(hintsShownBefore: Int): Pair<SavedConversationVeil, Boolean> =
        if (!isVisible) this to false else SavedConversationVeil(false) to (hintsShownBefore == 0)

    fun holdOnEmptySpace(): SavedConversationVeil = SavedConversationVeil(true)
}

/** The captions screen's hint, "Hold on empty space to bring back Save and New": the first three clears. */
object PauseVeilHint {
    const val LIMIT = 3
    fun shows(shownBefore: Int): Boolean = shownBefore < LIMIT
}

/** How a saved conversation is named (mock-up round2/02): "Today, 8:56 AM", "Yesterday, 7:12 PM", then dates. */
object SavedDates {
    fun title(date: Instant, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault(), locale: Locale = Locale.getDefault()): String {
        val d = ZonedDateTime.ofInstant(date, zone)
        val today = ZonedDateTime.ofInstant(now, zone).toLocalDate()
        val time = DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withLocale(locale).format(d)
        return when (d.toLocalDate()) {
            today -> "Today, $time"
            today.minusDays(1) -> "Yesterday, $time"
            // Date.formatted(date: .abbreviated, time: .shortened): "Dec 25, 2026 at 7:12 PM".
            else -> DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale).format(d) + " at " + time
        }
    }

    const val PREVIEW_LENGTH = 70

    /** One flat line of at most 70 characters (whole characters: an emoji or accent is never cut in half), then "…". */
    fun preview(transcript: String): String {
        val flat = transcript.replace("\r\n", " ").replace('\n', ' ').replace('\r', ' ').trim()
        val chars = BreakIterator.getCharacterInstance(Locale.ROOT).apply { setText(flat) }
        var end = 0
        repeat(PREVIEW_LENGTH) { val next = chars.next(); if (next == BreakIterator.DONE) return flat; end = next }
        if (chars.next() == BreakIterator.DONE) return flat
        return flat.substring(0, end).trimEnd() + "…"
    }
}

/** A question asked in place, in retro words (InPlaceQuestion): it acts once, answering clears it. */
data class InPlaceQuestion<T>(val asking: T? = null) {
    val isAsking: Boolean get() = asking != null
}

/** The saved pages' questions: [ Delete all ] at the foot of the list, [ Delete ] on one conversation. */
sealed interface SavedListQuestion {
    data object DeleteAll : SavedListQuestion
    data class Delete(val id: String) : SavedListQuestion
}
