package com.gileskayo.seal.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * #438 (difference 11 on PR #436): the Listening light and the "no one is talking" lines, against the iPhone's
 * ListeningActivityClassifierTests, ListeningActivityTrackerTests, StatusDotTests, ListeningLightTests and
 * AudioLevelTests, plus the words checked against the Swift source itself.
 */
class ListeningActivityTest {
    private val swift = File("../../Packages/CaptionCore/Sources/CaptionCore")

    // The classifier: 10 s since words, -60 dBFS floor.

    @Test fun wordsInTheLastTenSecondsAreActivelyListening() {
        assertEquals(ListeningActivity.ACTIVELY_LISTENING, ListeningActivityClassifier.classify(0.0, -80.0))
        assertEquals(ListeningActivity.ACTIVELY_LISTENING, ListeningActivityClassifier.classify(9.999, null))
    }

    @Test fun tenSecondsOfSilenceInARoomWithSoundIsNoOneTalking() {
        assertEquals(ListeningActivity.NO_ONE_TALKING, ListeningActivityClassifier.classify(10.0, -40.0))
        assertEquals(ListeningActivity.NO_ONE_TALKING, ListeningActivityClassifier.classify(10.0, -59.99))
    }

    @Test fun silenceAtTheFloorIsCantHear() {
        assertEquals(ListeningActivity.CANT_HEAR_ANYTHING, ListeningActivityClassifier.classify(10.0, -60.0))
        assertEquals(ListeningActivity.CANT_HEAR_ANYTHING, ListeningActivityClassifier.classify(1e9, -120.0))
    }

    @Test fun noLevelYetIsNoOneTalkingNotCantHear() {
        assertEquals(ListeningActivity.NO_ONE_TALKING, ListeningActivityClassifier.classify(Double.POSITIVE_INFINITY, null))
    }

    @Test fun theTrackerStartsWithNoOneTalkingAndFollowsWords() {
        val t = ListeningActivityTracker()
        assertEquals(ListeningActivity.NO_ONE_TALKING, t.activity(0, -40.0))
        assertEquals(ListeningActivity.CANT_HEAR_ANYTHING, t.activity(0, -70.0))
        t.recordSpeech(5_000)
        assertEquals(ListeningActivity.ACTIVELY_LISTENING, t.activity(14_999, -70.0))
        assertEquals(ListeningActivity.CANT_HEAR_ANYTHING, t.activity(15_000, -70.0))
        assertEquals(ListeningActivity.NO_ONE_TALKING, t.activity(15_000, -45.0))
    }

    /** A speaker who returns after a long silence: the activity flips back the moment words are captioned. */
    @Test fun aSpeakerReturningAfterHalfAnHourIsListeningAgainAtOnce() {
        val t = ListeningActivityTracker()
        t.recordSpeech(0)
        assertEquals(ListeningActivity.NO_ONE_TALKING, t.activity(30 * 60_000L, -50.0))
        t.recordSpeech(30 * 60_000L)
        assertEquals(ListeningActivity.ACTIVELY_LISTENING, t.activity(30 * 60_000L + 100, -50.0))
    }

    /** Music or a TV in the room: no words for a long time but a loud room is "no one talking", never "can't hear". */
    @Test fun musicOrATvWithNoWordsIsNoOneTalking() {
        val t = ListeningActivityTracker()
        for (s in 0..600) assertTrue(t.activity(s * 1000L, -25.0) != ListeningActivity.CANT_HEAR_ANYTHING)
    }

    // The words: the iPhone's, and they appear in the Swift source as written.

