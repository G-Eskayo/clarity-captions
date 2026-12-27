package com.gileskayo.seal.packs

import org.json.JSONObject

/**
 * A Seal pack's `pack.json` (ADR 0029 §5; CaptionCore `LanguagePack`; written by scripts/models/pack_json.py). The
 * Android packs list their files under `builds.onnx` (#437); `files` is read when a pack has no onnx build list.
 */
data class PackManifest(val id: String, val minAppBuild: Int, val sizeOnDisk: Long, val files: List<File>) {
    data class File(val path: String, val size: Long, val sha256: String)

    companion object {
        const val NAME = "pack.json"
        private val HEX64 = Regex("^[0-9a-f]{64}$")

        /** Throws [IllegalArgumentException] for anything a pack must not be: no files, a path that leaves the pack,
         *  a path twice, a bad hash or size. */
        fun parse(text: String): PackManifest {
            val o = try { JSONObject(text) } catch (e: Exception) { throw IllegalArgumentException("not JSON: ${e.message}") }
            val id = o.optString("id").ifEmpty { throw IllegalArgumentException("no id") }
            val list = o.optJSONObject("builds")?.optJSONArray("onnx") ?: o.optJSONArray("files")
                ?: throw IllegalArgumentException("no file list")
            val files = (0 until list.length()).map { i ->
                val f = list.getJSONObject(i)
                val path = f.getString("path")
                val size = f.getLong("size")
                val sha = f.getString("sha256")
                require(path.isNotEmpty() && !path.startsWith("/") && path.split('/').none { it == ".." || it.isEmpty() }) {
                    "bad path: $path" }
                require(size >= 0) { "bad size for $path" }
                require(HEX64.matches(sha)) { "bad sha256 for $path" }
                File(path, size, sha)
            }
            require(files.isNotEmpty()) { "the file list is empty" }
            require(files.map { it.path }.toSet().size == files.size) { "a path is listed twice" }
            require(files.none { it.path == NAME }) { "$NAME lists itself" }
            return PackManifest(id, o.optInt("minAppBuild", 0), files.sumOf { it.size }, files.sortedBy { it.path })
        }
    }
}
