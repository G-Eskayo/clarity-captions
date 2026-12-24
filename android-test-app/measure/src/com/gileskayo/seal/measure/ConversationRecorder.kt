package com.gileskayo.seal.measure

import java.time.Instant

/**
 * One conversation's measurements, from numbers only. The captions screen (or [ConversationMeter] on Android) feeds
 * it as things happen; nothing here takes text, and audio is counted, never kept. Clock: elapsed-realtime nanos.
 * Every method is synchronized: audio, decode, UI and sampler threads all call in.
 */
class ConversationRecorder(private val startNanos: Long, private val startEpochMs: Long = System.currentTimeMillis()) {
    val captionDelays = Samples()
    val finalDelays = Samples()
    private val decodeRtf = Samples()
    private val decodeSeconds = Samples()
    private var decodeTotal = 0.0
    private var decodes = 0L

    private var audioSamples = 0L
    private var audioRate = 0
    /** Recent chunks: (audio seconds at the chunk's end, elapsed nanos when it arrived). */
    private val chunks = ArrayDeque<Pair<Double, Long>>()

    private val memory = ArrayList<Pair<Long, Long>>()      // (nanos, bytes)
    private var memoryPeak = 0L
    private var memoryCount = 0L
    private val battery = ArrayList<Pair<Long, BatterySample>>()
    private val thermal = ArrayList<Triple<Long, Int, Float?>>()

    private val keepSamples = 20_000

    @Synchronized fun audioCaptured(samples: Int, sampleRate: Int, atNanos: Long) {
        if (samples <= 0 || sampleRate <= 0) return
        if (audioRate != 0 && audioRate != sampleRate) {   // rate changed: carry on in seconds
            audioSamples = Math.round(audioSamples.toDouble() / audioRate * sampleRate)
        }
        audioRate = sampleRate
        audioSamples += samples
        val end = audioSeconds()
        chunks.addLast(end to atNanos)
        while (chunks.size > 2 && chunks.first().first < end - 120.0) chunks.removeFirst()
    }

    /** The chunk itself is never looked at, only counted. */
    fun audioChunk(samples: ShortArray, sampleRate: Int, atNanos: Long) = audioCaptured(samples.size, sampleRate, atNanos)
    fun audioChunk(samples: FloatArray, sampleRate: Int, atNanos: Long) = audioCaptured(samples.size, sampleRate, atNanos)

    @Synchronized fun audioSeconds(): Double = if (audioRate == 0) 0.0 else audioSamples.toDouble() / audioRate

    /** When the sound at audio second [sec] was recorded, in elapsed ms: its chunk's arrival minus what came after it. */
    @Synchronized fun captureMillisOf(sec: Double): Double? {
        if (!sec.isFinite() || sec < 0 || chunks.isEmpty() || sec > chunks.last().first + 1e-9) return null
        val chunk = chunks.firstOrNull { it.first >= sec - 1e-9 } ?: return null
        return chunk.second / 1e6 - (chunk.first - sec) * 1000.0
    }

    @Synchronized fun decoded(computeSeconds: Double, windowSeconds: Double) {
        if (!computeSeconds.isFinite() || computeSeconds < 0) return
        decodes++
        decodeTotal += computeSeconds
        decodeSeconds.add(computeSeconds)
        if (windowSeconds > 0) decodeRtf.add(computeSeconds / windowSeconds)
    }

    /** A word whose sound ended at audio second [endSec] appeared on screen at [atNanos]. Returns false if untimeable. */
    @Synchronized fun wordShown(endSec: Double, atNanos: Long, settled: Boolean): Boolean {
        val captured = captureMillisOf(endSec) ?: return false
        val delay = atNanos / 1e6 - captured
        if (delay < 0) return false
        (if (settled) finalDelays else captionDelays).add(delay)
        return true
    }

    @Synchronized fun memorySample(rssBytes: Long, atNanos: Long) {
        if (rssBytes <= 0) return
        memoryCount++
        if (rssBytes > memoryPeak) memoryPeak = rssBytes
        if (memory.size < keepSamples) memory += atNanos to rssBytes
    }

    @Synchronized fun batterySample(sample: BatterySample, atNanos: Long) {
        if (!sample.percent.isFinite() || sample.percent < 0 || sample.percent > 100) return
        if (battery.size < keepSamples) battery += atNanos to sample
    }

    @Synchronized fun thermalSample(status: Int, headroom: Float?, atNanos: Long) {
        if (status < 0 || status >= Schema.thermalNames.size) return
        if (thermal.size < keepSamples) thermal += Triple(atNanos, status, headroom)
    }

    @Synchronized fun snapshot(atNanos: Long, device: DeviceInfo) = finish(atNanos, EndedBy.IN_PROGRESS, device)

