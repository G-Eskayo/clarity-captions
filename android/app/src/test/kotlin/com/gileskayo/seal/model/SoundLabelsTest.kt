package com.gileskayo.seal.model

import com.gileskayo.seal.labels.SoundClassifier
import com.gileskayo.seal.labels.SoundLabels
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.random.Random

/**
 * #438: the iPhone's sound labels (SoundLabelTests.swift, the same cases), YAMNet's names for them on Android, and the
 * pooling that gives YAMNet's half-second frames the iPhone's 1.5 s windows.
 */
class SoundLabelsTest {
    private val sounds = SoundLabelKind.entries.filter { !it.isStop }

    // Names

    @Test fun thirteenSoundsAndThreeStops() {
        assertEquals(13, sounds.size)
        assertEquals(listOf(SoundLabelKind.MUSIC, SoundLabelKind.CRYING, SoundLabelKind.RUNNING_WATER), sounds.filter { it.stopLabel != null })
        assertEquals(SoundLabelKind.entries.filter { it.isStop }, sounds.mapNotNull { it.stopLabel })
    }

    /** #370 on the iPhone: a name the classifier never produces is a sound never captioned. YAMNet's own class map. */
    @Test fun everyYamnetNameWeMatchIsOneYamnetProduces() {
        val csv = javaClass.getResource("/yamnet_class_map.csv")!!.readText().lines().drop(1).filter { it.isNotBlank() }
        val known = csv.map { line ->
            val name = line.split(",", limit = 3)[2]
            if (name.startsWith("\"")) name.removeSurrounding("\"") else name
        }.toSet()
        assertEquals(521, known.size)
        for (k in sounds) {
            assertTrue("$k has a YAMNet name", k.yamnetNames.isNotEmpty())
            assertEquals("$k", emptyList<String>(), k.yamnetNames.filter { it !in known })
        }
    }

    @Test fun noNameBelongsToTwoSounds() {
        val apple = SoundLabelKind.entries.flatMap { it.appleNames }
        assertEquals(apple.size, apple.toSet().size)
        val yam = SoundLabelKind.entries.flatMap { it.yamnetNames }
        assertEquals(yam.size, yam.toSet().size)
    }

    /** The iPhone's names, read from SoundLabel.swift, so the two lists can't drift. */
    @Test fun theAppleNamesAreTheIphones() {
        val src = File("../../Packages/CaptionCore/Sources/CaptionCore/SoundLabel.swift").readText()
        for (k in sounds) {
            val swiftName = k.name.lowercase().split('_').mapIndexed { i, p -> if (i == 0) p else p.replaceFirstChar(Char::uppercase) }.joinToString("")
            val line = src.lines().first { it.trim().startsWith("case .${swiftName}:") && it.contains("[\"") }
            assertEquals(k.name, k.appleNames.joinToString(", ") { "\"$it\"" }, line.substringAfter("[").substringBefore("]"))
            assertTrue(k.name, src.contains("case .$swiftName: String(localized: \"${k.displayText}\")"))
        }
    }

    @Test fun namesMapToTheirSound() {
        assertEquals(SoundLabelKind.DOORBELL, SoundLabelKind.fromApple("door_bell"))
        assertEquals(SoundLabelKind.DOORBELL, SoundLabelKind.fromYamnet("Doorbell"))
        assertEquals(SoundLabelKind.DOG_BARKING, SoundLabelKind.fromYamnet("Bow-wow"))
        assertEquals(SoundLabelKind.CRYING, SoundLabelKind.fromYamnet("Baby cry, infant cry"))
        assertEquals(SoundLabelKind.RUNNING_WATER, SoundLabelKind.fromYamnet("Sink (filling or washing)"))
        for (n in listOf("", "Speech", "music", "doorbell", "Television", "Siren", "Smoke detector, smoke alarm", "Car alarm",
                "Vehicle horn, car horn, honking", "Alarm clock", "musicStops", "Music stops"))
            assertNull(n, SoundLabelKind.fromYamnet(n))
    }

