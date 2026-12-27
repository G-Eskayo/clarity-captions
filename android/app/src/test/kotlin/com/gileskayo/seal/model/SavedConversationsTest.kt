package com.gileskayo.seal.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.Locale

/** #442: the saved conversations' rules, against the iPhone's (CaptionCore tests), and the ways they could break. */
class SavedConversationsTest {
    private val denver = ZoneId.of("America/Denver")
    private fun at(y: Int, mo: Int, d: Int, h: Int, mi: Int, zone: ZoneId = denver) = ZonedDateTime.of(y, mo, d, h, mi, 0, 0, zone).toInstant()
    private fun line(id: Long, text: String, speaker: Int? = null, sound: Boolean = false) = CaptionLine(id, text, true, speaker, sound)

    // MARK: the transcript

    @Test fun transcriptNamesSpeakersAsTheIPhoneDoes() {
        val lines = listOf(line(1, "Is it on?", 0), line(2, "[Laughter]", sound = true), line(3, "Hi.", 1), line(4, "No speaker yet."))
        assertEquals("Speaker 1: Is it on?\n[Laughter]\nSpeaker 2: Hi.\nNo speaker yet.", SavedTranscript.plainText(lines))
    }

    @Test fun nothingToSaveWhenEveryLineIsBlank() {
        assertFalse(SavedTranscript.hasContent(emptyList()))
        assertFalse(SavedTranscript.hasContent(listOf(line(1, ""), line(2, "   \n\t"))))
        assertTrue(SavedTranscript.hasContent(listOf(line(1, " "), line(2, "a"))))
    }

    // MARK: [ Save ] → [ Saved ] → [ Save ]

    @Test fun saveButtonFollowsTheContentNotTheClock() {
        var s = ConversationSession(id = "0E4B6D7A-1C2D-4E5F-8A9B-0C1D2E3F4A5B")
        assertEquals(ConversationSession.SaveButton.UNAVAILABLE, s.saveButton(emptyList()))
        assertEquals(ConversationSession.SaveButton.UNAVAILABLE, s.saveButton(listOf(line(1, "  "))))
        val lines = listOf(line(1, "Hello", 0))
        assertEquals(ConversationSession.SaveButton.SAVE, s.saveButton(lines))
        assertTrue(s.hasUnsavedChanges(lines))
        val (saved, after) = s.makeSaved(lines, at(2026, 12, 27, 8, 56))!!
        s = after
        assertEquals(ConversationSession.SaveButton.SAVED, s.saveButton(lines))
        assertFalse(s.hasUnsavedChanges(lines))
        assertEquals(s.id, saved.id)
        // New words after resuming: [ Save ] again, and saving again keeps the same conversation (same id).
        val more = lines + line(2, "Again")
        assertEquals(ConversationSession.SaveButton.SAVE, s.saveButton(more))
        val (again, _) = s.makeSaved(more, at(2026, 12, 27, 9, 10))!!
        assertEquals(saved.id, again.id)
        assertEquals("Speaker 1: Hello\nAgain", again.transcript)
    }

    @Test fun makeSavedRefusesAnEmptyConversation() {
        assertNull(ConversationSession().makeSaved(emptyList(), Instant.EPOCH))
        assertNull(ConversationSession().makeSaved(listOf(line(1, " ")), Instant.EPOCH))
    }

    @Test fun startedAtIsTheFirstStartAndNeverMoves() {
        val first = at(2026, 12, 27, 8, 0); val later = at(2026, 12, 27, 9, 0)
        val s = ConversationSession().captioningStarted(first).captioningStarted(later)
        assertEquals(first, s.startedAt)
        val (c, _) = s.makeSaved(listOf(line(1, "x")), later)!!
        assertEquals(first, c.startedAt); assertEquals(later, c.savedAt)
        // Never started (the demo, a restored screen): it started when it was saved.
        val (c2, _) = ConversationSession().makeSaved(listOf(line(1, "x")), later)!!
        assertEquals(later, c2.startedAt)
    }

    @Test fun savedTimesAreWholeSecondsSoAFileReadsBackEqual() {
        val (c, _) = ConversationSession().makeSaved(listOf(line(1, "x")), Instant.parse("2026-12-27T15:56:07.987654Z"))!!
        assertEquals(Instant.parse("2026-12-27T15:56:07Z"), c.savedAt)
        assertEquals(c, SavedConversationStore.decode(SavedConversationStore.encode(c)))
    }

