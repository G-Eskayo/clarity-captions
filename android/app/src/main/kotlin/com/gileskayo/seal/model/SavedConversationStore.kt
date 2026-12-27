package com.gileskayo.seal.model

import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * The saved conversations, one JSON file each in the app's own private folder (SavedConversationStore.swift, same
 * fields and the same ISO 8601 dates, so a file reads the same on both). The folder is inside the app's internal
 * storage: no other app can read it and the app turns backup off (android:allowBackup="false"), so the words never
 * leave the phone. Writes are atomic (a temporary file, then a rename), so a crash never leaves half a conversation.
 *
 * Unlike the iPhone, one file that can't be read is skipped, not the whole list: on the iPhone a single damaged file
 * makes every saved conversation disappear from the list. It stays on disk untouched (it could be read again later).
 *
 * Thread-safe; call it off the main thread.
 */
class SavedConversationStore(internal val directory: File) {
    private val lock = Any()

    /** What [all] found: the conversations, newest saved first, and how many files couldn't be read. */
    data class Listing(val conversations: List<SavedConversation>, val unreadable: Int)

    private fun fileFor(id: String): File {
        require(SavedConversation.isValidId(id)) { "not a conversation id" }
        return File(directory, "$id.json")
    }

    @Throws(IOException::class)
    fun save(c: SavedConversation) = synchronized(lock) {
        ensureDirectory()
        val target = fileFor(c.id)
        val tmp = File(directory, ".${c.id}.json.tmp")
        tmp.writeText(encode(c))
        if (!tmp.renameTo(target)) {
            tmp.delete()
            throw IOException("could not save ${target.name}")
        }
    }

    fun all(): Listing = synchronized(lock) {
        val files = directory.listFiles { f -> f.isFile && f.name.endsWith(".json") && !f.name.startsWith(".") } ?: return Listing(emptyList(), 0)
        var bad = 0
        val out = ArrayList<SavedConversation>(files.size)
        for (f in files) {
            val c = try { decode(f.readText()) } catch (_: Exception) { null }
            // A file whose name isn't its own id would be deleted under the wrong name: count it as unreadable.
            if (c == null || f.name != "${c.id}.json") bad++ else out += c
        }
        Listing(out.sortedWith(compareByDescending<SavedConversation> { it.savedAt }.thenBy { it.id }), bad)
    }

    fun find(id: String): SavedConversation? {
        if (!SavedConversation.isValidId(id)) return null
        return synchronized(lock) { fileFor(id).takeIf { it.isFile }?.let { try { decode(it.readText()) } catch (_: Exception) { null } } }
    }

    /** Deletes one; a missing one is already deleted. */
    fun delete(id: String) = synchronized(lock) {
        if (!SavedConversation.isValidId(id)) return@synchronized
        val f = fileFor(id)
        if (f.exists() && !f.delete()) throw IOException("could not delete ${f.name}")
    }

    /** [ Delete all ]: every saved conversation, damaged ones included (she asked for all of them to go). */
    fun deleteAll() = synchronized(lock) {
        directory.listFiles { f -> f.isFile && (f.name.endsWith(".json") || f.name.endsWith(".json.tmp")) }?.forEach { it.delete() }
        Unit
    }

    /** Deletes conversations kept longer than 30 days. Damaged files are left alone. */
    fun purgeExpired(now: Instant, zone: ZoneId = ZoneId.systemDefault()) {
        for (c in all().conversations) if (RetentionPolicy.isExpired(c.savedAt, now, zone)) delete(c.id)
    }

    private fun ensureDirectory() {
        if (!directory.isDirectory && !directory.mkdirs()) throw IOException("could not make ${directory.name}")
    }

    companion object {
        fun encode(c: SavedConversation): String = JSONObject()
            .put("id", c.id)
            .put("startedAt", DateTimeFormatter.ISO_INSTANT.format(c.startedAt))
            .put("savedAt", DateTimeFormatter.ISO_INSTANT.format(c.savedAt))
            .put("transcript", c.transcript)
            .toString()

        /** One saved file; throws on anything that isn't a whole conversation. */
        fun decode(text: String): SavedConversation {
            val o = JSONObject(text)
            val id = o.getString("id")
            require(SavedConversation.isValidId(id)) { "bad id" }
            val transcript = o.get("transcript") as? String ?: throw IllegalArgumentException("transcript is not text")
            return SavedConversation(id, date(o.getString("startedAt")), date(o.getString("savedAt")), transcript)
        }

        private fun date(s: String): Instant = OffsetDateTime.parse(s).toInstant()
    }
}
