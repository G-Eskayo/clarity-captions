package com.gileskayo.seal.packs

import java.security.MessageDigest

/** Remembers which pack contents already passed the sha256 check, so a pack is hashed once per version (CaptionCore
 *  `VerifiedPackRecord`). Android: SharedPreferences ([PrefsRecord]); tests: [MemoryRecord]. */
interface VerifiedRecord {
    fun fingerprint(id: String): String?
    fun record(id: String, fingerprint: String)
    fun forget(id: String)
}

class MemoryRecord : VerifiedRecord {
    val map = mutableMapOf<String, String>()
    override fun fingerprint(id: String) = map[id]
    override fun record(id: String, fingerprint: String) { map[id] = fingerprint }
    override fun forget(id: String) { map.remove(id) }
}

/**
 * Checks a pack before first use (CaptionCore `ModelPacks.check`): reads `pack.json`, refuses a pack for another id or a
 * newer app, and hashes every listed file once per fingerprint (pack.json plus each file's stamp). A file changed,
 * replaced or cut short changes the fingerprint, so it is hashed again and caught. O(total bytes) on a new fingerprint;
 * O(files) otherwise.
 */
class PackCheck(private val appBuild: Int, private val record: VerifiedRecord) {

    fun check(id: String, place: PackPlace, cancelled: () -> Boolean = { false }): PackPlace {
        val text = place.open(PackManifest.NAME)?.use { it.readBytes().decodeToString() }
        if (text == null) { record.forget(id); throw PackError.Corrupt(listOf("${PackManifest.NAME} missing")) }
        val manifest = try { PackManifest.parse(text) } catch (e: IllegalArgumentException) {
            record.forget(id); throw PackError.Corrupt(listOf("${PackManifest.NAME} unreadable: ${e.message}"))
        }
        if (manifest.id != id) { record.forget(id); throw PackError.Corrupt(listOf("${PackManifest.NAME} is for ${manifest.id}, not $id")) }
        if (manifest.minAppBuild > appBuild) throw PackError.NeedsNewerApp(manifest.minAppBuild)
        val print = fingerprint(text, manifest, place)
        if (print != null && record.fingerprint(id) == print) return place
        val problems = verify(manifest, place, cancelled)
        if (problems.isNotEmpty()) { record.forget(id); throw PackError.Corrupt(problems) }
        if (print != null) record.record(id, print)
        return place
    }

    private fun fingerprint(text: String, manifest: PackManifest, place: PackPlace): String? {
        val md = MessageDigest.getInstance("SHA-256")
        md.update(text.encodeToByteArray())
        for (f in manifest.files) md.update("${f.path}|${place.stamp(f.path) ?: return null}\n".encodeToByteArray())
        return hex(md.digest())
    }

    private fun verify(manifest: PackManifest, place: PackPlace, cancelled: () -> Boolean): List<String> {
        val problems = mutableListOf<String>()
        val buf = ByteArray(1 shl 20)
        for (f in manifest.files) {
            val input = place.open(f.path)
            if (input == null) { problems += "${f.path}: missing"; continue }
            val md = MessageDigest.getInstance("SHA-256")
            var size = 0L
            input.use { s ->
                while (true) {
                    if (cancelled()) throw PackError.Cancelled
                    val n = s.read(buf); if (n < 0) break
                    md.update(buf, 0, n); size += n
                }
            }
            when {
                size != f.size -> problems += "${f.path}: size $size, expected ${f.size}"
                hex(md.digest()) != f.sha256 -> problems += "${f.path}: SHA-256 mismatch"
            }
        }
        return problems
    }

    companion object {
        fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }
    }
}
