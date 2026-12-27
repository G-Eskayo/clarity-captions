package com.gileskayo.seal.model

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import java.nio.file.Files
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** #442: the saved files, tried with everything a phone can do to them. */
class SavedConversationStoreTest {
    private val root: File = Files.createTempDirectory("saved442").toFile()
    private val dir = File(root, "SavedConversations")
    private val store = SavedConversationStore(dir)
    private val utc = ZoneId.of("UTC")

    @After fun cleanUp() { root.deleteRecursively() }

    private fun conv(n: Int, transcript: String = "Speaker 1: conversation $n", savedAt: Instant = Instant.parse("2026-12-01T10:00:00Z").plusSeconds(n * 60L)) =
        SavedConversation("%08X-0000-4000-8000-000000000000".format(n), savedAt.minusSeconds(600), savedAt, transcript)

    @Test fun anEmptyOrMissingFolderIsAnEmptyList() {
        assertEquals(SavedConversationStore.Listing(emptyList(), 0), store.all())
        dir.mkdirs()
        assertEquals(SavedConversationStore.Listing(emptyList(), 0), store.all())
    }

    @Test fun savesAndListsNewestFirst() {
        store.save(conv(1)); store.save(conv(3)); store.save(conv(2))
        assertEquals(listOf(3, 2, 1).map { conv(it) }, store.all().conversations)
        assertEquals(conv(2), store.find(conv(2).id))
    }

    @Test fun savingAgainUpdatesTheSameConversation() {
        store.save(conv(1)); store.save(conv(1, "Speaker 1: more words"))
        val all = store.all().conversations
        assertEquals(1, all.size); assertEquals("Speaker 1: more words", all[0].transcript)
        assertEquals(listOf("${conv(1).id}.json"), dir.list()!!.toList())   // no temporary file left behind
    }

    @Test fun readsAFileTheIPhoneWrote() {
        dir.mkdirs()
        // JSONEncoder with .iso8601 dates, as SavedConversationStore.swift writes it (slashes escaped, keys in any order).
        File(dir, "0E4B6D7A-1C2D-4E5F-8A9B-0C1D2E3F4A5B.json").writeText(
            """{"transcript":"Speaker 1: It\u2019s 50\/50.\nSpeaker 2: OK","savedAt":"2026-12-27T15:56:00Z","id":"0E4B6D7A-1C2D-4E5F-8A9B-0C1D2E3F4A5B","startedAt":"2026-12-27T15:40:00Z"}""")
        val c = store.all().conversations.single()
        assertEquals("Speaker 1: It’s 50/50.\nSpeaker 2: OK", c.transcript)
        assertEquals(Instant.parse("2026-12-27T15:56:00Z"), c.savedAt)
        // Fractions and offsets read too.
        val d = SavedConversationStore.decode("""{"id":"0E4B6D7A-1C2D-4E5F-8A9B-0C1D2E3F4A5B","startedAt":"2026-12-27T08:40:00.5-07:00","savedAt":"2026-12-27T15:56:00.123Z","transcript":""}""")
        assertEquals(Instant.parse("2026-12-27T15:40:00.5Z"), d.startedAt)
    }

    @Test fun aDamagedFileIsSkippedNotTheWholeList() {
        store.save(conv(1)); store.save(conv(2))
        val damaged = mapOf(
            "empty" to "",
            "garbage" to "\u0000\u0001not json at all",
            "cut" to SavedConversationStore.encode(conv(9)).dropLast(20),
            "array" to "[1,2,3]",
            "noTranscript" to """{"id":"%s","startedAt":"2026-12-01T10:00:00Z","savedAt":"2026-12-01T10:00:00Z"}""",
            "numberTranscript" to """{"id":"%s","startedAt":"2026-12-01T10:00:00Z","savedAt":"2026-12-01T10:00:00Z","transcript":42}""",
            "badDate" to """{"id":"%s","startedAt":"yesterday","savedAt":"2026-12-01T10:00:00Z","transcript":"x"}""",
            "badId" to """{"id":"../../escape","startedAt":"2026-12-01T10:00:00Z","savedAt":"2026-12-01T10:00:00Z","transcript":"x"}""",
        )
        damaged.entries.forEachIndexed { i, (_, body) ->
            val id = "%08X-1111-4000-8000-000000000000".format(i)
            File(dir, "$id.json").writeText(body.replace("%s", id))
        }
        // A good conversation under someone else's name, and files that aren't conversations at all.
        File(dir, "%08X-2222-4000-8000-000000000000.json".format(1)).writeText(SavedConversationStore.encode(conv(5)))
        File(dir, "notes.txt").writeText("hello"); File(dir, "sub.json").mkdirs(); File(dir, ".x.json.tmp").writeText("{")
        val listing = store.all()
        assertEquals(listOf(conv(2), conv(1)), listing.conversations)
        assertEquals(damaged.size + 1, listing.unreadable)
        // Damaged files stay on disk; Delete all removes them too, and leaves what isn't ours.
        assertTrue(File(dir, "%08X-1111-4000-8000-000000000000.json".format(0)).exists())
        store.deleteAll()
        assertEquals(SavedConversationStore.Listing(emptyList(), 0), store.all())
        assertTrue(File(dir, "notes.txt").exists())
    }

