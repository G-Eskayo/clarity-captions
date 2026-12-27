package com.gileskayo.seal.engine

import android.content.res.AssetManager
import java.io.File
import java.io.FileNotFoundException

/**
 * Where an engine's model files are (#437): a folder on the phone (a pack Google Play downloaded, or one pushed by adb
 * for the test builds), or inside the app's own APKs (an install-time pack), read through the [AssetManager]. sherpa-onnx
 * reads both the same way: the whole file into memory, then one ONNX Runtime session from it.
 */
class ModelFiles(val assets: AssetManager?, val dir: String) {
    fun path(name: String) = "$dir/$name"

    fun has(name: String): Boolean = if (assets == null) File(dir, name).isFile
        else try { assets.open(path(name)).close(); true } catch (_: FileNotFoundException) { false }

    override fun toString() = if (assets == null) dir else "assets:$dir"

    companion object { fun folder(dir: File) = ModelFiles(null, dir.path) }
}
