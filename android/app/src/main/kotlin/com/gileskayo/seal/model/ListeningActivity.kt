package com.gileskayo.seal.model

import kotlin.math.log10
import kotlin.math.sqrt

/**
 * What's happening while captions listen (#438, difference 11 on PR #436), ported from the iPhone's
 * Packages/CaptionCore/Sources/CaptionCore/ListeningActivity.swift, ListeningActivityTracker.swift, StatusDot.swift,
 * ListeningLight.swift and AudioLevel.swift. Same thresholds, same words, same colours.
 */
enum class ListeningActivity { ACTIVELY_LISTENING, NO_ONE_TALKING, CANT_HEAR_ANYTHING }

/** ListeningActivityClassifier: from how long since the last words and the room's level. */
object ListeningActivityClassifier {
    const val SPEECH_SILENCE_THRESHOLD_SECONDS = 10.0
    const val SILENCE_FLOOR_DBFS = -60.0

    fun classify(secondsSinceSpeech: Double, roomLevelDbfs: Double?): ListeningActivity = when {
        secondsSinceSpeech < SPEECH_SILENCE_THRESHOLD_SECONDS -> ListeningActivity.ACTIVELY_LISTENING
        roomLevelDbfs == null -> ListeningActivity.NO_ONE_TALKING
        roomLevelDbfs <= SILENCE_FLOOR_DBFS -> ListeningActivity.CANT_HEAR_ANYTHING
        else -> ListeningActivity.NO_ONE_TALKING
    }
}

/** ListeningActivityTracker: when words were last captioned, in milliseconds of a monotonic clock. */
class ListeningActivityTracker {
    private var lastSpeechMs: Long? = null

    fun recordSpeech(nowMs: Long) { lastSpeechMs = nowMs }

    fun activity(nowMs: Long, roomLevelDbfs: Double?): ListeningActivity {
        val last = lastSpeechMs
        val seconds = if (last == null) Double.POSITIVE_INFINITY else (nowMs - last) / 1000.0
        return ListeningActivityClassifier.classify(seconds, roomLevelDbfs)
    }
}

/** The dot beside "Listening" (StatusDot): the Listening light, flat amber when nothing is heard, or nothing. */
sealed interface StatusDot {
    data class Pulsing(val levelDbfs: Double) : StatusDot
    data object FlatAmber : StatusDot
    data object Hidden : StatusDot

    companion object {
        /** The flat amber dot of "I can't hear anything": Color(red: 1, green: 0.68, blue: 0). */
        val AMBER = Rgba(1.0, 0.68, 0.0)

        fun select(state: CaptionState, activity: ListeningActivity?, roomLevelDbfs: Double?): StatusDot {
            if (state != CaptionState.Listening || activity == null) return Hidden
            return when (activity) {
                ListeningActivity.ACTIVELY_LISTENING, ListeningActivity.NO_ONE_TALKING -> Pulsing(roomLevelDbfs ?: -60.0)
                ListeningActivity.CANT_HEAR_ANYTHING -> FlatAmber
            }
        }
    }
}

/**
 * The Listening light (#180): an 8 pt red dot following the room in colour, never in size (owner, 2026-10-28: C).
 * Brighter while people talk, softer when it's quiet; Reduce Motion: steady full red.
 */
object ListeningLight {
    /** How far the quietest room fades the light toward the background; 0.2 keeps 3:1 on every look (WCAG 1.4.11). */
    const val QUIET_DEPTH = 0.2
    /** The light eases between room levels over this long (SwiftUI .easeInOut(duration: 0.6)). */
    const val EASE_MS = 600
    const val SIZE_DP = 8f

    fun color(background: Rgba, roomLevelDbfs: Double?, reduceMotion: Boolean): Rgba {
        val red = red(background)
        if (reduceMotion) return red
        return red.mixed(background, QUIET_DEPTH * (1 - brightness(roomLevelDbfs)))
    }

    /** The Stop circle's red on a light look, a lighter red on a dark look so it still reads. */
    fun red(background: Rgba): Rgba = if (background.isDark) Rgba(1.0, 0.36, 0.33) else Rgba(0.80, 0.12, 0.12)

    /** 0 (quiet: -60 dBFS or below, or no reading) … 1 (loud: -30 dBFS or above). */
    fun brightness(roomLevelDbfs: Double?): Double {
        if (roomLevelDbfs == null || roomLevelDbfs.isNaN()) return 0.0
        return ((roomLevelDbfs + 60) / 30).coerceIn(0.0, 1.0)
    }
}

/** This colour moved [amount] (0…1) of the way to [other] (RGBA.mixed). */
fun Rgba.mixed(other: Rgba, amount: Double): Rgba {
    val t = amount.coerceIn(0.0, 1.0)
    return Rgba(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t, a + (other.a - a) * t)
}

/** AudioLevel.rmsDBFS: RMS in dBFS, floored at -60 so silence isn't -infinity. */
object AudioLevel {
    const val FLOOR_DBFS = -60.0

    fun rmsDbfs(samples: FloatArray): Double {
        if (samples.isEmpty()) return FLOOR_DBFS
        var sum = 0.0
        for (s in samples) sum += s.toDouble() * s
        return toDbfs(sqrt(sum / samples.size))
    }

    /** 16-bit PCM, as the microphone and the recorded clips deliver it. */
    fun rmsDbfs(samples: ShortArray): Double {
        if (samples.isEmpty()) return FLOOR_DBFS
        var sum = 0.0
        for (s in samples) { val v = s / 32768.0; sum += v * v }
        return toDbfs(sqrt(sum / samples.size))
    }

    private fun toDbfs(rms: Double): Double = maxOf(20 * log10(maxOf(rms, 1e-6)), FLOOR_DBFS)
}