    @Test fun idsThatArePathsAreRefused() {
        store.save(conv(1))
        File(root, "outside.json").writeText("keep me")
        store.delete("../outside"); store.delete(".."); store.delete("")
        assertTrue(File(root, "outside.json").exists())
        assertNull(store.find("../outside"))
        try { store.save(conv(1).copy(id = "../outside")); fail("saved outside its folder") } catch (_: IllegalArgumentException) {}
        assertEquals("keep me", File(root, "outside.json").readText())
    }

    @Test fun deletingWhileItIsOpenOrTwiceIsHarmless() {
        store.save(conv(1)); store.save(conv(2))
        val open = store.find(conv(1).id)!!
        store.delete(open.id)
        store.delete(open.id)   // a second tap, or another screen already deleted it
        assertNull(store.find(open.id))
        assertEquals(listOf(conv(2)), store.all().conversations)
        store.deleteAll(); store.deleteAll()
        assertTrue(store.all().conversations.isEmpty())
    }

    @Test fun purgesOnlyWhatIsOlderThanThirtyDays() {
        val now = Instant.parse("2026-12-31T10:00:00Z")
        store.save(conv(1, savedAt = now.minusSeconds(30L * 86_400)))        // exactly 30 days: gone
        store.save(conv(2, savedAt = now.minusSeconds(30L * 86_400 - 1)))    // a second younger: kept
        store.save(conv(3, savedAt = now.plusSeconds(86_400)))               // the clock went backwards: kept
        dir.resolve("%08X-1111-4000-8000-000000000000.json".format(7)).writeText("{")   // damaged: left alone
        store.purgeExpired(now, utc)
        assertEquals(listOf(3, 2), store.all().conversations.map { it.id.take(8).toInt(16) })
        assertEquals(1, store.all().unreadable)
    }

    @Test fun aHugeTranscriptRoundTrips() {
        // Eight hours of talk is about 70,000 words; this is more than twice that, in one file.
        val words = buildString { repeat(40_000) { append("Speaker ${it % 3 + 1}: line $it with some words, ünïcödé, שלום, 你好 🙂\n") } }
        val c = conv(1, words)
        store.save(c)
        assertEquals(c, store.find(c.id))
        assertEquals(40_000, SavedConversationExport.shownLines(store.all().conversations.single().transcript).size)
    }

    @Test fun rightToLeftAndControlCharactersRoundTrip() {
        val text = "Speaker 1: שלום, מה שלומך?\nSpeaker 2: مرحبا \u202Eabc\u202C \"quoted\" \\ back\tslash \u0000 nul"
        store.save(conv(1, text))
        assertEquals(text, store.all().conversations.single().transcript)
    }

    @Test fun saveFailsLoudlyWhenTheFolderCantBeMade() {
        val blocker = File(root, "blocked"); blocker.writeText("a file where the folder should be")
        val s = SavedConversationStore(blocker)
        try { s.save(conv(1)); fail("saved into a file") } catch (_: java.io.IOException) {}
        assertEquals(SavedConversationStore.Listing(emptyList(), 0), s.all())
    }

    @Test fun manySavesAtOnceAllLand() {
        val pool = Executors.newFixedThreadPool(8)
        repeat(200) { n -> pool.execute { store.save(conv(n)); store.all() } }
        pool.shutdown(); assertTrue(pool.awaitTermination(30, TimeUnit.SECONDS))
        val listing = store.all()
        assertEquals(200, listing.conversations.size); assertEquals(0, listing.unreadable)
        assertFalse(dir.list()!!.any { it.endsWith(".tmp") })
    }
}
