package com.gileskayo.seal.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * #438: the iPhone's speaker label rules (SpeakerLabelSmootherTests.swift, SpeakerAlignerTests, SpeakerLabelStateTests,
 * ThemeAndScrollTests' palette cases), case for case.
 */
class SpeakerLabelsTest {
    private fun seg(s: Int, a: Double, b: Double) = SpeakerSegment(s, a, b)

    @Test fun noSegmentsMeansNoLabelYet() = assertNull(SpeakerLabelSmoother().label(0.0, 2.0, emptyList(), false))

    @Test fun oneVoiceStaysOneSpeaker() {
        val s = SpeakerLabelSmoother()
        val segs = listOf(seg(0, 0.0, 4.0), seg(0, 4.3, 9.0))
        assertEquals(0, s.label(0.0, 2.0, segs, false))
        assertEquals(0, s.label(0.0, 4.0, segs, true))
        assertEquals(0, s.label(4.3, 9.0, segs, true))
    }

    @Test fun aLaughLengthBlipOfAnotherSlotDoesNotChangeTheSpeaker() {
        val s = SpeakerLabelSmoother()
        val segs = listOf(seg(0, 0.0, 2.0), seg(1, 2.0, 2.24), seg(0, 2.24, 6.0))
        assertEquals(0, s.label(0.0, 1.8, segs, false))
        assertEquals(0, s.label(1.9, 2.4, segs, false))
        assertEquals(0, s.label(0.0, 6.0, segs, true))
    }

    @Test fun aShortPitchChangeMidSentenceKeepsTheCurrentSpeakerWhileLive() {
        val s = SpeakerLabelSmoother()
        assertEquals(0, s.label(0.0, 3.0, listOf(seg(0, 0.0, 3.0)), true))
        assertEquals(0, s.label(3.4, 4.0, listOf(seg(0, 0.0, 3.0), seg(0, 3.4, 4.0)), false))
        assertEquals(0, s.label(3.4, 4.7, listOf(seg(0, 0.0, 3.0), seg(0, 3.4, 4.0), seg(1, 4.0, 4.7)), false))
    }

    private fun knownPair(): Pair<SpeakerLabelSmoother, List<SpeakerSegment>> {
        val s = SpeakerLabelSmoother()
        val history = listOf(seg(0, 0.0, 3.0), seg(1, 3.5, 6.5))
        s.label(0.0, 3.0, history, true); s.label(3.5, 6.5, history, true)
        s.label(7.0, 9.0, history + seg(0, 7.0, 9.0), true)
        return s to history + seg(0, 7.0, 9.0)
    }

    @Test fun aBlipOfAKnownVoiceDoesNotTakeAShortCaption() {
        val (s, h) = knownPair()
        assertEquals(0, s.label(10.0, 10.4, h + listOf(seg(0, 9.3, 10.0), seg(1, 10.0, 10.24), seg(0, 10.24, 14.0)), true))
    }

    @Test fun aLiveResultNeedsASecondOfTheOtherVoiceBeforeSwitching() {
        val (s, h) = knownPair()
        assertEquals(0, s.label(9.3, 9.9, h + seg(0, 9.3, 9.9), false))
        assertEquals(0, s.label(9.3, 10.6, h + listOf(seg(0, 9.3, 9.9), seg(1, 9.9, 10.6)), false))
        assertEquals(1, s.label(9.3, 11.2, h + listOf(seg(0, 9.3, 9.9), seg(1, 9.9, 11.2)), false))
    }

    @Test fun aNewUtteranceOfAKnownVoiceIsLabeledAtOnce() {
        val (s, h) = knownPair()
        assertEquals(1, s.label(9.6, 10.3, h + seg(1, 9.6, 10.3), false))
    }

    @Test fun aRealTurnIsShownAndNumberedInOrderOfAppearance() {
        val s = SpeakerLabelSmoother()
        val segs = listOf(seg(2, 0.0, 4.0), seg(0, 4.5, 8.5))
        assertEquals(0, s.label(0.0, 4.0, segs, true))
        assertEquals(1, s.label(4.5, 8.5, segs, true))
        assertEquals(0, s.label(9.0, 10.0, segs + seg(2, 9.0, 10.5), true))
    }

    @Test fun rapidBackAndForthStillAlternates() {
        val s = SpeakerLabelSmoother()
        val segs = ArrayList<SpeakerSegment>()
        val shown = (0 until 6).map { i ->
            val a = i * 1.7
            segs += seg(i % 2, a, a + 1.5)
            s.label(a, a + 1.5, segs, true)
        }
        assertEquals(listOf(0, 1, 0, 1, 0, 1), shown)
    }

    @Test fun aKnownVoicesShortReplyKeepsItsLabel() {
        val s = SpeakerLabelSmoother()
        val earlier = listOf(seg(1, 0.0, 3.0), seg(0, 3.5, 7.0), seg(1, 7.6, 8.0))
        assertEquals(0, s.label(0.0, 3.0, earlier, true))
        assertEquals(1, s.label(3.5, 7.0, earlier, true))
        assertEquals(0, s.label(7.6, 8.0, earlier, true))
    }

