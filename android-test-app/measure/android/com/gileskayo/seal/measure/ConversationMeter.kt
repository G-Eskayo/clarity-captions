package com.gileskayo.seal.measure

import android.content.Context
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

/**
 * The measurement layer a captions screen plugs into (#341, for #411). The screen calls [start] when captions start
 * and [stop] when they stop; in between it passes audio chunks, decode times and what it shows. Everything else
 * (memory, battery, heat, crash recovery, the results file) happens here with nothing for the tester to do.
 *
 *     val meter = ConversationMeter.start(context, pack = "parakeet-v3-int8", threads = 2, provider = "cpu")
 *     meter.audio(chunk, 16000)          // every chunk from the mic
 *     meter.decoded(seconds, window)     // every decode
 *     meter.shown(final, volatile)       // every caption update on screen
 *     meter.stop()
 *
 * Numbers only: captions go through [CaptionTap], which keeps word end times and drops the text. Audio is counted.
 */
class ConversationMeter private constructor(
    private val ctx: Context,
    private val store: ResultsStore,
    private val device: DeviceInfo,
) {
    private val recorder = ConversationRecorder(SystemClock.elapsedRealtimeNanos(), System.currentTimeMillis())
    private val tap = CaptionTap(recorder)
    private val sampler: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor { r -> Thread(r, "seal-meter").apply { isDaemon = true } }
    private val thermalListener = PowerManager.OnThermalStatusChangedListener { status ->
        recorder.thermalSample(status, null, SystemClock.elapsedRealtimeNanos())
    }
    @Volatile private var stopped = false

    private fun begin() {
        val pm = ctx.getSystemService(PowerManager::class.java)
        pm?.addThermalStatusListener(ctx.mainExecutor, thermalListener)
        sampleFast(); sampleBattery(); checkpoint()
        sampler.scheduleWithFixedDelay(::sampleFast, FAST_MS, FAST_MS, TimeUnit.MILLISECONDS)
        sampler.scheduleWithFixedDelay(::sampleBattery, BATTERY_MS, BATTERY_MS, TimeUnit.MILLISECONDS)
        sampler.scheduleWithFixedDelay(::checkpoint, ResultsStore.CHECKPOINT_EVERY_MS, ResultsStore.CHECKPOINT_EVERY_MS, TimeUnit.MILLISECONDS)
    }

    private fun now() = SystemClock.elapsedRealtimeNanos()

    private fun sampleFast() = guard {
        recorder.memorySample(DeviceProbes.rssBytes(), now())
        val status = DeviceProbes.thermalStatus(ctx)
        if (status >= 0) recorder.thermalSample(status, DeviceProbes.thermalHeadroom(ctx), now())
    }

    private fun sampleBattery() = guard { DeviceProbes.battery(ctx)?.let { recorder.batterySample(it, now()) } }

    private fun checkpoint() = guard { if (!stopped) store.checkpoint(recorder.snapshot(now(), device)) }

    private inline fun guard(block: () -> Unit) {
        try { block() } catch (t: Throwable) { Log.w(TAG, "meter sample failed: ${t.javaClass.simpleName}") }
    }

    fun audio(chunk: ShortArray, sampleRate: Int) = recorder.audioChunk(chunk, sampleRate, now())
    fun decoded(computeSeconds: Double, windowSeconds: Double) = recorder.decoded(computeSeconds, windowSeconds)
    fun shown(final: List<CaptionWord>, volatile: List<CaptionWord>) = tap.shown(final, volatile, now())
    fun audioSeconds() = recorder.audioSeconds()

    /** Ends the conversation and saves it. Safe to call twice. */
    @Synchronized fun stop(endedBy: EndedBy = EndedBy.STOPPED): ConversationRecord? {
        if (stopped) return null
        stopped = true
        sampler.shutdownNow()
        try { ctx.getSystemService(PowerManager::class.java)?.removeThermalStatusListener(thermalListener) } catch (_: Exception) {}
        sampleFast(); sampleBattery()
        val rec = recorder.finish(now(), endedBy, device)
        store.complete(rec)
        return rec
    }

    companion object {
        private const val TAG = "SealMeter"
        const val FAST_MS = 5_000L
        const val BATTERY_MS = 30_000L

        fun storeDir(ctx: Context) = File(ctx.filesDir, "measure")
        fun store(ctx: Context) = ResultsStore(storeDir(ctx))

        /**
         * Call once per process start, before anything else: finishes a conversation the last process didn't (crash,
         * ANR, killed) with the reason Android recorded, and counts exits outside conversations.
         */
        fun onAppStart(ctx: Context): ResultsStore = store(ctx).also { it.recover(DeviceProbes.exits(ctx)) }

        fun start(ctx: Context, pack: String, threads: Int, provider: String): ConversationMeter {
            val app = ctx.applicationContext
            return ConversationMeter(app, store(app), DeviceProbes.device(app, pack, threads, provider)).also { it.begin() }
        }
    }
}