    @Test fun theWordsMatchTheIphone() {
        val L = CaptionState.Listening
        assertEquals("Listening", StatusWords.headline(L, ListeningActivity.ACTIVELY_LISTENING, false))
        assertNull(StatusWords.secondLine(L, ListeningActivity.ACTIVELY_LISTENING))
        assertEquals("Listening", StatusWords.headline(L, ListeningActivity.NO_ONE_TALKING, true))
        assertEquals("No one is talking right now", StatusWords.secondLine(L, ListeningActivity.NO_ONE_TALKING))
        assertEquals("I can't hear anything", StatusWords.headline(L, ListeningActivity.CANT_HEAR_ANYTHING, false))
        assertEquals("Is something covering the microphone?", StatusWords.secondLine(L, ListeningActivity.CANT_HEAR_ANYTHING))
        assertEquals("Listening. No one is talking right now", StatusWords.announcement(L, ListeningActivity.NO_ONE_TALKING))
        assertEquals("I can't hear anything. Is something covering the microphone?",
            StatusWords.announcement(L, ListeningActivity.CANT_HEAR_ANYTHING))
        assertEquals("Listening", StatusWords.announcement(L, ListeningActivity.ACTIVELY_LISTENING))
        val src = File(swift, "MainScreen.swift").readText()
        for (w in listOf("No one is talking right now", "I can't hear anything", "Is something covering the microphone?"))
            assertTrue(w, src.contains("\"$w\""))
    }

    @Test fun anActivityLeftOverFromListeningChangesNothingOnceStopped() {
        for (a in ListeningActivity.entries) {
            assertEquals("Paused", StatusWords.headline(CaptionState.Idle, a, true))
            assertEquals("Ready", StatusWords.headline(CaptionState.Idle, a, false))
            assertNull(StatusWords.secondLine(CaptionState.Idle, a))
            assertEquals("No one talked for 5 minutes", StatusWords.secondLine(CaptionState.PausedQuiet(5), a))
            assertEquals("Getting ready…", StatusWords.headline(CaptionState.Preparing, a, false))
        }
        assertEquals("Listening", StatusWords.headline(CaptionState.Listening, null, false))
        assertNull(StatusWords.secondLine(CaptionState.Listening, null))
    }

    // The dot.

    @Test fun theDotPulsesWhileListeningIsAmberWhenNothingIsHeardAndHiddenOtherwise() {
        val L = CaptionState.Listening
        assertEquals(StatusDot.Pulsing(-42.0), StatusDot.select(L, ListeningActivity.ACTIVELY_LISTENING, -42.0))
        assertEquals(StatusDot.Pulsing(-60.0), StatusDot.select(L, ListeningActivity.NO_ONE_TALKING, null))
        assertEquals(StatusDot.FlatAmber, StatusDot.select(L, ListeningActivity.CANT_HEAR_ANYTHING, -80.0))
        assertEquals(StatusDot.Hidden, StatusDot.select(L, null, -40.0))
        for (s in listOf(CaptionState.Idle, CaptionState.Preparing, CaptionState.Failed("x"), CaptionState.PausedQuiet(5),
                CaptionState.MicrophoneOff(true)))
            assertEquals(StatusDot.Hidden, StatusDot.select(s, ListeningActivity.ACTIVELY_LISTENING, -40.0))
        assertTrue(File("../../Apps/Spike/Sources/ContentView.swift").readText().contains(".fill(Color(red: 1, green: 0.68, blue: 0))"))
        assertEquals(Rgba(1.0, 0.68, 0.0), StatusDot.AMBER)
    }

    // The light (ListeningLightTests, every look).

    @Test fun theLightIsRedOnEveryLook() {
        for (look in Look.all) {
            val red = ListeningLight.color(look.background, -30.0, false)
            assertTrue(look.id, red.r > red.g + 0.4 && red.r > red.b + 0.4)
        }
    }

    @Test fun evenTheQuietestRoomKeepsTheLightAtThreeToOneOnEveryLook() {
        for (look in Look.all) for (level in listOf(null, -120.0, -60.0, -59.0)) {
            val c = ListeningLight.color(look.background, level, false)
            assertTrue("${look.id} at $level", Rgba.contrast(c, look.background) >= 3)
        }
    }

    @Test fun aLoudRoomIsBrighterThanAQuietOneOnEveryLook() {
        for (look in Look.all) {
            val quiet = ListeningLight.color(look.background, -60.0, false)
            val loud = ListeningLight.color(look.background, -30.0, false)
            assertTrue(look.id, Rgba.contrast(loud, look.background) > Rgba.contrast(quiet, look.background) + 0.8)
        }
    }

