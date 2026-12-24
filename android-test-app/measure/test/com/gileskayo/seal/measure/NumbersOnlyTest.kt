package com.gileskayo.seal.measure

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.util.Base64

/**
 * The owner's rule for the test build: numbers only. No caption text and no audio may reach anything the meter
 * writes (the results file, the summary, the checkpoint, the stored conversations). Feeds known captions and a
 * known audio pattern through every entry point a captions screen uses, then reads every byte written.
 */
class NumbersOnlyTest {
    private val ms = 1_000_000L
    private val captions = listOf(
        "Margarethe", "pineapple", "confidential", "Rumpelstiltskin", "שָׁלוֹם", "Tiếng", "مرحبا", "Καλημέρα", "👍𠜎",
        "4111111111111111", "hunter2", "Wednesday",
    )
    private val device = DeviceInfo("samsung", "SM-A266B", "15", 35, "arm64-v8a", false, "0.1", 1, "parakeet-v3-int8", 2, "cpu")

    /** A loud, distinctive pattern no silence or counter would produce. */
    private val audio = ShortArray(16000) { i -> ((i * 7919 + 12345) % 30000 - 15000).toShort() }

    private fun runConversation(dir: File) {
        val store = ResultsStore(dir)
        val r = ConversationRecorder(0, 1_766_000_000_000)
        val tap = CaptionTap(r)
        var t = 0L
        repeat(20) { hop ->
            t += 1000
            r.audioChunk(audio, 16000, t * ms)
            r.decoded(0.2, 10.0)
            val words = captions.mapIndexed { k, text -> CaptionWord(text, hop + k * 0.05, hop + k * 0.05 + 0.04) }
            tap.shown(final = words.take(4), volatile = words.drop(4), atNanos = (t + 300) * ms)
            r.memorySample(400L shl 20, t * ms)
            if (hop == 10) store.checkpoint(r.snapshot(t * ms, device))
        }
        store.checkpoint(r.snapshot(t * ms, device))
        store.complete(r.finish(t * ms, EndedBy.STOPPED, device))
        store.writeResults(device, 1_766_000_100_000)
        // An interrupted one too, so the recovery path is covered.
        store.checkpoint(r.snapshot(t * ms, device))
        ResultsStore(dir).recover(listOf(ExitEvent(1_766_000_010_000, ExitReasons.CRASH)))
        ResultsStore(dir).writeResults(device, 1_766_000_200_000)
    }

    private fun everyByteWritten(dir: File): List<Pair<File, ByteArray>> =
        dir.walkTopDown().filter { it.isFile }.map { it to it.readBytes() }.toList()

    @Test fun noCaptionTextReachesAnyFile() {
        val dir = Files.createTempDirectory("numbers-only").toFile()
        runConversation(dir)
        val files = everyByteWritten(dir)
        assertTrue("expected results, checkpoint and conversation files", files.size >= 3)
        for ((f, bytes) in files) {
            val asUtf8 = String(bytes, Charsets.UTF_8)
            val asUtf16 = String(bytes, Charsets.UTF_16LE)
            for (c in captions) {
                assertFalse("'$c' found in ${f.name}", asUtf8.contains(c, ignoreCase = true))
                assertFalse("'$c' (UTF-16) found in ${f.name}", asUtf16.contains(c))
                // Escaped forms: a JSON writer could turn the Hebrew into \u05e9... and still leak it.
                val escaped = c.map { "\\u%04x".format(it.code) }.joinToString("")
                assertFalse("'$c' escaped found in ${f.name}", asUtf8.contains(escaped, ignoreCase = true))
                assertFalse("'$c' base64 found in ${f.name}", asUtf8.contains(Base64.getEncoder().encodeToString(c.toByteArray())))
            }
        }
    }

    @Test fun noAudioBytesReachAnyFile() {
        val dir = Files.createTempDirectory("numbers-only").toFile()
        runConversation(dir)
        val needles = mutableListOf<ByteArray>()
        for (order in listOf(ByteOrder.LITTLE_ENDIAN, ByteOrder.BIG_ENDIAN)) {
            val pcm = ByteBuffer.allocate(16).order(order); for (k in 100 until 108) pcm.putShort(audio[k]); needles += pcm.array()
            val flt = ByteBuffer.allocate(16).order(order); for (k in 100 until 104) flt.putFloat(audio[k] / 32768f); needles += flt.array()
        }
        val decimal = (100 until 104).joinToString(",") { audio[it].toString() }
        for ((f, bytes) in everyByteWritten(dir)) {
            for (n in needles) assertFalse("audio bytes in ${f.name}", indexOf(bytes, n) >= 0)
            val text = String(bytes, Charsets.UTF_8)
            assertFalse("audio as text in ${f.name}", text.replace(" ", "").contains(decimal))
            assertFalse("audio base64 in ${f.name}", text.contains(Base64.getEncoder().encodeToString(needles[0]).take(12)))
            assertTrue("a written file is bigger than numbers could make it: ${f.name} ${bytes.size}", bytes.size < 64_000)
        }
    }

    @Test fun theOnlyStringsInTheResultsAreTheAllowedFields() {
        val dir = Files.createTempDirectory("numbers-only").toFile()
        runConversation(dir)
        val json = File(dir, "results/seal-results.json").readText()
        JsonCheck.assertValid(json)
        val keys = Regex("\"([a-z0-9_]+)\"\\s*:").findAll(json).map { it.groupValues[1] }.toSet()
        val allowed = Schema.fields.map { it.key }.toSet() + Schema.fileKeys
        assertEquals(emptySet<String>(), keys - allowed)
        // Every quoted string value belongs to a key the schema types as a string.
        val stringKeys = Schema.fields.filter { it.type == FieldType.TEXT }.map { it.key }.toSet() + Schema.fileTextKeys
        for (m in Regex("\"([a-z0-9_]+)\"\\s*:\\s*\"").findAll(json)) {
            assertTrue("string value under ${m.groupValues[1]}", m.groupValues[1] in stringKeys)
        }
    }

    @Test fun textFieldsAreDeviceAndBuildFactsOnly() {
        // The schema can never grow a free-text field by accident: this list is the whole set, reviewed by hand.
        val text = Schema.fields.filter { it.type == FieldType.TEXT }.map { it.key }.toSet()
        assertEquals(setOf("conversation_id", "started_at", "ended_by", "thermal_status_max_name", "phone_manufacturer",
            "phone_model", "android_version", "abi", "app_version_name", "pack", "engine_provider"), text)
    }

    @Test fun recorderHasNoWayToTakeText() {
        // Only CaptionTap sees words, and it hands the recorder times. No public recorder method takes a String.
        val takesText = ConversationRecorder::class.java.methods.filter { m -> m.parameterTypes.any { it == String::class.java || it == CharSequence::class.java } }
        assertEquals(emptyList<String>(), takesText.map { it.name })
    }

    private fun indexOf(hay: ByteArray, needle: ByteArray): Int {
        outer@ for (i in 0..hay.size - needle.size) { for (j in needle.indices) if (hay[i + j] != needle[j]) continue@outer; return i }
        return -1
    }
}