    /** ADR 0016: Seal must never be someone's only alarm. */
    @Test fun alarmsSirensAndHornsAreNotCaptioned() {
        val all = SoundLabelKind.entries.flatMap { it.yamnetNames + it.appleNames }.joinToString("|").lowercase()
        for (w in listOf("siren", "alarm", "horn", "smoke")) assertFalse(w, all.contains(w))
    }

    @Test fun captionsAndSavedNames() {
        assertEquals(listOf("[Laughter]", "[Applause]", "[Doorbell]", "[Phone ringing]", "[Knocking]", "[Music]", "[Thunder]",
            "[Dog barking]", "[Crying]", "[Glass breaking]", "[Running water]", "[Coughing]", "[Sneezing]", "[Music stops]",
            "[Crying stops]", "[Running water stops]"), SoundLabelKind.entries.map { it.caption })
        assertEquals(listOf("laughter", "applause", "doorbell", "phoneRinging", "knock", "music", "thunder", "dogBarking", "crying",
            "glassBreaking", "runningWater", "coughing", "sneezing", "musicStops", "cryingStops", "runningWaterStops"),
            SoundLabelKind.entries.map { it.savedName })
        for (k in SoundLabelKind.entries) assertEquals(k, SoundLabelKind.fromSaved(k.savedName))
    }

    @Test fun talkBackSaysItIsASound() {
        assertEquals("Laughter sound", SoundLabelKind.LAUGHTER.accessibilityText)
        assertEquals("Sound: Music stops", SoundLabelKind.MUSIC_STOPS.accessibilityText)
        assertEquals(SoundLabelKind.entries.size, SoundLabelKind.entries.map { it.accessibilityText }.toSet().size)
    }

    // When it says it: the iPhone's detector cases, with Apple's names and bars.

    private fun play(name: String, confidences: List<Double>, names: SoundClassifierNames = SoundClassifierNames.APPLE): List<String> {
        val d = SoundLabelDetector(names)
        return confidences.flatMapIndexed { i, c ->
            val t = 3 + i * 1.5
            d.heard(listOf(name to c), t).map { "${it.savedName} $t" }
        }
    }
    private fun loud(n: Int, c: Double = 0.9) = List(n) { c }
    private fun quiet(n: Int) = List(n) { 0.0 }

    @Test fun thresholdIsInclusive() {
        assertEquals(emptyList<String>(), play("laughter", listOf(0.649)))
        assertEquals(listOf("laughter 3.0"), play("laughter", listOf(0.65)))
    }

    @Test fun aMinuteOfBarkingIsOneLine() {
        assertEquals(listOf("dogBarking 3.0"), play("dog_bark", loud(40)))
        assertEquals(listOf("dogBarking 3.0"), play("dog_bark", List(60) { if (it % 4 == 0) 0.9 else 0.5 }))
    }

    @Test fun longApplauseIsOneLine() = assertEquals(listOf("applause 3.0"), play("applause", loud(20)))

    @Test fun soundsWithNoStopLineNeverWriteOne() {
        for (k in sounds.filter { it.stopLabel == null }) assertEquals("$k", 1, play(k.appleNames[0], loud(20) + quiet(100)).size)
    }

    @Test fun musicStartsAfterThreeWindowsAndStopsAfterNineQuietSeconds() {
        assertEquals(emptyList<String>(), play("music", listOf(0.9, 0.9) + quiet(40)))
        assertEquals(listOf("music 6.0", "musicStops 25.5"), play("music", loud(10) + quiet(40)))
        assertEquals(emptyList<String>(), play("music", List(30) { if (it % 3 == 2) 0.1 else 0.9 }))
    }

    @Test fun aBriefDipInMusicWritesNothing() =
        assertEquals(listOf("music 6.0"), play("music", loud(5) + quiet(4) + loud(5) + quiet(4) + loud(5)))

    /** Talk over music (or a TV) hides it from the show bar for minutes, but a trace is left: it hasn't stopped. */
    @Test fun musicUnderTalkHasNotStopped() {
        assertEquals(listOf("music 6.0"), play("music", loud(5) + loud(200, 0.2)))
        assertEquals("musicStops 18.0", play("music", loud(5) + loud(200, 0.149)).last())
    }

