package com.gileskayo.seal.spike

import android.app.Activity
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import android.widget.TextView
import java.io.File
import java.security.MessageDigest
import java.text.Normalizer

/**
 * Runs the spike once on launch and writes results to the app's external files dir (adb can pull it from a release
 * build, where run-as is not allowed): android-output.txt (the committer trace, to diff with the Mac's) and
 * results.txt (checks and timings). Logcat tag SealSpike gets the summary.
 */
class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val view = TextView(this).apply { text = "running…" }
        setContentView(view)
        Thread {
            val report = try { run() } catch (t: Throwable) { "FAILED: ${Log.getStackTraceString(t)}" }
            File(getExternalFilesDir(null), "results.txt").writeText(report)
            report.lines().forEach { Log.i(TAG, it) }
            Log.i(TAG, "DONE")
            runOnUiThread { view.text = report }
        }.start()
    }

    private fun run(): String {
        val r = StringBuilder()
        fun line(s: String) { r.append(s).append('\n') }
        val dir = getExternalFilesDir(null)!!

        // 1. The committer trace, through byte arrays and through strings.
        val load0 = SystemClock.elapsedRealtimeNanos()
        SwiftBridge.noop(0)   // forces System.loadLibrary
        line("first call incl. library load: ${(SystemClock.elapsedRealtimeNanos() - load0) / 1000} us")
        val json = assets.open("scenarios.json").readBytes()
        val t0 = SystemClock.elapsedRealtimeNanos()
        val out = SwiftBridge.runScenarios(json)
        line("runScenarios (all scenarios, bytes): ${(SystemClock.elapsedRealtimeNanos() - t0) / 1000} us")
        File(dir, "android-output.txt").writeBytes(out)
        line("trace sha256 (bytes path): ${sha256(out)}  lines=${String(out, Charsets.UTF_8).lines().size - 1}")
        val outString = SwiftBridge.runScenariosString(String(json, Charsets.UTF_8))
        line("trace sha256 (string path): ${sha256(outString.toByteArray(Charsets.UTF_8))}")
        line("string path == bytes path: ${outString == String(out, Charsets.UTF_8)}")

        // 2. Text across the boundary.
        for (s in listOf("שָׁלוֹם", "Tiếng Việt", Normalizer.normalize("Tiếng Việt", Normalizer.Form.NFD), "👍 𠜎")) {
            val expected = s.toByteArray(Charsets.UTF_8)
            val got = SwiftBridge.echoBytes(expected)
            val mutf8 = SwiftBridge.echoModifiedUtf8(s)
            line("echo '$s': bytes exact=${got.contentEquals(expected)}; modified-UTF-8 equals UTF-8=${mutf8.contentEquals(expected)} (${mutf8.size} vs ${expected.size} bytes)")
        }
        val nfc = Normalizer.normalize("Việt", Normalizer.Form.NFC)
        val nfd = Normalizer.normalize("Việt", Normalizer.Form.NFD)
        line("Kotlin: NFC == NFD for 'Việt': ${nfc == nfd} (Swift's String == says true)")

        // 3. Call overhead.
        repeat(20_000) { SwiftBridge.noop(it) }
        var n = 1_000_000
        var a = SystemClock.elapsedRealtimeNanos()
        var acc = 0
        for (i in 0 until n) acc += SwiftBridge.noop(i)
        line("noop JNI call: ${"%.1f".format((SystemClock.elapsedRealtimeNanos() - a).toDouble() / n)} ns/call (acc=$acc)")
        val kb = ByteArray(1024) { (it % 251).toByte() }
        n = 200_000
        a = SystemClock.elapsedRealtimeNanos()
        for (i in 0 until n) SwiftBridge.echoBytes(kb)
        line("echoBytes 1 KiB: ${"%.1f".format((SystemClock.elapsedRealtimeNanos() - a).toDouble() / n)} ns/call")

        // 4. One live committer fed a hop at a time, as the app's loop would (Hebrew words, 12-word windows).
        val words = listOf("שלום", "לכולם", "מה", "שלומכם", "היום", "Việt", "Nam")
        val sep = byteArrayOf(0x1F)
        val texts = words.indices.map { i -> (0 until 12).map { words[(i + it) % words.size] } }
            .map { ws -> ws.map { it.toByteArray(Charsets.UTF_8) }.reduce { x, y -> x + sep + y } }
        val times = DoubleArray(24) { k -> 0.1 + (k / 2) * 0.45 + (k % 2) * 0.3 }
        val h = SwiftBridge.committerNew()
        repeat(2_000) { SwiftBridge.committerIngest(h, texts[it % texts.size], times, 0.0, 6.0) }
        n = 100_000
        a = SystemClock.elapsedRealtimeNanos()
        var audioEnd = 6.0
        var finals = 0L
        for (i in 0 until n) {
            val ws = SwiftBridge.committerWindowStart(h, audioEnd)
            val res = SwiftBridge.committerIngest(h, texts[i % 2], times, ws, audioEnd)
            finals += res shr 32
            audioEnd += 0.5
        }
        line("committer hop (windowStart + ingest of 12 words): ${"%.0f".format((SystemClock.elapsedRealtimeNanos() - a).toDouble() / n)} ns/hop (finals=$finals)")
        SwiftBridge.committerFree(h)
        line("committer hop inside Swift (no JNI): ${"%.0f".format(SwiftBridge.benchHopsInSwift(100_000))} ns/hop")
        line("abi=${android.os.Build.SUPPORTED_ABIS.joinToString()} sdk=${android.os.Build.VERSION.SDK_INT} debuggable=${(applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0}")
        return r.toString()
    }

    private fun sha256(b: ByteArray) = MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }

    companion object { const val TAG = "SealSpike" }
}
