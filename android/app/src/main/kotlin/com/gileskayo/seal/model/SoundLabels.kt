package com.gileskayo.seal.model

/**
 * The sound captions Seal writes beside speech (ADR 0016, #394, #438), ported from the iPhone's
 * Packages/CaptionCore/Sources/CaptionCore/SoundLabel.swift: the same sounds, words, start and stop rules.
 *
 * The iPhone hears them with Apple's SoundAnalysis classifier, which Android doesn't have. Android uses YAMNet (#161,
 * evidence 2026-12-20-yamnet-matches-apple-with-its-own-threshold): the same AudioSet sounds under Google's names, so
 * each kind lists both names. [savedName] is written into the conversation file: never rename one.
 * Alarms, sirens and car horns are left out on purpose: Seal must never be someone's only alarm (#394).
 */
enum class SoundLabelKind(
    val savedName: String,
    val displayText: String,
    /** SNClassifierIdentifier.version1's names (the iPhone's). */
    val appleNames: List<String>,
    /** YAMNet's class names (yamnet_label_list.txt, AudioSet's display names). */
    val yamnetNames: List<String>,
) {
    LAUGHTER("laughter", "Laughter", listOf("laughter"), listOf("Laughter")),
    APPLAUSE("applause", "Applause", listOf("applause"), listOf("Applause")),
    DOORBELL("doorbell", "Doorbell", listOf("door_bell"), listOf("Doorbell")),
    PHONE_RINGING("phoneRinging", "Phone ringing", listOf("telephone_bell_ringing"), listOf("Telephone bell ringing")),
    KNOCK("knock", "Knocking", listOf("knock"), listOf("Knock")),
    MUSIC("music", "Music", listOf("music"), listOf("Music")),
    THUNDER("thunder", "Thunder", listOf("thunder"), listOf("Thunder")),
    DOG_BARKING("dogBarking", "Dog barking", listOf("dog", "dog_bark", "dog_bow_wow"), listOf("Dog", "Bark", "Bow-wow")),
    CRYING("crying", "Crying", listOf("crying_sobbing", "baby_crying"), listOf("Crying, sobbing", "Baby cry, infant cry")),
    GLASS_BREAKING("glassBreaking", "Glass breaking", listOf("glass_breaking"), listOf("Shatter")),
    RUNNING_WATER("runningWater", "Running water", listOf("water_tap_faucet", "sink_filling_washing"),
        listOf("Water tap, faucet", "Sink (filling or washing)")),
    COUGHING("coughing", "Coughing", listOf("cough"), listOf("Cough")),
    SNEEZING("sneezing", "Sneezing", listOf("sneeze"), listOf("Sneeze")),
    // The end of a sound that goes on (owner, PR #389).
    MUSIC_STOPS("musicStops", "Music stops", emptyList(), emptyList()),
    CRYING_STOPS("cryingStops", "Crying stops", emptyList(), emptyList()),
    RUNNING_WATER_STOPS("runningWaterStops", "Running water stops", emptyList(), emptyList());

    val isStop: Boolean get() = appleNames.isEmpty()

    /** What TalkBack reads, so a sound isn't mistaken for something somebody said. */
    val accessibilityText: String get() = if (isStop) "Sound: $displayText" else "$displayText sound"

    /** "[Laughter]" (SoundLabelFormatter.caption). */
    val caption: String get() = "[$displayText]"

    /** The line that says a lasting sound ended: only for sounds that really go on and whose end is heard reliably. */
    val stopLabel: SoundLabelKind? get() = when (this) {
        MUSIC -> MUSIC_STOPS
        CRYING -> CRYING_STOPS
        RUNNING_WATER -> RUNNING_WATER_STOPS
        else -> null
    }

    /** Seconds without a trace of the sound before it has stopped. */
    val stopAfter: Double get() = if (this == MUSIC) 9.0 else 24.0

    /** Windows in a row (1.5 s apart) before it counts. Music fills at least 6 s. */
    val windowsNeeded: Int get() = if (this == MUSIC) 3 else 1

    /** For a sound with no stop line: how long unheard before hearing it again is worth a new line. */
    val quietGap: Double get() = when (this) {
        DOORBELL, KNOCK, GLASS_BREAKING -> 6.0
        LAUGHTER, PHONE_RINGING -> 10.0
        MUSIC -> 60.0
        else -> 30.0
    }

    companion object {
        private val byApple = entries.flatMap { k -> k.appleNames.map { it to k } }.toMap()
        private val byYamnet = entries.flatMap { k -> k.yamnetNames.map { it to k } }.toMap()
        private val bySaved = entries.associateBy { it.savedName }

        fun fromApple(name: String): SoundLabelKind? = byApple[name]
        fun fromYamnet(name: String): SoundLabelKind? = byYamnet[name]
        fun fromSaved(name: String): SoundLabelKind? = bySaved[name]
    }
}