    @Test fun idsAreTheIPhonesUuidStrings() {
        val id = SavedConversation.newId()
        assertTrue(SavedConversation.isValidId(id)); assertEquals(id.uppercase(Locale.ROOT), id)
        assertNotEquals(id, SavedConversation.newId())
        for (bad in listOf("", "..", "../x", "a/b", "0E4B6D7A-1C2D-4E5F-8A9B-0C1D2E3F4A5B/../../x", "0E4B6D7A-1C2D-4E5F-8A9B-0C1D2E3F4A5", " 0E4B6D7A-1C2D-4E5F-8A9B-0C1D2E3F4A5B"))
            assertFalse(bad, SavedConversation.isValidId(bad))
    }

    // MARK: kept 30 days

    @Test fun keptThirtyCalendarDaysThenDeleted() {
        val saved = at(2026, 10, 18, 9, 2)
        assertFalse(RetentionPolicy.isExpired(saved, at(2026, 11, 17, 9, 1), denver))
        // 30 days across the end of daylight saving (Nov 1) is 30 calendar days, not 30 × 24 hours.
        assertTrue(RetentionPolicy.isExpired(saved, at(2026, 11, 17, 9, 2), denver))
        assertFalse(RetentionPolicy.isExpired(saved, saved, denver))
        // A clock set backwards never deletes early.
        assertFalse(RetentionPolicy.isExpired(saved, at(2025, 1, 1, 0, 0), denver))
    }

    // MARK: search

    @Test fun searchIsTrimmedAndCaseInsensitive() {
        val a = SavedConversation("A0000000-0000-0000-0000-000000000000", Instant.EPOCH, Instant.EPOCH, "Speaker 1: Happy birthday, Mom.")
        val b = SavedConversation("B0000000-0000-0000-0000-000000000000", Instant.EPOCH, Instant.EPOCH, "Luigi's on Fifth")
        val all = listOf(a, b)
        assertEquals(all, SavedConversationSearch.filter(all, ""))
        assertEquals(all, SavedConversationSearch.filter(all, "   \n"))
        assertEquals(listOf(a), SavedConversationSearch.filter(all, "  BIRTHDAY "))
        assertEquals(listOf(b), SavedConversationSearch.filter(all, "luigi's"))
        assertEquals(emptyList<SavedConversation>(), SavedConversationSearch.filter(all, "nothing like it"))
        // Regex characters are plain text.
        assertEquals(emptyList<SavedConversation>(), SavedConversationSearch.filter(all, ".*"))
        val hebrew = a.copy(transcript = "שלום, מה שלומך?")
        assertEquals(listOf(hebrew), SavedConversationSearch.filter(listOf(hebrew), "שלומך"))
    }

    // MARK: the list's titles and previews

    @Test fun titlesSayTodayYesterdayThenTheDate() {
        val now = at(2026, 12, 27, 10, 0)
        val us = Locale.US
        assertEquals("Today, 8:56\u202FAM", SavedDates.title(at(2026, 12, 27, 8, 56), now, denver, us).normalizeSpaces("\u202F"))
        assertEquals("Today, 12:00\u202FAM", SavedDates.title(at(2026, 12, 27, 0, 0), now, denver, us).normalizeSpaces("\u202F"))
        assertEquals("Yesterday, 7:12\u202FPM", SavedDates.title(at(2026, 12, 26, 19, 12), now, denver, us).normalizeSpaces("\u202F"))
        assertEquals("Yesterday, 11:59\u202FPM", SavedDates.title(at(2026, 12, 26, 23, 59), now, denver, us).normalizeSpaces("\u202F"))
        assertEquals("Dec 25, 2026 at 7:12\u202FPM", SavedDates.title(at(2026, 12, 25, 19, 12), now, denver, us).normalizeSpaces("\u202F"))
        // Today is the phone's day, not UTC's: 8 PM in Denver is already tomorrow in UTC.
        val evening = at(2026, 12, 27, 20, 0)
        assertTrue(SavedDates.title(evening, at(2026, 12, 27, 21, 0), denver, us).startsWith("Today"))
    }

