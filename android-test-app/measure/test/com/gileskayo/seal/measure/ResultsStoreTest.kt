package com.gileskayo.seal.measure

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

class ResultsStoreTest {
    private val s = 1_000_000_000L
    private val device = DeviceInfo("Google", "sdk_gphone64_arm64 \"test\" \\ model", "15", 35, "arm64-v8a", true, "0.1", 1, "parakeet-v3-int8", 2, "cpu")
    private fun tmp(): File = Files.createTempDirectory("seal-results").toFile()

    private fun record(startEpochMs: Long, endedBy: EndedBy = EndedBy.STOPPED, seconds: Long = 60): ConversationRecord {
        val r = ConversationRecorder(0, startEpochMs)
        r.audioCaptured((16000 * seconds).toInt(), 16000, seconds * s)
        r.decoded(1.0, 10.0)
        return r.finish(seconds * s, endedBy, device)
    }

    @Test fun completedConversationsAreWrittenAsJsonAndSummary() {
        val store = ResultsStore(tmp())
        store.complete(record(1_766_000_000_000))
        store.complete(record(1_766_000_100_000))
        val files = store.writeResults(device, nowEpochMs = 1_766_000_200_000)
        val json = files.json.readText()
        assertTrue(json.startsWith("{"))
        assertEquals(2, Regex("\"conversation_id\"").findAll(json).count())
        assertTrue(json.contains("\"schema_version\": ${Schema.VERSION}"))
        // Quotes and backslashes in a phone's name are escaped, so the file stays valid JSON.
        assertTrue(json.contains("sdk_gphone64_arm64 \\\"test\\\" \\\\ model"))
        JsonCheck.assertValid(json)
        val text = files.summary.readText()
        assertTrue(text.contains("2 conversations"))
        assertTrue(text.contains("Real-time factor"))
    }

    @Test fun aRoundTripThroughDiskKeepsEveryValue() {
        val store = ResultsStore(tmp())
        val rec = record(1_766_000_000_000)
        store.complete(rec)
        val back = store.conversations().single()
        assertEquals(rec.values, back.values)
    }

    @Test fun anInterruptedConversationIsFinishedOnNextLaunchWithTheCrashThatEndedIt() {
        val dir = tmp()
        val first = ResultsStore(dir)
        val start = 1_766_000_000_000
        first.checkpoint(record(start, EndedBy.IN_PROGRESS))   // updated_epoch_ms = start + 60 s
        // Next launch: the system reports a native crash 30 s after the last checkpoint and an old ANR from before.
        val next = ResultsStore(dir)
        next.recover(listOf(ExitEvent(start + 90_000, ExitReasons.CRASH_NATIVE), ExitEvent(start - 600_000, ExitReasons.ANR)))
        val rec = next.conversations().single()
        assertEquals("crash", rec.values["ended_by"])
        assertEquals(1.0, rec.number("crashes")!!, 0.0)
        assertEquals(0.0, rec.number("anrs")!!, 0.0)
        assertEquals(ExitReasons.CRASH_NATIVE.toDouble(), rec.number("exit_reason_code")!!, 0.0)
        assertEquals(1, next.outsideCounts().anrs)
        assertFalse(next.hasCheckpoint())
    }

    @Test fun anInterruptedConversationWithNoExitRecordIsMarkedUnknown() {
        val dir = tmp()
        ResultsStore(dir).checkpoint(record(1_766_000_000_000, EndedBy.IN_PROGRESS))
        val next = ResultsStore(dir)
        next.recover(emptyList())
        assertEquals("unknown", next.conversations().single().values["ended_by"])
    }

    @Test fun anrEndsAConversationAsAnr() {
        val dir = tmp()
        val start = 1_766_000_000_000
        ResultsStore(dir).checkpoint(record(start, EndedBy.IN_PROGRESS))
        val next = ResultsStore(dir)
        next.recover(listOf(ExitEvent(start + 70_000, ExitReasons.ANR)))
        assertEquals("anr", next.conversations().single().values["ended_by"])
        assertEquals(1.0, next.conversations().single().number("anrs")!!, 0.0)
    }

    @Test fun recoverTwiceDoesNotCountTheSameExitTwice() {
        val dir = tmp()
        val store = ResultsStore(dir)
        val exits = listOf(ExitEvent(1_766_000_000_000, ExitReasons.CRASH))
        store.recover(exits)
        ResultsStore(dir).recover(exits)
        assertEquals(1, ResultsStore(dir).outsideCounts().crashes)
    }

    @Test fun aCorruptFileIsSkippedNotFatal() {
        val dir = tmp()
        val store = ResultsStore(dir)
        store.complete(record(1_766_000_000_000))
        File(dir, "conversations/garbage.properties").writeText("\u0000\u0001 not = a [record")
        assertEquals(1, ResultsStore(dir).conversations().size)
        ResultsStore(dir).writeResults(device, 0)
    }

    @Test fun keepsOnlyTheNewestConversations() {
        val store = ResultsStore(tmp(), keep = 3)
        for (i in 0 until 5) store.complete(record(1_766_000_000_000 + i * 1000L))
        assertEquals(3, store.conversations().size)
        assertEquals(1_766_000_002_000.0, store.conversations().first().number("started_epoch_ms")!!, 0.0)
    }
}

/** A strict little JSON checker: the results file must parse. */
object JsonCheck {
    fun assertValid(s: String) {
        var i = 0
        fun ws() { while (i < s.length && s[i].isWhitespace()) i++ }
        fun fail(): Nothing = throw AssertionError("invalid JSON at $i: ${s.substring(maxOf(0, i - 20), minOf(s.length, i + 20))}")
        fun value() {
            ws()
            if (i >= s.length) fail()
            when (s[i]) {
                '{' -> { i++; ws(); if (s[i] == '}') { i++; return }
                    while (true) { ws(); if (s[i] != '"') fail(); value(); ws(); if (s[i] != ':') fail(); i++; value(); ws()
                        if (s[i] == ',') { i++; continue }; if (s[i] == '}') { i++; return }; fail() } }
                '[' -> { i++; ws(); if (s[i] == ']') { i++; return }
                    while (true) { value(); ws(); if (s[i] == ',') { i++; continue }; if (s[i] == ']') { i++; return }; fail() } }
                '"' -> { i++; while (s[i] != '"') { if (s[i] == '\\') i++; if (s[i] < ' ') fail(); i++ }; i++ }
                else -> {
                    val m = Regex("^(-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?|true|false|null)").find(s.substring(i)) ?: fail()
                    i += m.value.length
                }
            }
        }
        value(); ws(); if (i != s.length) fail()
    }
}