    @Test fun aStopIsNeverWrittenWithoutItsStart() {
        for (n in listOf("music", "crying_sobbing", "water_tap_faucet")) assertEquals(n, emptyList<String>(), play(n, loud(20, 0.6) + quiet(40)))
    }

    @Test fun aShortCryHasNoStopLine() = assertEquals(listOf("crying 3.0"), play("baby_crying", loud(2) + quiet(40)))

    @Test fun startAndStopTakeTurnsHoweverItFlickers() {
        val rng = Random(394)
        for (n in listOf("music", "crying_sobbing", "water_tap_faucet")) repeat(200) {
            val c = ArrayList<Double>()
            while (c.size < 200) { val v = rng.nextInt(100) / 100.0; repeat(rng.nextInt(15) + 1) { c += v } }
            val got = play(n, c).map { it.contains("Stops") }
            assertNotEquals(true, got.firstOrNull())
            assertFalse("two stops in a row", got.zipWithNext().any { (a, b) -> a && b })
        }
    }

    @Test fun musicStoppingAndStartingAgainSaysSo() =
        assertEquals(listOf("music", "musicStops", "music"), play("music", loud(5) + quiet(10) + loud(5)).map { it.split(' ')[0] })

    @Test fun aLastingSoundWithNoStopShowsAgainAfterItsQuietGap() {
        val d = SoundLabelDetector()
        assertEquals(listOf(SoundLabelKind.DOG_BARKING), d.heard(listOf("dog" to 0.9), 3.0))
        assertEquals(emptyList<SoundLabelKind>(), d.heard(listOf("dog" to 0.9), 32.9))
        assertEquals(listOf(SoundLabelKind.DOG_BARKING), d.heard(listOf("dog" to 0.9), 63.0))
    }

    @Test fun aSecondDoorbellOrKnockIsNew() {
        for (n in listOf("door_bell", "knock")) {
            val d = SoundLabelDetector()
            assertEquals(1, d.heard(listOf(n to 0.9), 3.0).size)
            assertEquals(0, d.heard(listOf(n to 0.9), 4.5).size)
            assertEquals(n, 1, d.heard(listOf(n to 0.9), 10.5).size)
        }
    }

    @Test fun alternatingSoundsShowOnceEach() {
        val d = SoundLabelDetector()
        val got = (0 until 40).flatMap { d.heard(listOf((if (it % 2 == 0) "dog" else "applause") to 0.9), it * 1.5) }
        assertEquals(listOf(SoundLabelKind.DOG_BARKING, SoundLabelKind.APPLAUSE), got)
    }

    @Test fun twoSoundsInOneWindowBothShowAndTwoNamesOfOneShowOnce() {
        val d = SoundLabelDetector()
        assertEquals(setOf(SoundLabelKind.LAUGHTER, SoundLabelKind.APPLAUSE),
            d.heard(listOf("laughter" to 0.7, "applause" to 0.8, "speech" to 0.99), 3.0).toSet())
        assertEquals(listOf(SoundLabelKind.DOG_BARKING), d.heard(listOf("dog" to 0.9, "dog_bark" to 0.9), 4.5))
    }

    @Test fun aClockThatRestartsNeverSilencesASoundOrInventsAStop() {
        val d = SoundLabelDetector()
        repeat(5) { d.heard(listOf("water_tap_faucet" to 0.9), 500 + it * 1.5) }
        assertEquals(emptyList<SoundLabelKind>(), d.heard(emptyList(), 3.0))
        assertEquals(listOf(SoundLabelKind.RUNNING_WATER), d.heard(listOf("water_tap_faucet" to 0.9), 4.5))
    }

    @Test fun aNotANumberConfidenceIsIgnored() = assertEquals(emptyList<String>(), play("knock", listOf(Double.NaN)))

    // YAMNet's bars (a decision for the owner): 0.10 to show.

