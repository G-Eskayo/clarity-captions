package com.gileskayo.seal.measure

import java.io.File
import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Instant
import java.util.Properties

data class ExitCounts(val crashes: Int, val anrs: Int, val other: Int)

class ResultFiles(val json: File, val summary: File)

/**
 * Conversations on disk, in the app's own files folder. A running conversation is checkpointed to current.properties;
 * a finished one moves to conversations/. If the app dies, the next launch finishes the checkpoint with the exit
 * Android recorded ([recover]). [writeResults] makes the two files the tester sends: JSON and a readable summary.
 * All writes go to a temp file first and are renamed, so a crash mid-write never leaves half a file.
 */
class ResultsStore(private val dir: File, private val keep: Int = 200) {
    private val conversationsDir = File(dir, "conversations")
    private val checkpointFile = File(dir, "current.properties")
    private val exitsFile = File(dir, "exits.properties")
    private val resultsDir = File(dir, "results")

    init { conversationsDir.mkdirs(); resultsDir.mkdirs() }

    @Synchronized fun checkpoint(record: ConversationRecord) = save(checkpointFile, record)

    @Synchronized fun hasCheckpoint() = checkpointFile.exists()

    @Synchronized fun complete(record: ConversationRecord) {
        val id = (record.values["conversation_id"] as? String)?.filter { it.isLetterOrDigit() } ?: "c${System.nanoTime()}"
        save(File(conversationsDir, "$id.properties"), record)
        checkpointFile.delete()
        val all = files()
        if (all.size > keep) all.take(all.size - keep).forEach { it.delete() }
    }

    /** Exits since the last call (ApplicationExitInfo). One inside the checkpointed conversation ends it. */
    @Synchronized fun recover(exits: List<ExitEvent>) {
        val p = loadProps(exitsFile)
        val watermark = p.getProperty("watermark_epoch_ms")?.toLongOrNull() ?: Long.MIN_VALUE
        val fresh = exits.filter { it.timestampEpochMs > watermark }.sortedBy { it.timestampEpochMs }
        val cp = if (checkpointFile.exists()) load(checkpointFile) else null
        if (checkpointFile.exists() && cp == null) checkpointFile.delete()   // unreadable: nothing to finish
        val from = cp?.number("started_epoch_ms")?.toLong()
        val to = cp?.number("updated_epoch_ms")?.toLong()?.plus(CHECKPOINT_GRACE_MS)
        val inside = if (cp == null || from == null || to == null) emptyList()
            else fresh.filter { it.timestampEpochMs in from..to }
        if (cp != null) {
            val ending = inside.firstOrNull { ExitReasons.isCrash(it.reason) } ?: inside.firstOrNull { ExitReasons.isAnr(it.reason) }
                ?: inside.lastOrNull()
            complete(cp.with(mapOf(
                "ended_by" to (ending?.let { ExitReasons.endedBy(it.reason) } ?: EndedBy.UNKNOWN).word,
                "crashes" to inside.count { ExitReasons.isCrash(it.reason) }.toLong(),
                "anrs" to inside.count { ExitReasons.isAnr(it.reason) }.toLong(),
                "exit_reason_code" to (ending?.reason?.toLong() ?: -1L),
            )))
        }
        val outside = fresh - inside.toSet()
        val c = outsideCounts()
        p.setProperty("crashes", (c.crashes + outside.count { ExitReasons.isCrash(it.reason) }).toString())
        p.setProperty("anrs", (c.anrs + outside.count { ExitReasons.isAnr(it.reason) }).toString())
        p.setProperty("other", (c.other + outside.count { !ExitReasons.isCrash(it.reason) && !ExitReasons.isAnr(it.reason) }).toString())
        fresh.lastOrNull()?.let { p.setProperty("watermark_epoch_ms", it.timestampEpochMs.toString()) }
        writeAtomically(exitsFile) { f -> f.outputStream().use { p.store(it, "Seal test app: exits outside conversations") } }
    }

    @Synchronized fun outsideCounts(): ExitCounts {
        val p = loadProps(exitsFile)
        fun n(k: String) = p.getProperty(k)?.toIntOrNull() ?: 0
        return ExitCounts(n("crashes"), n("anrs"), n("other"))
    }