/** Which classifier's names and bars a [SoundLabelDetector] reads. */
data class SoundClassifierNames(
    val kindOf: (String) -> SoundLabelKind?,
    /** Minimum confidence to show a sound. */
    val threshold: Double,
    /** A sound already shown is still there down to this. */
    val traceThreshold: Double,
) {
    companion object {
        /** The iPhone's bars (SoundLabelDetector.threshold / traceThreshold). */
        val APPLE = SoundClassifierNames(SoundLabelKind::fromApple, 0.65, 0.15)
        /**
         * YAMNet: 0.10 to show, held-out on #161's recordings (it caught 55% of sounds at 0.10 against Apple's 49%,
         * and none of the laughter at 0.65). The trace bar keeps Apple's ratio (0.15 / 0.65 of the show bar): chosen,
         * not measured. Both are a decision for the owner on #438.
         */
        val YAMNET = SoundClassifierNames(SoundLabelKind::fromYamnet, 0.10, 0.10 * 0.15 / 0.65)
    }
}

/**
 * Turns the classifier's windows into the sounds worth a caption (#394): each one when it starts, once, and for a sound
 * that goes on, once more when it stops. Every sound is remembered on its own. A new session starts from nothing.
 * Windows step 1.5 s, as Apple's do; [SoundWindows] pools YAMNet's half-second frames into such windows.
 */
class SoundLabelDetector(private val names: SoundClassifierNames = SoundClassifierNames.APPLE) {
    private class Memory(var firstHeard: Double, var lastHeard: Double, var lastTrace: Double, var run: Int = 0, var shown: Boolean = false)

    private val memory = HashMap<SoundLabelKind, Memory>()

    /** One window's scores, at the audio time it ends. Returns the captions to write now, stops first. */
    fun heard(scores: List<Pair<String, Double>>, time: Double): List<SoundLabelKind> {
        val best = HashMap<SoundLabelKind, Double>()
        for ((name, c) in scores) {
            if (!(c >= names.traceThreshold)) continue   // NaN never passes
            val kind = names.kindOf(name) ?: continue
            best[kind] = maxOf(best[kind] ?: 0.0, c)
        }
        val stops = ArrayList<SoundLabelKind>(); val starts = ArrayList<SoundLabelKind>()
        for (kind in SoundLabelKind.entries) {
            if (kind.isStop) continue
            // A clock that went back is a new session's.
            memory[kind]?.let { if (time < it.lastTrace) memory.remove(kind) }
            val score = best[kind] ?: 0.0
            val silence = memory[kind]?.let { time - it.lastTrace } ?: 0.0
            val m0 = memory[kind]
            val stop = kind.stopLabel
            if (m0 != null && stop != null && m0.shown && silence >= kind.stopAfter && m0.lastTrace - m0.firstHeard >= LASTING) {
                stops += stop
                memory.remove(kind)
            }
            if (score > 0) memory[kind]?.lastTrace = time
            if (score < names.threshold) { memory[kind]?.run = 0; continue }
            var m = memory[kind] ?: Memory(time, time, time)
            if (time - m.lastHeard >= kind.quietGap && (kind.stopLabel == null || silence >= kind.stopAfter)) m = Memory(time, time, time)
            m.lastHeard = time
            m.run += 1
            if (!m.shown) {
                if (m.run == 1) m.firstHeard = time
                if (m.run >= kind.windowsNeeded) { m.shown = true; starts += kind }
            }
            memory[kind] = m
        }
        return stops + starts
    }

    companion object {
        /** Shorter than this, a sound didn't last, and its end isn't worth a line. */
        const val LASTING = 6.0
    }
}

/**
 * Pools a frame classifier's scores (YAMNet: 0.975 s frames every 0.4875 s) into Apple-like windows: [windowSeconds]
 * long, every [stepSeconds], each name's best score over the frames that end inside the window. So the detector's
 * rules (three windows of music, 1.5 s apart) mean the same time on both phones.
 */
class SoundWindows(private val windowSeconds: Double = 3.0, private val stepSeconds: Double = 1.5) {
    private val frames = ArrayDeque<Pair<Double, Map<String, Double>>>()
    private var nextEnd = windowSeconds

    /** One frame's scores at the audio time it ends; returns every window that is now complete, oldest first. */
    fun frame(end: Double, scores: Map<String, Double>): List<Pair<Double, List<Pair<String, Double>>>> {
        if (frames.isNotEmpty() && end < frames.last().first) { frames.clear(); nextEnd = windowSeconds }   // a new session
        frames.addLast(end to scores)
        val out = ArrayList<Pair<Double, List<Pair<String, Double>>>>()
        while (end >= nextEnd) {
            val from = nextEnd - windowSeconds
            val best = HashMap<String, Double>()
            for ((t, s) in frames) if (t > from && t <= nextEnd) for ((n, c) in s) if (!c.isNaN()) best[n] = maxOf(best[n] ?: 0.0, c)
            out += nextEnd to best.toList()
            nextEnd += stepSeconds
            while (frames.isNotEmpty() && frames.first().first <= nextEnd - windowSeconds) frames.removeFirst()
        }
        return out
    }
}