    /** Java's and Android's time formats put either a space or a narrow no-break space before AM/PM. */
    private fun String.normalizeSpaces(to: String) = replace(Regex("[ \u00A0\u202F](?=[AP]M)"), to)

    @Test fun previewIsOneLineOfSeventyCharacters() {
        assertEquals("Speaker 1: Hi. Speaker 2: Hello", SavedDates.preview("Speaker 1: Hi.\nSpeaker 2: Hello\n"))
        val seventy = "x".repeat(70)
        assertEquals(seventy, SavedDates.preview(seventy))
        assertEquals("x".repeat(70) + "…", SavedDates.preview("x".repeat(71)))
        assertEquals("", SavedDates.preview(""))
        assertEquals("", SavedDates.preview("\n\n  \r\n"))
        // A space at the cut isn't left before the "…".
        assertEquals("a".repeat(69) + "…", SavedDates.preview("a".repeat(69) + " " + "b".repeat(30)))
    }

    @Test fun previewNeverCutsAnEmojiOrAnAccentInHalf() {
        val family = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67"   // one character, eight UTF-16 units
        val p = SavedDates.preview(family.repeat(100))
        assertTrue(p.endsWith("…"))
        val body = p.dropLast(1)
        assertFalse(body.last().isHighSurrogate())
        assertEquals(0, body.length % family.length)
        val accented = "e\u0301".repeat(100)   // é as e + combining accent
        val q = SavedDates.preview(accented).dropLast(1)
        assertEquals("e\u0301".repeat(70), q)
    }

    @Test fun previewOfAHugeTranscriptIsQuick() {
        val huge = "Speaker 1: " + "word ".repeat(1_000_000)
        val t0 = System.nanoTime()
        val p = SavedDates.preview(huge)
        assertTrue((System.nanoTime() - t0) / 1e6 < 2_000)
        assertEquals(71, p.length)
    }

    // MARK: share

    @Test fun shareTextAndFileName() {
        val c = SavedConversation("A0000000-0000-0000-0000-000000000000", at(2026, 10, 18, 9, 2), at(2026, 10, 18, 9, 30), "\n  Speaker 1: Hi.\n\n")
        assertTrue(SavedConversationExport.canShare(c))
        assertEquals("Speaker 1: Hi.\n", SavedConversationExport.text(c))
        assertEquals("Seal Speak 2026-10-18 09.02.txt", SavedConversationExport.fileName(c, denver))
        assertEquals("Seal Speak 2026-10-18 15.02.txt", SavedConversationExport.fileName(c, ZoneId.of("UTC")))
        assertFalse(SavedConversationExport.canShare(c.copy(transcript = " \n ")))
        // Arabic digits in the phone's locale must never reach the file name.
        val saved = Locale.getDefault()
        try { Locale.setDefault(Locale.forLanguageTag("ar-EG")); assertEquals("Seal Speak 2026-10-18 09.02.txt", SavedConversationExport.fileName(c, denver)) }
        finally { Locale.setDefault(saved) }
    }

    @Test fun shownLinesDropBlankLinesWhateverTheLineEnds() {
        assertEquals(listOf("a", "b", "c"), SavedConversationExport.shownLines("a\r\n\r\nb\n  \nc\r"))
        assertEquals(emptyList<String>(), SavedConversationExport.shownLines(""))
    }

    // MARK: the dim on a saved conversation, and its hint

    @Test fun savedVeilClearsOnceAndHintsOnlyTheFirstTimeEver() {
        val v = SavedConversationVeil()
        assertTrue(v.isVisible)
        val (cleared, hint) = v.tap(hintsShownBefore = 0)
        assertFalse(cleared.isVisible); assertTrue(hint)
        // A second tap on a cleared page does nothing.
        assertEquals(cleared to false, cleared.tap(0))
        assertTrue(cleared.holdOnEmptySpace().isVisible)
        assertEquals(false, cleared.holdOnEmptySpace().tap(hintsShownBefore = 1).second)
    }

    @Test fun captionsHintShowsTheFirstThreeTimes() {
        assertTrue(PauseVeilHint.shows(0)); assertTrue(PauseVeilHint.shows(2)); assertFalse(PauseVeilHint.shows(3)); assertFalse(PauseVeilHint.shows(99))
    }
}