    /** Oldest first. Unreadable files are skipped. */
    @Synchronized fun conversations(): List<ConversationRecord> =
        files().mapNotNull { load(it) }.sortedBy { it.number("started_epoch_ms") ?: 0.0 }

    @Synchronized fun writeResults(device: DeviceInfo, nowEpochMs: Long): ResultFiles {
        val list = conversations()
        val json = File(resultsDir, "seal-results.json")
        val summary = File(resultsDir, "seal-results.txt")
        val exits = outsideCounts()
        writeAtomically(json) { it.writeText(ResultsFormat.json(list, device, exits, nowEpochMs), Charsets.UTF_8) }
        writeAtomically(summary) { it.writeText(ResultsFormat.summary(list, device, exits, nowEpochMs), Charsets.UTF_8) }
        return ResultFiles(json, summary)
    }

    private fun files() = (conversationsDir.listFiles { f -> f.name.endsWith(".properties") } ?: emptyArray())
        .sortedBy { it.name }

    private fun save(file: File, record: ConversationRecord) {
        val p = Properties()
        for (f in Schema.fields) p.setProperty(f.key, encode(record.values[f.key]))
        writeAtomically(file) { out -> out.outputStream().use { p.store(it, null) } }
    }

    private fun load(file: File): ConversationRecord? = try {
        val p = loadProps(file)
        val values = LinkedHashMap<String, Any?>()
        for (f in Schema.fields) {
            val raw = p.getProperty(f.key) ?: return null
            values[f.key] = decode(raw)
        }
        if (values["conversation_id"] !is String || values["started_epoch_ms"] !is Long) null else ConversationRecord(values)
    } catch (e: Exception) { null }

    private fun loadProps(file: File) = Properties().apply {
        if (file.exists()) try { file.inputStream().use { load(it) } } catch (e: Exception) { clear() }
    }

    private fun encode(v: Any?): String = when (v) {
        null -> "n:"
        is String -> "s:$v"
        is Boolean -> "b:$v"
        is Long -> "l:$v"
        is Int -> "l:$v"
        is Double -> "d:$v"
        is Number -> "d:${v.toDouble()}"
        else -> error("not a record value: ${v::class.java.simpleName}")
    }

    private fun decode(raw: String): Any? = when {
        raw == "n:" -> null
        raw.startsWith("s:") -> raw.substring(2)
        raw.startsWith("b:") -> raw.substring(2).toBooleanStrict()
        raw.startsWith("l:") -> raw.substring(2).toLong()
        raw.startsWith("d:") -> raw.substring(2).toDouble()
        else -> throw IllegalArgumentException("bad value")
    }

    private fun writeAtomically(target: File, write: (File) -> Unit) {
        val tmp = File(target.parentFile, ".${target.name}.tmp")
        write(tmp)
        if (!tmp.renameTo(target)) { target.delete(); check(tmp.renameTo(target)) { "could not write ${target.name}" } }
    }

    companion object {
        /** An exit up to this long after the last checkpoint still belongs to that conversation. */
        const val CHECKPOINT_GRACE_MS = 60_000L
        /** How often [ConversationMeter] checkpoints. */
        const val CHECKPOINT_EVERY_MS = 15_000L
    }
}

