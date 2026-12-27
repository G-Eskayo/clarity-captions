package com.gileskayo.seal.measure

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ConversationRecorderTest {
    private val s = 1_000_000_000L
    private val device = DeviceInfo("samsung", "SM-A266B", "15", 35, "arm64-v8a", false, "0.1-test", 3, "parakeet-v3-int8", 2, "cpu")

    @Test fun realTimeFactorIsDecodeTimeOverAudioTime() {
        val r = ConversationRecorder(0)
        r.audioCaptured(16000 * 10, 16000, 10 * s)
        r.decoded(computeSeconds = 0.5, windowSeconds = 5.0)
        r.decoded(computeSeconds = 1.5, windowSeconds = 10.0)
        val rec = r.finish(10 * s, EndedBy.STOPPED, device)
        assertEquals(0.2, rec.number("real_time_factor")!!, 1e-9)
        assertEquals(0.125, rec.number("decode_rtf_median")!!, 1e-9)
        assertEquals(2.0, rec.number("decodes")!!, 0.0)
        assertEquals(10.0, rec.number("audio_seconds")!!, 1e-9)
    }

    @Test fun peakAndSteadyMemoryIgnoreTheWarmUp() {
        val r = ConversationRecorder(0)
        // Model load spike in the first two minutes, then a steady 400 MB with one 450 MB sample.
        r.memorySample(900L shl 20, 10 * s)
        for (t in 130..600 step 10) r.memorySample((if (t == 300) 450L else 400L) shl 20, t * s)
        val rec = r.finish(600 * s, EndedBy.STOPPED, device)
        assertEquals(900.0, rec.number("memory_peak_mb")!!, 0.0)
        assertEquals(400.0, rec.number("memory_steady_mb")!!, 0.0)
    }

    @Test fun shortConversationStillHasASteadyMemoryFromItsLaterHalf() {
        val r = ConversationRecorder(0)
        r.memorySample(500L shl 20, 5 * s); r.memorySample(300L shl 20, 20 * s); r.memorySample(310L shl 20, 25 * s)
        val rec = r.finish(30 * s, EndedBy.STOPPED, device)
        assertEquals(305.0, rec.number("memory_steady_mb")!!, 0.0)
    }

    @Test fun batteryDrainPerHourOverUnpluggedTimeOnly() {
        val r = ConversationRecorder(0)
        r.batterySample(BatterySample(100.0, 4_000_000, plugged = false, tempDeciC = 300), 0)
        r.batterySample(BatterySample(95.0, 3_800_000, plugged = false, tempDeciC = 320), 1800 * s)
        // Plugged in for the next ten minutes: charging must not count as negative drain.
        r.batterySample(BatterySample(99.0, 3_950_000, plugged = true, tempDeciC = 330), 2400 * s)
        val rec = r.finish(2400 * s, EndedBy.STOPPED, device)
        assertEquals(10.0, rec.number("battery_drain_percent_per_hour")!!, 1e-9)
        assertEquals(400.0, rec.number("battery_drain_mah_per_hour")!!, 1e-9)
        assertEquals(1800.0, rec.number("battery_measured_seconds")!!, 1e-9)
        assertEquals(true, rec.values["battery_charging"])
        assertEquals(303.15, rec.number("battery_temp_start_k")!!, 1e-9)
        assertEquals(306.15, rec.number("battery_temp_max_k")!!, 1e-9)
    }

    @Test fun batteryDrainNeedsFiveUnpluggedMinutes() {
        val r = ConversationRecorder(0)
        r.batterySample(BatterySample(100.0, null, false, 300), 0)
        r.batterySample(BatterySample(100.0, null, false, 300), 120 * s)
        val rec = r.finish(120 * s, EndedBy.STOPPED, device)
        assertNull(rec.number("battery_drain_percent_per_hour"))
        assertNull(rec.number("battery_drain_mah_per_hour"))
    }

    @Test fun chargeCounterThatIsMissingOrBogusGivesNoMah() {
        val r = ConversationRecorder(0)
        r.batterySample(BatterySample(100.0, Long.MIN_VALUE, false, 300), 0)
        r.batterySample(BatterySample(90.0, 0, false, 300), 3600 * s)
        val rec = r.finish(3600 * s, EndedBy.STOPPED, device)
        assertEquals(10.0, rec.number("battery_drain_percent_per_hour")!!, 1e-9)
        assertNull(rec.number("battery_drain_mah_per_hour"))
    }

    @Test fun aChargeCounterThatNeverMovesWhileThePercentFallsIsNotZeroDrain() {
        val r = ConversationRecorder(0)
        r.batterySample(BatterySample(100.0, 3_000_000, false, 250), 0)
        r.batterySample(BatterySample(91.0, 3_000_000, false, 250), 1800 * s)
        val rec = r.finish(1800 * s, EndedBy.STOPPED, device)
        assertEquals(18.0, rec.number("battery_drain_percent_per_hour")!!, 1e-9)
        assertNull(rec.number("battery_drain_mah_per_hour"))
    }

    @Test fun thermalTimeInEachStatusAndTheWorst() {
        val r = ConversationRecorder(0)
        r.thermalSample(0, 0.3f, 0)
        r.thermalSample(2, 0.9f, 60 * s)
        r.thermalSample(1, Float.NaN, 90 * s)
        val rec = r.finish(120 * s, EndedBy.STOPPED, device)
        assertEquals(60.0, rec.number("thermal_seconds_none")!!, 1e-9)
        assertEquals(30.0, rec.number("thermal_seconds_moderate")!!, 1e-9)
        assertEquals(30.0, rec.number("thermal_seconds_light")!!, 1e-9)
        assertEquals(0.0, rec.number("thermal_seconds_severe")!!, 1e-9)
        assertEquals(2.0, rec.number("thermal_status_max")!!, 0.0)
        assertEquals("moderate", rec.values["thermal_status_max_name"])
        assertEquals(0.9, rec.number("thermal_headroom_max")!!, 1e-6)
    }

    @Test fun anEmptyConversationHasNoDivideByZero() {
        val rec = ConversationRecorder(5 * s).finish(5 * s, EndedBy.STOPPED, device)
        assertEquals(0.0, rec.number("conversation_seconds")!!, 0.0)
        assertNull(rec.number("real_time_factor"))
        assertNull(rec.number("caption_delay_median_ms"))
        for ((k, v) in rec.values) if (v is Double) assertTrue("$k=$v", v.isFinite())
    }

    @Test fun clockGoingBackwardsNeverMakesNegativeDurations() {
        val r = ConversationRecorder(100 * s)
        r.thermalSample(0, null, 100 * s)
        r.thermalSample(3, null, 50 * s)
        val rec = r.finish(10 * s, EndedBy.STOPPED, device)
        assertEquals(0.0, rec.number("conversation_seconds")!!, 0.0)
        for ((k, v) in rec.values) if (k.startsWith("thermal_seconds")) assertFalse("$k=$v", (v as Double) < 0)
    }

    @Test fun everyFieldOfTheSchemaIsPresentAndNothingElse() {
        val rec = ConversationRecorder(0).finish(0, EndedBy.STOPPED, device)
        assertEquals(Schema.fields.map { it.key }.toSet(), rec.values.keys)
    }

    @Test fun deviceFieldsAreCopiedIn() {
        val rec = ConversationRecorder(0).finish(0, EndedBy.CRASH, device)
        assertEquals("SM-A266B", rec.values["phone_model"])
        assertEquals("crash", rec.values["ended_by"])
        assertEquals("parakeet-v3-int8", rec.values["pack"])
        assertEquals(35.0, rec.number("android_sdk")!!, 0.0)
    }
}
