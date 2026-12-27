package com.gileskayo.seal.packs

import java.io.File
import java.nio.file.Files
import java.security.MessageDigest

/** A pack in a temporary folder, and a fake Play that can be offline, run out of room, hang, or deliver a damaged pack
 *  (CaptionCore `ModelPacksTests.FakeStore`). */
object PackFixtures {
    val files: Map<String, ByteArray> = mapOf(
        "encoder.int8.onnx" to ByteArray(3_000_000) { (it * 31 % 251).toByte() },   // bigger than one read buffer
        "tokens.txt" to "a b c".encodeToByteArray(),
    )

    fun sha(b: ByteArray) = PackCheck.hex(MessageDigest.getInstance("SHA-256").digest(b))

    fun manifest(id: String, minAppBuild: Int = 1, files: Map<String, ByteArray> = this.files, onnx: Boolean = true): String {
        val rows = files.entries.sortedBy { it.key }.joinToString(",") {
            """{"path":"${it.key}","size":${it.value.size},"sha256":"${sha(it.value)}"}"""
        }
        val list = if (onnx) """"files":[$rows],"builds":{"onnx":[$rows]}""" else """"files":[$rows]"""
        return """{"id":"$id","kind":"speech","languages":["en"],"engine":"parakeet","minAppBuild":$minAppBuild,
            "sizeOnDisk":${files.values.sumOf { it.size }},$list,"credit":"test"}"""
    }

    fun tempDir(): File = Files.createTempDirectory("seal-packs").toFile().apply { deleteOnExit() }

    fun writePack(dir: File, id: String, damage: Damage = Damage.NONE, manifest: String = manifest(id)) {
        dir.mkdirs()
        files.entries.sortedBy { it.key }.forEachIndexed { i, (path, data) ->
            if (damage == Damage.PARTIAL && i == files.size - 1) return@forEachIndexed
            var bytes = data
            if (damage == Damage.CORRUPT && i == 0) bytes = data.copyOf().also { it[it.size / 2] = (it[it.size / 2] + 1).toByte() }
            if (damage == Damage.SHORT && i == 0) bytes = data.copyOf(data.size - 1)
            File(dir, path).writeBytes(bytes)
        }
        File(dir, PackManifest.NAME).writeText(manifest)
    }

    enum class Damage { NONE, CORRUPT, PARTIAL, SHORT }
}

class FakePlay(private val root: File, var deliveries: MutableList<Gives> = mutableListOf()) : PackSource {
    sealed class Gives {
        object Good : Gives()
        object Corrupt : Gives()
        object Partial : Gives()
        data class Fails(val error: Exception) : Gives()
        /** Never moves: waits until stopped (a dead connection, Play stuck in "pending"). */
        object Hangs : Gives()
        /** Moves halfway, then the connection drops (Play's NETWORK_ERROR). */
        object DropsHalfway : Gives()
        /** Keeps saying the same progress (Play repeating "40%" on a dead connection): that isn't moving. */
        object Repeats : Gives()
    }

    var downloads = 0; var removals = 0
    var installTime = false
    var progressSteps = listOf(0.1, 0.5, 0.9, 1.0)
    val seen = mutableListOf<Double>()
    var manifestFor: (String) -> String = { PackFixtures.manifest(it) }

    override fun local(id: String): PackPlace? = File(root, id).takeIf { it.isDirectory }?.let { PackPlace.Folder(it) }
    override fun downloadable(id: String) = !installTime
    override fun remove(id: String) { removals++; File(root, id).deleteRecursively() }

    override fun download(id: String, progress: (Double) -> Unit, stop: StopSignal) {
        downloads++
        val d = if (deliveries.isEmpty()) Gives.Good else deliveries.removeAt(0)
        when (d) {
            is Gives.Fails -> throw d.error
            Gives.Hangs -> { while (!stop.stopped) Thread.sleep(5); throw RuntimeException("stopped") }
            Gives.Repeats -> { while (!stop.stopped) { progress(0.4); Thread.sleep(5) }; throw RuntimeException("stopped") }
            Gives.DropsHalfway -> { progress(0.3); progress(0.5); throw PackError.Offline }
            else -> Unit
        }
        for (p in progressSteps) { if (stop.stopped) throw RuntimeException("stopped"); progress(p) }
        val damage = when (d) { Gives.Corrupt -> PackFixtures.Damage.CORRUPT; Gives.Partial -> PackFixtures.Damage.PARTIAL
            else -> PackFixtures.Damage.NONE }
        PackFixtures.writePack(File(root, id), id, damage, manifestFor(id))
    }
}