    @Test fun anInterruptionGoesToWhoeverSaysMostOfTheCaption() {
        val s = SpeakerLabelSmoother()
        assertEquals(0, s.label(0.0, 3.0, listOf(seg(0, 0.0, 3.0), seg(1, 10.0, 12.0)), true))
        assertEquals(1, s.label(12.5, 16.0, listOf(seg(0, 0.0, 3.0), seg(1, 10.0, 12.0), seg(0, 12.5, 13.5), seg(1, 13.5, 16.0)), true))
    }

    @Test fun aNewPersonsFirstShortUtteranceIsTheirsAtOnce() {
        val s = SpeakerLabelSmoother()
        assertEquals(0, s.label(0.0, 4.0, listOf(seg(0, 0.0, 4.0)), true))
        assertEquals(1, s.label(4.5, 5.3, listOf(seg(0, 0.0, 4.0), seg(2, 4.5, 5.3)), false))
    }

    @Test fun aLiveScrapOfAnUnseenSlotDoesNotTakeANumber() {
        val s = SpeakerLabelSmoother()
        assertEquals(0, s.label(0.0, 3.0, listOf(seg(0, 0.0, 3.0)), true))
        val scrap = listOf(seg(0, 0.0, 3.0), seg(1, 3.2, 3.36))
        assertNull(s.label(3.2, 3.4, scrap, false))
        assertEquals(1, s.label(3.2, 6.4, scrap + seg(2, 3.36, 6.4), false))
        val finals = SpeakerLabelSmoother()
        assertEquals(0, finals.label(0.0, 3.0, listOf(seg(0, 0.0, 3.0)), true))
        assertEquals(1, finals.label(3.2, 3.4, scrap, true))
    }

    @Test fun aNewVoiceAfterALongSilenceIsANewSpeaker() {
        val s = SpeakerLabelSmoother()
        val segs = listOf(seg(0, 0.0, 5.0), seg(1, 30.0, 34.0))
        assertEquals(0, s.label(0.0, 5.0, segs, true))
        assertEquals(1, s.label(30.0, 34.0, segs, true))
    }

    @Test fun theFirstCaptionTakesWhateverSlotItHasAndAZeroLengthOneUsesItsSegment() {
        assertEquals(0, SpeakerLabelSmoother().label(0.0, 0.6, listOf(seg(3, 0.0, 0.6)), false))
        assertEquals(0, SpeakerLabelSmoother().label(2.0, 2.0, listOf(seg(1, 0.0, 5.0)), false))
    }

    @Test fun tiesPreferCurrentThenLowestNumberThenLowestSlot() {
        val s = SpeakerLabelSmoother()
        assertEquals(0, s.label(0.0, 2.0, listOf(seg(0, 0.0, 2.0)), true))
        assertEquals(0, s.label(2.0, 3.0, listOf(seg(0, 0.0, 2.0), seg(1, 2.0, 3.0), seg(0, 2.0, 3.0)), true))
        val t = SpeakerLabelSmoother(); val numbering = HashMap<Int, Int>()
        assertEquals(0, t.label(0.0, 1.0, listOf(seg(1, 0.0, 1.0)), true, numbering))
        assertEquals(1, t.label(1.0, 2.0, listOf(seg(1, 0.0, 1.0), seg(0, 1.0, 2.0)), true, numbering))
        assertEquals(2, t.label(2.0, 3.0, listOf(seg(1, 0.0, 1.0), seg(0, 1.0, 2.0), seg(2, 2.0, 3.0)), true, numbering))
        assertEquals(0, t.label(3.0, 4.0, listOf(seg(0, 3.0, 4.0), seg(1, 3.0, 4.0)), true, numbering))
        assertEquals(0, SpeakerLabelSmoother().label(0.0, 1.0, listOf(seg(3, 0.0, 1.0), seg(1, 0.0, 1.0)), true))
    }

    @Test fun anUnsureLineDoesNotMakeAGhostSpeaker() {
        val (s, h) = knownPair()
        val segs = h + listOf(seg(0, 9.3, 10.1), seg(2, 10.1, 11.3))
        assertEquals(0, s.label(9.3, 11.3, segs, true))
        assertEquals(0, s.label(11.6, 13.0, segs + seg(0, 11.6, 13.0), true))
    }

    @Test fun aNewcomerTalkingOverSomeoneShowsOnceTheyHaveFourSeconds() {
        val (s, h) = knownPair()
        var segs = h + listOf(seg(0, 9.3, 11.0), seg(2, 10.0, 12.0))
        assertEquals(0, s.label(10.0, 12.0, segs, true))
        segs = segs + listOf(seg(0, 12.4, 13.4), seg(2, 12.4, 15.0))
        assertEquals(2, s.label(12.4, 15.0, segs, true))
        assertEquals(2, s.label(15.5, 17.0, segs + seg(2, 15.5, 17.0), true))
    }

