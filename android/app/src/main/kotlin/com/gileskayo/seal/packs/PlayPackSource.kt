package com.gileskayo.seal.packs

import android.content.Context
import android.content.SharedPreferences
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.storage.StorageManager
import android.util.Log
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.IntentSenderRequest
import com.google.android.play.core.assetpacks.AssetPackException
import com.google.android.play.core.assetpacks.AssetPackManager
import com.google.android.play.core.assetpacks.AssetPackManagerFactory
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.AssetPackStateUpdateListener
import com.google.android.play.core.assetpacks.model.AssetPackErrorCode
import com.google.android.play.core.assetpacks.model.AssetPackStatus
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Google Play's packs on this phone (#437), through the Play Asset Delivery library. An install-time pack is inside the
 * app's APKs (read through the AssetManager); a fast-follow or on-demand pack is fetched by the Play Store into the
 * app's internal storage, and Play keeps downloading it if the app closes. With `bundletool --local-testing` the same
 * library reads the packs bundletool pushed to the phone instead of asking Play.
 */
class PlayPackSource(private val ctx: Context, private val manager: AssetPackManager = AssetPackManagerFactory.getInstance(ctx)) : PackSource {
    private val appStamp: String = ctx.packageManager.getPackageInfo(ctx.packageName, 0).let {
        "${if (Build.VERSION.SDK_INT >= 28) it.longVersionCode else @Suppress("DEPRECATION") it.versionCode.toLong()}|${it.lastUpdateTime}"
    }
    /** Play asked the person to confirm (mobile data, or an app Play didn't install); the next Try again shows its dialog. */
    @Volatile var needsConfirmation = false
        private set

    private fun inApp(id: String): Boolean = try { ctx.assets.open("$id/${PackManifest.NAME}").close(); true } catch (_: FileNotFoundException) { false }

    override fun local(id: String): PackPlace? {
        if (inApp(id)) return PackPlace.Assets(ctx.assets, id, appStamp)
        val path = manager.getPackLocation(id)?.assetsPath() ?: return null
        return File(path, id).takeIf { it.isDirectory }?.let { PackPlace.Folder(it) }
    }

    override fun downloadable(id: String) = !inApp(id)

    override fun download(id: String, progress: (Double) -> Unit, stop: StopSignal) {
        val done = CountDownLatch(1)
        var outcome: Throwable? = null
        var lastStatus = -1
        fun finish(e: Throwable?) = synchronized(done) { if (done.count > 0) { outcome = e; done.countDown() } }
        fun handle(s: AssetPackState) {
            if (s.name() != id) return
            if (s.status() != lastStatus) { lastStatus = s.status(); Log.i(TAG, "PACK_PLAY id=$id status=${s.status()} error=${s.errorCode()} bytes=${s.bytesDownloaded()}/${s.totalBytesToDownload()}") }
            when (s.status()) {
                // Downloading is the first 90%; Play unpacking it into the app's storage is the last 10%.
                AssetPackStatus.DOWNLOADING -> if (s.totalBytesToDownload() > 0) progress(0.9 * s.bytesDownloaded() / s.totalBytesToDownload())
                AssetPackStatus.TRANSFERRING -> progress(0.9 + 0.1 * s.transferProgressPercentage() / 100.0)
                AssetPackStatus.COMPLETED -> finish(null)
                AssetPackStatus.FAILED -> finish(playError(s.errorCode(), s.totalBytesToDownload()))
                AssetPackStatus.CANCELED -> finish(PackError.Cancelled)
                AssetPackStatus.WAITING_FOR_WIFI -> { needsConfirmation = true; finish(PackError.MobileData(s.totalBytesToDownload())) }
                AssetPackStatus.REQUIRES_USER_CONFIRMATION -> { needsConfirmation = true; finish(PackError.Failed("Play asks to confirm")) }
                else -> Unit   // PENDING, NOT_INSTALLED, UNKNOWN: the stall watch decides
            }
        }
        val listener = AssetPackStateUpdateListener { handle(it) }
        manager.registerListener(listener)
        try {
            stop.onStop {
                // Given up (stalled or stopped): stop Play's transfer too, or hundreds of megabytes keep coming.
                manager.cancel(listOf(id)); finish(stop.reason)
            }
            manager.fetch(listOf(id))
                .addOnSuccessListener { states -> states.packStates()[id]?.let(::handle) }
                .addOnFailureListener { e -> finish(if (e is AssetPackException) playError(e.errorCode, 0) else PackError.Failed(e.toString())) }
            while (!done.await(1, TimeUnit.SECONDS)) { /* the stall watch stops it */ }
        } finally {
            manager.unregisterListener(listener)
        }
        outcome?.let { throw it }
    }

    override fun remove(id: String) {
        if (inApp(id)) return
        val gone = CountDownLatch(1)
        manager.removePack(id).addOnCompleteListener { gone.countDown() }
        gone.await(30, TimeUnit.SECONDS)
        // removePack only forgets Play's copy; make sure no damaged files stay behind either way.
        manager.getPackLocation(id)?.assetsPath()?.let { File(it, id).deleteRecursively() }
    }

    /** Shows Play's own "download over mobile data?" (or "confirm this download") window. Returns whether it showed. */
    fun confirm(launcher: ActivityResultLauncher<IntentSenderRequest>): Boolean {
        if (!needsConfirmation) return false
        needsConfirmation = false
        return manager.showConfirmationDialog(launcher)
    }

    /** Whether the phone has a network that reaches the internet; null if it can't tell. */
    fun isOnline(): Boolean? = try {
        val cm = ctx.getSystemService(ConnectivityManager::class.java)
        cm.getNetworkCapabilities(cm.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) ?: false
    } catch (_: SecurityException) { null }

    /** Space the system would give the app for something the person asked for (it may clear caches to make it). */
    fun freeBytes(): Long? = try {
        val sm = ctx.getSystemService(StorageManager::class.java)
        sm.getAllocatableBytes(sm.getUuidForPath(ctx.filesDir))
    } catch (_: Exception) { null }

    companion object {
        const val TAG = "SealSpeak"

        /** What a Play error code means for the person. */
        fun playError(code: Int, bytes: Long): PackError = when (code) {
            AssetPackErrorCode.NETWORK_ERROR -> PackError.Offline
            AssetPackErrorCode.INSUFFICIENT_STORAGE -> PackError.LowDisk(null, null)
            else -> PackError.Failed("Play error $code")
        }
    }
}

/** The sha256 check's memory, in the app's own preferences (left out of backups with the rest: allowBackup=false). */
class PrefsRecord(private val prefs: SharedPreferences) : VerifiedRecord {
    override fun fingerprint(id: String): String? = prefs.getString("verified.$id", null)
    override fun record(id: String, fingerprint: String) { prefs.edit().putString("verified.$id", fingerprint).apply() }
    override fun forget(id: String) { prefs.edit().remove("verified.$id").apply() }
}