    @Test fun yamnetShowsAtItsOwnBarAndTheTraceBarIsBelowIt() {
        val y = SoundClassifierNames.YAMNET
        assertEquals(0.10, y.threshold, 0.0)
        assertTrue(y.traceThreshold < y.threshold)
        assertEquals(emptyList<String>(), play("Laughter", listOf(0.099), y))
        assertEquals(listOf("laughter 3.0"), play("Laughter", listOf(0.10), y))
        assertEquals("Apple's name means nothing to YAMNet", emptyList<String>(), play("laughter", listOf(0.9), y))
    }

    // Pooling YAMNet's frames into the iPhone's windows.

    @Test fun framesPoolIntoThreeSecondWindowsEveryOneAndAHalf() {
        val w = SoundWindows()
        val ends = ArrayList<Double>()
        var t = 0.975
        while (t < 10) { ends += w.frame(t, mapOf("Music" to 0.5)).map { it.first }; t += 0.4875 }
        assertEquals(listOf(3.0, 4.5, 6.0, 7.5, 9.0), ends)
    }

    @Test fun aWindowTakesTheBestScoreOfItsFrames() {
        val w = SoundWindows()
        w.frame(0.975, mapOf("Knock" to 0.05))
        w.frame(1.4625, mapOf("Knock" to 0.7, "Music" to Double.NaN))
        w.frame(1.95, mapOf("Knock" to 0.2))
        val out = w.frame(3.0, emptyMap())
        assertEquals(1, out.size)
        assertEquals(0.7, out[0].second.toMap()["Knock"]!!, 0.0)
        assertFalse(out[0].second.toMap().containsKey("Music"))
    }

    @Test fun aClockThatGoesBackStartsAgain() {
        val w = SoundWindows()
        w.frame(5.0, mapOf("Knock" to 0.9))
        assertEquals(emptyList<Any>(), w.frame(1.0, mapOf("Knock" to 0.9)))
        assertEquals(listOf(3.0), w.frame(3.0, emptyMap()).map { it.first })
    }

    /** The whole Android path with a stand-in classifier: music, a TV's talk, a doorbell; nothing blocks, nothing repeats. */
    private class Fake(val score: (Long) -> Map<String, Double>) : SoundClassifier {
        override val frameSamples = 15_600
        override val hopSamples = 7_800
        var frames = 0L
        override fun classify(frame: FloatArray): Map<String, Double> = score(frames++)
        override fun close() {}
    }

    private fun run(labels: SoundLabels, seconds: Int): List<Pair<Double, SoundLabelKind>> {
        val out = ArrayList<Pair<Double, SoundLabelKind>>()
        val chunk = ShortArray(1600)
        for (i in 0 until seconds * 10) for (k in labels.feed(chunk)) out += (i + 1) / 10.0 to k
        return out
    }

    @Test fun twoMinutesOfMusicIsOneLineAndItsEndOneMore() {
        // Music for 60 s (frames end every 0.4875 s), then quiet.
        val f = Fake { n -> if ((n * 0.4875 + 0.975) < 60) mapOf("Music" to 0.4) else emptyMap() }
        val got = run(SoundLabels(f), 120)
        assertEquals(listOf(SoundLabelKind.MUSIC, SoundLabelKind.MUSIC_STOPS), got.map { it.second })
        assertTrue("music after three windows, about 6 s in: ${got[0].first}", got[0].first in 5.5..6.6)
        assertTrue("the stop about 9 s after the music ends: ${got[1].first}", got[1].first in 68.0..72.0)
    }

    @Test fun aTvTalkingInTheBackgroundIsNeverASoundLabel() {
        val f = Fake { mapOf("Speech" to 0.9, "Television" to 0.6, "Narration, monologue" to 0.5, "Music" to 0.05) }
        assertEquals(emptyList<Any>(), run(SoundLabels(f), 300))
    }

    @Test fun aDoorbellInTheMiddleOfMusicShowsOnce() {
        val f = Fake { n ->
            val t = n * 0.4875 + 0.975
            buildMap { put("Music", 0.5); if (t in 20.0..21.5) put("Doorbell", 0.3) }
        }
        val got = run(SoundLabels(f), 60).map { it.second }
        assertEquals(listOf(SoundLabelKind.MUSIC, SoundLabelKind.DOORBELL), got)
    }
}