    @Test fun levelsPastTheEndsAreClampedNotExtrapolated() {
        val bg = Look.named("paper").background
        assertEquals(ListeningLight.color(bg, -30.0, false), ListeningLight.color(bg, 0.0, false))
        assertEquals(ListeningLight.color(bg, -60.0, false), ListeningLight.color(bg, -200.0, false))
        assertEquals(ListeningLight.color(bg, -60.0, false), ListeningLight.color(bg, Double.NaN, false))
        assertEquals(ListeningLight.color(bg, -60.0, false), ListeningLight.color(bg, Double.NEGATIVE_INFINITY, false))
    }

    @Test fun louderNeverMakesItDimmer() {
        val bg = Look.named("harbor").background
        var last = 0.0
        var level = -70.0
        while (level <= -20) {
            val c = Rgba.contrast(ListeningLight.color(bg, level, false), bg)
            assertTrue("at $level", c >= last - 1e-9)
            last = c; level += 1
        }
    }

    @Test fun reduceMotionIsSteadyFullRed() {
        for (look in Look.all) {
            val quiet = ListeningLight.color(look.background, -60.0, true)
            assertEquals(look.id, quiet, ListeningLight.color(look.background, -30.0, true))
            assertEquals(look.id, quiet, ListeningLight.color(look.background, -30.0, false))
        }
    }

    /** The exact colours: the iPhone's red values and depth, read from ListeningLight.swift. */
    @Test fun theRedsAndDepthAreTheIphones() {
        val src = File(swift, "ListeningLight.swift").readText()
        assertTrue(src.contains("RGBA(1.0, 0.36, 0.33) : RGBA(0.80, 0.12, 0.12)"))
        assertTrue(src.contains("static let quietDepth = 0.2"))
        assertEquals(Rgba(0.80, 0.12, 0.12), ListeningLight.red(Look.named("paper").background))
        assertEquals(Rgba(1.0, 0.36, 0.33), ListeningLight.red(Look.named("harbor").background))
        assertEquals(0.2, ListeningLight.QUIET_DEPTH, 0.0)
        assertTrue(File("../../Packages/CaptionCore/Sources/CaptionUI/ListeningLightView.swift").readText()
            .contains(".easeInOut(duration: 0.6)"))
        assertEquals(600, ListeningLight.EASE_MS)
    }

    // The room level.

    @Test fun silenceIsTheFloorNotMinusInfinity() {
        assertEquals(-60.0, AudioLevel.rmsDbfs(ShortArray(1600)), 0.0)
        assertEquals(-60.0, AudioLevel.rmsDbfs(ShortArray(0)), 0.0)
        assertEquals(-60.0, AudioLevel.rmsDbfs(FloatArray(0)), 0.0)
    }

    @Test fun fullScaleIsZeroAndHalfIsMinusSix() {
        assertEquals(0.0, AudioLevel.rmsDbfs(FloatArray(100) { if (it % 2 == 0) 1f else -1f }), 1e-9)
        assertEquals(-6.02, AudioLevel.rmsDbfs(FloatArray(100) { if (it % 2 == 0) 0.5f else -0.5f }), 0.01)
        assertEquals(-6.02, AudioLevel.rmsDbfs(ShortArray(100) { if (it % 2 == 0) 16384 else -16384 }), 0.01)
        assertEquals(0.0, AudioLevel.rmsDbfs(ShortArray(100) { Short.MIN_VALUE }), 1e-9)
    }

    @Test fun aWhisperIsAboveTheFloorAndAHumBelowIt() {
        assertTrue(AudioLevel.rmsDbfs(ShortArray(1600) { if (it % 2 == 0) 100 else -100 }) > -60)   // about -50 dBFS
        assertEquals(-60.0, AudioLevel.rmsDbfs(ShortArray(1600) { if (it % 2 == 0) 10 else -10 }), 0.0)   // about -70
    }
}
