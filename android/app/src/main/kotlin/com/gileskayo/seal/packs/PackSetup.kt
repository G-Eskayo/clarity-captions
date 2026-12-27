package com.gileskayo.seal.packs

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.gileskayo.seal.BuildConfig
import java.io.File
import java.util.concurrent.Executors

/** The packs this build knows about (#437). Each later language is one line here plus its asset-pack module. */
object SealPacks {
    /** Parakeet v3 int8 (sherpa-onnx's export): English and 24 more European languages, 672 MB. Install-time in the
     *  release bundle, so a phone from Google Play can caption at once; `-Pseal.englishDelivery=on-demand` builds a
     *  bundle where it downloads instead, to prove the download path. */
    val english = PackSpec(BuildConfig.ENGLISH_PACK, "English", BuildConfig.ENGLISH_PACK_BYTES,
        Delivery.valueOf(BuildConfig.ENGLISH_DELIVERY.uppercase().replace('-', '_')))
}

/**
 * Gets the caption language's pack ready before the captions screen opens (#437): the iPhone's first-run speech-model
 * step. Setup is automatic and visible, never silent: checking, then (when the pack isn't in the app) the download with
 * real progress, and every stop says why with a button. State is Compose state, changed on the main thread only.
 */
class PackSetup(ctx: Context, val pack: PackSpec = SealPacks.english) {
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor { r -> Thread(r, "seal-pack-setup") }
    val play = PlayPackSource(ctx)
    private val packs = ModelPacks(play, PackCheck(BuildConfig.VERSION_CODE, PrefsRecord(ctx.getSharedPreferences("seal-packs", 0))),
        isOnline = play::isOnline, freeBytes = play::freeBytes)
    /** Debug builds only: the pack the #411 emulator script pushes with adb (no pack.json, so no check). */
    private val pushed = if (BuildConfig.DEBUG) File(ctx.getExternalFilesDir(null), "packs/parakeet-v3-int8") else null

    var state by mutableStateOf<SetupState>(SetupState.Checking)
        private set
    private var running = false
    private var stop = StopSignal()

    /** Debug screenshots only: show a state without doing anything. */
    var frozen = false

    fun begin() {
        if (running || frozen || state is SetupState.Ready) return
        running = true
        stop = StopSignal()
        val stop = stop
        state = SetupState.Checking
        work.execute {
            var lastPercent = -1
            val outcome: SetupState = try {
                val place = pushedPack() ?: packs.ready(pack, stop) ?: run {
                    Log.i(TAG, "PACK_DOWNLOAD id=${pack.id}")
                    packs.install(pack, { p ->
                        val pct = (p * 100).toInt()
                        if (pct != lastPercent) { lastPercent = pct; Log.i(TAG, "PACK_PROGRESS id=${pack.id} percent=$pct") }
                        main.post { if (!frozen) state = SetupState.Downloading(p) }
                    }, stop)
                }
                SetupState.Ready(place)
            } catch (e: PackError) {
                Log.w(TAG, "PACK_STOPPED id=${pack.id} why=${e.message}")
                SetupState.Stopped(e.problem)
            } catch (t: Throwable) {
                Log.e(TAG, "PACK_STOPPED id=${pack.id} why=${t}", t)
                SetupState.Stopped(DownloadProblem.Failed)
            }
            if (outcome is SetupState.Ready) Log.i(TAG, "PACK_READY id=${pack.id} place=${outcome.place}")
            main.post { running = false; if (!frozen) state = outcome }
        }
    }

    private fun pushedPack(): PackPlace? = pushed?.takeIf { File(it, "encoder.int8.onnx").isFile }?.let { PackPlace.Folder(it) }

    fun show(s: SetupState) { frozen = true; state = s }

    /** Whether a pack is on the phone now, without checking its files (Settings' language list, #440). This setup's
     *  own pack counts once it is ready. Never touches the network. */
    fun isHere(p: PackSpec): Boolean = if (p.id == pack.id) state is SetupState.Ready else play.local(p.id) != null

    /** Downloads and checks another language's pack (Settings' caption language, #440). Off the main thread. */
    fun install(p: PackSpec, progress: (Double) -> Unit, stop: StopSignal): PackPlace = packs.install(p, progress, stop)

    companion object { const val TAG = "SealSpeak" }
}