    @Synchronized fun finish(atNanos: Long, endedBy: EndedBy, device: DeviceInfo): ConversationRecord {
        val seconds = maxOf(0.0, (atNanos - startNanos) / 1e9)
        val audio = audioSeconds()
        val v = LinkedHashMap<String, Any?>()
        v["conversation_id"] = "c$startEpochMs"
        v["started_at"] = Instant.ofEpochMilli(startEpochMs).toString()
        v["started_epoch_ms"] = startEpochMs
        v["updated_epoch_ms"] = startEpochMs + Math.round(seconds * 1000)
        v["ended_by"] = endedBy.word
        v["conversation_seconds"] = seconds
        v["audio_seconds"] = audio
        v["caption_delay_median_ms"] = captionDelays.median()
        v["caption_delay_p95_ms"] = captionDelays.percentile(95.0)
        v["caption_delay_samples"] = captionDelays.count
        v["final_delay_median_ms"] = finalDelays.median()
        v["final_delay_p95_ms"] = finalDelays.percentile(95.0)
        v["real_time_factor"] = if (audio > 0 && decodes > 0) decodeTotal / audio else null
        v["decode_rtf_median"] = decodeRtf.median()
        v["decode_seconds_p95"] = decodeSeconds.percentile(95.0)
        v["decodes"] = decodes
        putMemory(v, seconds)
        putBattery(v)
        putThermal(v, atNanos)
        v["crashes"] = 0L
        v["anrs"] = 0L
        v["exit_reason_code"] = -1L
        v["phone_manufacturer"] = device.manufacturer
        v["phone_model"] = device.model
        v["android_version"] = device.androidVersion
        v["android_sdk"] = device.sdk.toLong()
        v["abi"] = device.abi
        v["emulator"] = device.emulator
        v["app_version_name"] = device.appVersionName
        v["app_version_code"] = device.appVersionCode
        v["pack"] = device.pack
        v["engine_threads"] = device.engineThreads.toLong()
        v["engine_provider"] = device.engineProvider
        check(v.keys == Schema.byKey.keys) { "record and schema differ: ${v.keys xor Schema.byKey.keys}" }
        return ConversationRecord(v)
    }

    private infix fun Set<String>.xor(o: Set<String>) = (this - o) + (o - this)

    private fun mb(bytes: Long) = bytes / (1024.0 * 1024.0)

    /** Steady = median after the warm-up (model load, first decodes): 2 minutes, or the first half if shorter. */
    private fun putMemory(v: MutableMap<String, Any?>, seconds: Double) {
        v["memory_peak_mb"] = if (memoryCount == 0L) null else mb(memoryPeak)
        val warmUp = startNanos + (minOf(120.0, seconds / 2) * 1e9).toLong()
        val steady = Samples().apply { for ((t, b) in memory) if (t >= warmUp) add(mb(b)) }
        v["memory_steady_mb"] = steady.median()
        v["memory_samples"] = memoryCount
    }

    /** Drain over unplugged stretches only (charging is not negative drain), and only over 5 minutes or more. */
    private fun putBattery(v: MutableMap<String, Any?>) {
        v["battery_start_percent"] = battery.firstOrNull()?.second?.percent
        v["battery_end_percent"] = battery.lastOrNull()?.second?.percent
        var pctDrop = 0.0; var pctSeconds = 0.0; var uah = 0.0; var uahSeconds = 0.0
        for ((a, b) in battery.zipWithNext()) {
            val dt = (b.first - a.first) / 1e9
            if (dt <= 0 || a.second.plugged || b.second.plugged) continue
            pctDrop += a.second.percent - b.second.percent; pctSeconds += dt
            val ca = a.second.chargeMicroAh; val cb = b.second.chargeMicroAh
            if (ca != null && cb != null && ca > 0 && cb > 0) { uah += (ca - cb).toDouble(); uahSeconds += dt }
        }
        v["battery_drain_percent_per_hour"] = if (pctSeconds >= 300) pctDrop / pctSeconds * 3600 else null
        // A counter that never moves while the percentage falls is a stub (the emulator's is): no number, not 0.
        val counterFrozen = uah == 0.0 && pctDrop > 0
        v["battery_drain_mah_per_hour"] = if (uahSeconds >= 300 && !counterFrozen) uah / 1000 / uahSeconds * 3600 else null
        v["battery_measured_seconds"] = if (battery.isEmpty()) null else pctSeconds
        v["battery_charging"] = if (battery.isEmpty()) null else battery.any { it.second.plugged }
        fun k(deci: Int?) = deci?.let { it / 10.0 + 273.15 }
        v["battery_temp_start_k"] = k(battery.firstOrNull { it.second.tempDeciC != null }?.second?.tempDeciC)
        v["battery_temp_max_k"] = k(battery.mapNotNull { it.second.tempDeciC }.maxOrNull())
    }

    /** Sample and hold: each status lasts until the next reading (or the end). */
    private fun putThermal(v: MutableMap<String, Any?>, endNanos: Long) {
        val seconds = DoubleArray(Schema.thermalNames.size)
        for ((i, s) in thermal.withIndex()) {
            val until = if (i + 1 < thermal.size) thermal[i + 1].first else endNanos
            seconds[s.second] += maxOf(0.0, (until - s.first) / 1e9)
        }
        val worst = thermal.maxOfOrNull { it.second }
        v["thermal_status_max"] = worst?.toLong()
        v["thermal_status_max_name"] = worst?.let { Schema.thermalNames[it] }
        v["thermal_headroom_max"] = thermal.mapNotNull { it.third?.toDouble()?.takeIf { h -> h.isFinite() && h >= 0 } }.maxOrNull()
        for ((i, name) in Schema.thermalNames.withIndex()) v["thermal_seconds_$name"] = if (thermal.isEmpty()) null else seconds[i]
    }
}

/**
 * Where caption text stops. The captions screen hands over what it shows; this keeps only when each word's sound
 * ended, and gives the recorder the delay for words appearing (and settling) for the first time.
 */
class CaptionTap(private val recorder: ConversationRecorder) {
    private var shownUpTo = Double.NEGATIVE_INFINITY
    private var settledUpTo = Double.NEGATIVE_INFINITY

    @Synchronized fun shown(final: List<CaptionWord>, volatile: List<CaptionWord>, atNanos: Long) {
        for (w in final + volatile) {
            val end = w.end
            if (end.isFinite() && end > shownUpTo + 1e-6 && recorder.wordShown(end, atNanos, settled = false)) shownUpTo = end
        }
        for (w in final) {
            val end = w.end
            if (end.isFinite() && end > settledUpTo + 1e-6 && recorder.wordShown(end, atNanos, settled = true)) settledUpTo = end
        }
    }
}