    @Test fun aSlotTheOtherFaceToFaceEngineNumberedIsNotAGhost() {
        val numbering = HashMap<Int, Int>()
        val a = SpeakerLabelSmoother(); val b = SpeakerLabelSmoother()
        assertEquals(0, a.label(0.0, 3.0, listOf(seg(0, 0.0, 3.0)), true, numbering))
        assertEquals(1, a.label(3.5, 5.0, listOf(seg(0, 0.0, 3.0), seg(1, 3.5, 5.0)), true, numbering))
        assertEquals(1, b.label(5.5, 7.3, listOf(seg(0, 0.0, 3.0), seg(1, 3.5, 5.0), seg(0, 5.5, 6.1), seg(1, 6.1, 7.3)), true, numbering))
    }

    /** The iPhone's tuned settings, read from SpeakerLabelSmoother.swift. */
    @Test fun theSettingsAreTheIphones() {
        val src = File("../../Packages/CaptionCore/Sources/CaptionCore/SpeakerLabelSmoother.swift").readText()
        assertTrue(src.contains("init(minSegmentSeconds: Double = 0.25, switchSeconds: Double = 1.0, newSpeakerSeconds: Double = 4.0,"))
        assertTrue(src.contains("unsureShare: Double = 0.3)"))
        val s = SpeakerLabelSmoother()
        assertEquals(listOf(0.25, 1.0, 4.0, 0.3), listOf(s.minSegmentSeconds, s.switchSeconds, s.newSpeakerSeconds, s.unsureShare))
    }

    // The aligner

    @Test fun theAlignerTakesTheMostOverlapAndFallsBackForAZeroLengthCaption() {
        assertEquals(1, SpeakerAligner.speaker(0.0, 4.0, listOf(seg(0, 0.0, 1.0), seg(1, 1.0, 4.0))))
        assertNull(SpeakerAligner.speaker(5.0, 6.0, listOf(seg(0, 0.0, 1.0))))
        assertEquals(0, SpeakerAligner.speaker(0.5, 0.5, listOf(seg(0, 0.0, 1.0))))
        assertNull(SpeakerAligner.bestSlot(emptyMap()))
    }

    // The label row

    @Test fun theLabelRowFollowsTheLineAndWhetherLabelsRun() {
        val live = CaptionLine(1, "hi", false); val done = CaptionLine(2, "hi", true)
        assertEquals(SpeakerLabelState.Pending, SpeakerLabelState.of(live, true))
        assertEquals(SpeakerLabelState.Unknown, SpeakerLabelState.of(done, true))
        assertEquals(SpeakerLabelState.None, SpeakerLabelState.of(done, false))
        assertEquals(SpeakerLabelState.None, SpeakerLabelState.of(live, false))
        assertEquals(SpeakerLabelState.Resolved(2), SpeakerLabelState.of(done.copy(speaker = 2), false))
        assertEquals(SpeakerLabelState.None, SpeakerLabelState.of(CaptionLine(3, "[Music]", true, isSound = true), true))
        assertEquals(listOf("Speaker", "Speaker unknown", "Speaker 1", "Speaker 12"),
            listOf(SpeakerWords.PENDING, SpeakerWords.UNKNOWN, SpeakerWords.resolved(0), SpeakerWords.resolved(11)))
        val src = File("../../Apps/Spike/Sources/ContentView.swift").readText()
        for (w in listOf("String(localized: \"Speaker\")", "String(localized: \"Speaker unknown\")", "String(localized: \"Speaker \\(sp + 1)\")"))
            assertTrue(w, src.contains(w))
    }

    // The palette

    @Test fun theFirstTwoColoursAreTheLooksOwnAndAllFourReadOnEveryLook() {
        for (look in Look.all) {
            val c = SpeakerPalette.colors(look)
            assertEquals(look.id, 4, c.size)
            assertEquals(look.id, look.speakers, c.take(2))
            assertEquals(look.id, 4, c.toSet().size)
            for (x in c) assertTrue("${look.id} $x", Rgba.contrast(x, look.background) >= 4.5)
            assertEquals(c[0], SpeakerPalette.color(look, 4))
            assertEquals(c[3], SpeakerPalette.color(look, 7))
        }
    }

    @Test fun theThirdAndFourthAreTheIphonesGenericColours() {
        // (theme.speakers + rest).prefix(4): the generic palette's first two, which no look repeats.
        assertEquals(listOf(Rgba(0.05, 0.25, 0.65), Rgba(0.65, 0.25, 0.0)), SpeakerPalette.colors(Look.named("paper")).drop(2))
        assertEquals(listOf(Rgba(0.45, 0.70, 1.0), Rgba(1.0, 0.65, 0.30)), SpeakerPalette.colors(Look.named("harbor")).drop(2))
    }

    @Test fun thePlaceholderIsQuieterThanAnySpeakerButStillReads() {
        for (look in Look.all) {
            val p = SpeakerPalette.placeholder(look)
            val pc = Rgba.contrast(p, look.background)
            assertTrue("${look.id} $pc", pc >= 3.0)
            assertTrue(look.id, SpeakerPalette.colors(look).all { Rgba.contrast(it, look.background) > pc } || pc < 4.6)
        }
    }
}