/** The two files the tester sends. Field order and labels come from [Schema]. */
object ResultsFormat {
    fun json(list: List<ConversationRecord>, device: DeviceInfo, exits: ExitCounts, nowEpochMs: Long): String {
        val b = StringBuilder()
        b.append("{\n")
        b.append("  \"schema\": ").append(str(Schema.NAME)).append(",\n")
        b.append("  \"schema_version\": ").append(Schema.VERSION).append(",\n")
        b.append("  \"generated_at\": ").append(str(Instant.ofEpochMilli(nowEpochMs).toString())).append(",\n")
        b.append("  \"device\": {\n")
        val d = deviceValues(device).entries.toList()
        d.forEachIndexed { i, (k, v) -> b.append("    ").append(str(k)).append(": ").append(value(Schema.byKey.getValue(k), v)).append(if (i < d.size - 1) ",\n" else "\n") }
        b.append("  },\n")
        b.append("  \"exits_outside_conversations\": {\"crashes\": ${exits.crashes}, \"anrs\": ${exits.anrs}, \"other\": ${exits.other}},\n")
        b.append("  \"conversation_count\": ").append(list.size).append(",\n")
        b.append("  \"conversations\": [")
        list.forEachIndexed { i, rec ->
            b.append(if (i == 0) "\n" else ",\n").append("    {\n")
            Schema.fields.forEachIndexed { j, f ->
                b.append("      ").append(str(f.key)).append(": ").append(value(f, rec.values[f.key]))
                b.append(if (j < Schema.fields.size - 1) ",\n" else "\n")
            }
            b.append("    }")
        }
        b.append(if (list.isEmpty()) "]\n" else "\n  ]\n")
        b.append("}\n")
        return b.toString()
    }

    fun summary(list: List<ConversationRecord>, device: DeviceInfo, exits: ExitCounts, nowEpochMs: Long): String {
        val b = StringBuilder()
        b.append("Seal Speak for Android: test results (numbers only, no audio, no captions)\n")
        b.append("Made ${Instant.ofEpochMilli(nowEpochMs)}\n")
        b.append("Phone: ${device.manufacturer} ${device.model}, Android ${device.androidVersion} (API ${device.sdk})")
        if (device.emulator) b.append(", EMULATOR")
        b.append("\nApp build: ${device.appVersionName} (${device.appVersionCode}), pack ${device.pack}\n")
        b.append("${list.size} conversations. Crashes outside a conversation: ${exits.crashes}, not responding: ${exits.anrs}\n")
        for ((i, rec) in list.withIndex()) {
            b.append("\nConversation ${i + 1} of ${list.size}\n")
            for (f in Schema.fields) {
                if (f.key in deviceKeys) continue
                b.append("  ").append(f.label).append(": ").append(readable(f, rec.values[f.key])).append('\n')
            }
        }
        return b.toString()
    }

    private val deviceKeys = setOf("phone_manufacturer", "phone_model", "android_version", "android_sdk", "abi", "emulator",
        "app_version_name", "app_version_code", "pack", "engine_threads", "engine_provider")

    private fun deviceValues(d: DeviceInfo) = linkedMapOf<String, Any?>(
        "phone_manufacturer" to d.manufacturer, "phone_model" to d.model, "android_version" to d.androidVersion,
        "android_sdk" to d.sdk.toLong(), "abi" to d.abi, "emulator" to d.emulator, "app_version_name" to d.appVersionName,
        "app_version_code" to d.appVersionCode, "pack" to d.pack, "engine_threads" to d.engineThreads.toLong(),
        "engine_provider" to d.engineProvider)

    private fun readable(f: Field, v: Any?): String = when {
        v == null -> "not measured"
        f.key.endsWith("_k") && v is Number -> "${round(v.toDouble(), 2)} K (${round(v.toDouble() - 273.15, 1)} °C)"
        v is Double -> round(v, 3)
        else -> v.toString()
    }

    private fun value(f: Field, v: Any?): String = when {
        v == null -> "null"
        f.type == FieldType.TEXT -> str(v.toString())
        f.type == FieldType.FLAG -> (v as? Boolean)?.toString() ?: "null"
        f.type == FieldType.INTEGER -> (v as? Number)?.toLong()?.toString() ?: "null"
        else -> (v as? Number)?.toDouble()?.takeIf { it.isFinite() }?.let { round(it, 4) } ?: "null"
    }

    private fun round(v: Double, places: Int): String =
        BigDecimal(v).setScale(places, RoundingMode.HALF_UP).stripTrailingZeros().toPlainString()

    fun str(s: String): String {
        val b = StringBuilder("\"")
        for (c in s) when {
            c == '"' -> b.append("\\\"")
            c == '\\' -> b.append("\\\\")
            c < ' ' || c == '\u2028' || c == '\u2029' -> b.append("\\u%04x".format(c.code))
            else -> b.append(c)
        }
        return b.append('"').toString()
    }
}
