package com.gileskayo.seal.packs

import android.content.res.AssetManager
import com.gileskayo.seal.engine.ModelFiles
import java.io.File
import java.io.FileNotFoundException
import java.io.InputStream

/**
 * Where a pack's files are on this phone (#437). Play Asset Delivery puts an install-time pack inside the app's own
 * APKs (read through the [AssetManager]) and a fast-follow or on-demand pack in a folder of the app's internal storage.
 * Each pack is one folder named after its id: `<id>/pack.json` and the model's files beside it.
 */
sealed interface PackPlace {
    /** The file's bytes, or null if it isn't there. */
    fun open(path: String): InputStream?

    /** Something that changes whenever the file could have changed (size and time for a file), or null if missing. */
    fun stamp(path: String): String?

    /** What the engine loads. */
    val model: ModelFiles

    /** A folder the app may delete (a downloaded pack); install-time packs belong to the app's APKs. */
    val removable: Boolean

    data class Folder(val dir: File) : PackPlace {
        override fun open(path: String): InputStream? = File(dir, path).takeIf { it.isFile }?.inputStream()
        override fun stamp(path: String): String? = File(dir, path).takeIf { it.isFile }?.let { "${it.length()}|${it.lastModified()}" }
        override val model get() = ModelFiles(null, dir.path)
        override val removable get() = true
    }

    /**
     * Inside the installed app. Its files can only change when the app itself is reinstalled or updated, so the stamp is
     * the app's own [appStamp] (version and install time), with the length for files that are stored uncompressed.
     */
    class Assets(val assets: AssetManager, val dir: String, private val appStamp: String) : PackPlace {
        override fun open(path: String): InputStream? = try { assets.open("$dir/$path") } catch (_: FileNotFoundException) { null }
        override fun stamp(path: String): String? = open(path)?.use { appStamp }
        override val model get() = ModelFiles(assets, dir)
        override val removable get() = false
        override fun toString() = "Assets($dir)"
    }
}
