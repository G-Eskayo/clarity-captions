package com.gileskayo.seal.packs

import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

/** How Google Play delivers a pack (Play Asset Delivery's three modes). */
enum class Delivery { INSTALL_TIME, FAST_FOLLOW, ON_DEMAND }

/** One Seal pack the app knows about: its asset-pack name (also its folder), the caption language it serves, the
 *  download size for the free-space check, and how Play delivers it. */
data class PackSpec(val id: String, val language: String, val expectedBytes: Long, val delivery: Delivery)

/** Tells a running download to stop; the first reason wins. */
class StopSignal {
    @Volatile var reason: PackError? = null
        private set
    val stopped: Boolean get() = reason != null
    private val listeners = mutableListOf<() -> Unit>()

    fun stop(why: PackError = PackError.Cancelled) {
        val fire = synchronized(this) {
            if (reason != null) return
            reason = why
            listeners.toList()
        }
        fire.forEach { it() }
    }

    /** Runs [block] once when stopped (at once if it already is). */
    fun onStop(block: () -> Unit) {
        val now = synchronized(this) { if (reason == null) { listeners += block; false } else true }
        if (now) block()
    }
}

/** Where packs come from on this phone: Google Play's AssetPackManager ([PlayPackSource]); fakes in tests. */
interface PackSource {
    /** The pack's place if it is on the phone now. Never touches the network. */
    fun local(id: String): PackPlace?
    /** Whether the app can ask for it (install-time packs come with the app and can't be asked for again). */
    fun downloadable(id: String): Boolean
    /** Downloads the pack, reporting progress 0..1, and returns when it is on the phone. Returns promptly (throwing)
     *  once [stop] is stopped. Throws [PackError] for what Play reports. */
    fun download(id: String, progress: (Double) -> Unit, stop: StopSignal)
    /** Deletes a downloaded pack. */
    fun remove(id: String)
}

/**
 * The one seam between Google Play's packs and the engine (CaptionCore `ModelPacks` + `SpeechDownload`, #437): look for
 * a pack, download it with progress that only moves forward, give up on one that stops moving, check every file against
 * `pack.json` before first use, and delete it. A pack that fails the check is deleted and asked for once more; a second
 * failure is reported, never used. Calls for the same pack wait for each other: one download at a time.
 */
class ModelPacks(
    private val source: PackSource,
    private val check: PackCheck,
    /** null: don't know (let it try). */
    private val isOnline: () -> Boolean? = { null },
    private val freeBytes: () -> Long? = { null },
    private val stallMillis: Long = 90_000,
    private val tickMillis: Long = 1_000,
) {
    private val locks = mutableMapOf<String, Any>()
    private fun lockFor(id: String) = synchronized(locks) { locks.getOrPut(id) { Any() } }

    /** The pack's place if it is here and passes the check; null otherwise. Never downloads. Off the main thread: the
     *  first look at a new version hashes every file. */
    fun ready(pack: PackSpec, stop: StopSignal = StopSignal()): PackPlace? {
        val place = source.local(pack.id) ?: return null
        return try { check.check(pack.id, place) { stop.stopped } } catch (e: PackError) {
            if (e == PackError.Cancelled) throw e
            null
        }
    }

    /** Makes the pack ready, downloading it if it can, and returns its place. Throws [PackError]. */
    fun install(pack: PackSpec, progress: (Double) -> Unit = {}, stop: StopSignal = StopSignal()): PackPlace =
        synchronized(lockFor(pack.id)) { fetch(pack, Forward(progress), stop) }

    fun remove(pack: PackSpec) = synchronized(lockFor(pack.id)) {
        val place = source.local(pack.id)
        if (place != null && place.removable) source.remove(pack.id)
    }

    private fun fetch(pack: PackSpec, progress: Forward, stop: StopSignal): PackPlace {
        var last: List<String> = emptyList()
        for (attempt in 0..1) {
            if (stop.stopped) throw stop.reason!!
            if (source.local(pack.id) == null) {
                if (!source.downloadable(pack.id)) throw PackError.Reinstall("${pack.id} is not in the app")
                if (isOnline() == false) throw PackError.Offline
                val needed = pack.expectedBytes * 2 + SPARE_BYTES
                freeBytes()?.let { if (it < needed) throw PackError.LowDisk(needed, it) }
                download(pack, progress, stop)
            }
            val place = source.local(pack.id) ?: throw PackError.Failed("Play said done, but the pack isn't here")
            try {
                val ok = check.check(pack.id, place) { stop.stopped }
                progress.done()
                return ok
            } catch (e: PackError.Corrupt) {
                last = e.problems
                if (!place.removable || !source.downloadable(pack.id)) throw PackError.Reinstall(e.problems.joinToString("; "))
                // Partial or damaged: delete it so Play delivers it whole, then ask once more.
                source.remove(pack.id)
            }
        }
        throw PackError.Corrupt(last)
    }

    /** Runs the source's download with a stall watch: no forward progress for [stallMillis] stops it as [PackError.Stalled]. */
    private fun download(pack: PackSpec, progress: Forward, stop: StopSignal) {
        val mine = StopSignal()
        stop.onStop { mine.stop(stop.reason!!) }
        var best = -1.0
        var lastMove = System.nanoTime()
        val timer: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor { r -> Thread(r, "seal-pack-stall").apply { isDaemon = true } }
        timer.scheduleWithFixedDelay({
            if (System.nanoTime() - lastMove > stallMillis * 1_000_000) mine.stop(PackError.Stalled)
        }, tickMillis, tickMillis, TimeUnit.MILLISECONDS)
        try {
            source.download(pack.id, { p ->
                val c = p.coerceIn(0.0, 1.0)
                if (c > best) { best = c; lastMove = System.nanoTime() }
                progress.report(minOf(c, 0.99))   // 100% once the check passes
            }, mine)
            mine.reason?.let { throw it }
        } catch (e: Exception) {
            throw mine.reason ?: (e as? PackError ?: PackError.Failed(e.javaClass.simpleName + ": " + e.message))
        } finally {
            timer.shutdownNow()
        }
    }

    /** Progress that never goes backwards (a retry after a damaged pack starts again from where it was shown). */
    private class Forward(private val out: (Double) -> Unit) {
        private var shown = -1.0
        @Synchronized fun report(p: Double) { if (p > shown) { shown = p; out(p) } }
        fun done() = report(1.0)
    }

    companion object {
        /** Room kept free beyond the download and its unpacked copy, so a pack never fills the phone. */
        const val SPARE_BYTES = 100_000_000L
    }
}
