package com.gileskayo.seal.model

import com.gileskayo.seal.model.FaceToFaceHalf.OWNER
import com.gileskayo.seal.model.FaceToFaceHalf.PARTNER
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * #443: the face-to-face split, held to the iPhone's CaptionCore tests (FaceToFaceSplitTests, FaceToFaceStatusTests,
 * FaceToFaceTests, SaidFoldTests), plus tests that try to break it the Android way.
 */
class FaceToFaceSplitTest {
    private val en = Lang.of("en-US"); private val es = Lang.of("es-ES"); private val fr = Lang.of("fr-FR")
    private val downloaded = listOf(en, es, fr)
    private fun tags(ls: List<Lang>) = ls.map { it.tag }
    private fun choices(s: FaceToFaceSplit, h: FaceToFaceHalf) = tags(s.choices(h, downloaded))
    private fun line(id: Long, text: String = "words", speaker: Int? = 0, lane: FaceToFaceHalf? = null, isFinal: Boolean = true,
                     isSound: Boolean = false) = CaptionLine(id, text, isFinal, speaker, isSound, lane)
    private val nobody = SpeakerSides()

    @Test fun theSplitOpensWithBothListsAndNoCaptions() {
        val s = FaceToFaceSplit()
        assertTrue(s.showsList(OWNER)); assertTrue(s.showsList(PARTNER))
        assertNull(s.captions); assertNull(s.languagePair)
        assertEquals(listOf("en-US", "es-ES", "fr-FR"), choices(s, OWNER))
        assertEquals(FaceToFaceSplit.Control.STOP, s.control)
    }

    @Test fun linesFromBeforeTheSplitShowAsSaidOnBothHalves() {
        val s = FaceToFaceSplit.opening(listOf(line(1)))
        assertNull(s.half(line(1), nobody))
        assertEquals(1, s.shown(listOf(line(1)), nobody).size)
    }

    @Test fun aTapStartsThatHalfAloneAndTheOtherListLeavesItOut() {
        val p = FaceToFaceSplit().pick(en, OWNER)
        assertTrue(p.restarts)
        assertEquals(FaceToFaceSplit.Captions.One(OWNER, en), p.split.captions)
        assertFalse(p.split.showsList(OWNER)); assertTrue(p.split.showsList(PARTNER))
        assertEquals(listOf("es-ES", "fr-FR"), choices(p.split, PARTNER))
        val other = FaceToFaceSplit().pick(es, PARTNER).split
        assertEquals(listOf("en-US", "fr-FR"), choices(other, OWNER))
    }

    @Test fun withOneHalfPickedEverythingIsOnItAndASoundLabelIsOnNeither() {
        val s = FaceToFaceSplit().pick(en, OWNER).split.sessionStarted()
        assertEquals(OWNER, s.half(line(1, speaker = 0), nobody))
        assertEquals(OWNER, s.half(line(2, speaker = 1), nobody))
        assertNull(s.half(line(3, "[Laughter]", speaker = null, isSound = true), nobody))
        assertNull(s.languagePair)
    }

    @Test fun bothPickedVoicesTakeTheirHalfFromTheMatch() {
        val s = FaceToFaceSplit().pick(en, OWNER).split.pick(es, PARTNER).split.sessionStarted()
        assertEquals(FaceToFaceSplit.Captions.Both(en, es), s.captions)
        assertEquals(en to es, s.languagePair)
        assertNull("nobody is matched yet", s.half(line(1, speaker = 0), nobody))
        val sides = SpeakerSides(mapOf(0 to OWNER, 1 to PARTNER))
        assertEquals(OWNER, s.half(line(1, speaker = 0), sides))
        assertEquals(PARTNER, s.half(line(2, speaker = 1), sides))
    }

    @Test fun theOtherEnginesTryGoesWhenTheSessionEndsAndKeptLinesStaySettled() {
        val s = FaceToFaceSplit().pick(en, OWNER).split.pick(es, PARTNER).split.sessionStarted()
        val lines = listOf(line(1, "Where is the station", lane = OWNER), line(2, "Wear is the stay shun", lane = PARTNER))
        val ended = s.sessionEnded(lines, SpeakerSides(mapOf(0 to OWNER)))
        assertEquals(setOf(2L), ended.gone)
        assertNull(ended.split.running)
        // A later session numbers voice 0 as the other person: the kept line doesn't move or hide.
        val later = SpeakerSides(mapOf(0 to PARTNER))
        val next = ended.split.sessionStarted()
        assertEquals(OWNER, next.half(lines[0], later))
        assertTrue(next.isShown(lines[0], later))
    }

    @Test fun endingASessionTwiceIsHarmless() {
        var s = FaceToFaceSplit().pick(en, OWNER).split.sessionStarted()
        s = s.sessionEnded(listOf(line(1)), nobody).split
        s = s.pick(es, PARTNER).split
        assertTrue(s.sessionEnded(listOf(line(1)), nobody).gone.isEmpty())
        assertEquals(OWNER, s.half(line(1), nobody))
    }

    @Test fun pickingAgain() {
        var s = FaceToFaceSplit().pick(en, OWNER).split.pick(es, PARTNER).split.openList(OWNER)
        assertTrue(s.showsList(OWNER)); assertFalse(s.showsList(PARTNER))
        assertEquals("captions carry on while she looks", FaceToFaceSplit.Captions.Both(en, es), s.captions)
        assertEquals(listOf("en-US", "fr-FR"), choices(s, OWNER))
        // The same language again (another region of it, too) only closes the list.
        val same = s.pick(Lang.of("en-GB"), OWNER)
        assertFalse(same.restarts); assertFalse(same.split.showsList(OWNER))
        s = same.split.openList(PARTNER)
        val other = s.pick(fr, PARTNER)
        assertTrue(other.restarts)
        assertEquals(listOf("en-US", "es-ES"), choices(other.split, OWNER))
    }

    @Test fun aHalfWithNoLanguageHasNoNameToTap() {
        val s = FaceToFaceSplit().openList(PARTNER)
        assertEquals(FaceToFaceSplit(), s)
    }

    @Test fun pauseAndResume() {
        val paused = FaceToFaceSplit().pick(en, OWNER).split.pick(es, PARTNER).split.stoppedOnTheirOwn()
        assertTrue(paused.isPaused); assertEquals(FaceToFaceSplit.Control.START, paused.control); assertTrue(paused.offersLeaveBesideStart)
        assertFalse("the lines stay", paused.showsList(OWNER))
        val resumed = paused.resume()!!
        assertFalse(resumed.isPaused); assertEquals(FaceToFaceSplit.Control.STOP, resumed.control)
        assertNull("already captioning", resumed.resume())
        // A tap while paused always starts, even the same language.
        val again = paused.openList(PARTNER).pick(es, PARTNER)
        assertTrue(again.restarts); assertFalse(again.split.isPaused)
    }

    @Test fun nothingToPauseBeforeAnyonePicks() {
        val s = FaceToFaceSplit().stoppedOnTheirOwn()
        assertFalse(s.isPaused); assertNull(s.resume())
    }
}

class FaceToFaceListsTest {
    private val en = Lang.of("en-US"); private val es = Lang.of("es-ES"); private val fr = Lang.of("fr-FR")

    @Test fun eachLanguageIsNamedInItself() {
        assertEquals("English", FaceToFace.nameInItself(en))
        assertEquals("Español", FaceToFace.nameInItself(es))
        assertEquals("Français", FaceToFace.nameInItself(fr))
        // Right to left, and a script with no capitals: named in itself, untouched.
        assertEquals("עברית", FaceToFace.nameInItself(Lang.of("he-IL")))
        assertEquals("العربية", FaceToFace.nameInItself(Lang.of("ar-EG")))
        assertEquals("日本語", FaceToFace.nameInItself(Lang.of("ja-JP")))
    }

    @Test fun theListIsOneRowPerLanguageInNameOrder() {
        val list = FaceToFace.choices(listOf(fr, Lang.of("en-GB"), es, en), takenByOtherHalf = null)
        assertEquals(listOf("en-GB", "es-ES", "fr-FR"), list.map { it.tag })
        assertEquals(listOf("es-ES", "fr-FR"), FaceToFace.choices(listOf(en, es, fr), Lang.of("en-AU")).map { it.tag })
    }

    @Test fun onlyFullyReadyLanguagesAreOffered() {
        val r = FaceToFaceReadyLanguages(listOf(en, es, fr), speechInstalled = listOf(Lang.of("en-GB"), es, fr)) { a, b ->
            FaceToFaceReadyLanguages.pairKey(a, b) != FaceToFaceReadyLanguages.pairKey(es, fr)
        }
        assertEquals("another region of English is the one used", listOf("en-GB", "es-ES", "fr-FR"), r.languages.map { it.tag })
        assertEquals(FaceToFaceReadyLanguages.Opening.SPLIT, r.opening)
        // Spanish picked across: French doesn't translate with it, so her list leaves it out.
        val split = FaceToFaceSplit().pick(es, FaceToFaceHalf.PARTNER).split
        assertEquals(listOf("en-GB"), r.choices(FaceToFaceHalf.OWNER, split).map { it.tag })
    }

    @Test fun fewerThanTwoReadyOpensTheSetup() {
        val one = FaceToFaceReadyLanguages(listOf(en, es), speechInstalled = listOf(en)) { _, _ -> true }
        assertEquals(FaceToFaceReadyLanguages.Opening.SETUP, one.opening)
        assertTrue(one.languages.isEmpty())
        assertEquals(FaceToFaceReadyLanguages.Opening.SETUP, FaceToFaceReadyLanguages.none.opening)
        // Two speech engines, but no translation between them: still the setup.
        val noPair = FaceToFaceReadyLanguages(listOf(en, es), listOf(en, es)) { _, _ -> false }
        assertEquals(FaceToFaceReadyLanguages.Opening.SETUP, noPair.opening)
    }

    @Test fun theButtonNeedsABigScreenAndTranslationEitherWayRound() {
        assertTrue(FaceToFace.offersSplit(744.0, 1133.0, translationOn = true))   // iPad mini, upright
        assertTrue(FaceToFace.offersSplit(1133.0, 744.0, translationOn = true))   // turned sideways mid-conversation
        assertTrue(FaceToFace.offersSplit(600.0, 960.0, translationOn = true))    // the line itself
        assertFalse(FaceToFace.offersSplit(599.9, 960.0, translationOn = true))
        assertFalse(FaceToFace.offersSplit(402.0, 874.0, translationOn = true))   // a phone
        assertFalse(FaceToFace.offersSplit(874.0, 402.0, translationOn = true))   // a phone on its side
        assertFalse(FaceToFace.offersSplit(744.0, 1133.0, translationOn = false))
        assertFalse("Android 1.1 is base captions only, like the iPhone's", SealFeatures.captionsOnly.offersFaceToFace)
    }

    @Test fun herControlIsTheStopCircleOrStartCaptions() {
        val stop = PrimaryControl.inSplit(FaceToFaceSplit.Control.STOP)
        assertTrue(stop.compact); assertTrue(stop.isEnabled); assertEquals(ControlAction.STOP, stop.action)
        val start = PrimaryControl.inSplit(FaceToFaceSplit.Control.START)
        assertEquals("Start captions", start.title); assertFalse(start.compact)
    }
}

class FaceToFaceEntriesTest {
    private fun line(id: Long, text: String, speaker: Int?, isFinal: Boolean = true, isSound: Boolean = false) =
        CaptionLine(id, text, isFinal, speaker, isSound)
    private val sides = mapOf(0 to FaceToFaceHalf.PARTNER, 1 to FaceToFaceHalf.OWNER)
    private val half: (CaptionLine) -> FaceToFaceHalf? = { l -> l.speaker?.let { sides[it] } }
    private val translate: (CaptionLine, FaceToFaceHalf) -> String? = { l, _ -> "T(${l.text})" }

    @Test fun herHalfShowsTheOtherPersonTranslatedAndHerOwnAsSaid() {
        val lines = listOf(line(1, "Hola", 0), line(2, "Hi", 1))
        val mine = FaceToFace.entries(FaceToFaceHalf.OWNER, lines, half, translate)
        assertEquals("T(Hola)", mine[0].text); assertEquals("Hola", mine[0].said); assertTrue(mine[0].isTranslated)
        assertEquals("Hi", mine[1].text); assertNull(mine[1].said)
        val theirs = FaceToFace.entries(FaceToFaceHalf.PARTNER, lines, half, translate)
        assertEquals("Hola", theirs[0].text); assertEquals("T(Hi)", theirs[1].text)
    }

    @Test fun wordsStillBeingSaidAndUnknownVoicesAndSoundsShowAsSaid() {
        val lines = listOf(line(1, "Hola que", 0, isFinal = false), line(2, "Bonjour", 7), line(3, "[Laughter]", null, isSound = true))
        val e = FaceToFace.entries(FaceToFaceHalf.OWNER, lines, half, translate)
        assertEquals(listOf("Hola que", "Bonjour", "[Laughter]"), e.map { it.text })
        assertTrue(e.none { it.isTranslated })
        assertFalse(e[0].isFinal); assertTrue(e[2].isSound)
    }

    @Test fun aTranslationNotArrivedYetShowsAsSaidAndBlankLinesAreLeftOut() {
        val lines = listOf(line(1, "Hola", 0), line(2, "   ", 1), line(3, "", 0))
        val e = FaceToFace.entries(FaceToFaceHalf.OWNER, lines, half) { _, _ -> null }
        assertEquals(listOf("Hola"), e.map { it.text }); assertNull(e[0].said)
    }

    @Test fun aVeryLongCaptionIsKeptWhole() {
        val long = (1..5_000).joinToString(" ") { "palabra$it" }
        val e = FaceToFace.entries(FaceToFaceHalf.PARTNER, listOf(line(1, long, 0)), half, translate)
        assertEquals(long, e.single().text)
        val mine = FaceToFace.entries(FaceToFaceHalf.OWNER, listOf(line(1, long, 0)), half, translate)
        assertEquals(long, mine.single().said)
    }

    @Test fun eachTranslatorGetsOnlyItsHalfsLines() {
        val lines = listOf(line(1, "Hola", 0), line(2, "Hi", 1), line(3, "[Music]", null, isSound = true), line(4, "?", 9))
        assertEquals(listOf(1L), FaceToFace.linesSaidOn(FaceToFaceHalf.PARTNER, lines, half).map { it.id })
        assertEquals(listOf(2L), FaceToFace.linesSaidOn(FaceToFaceHalf.OWNER, lines, half).map { it.id })
    }
}

class FaceToFaceStatusTest {
    private val en = Lang.of("en-US"); private val es = Lang.of("es-ES")
    private fun words(h: FaceToFaceHalf, s: FaceToFaceSplit, st: CaptionState) = FaceToFaceStatus.of(h, s, st).words(h)

    @Test fun theSplitNeverSitsSilent() {
        val open = FaceToFaceSplit()
        assertEquals("Tap your language to start", words(FaceToFaceHalf.OWNER, open, CaptionState.Idle))
        val one = open.pick(en, FaceToFaceHalf.OWNER).split
        assertEquals("between the tap and the engine", "Starting…", words(FaceToFaceHalf.OWNER, one, CaptionState.Idle))
        assertEquals("Starting…", words(FaceToFaceHalf.OWNER, one, CaptionState.Preparing))
        assertEquals("Listening. Waiting for the other person to pick", words(FaceToFaceHalf.OWNER, one, CaptionState.Listening))
        assertEquals("Tap your language to start", words(FaceToFaceHalf.PARTNER, one, CaptionState.Listening))
        val both = one.pick(es, FaceToFaceHalf.PARTNER).split
        assertEquals("Listening", words(FaceToFaceHalf.PARTNER, both, CaptionState.Listening))
        assertEquals("Tap a language to switch", words(FaceToFaceHalf.OWNER, both.openList(FaceToFaceHalf.OWNER), CaptionState.Listening))
    }

    @Test fun pausedAndFailedTellOnlyHerToTapStart() {
        val paused = FaceToFaceSplit().pick(en, FaceToFaceHalf.OWNER).split.stoppedOnTheirOwn()
        assertEquals("Paused. Tap Start to carry on", words(FaceToFaceHalf.OWNER, paused, CaptionState.PausedQuiet(5)))
        assertEquals("Paused", words(FaceToFaceHalf.PARTNER, paused.pick(es, FaceToFaceHalf.PARTNER).split.stoppedOnTheirOwn(), CaptionState.Idle))
        val failed = CaptionState.Failed("The microphone stopped")
        assertEquals("The microphone stopped. Tap Start to try again", words(FaceToFaceHalf.OWNER, paused, failed))
        assertEquals("The microphone stopped", FaceToFaceStatus.Failed("The microphone stopped").words(FaceToFaceHalf.PARTNER))
    }
}

class SaidFoldTest {
    @Test fun aTapOpensAndAnotherFolds() {
        var f = SaidFold()
        f = f.tap(3); assertTrue(f.isOpen(3))
        f = f.tap(3); assertFalse(f.isOpen(3))
    }

    @Test fun aTapWhileSelectingChangesNothing() = assertFalse(SaidFold().tap(3, selecting = true).isOpen(3))

    @Test fun aNewConversationStartsFoldedThoughIdsAreReused() {
        val f = SaidFold().tap(1).tap(2).keepOnly(listOf(2L, 5L))
        assertEquals(setOf(2L), f.opened)
    }

    @Test fun tappingQuicklyManyTimesEndsWhereItShould() {
        var f = SaidFold()
        repeat(1_001) { f = f.tap(7) }
        assertTrue(f.isOpen(7))
    }
}

/**
 * The flow, through a stand-in for the engines that reports a stop the way the live controller does (at once, back into
 * the session), so the split's own stops can't be taken for captions stopping on their own.
 */
class FaceToFaceSessionTest {
    private val en = Lang.of("en-US"); private val es = Lang.of("es-ES"); private val fr = Lang.of("fr-FR")
    private val ready = FaceToFaceReadyLanguages(listOf(en, fr, es), listOf(en, fr, es)) { _, _ -> true }

    private class Fake : FaceToFaceSession.Engines {
        val captionLines = CaptionLines()
        var session: FaceToFaceSession? = null
        var running: FaceToFaceSplit.Captions? = null
        var oneWayRunning = false
        val started = mutableListOf<FaceToFaceSplit.Captions>()
        var stops = 0
        /** A start that never finishes (the owner's iPad, #245): stop must still leave. */
        var hangs = false
        override val lines get() = captionLines.lines
        override fun stop() {
            stops++
            val was = running != null || oneWayRunning
            running = null; oneWayRunning = false
            if (was) session?.captionsEnded()
        }
        override fun start(captions: FaceToFaceSplit.Captions) { started += captions; if (!hangs) running = captions }
        override fun remove(ids: Set<Long>) = captionLines.remove(ids)
        /** Captions stopping by themselves: the quiet stop or an error. */
        fun endOnTheirOwn() { running = null; session?.captionsEnded() }
    }

    private fun session(features: SealFeatures = SealFeatures.withTranslation): Pair<FaceToFaceSession, Fake> {
        val fake = Fake()
        val s = FaceToFaceSession(features, fake)
        fake.session = s
        return s to fake
    }

    @Test fun aBuildWithoutTranslationNeverOpensIt() {
        val (s, _) = session(SealFeatures.captionsOnly)
        assertFalse(s.open(ready)); assertFalse(s.isOpen); assertFalse(s.needsSetup)
    }

    @Test fun fewerThanTwoReadyOpensTheSetupAndOneWayCaptionsCarryOn() {
        val (s, fake) = session()
        fake.oneWayRunning = true
        assertFalse(s.open(FaceToFaceReadyLanguages.none))
        assertTrue(s.needsSetup); assertTrue(fake.oneWayRunning); assertFalse(s.isOpen)
    }

    @Test fun openingWhileListeningStopsOneWayCaptionsAndKeepsTheirLinesAsSaid() {
        val (s, fake) = session()
        fake.captionLines.addLine("Before the split", true, speaker = 0)
        fake.oneWayRunning = true
        assertTrue(s.open(ready))
        assertFalse(fake.oneWayRunning)
        assertFalse("the split's own stop of one-way captions isn't a pause", s.split.isPaused)
        assertTrue("nothing captions until a half picks", fake.started.isEmpty())
        assertNull(s.half(fake.lines[0]))
        assertFalse("a second tap does nothing", s.open(ready))
    }

    @Test fun theWholeFlowAsTwoPeopleTapIt() {
        val (s, fake) = session()
        s.open(ready)
        s.pick(en, FaceToFaceHalf.OWNER)
        assertEquals(listOf<FaceToFaceSplit.Captions>(FaceToFaceSplit.Captions.One(FaceToFaceHalf.OWNER, en)), fake.started)
        s.pick(es, FaceToFaceHalf.PARTNER)
        assertEquals(FaceToFaceSplit.Captions.Both(en, es), fake.running)
        assertFalse("restarting in both languages isn't a pause", s.split.isPaused)
        s.openList(FaceToFaceHalf.OWNER)
        s.pick(en, FaceToFaceHalf.OWNER)
        assertEquals("the same language again restarts nothing", 2, fake.started.size)
        fake.endOnTheirOwn()
        assertTrue(s.split.isPaused); assertEquals(FaceToFaceSplit.Control.START, s.split.control)
        s.perform(FaceToFaceSplit.Control.START)
        assertEquals(FaceToFaceSplit.Captions.Both(en, es), fake.running); assertFalse(s.split.isPaused)
        s.perform(FaceToFaceSplit.Control.STOP)
        assertFalse(s.isOpen); assertNull(fake.running)
    }

    @Test fun stopLeavesInEveryStateEvenWhenTheStartHangs() {
        for (step in 0..4) {
            val (s, fake) = session()
            fake.hangs = step == 4
            s.open(ready)
            if (step >= 1) s.pick(en, FaceToFaceHalf.OWNER)
            if (step >= 2) s.pick(es, FaceToFaceHalf.PARTNER)
            if (step == 3) fake.endOnTheirOwn()
            if (step == 3) assertEquals(FaceToFaceSplit.Control.START, s.split.control)
            s.perform(FaceToFaceSplit.Control.STOP)
            assertFalse("step $step", s.isOpen)
            assertNull("step $step", fake.running)
        }
    }

    @Test fun tappingLanguagesFastWhileListeningEndsInTheLastPick() {
        val (s, fake) = session()
        s.open(ready)
        s.pick(en, FaceToFaceHalf.OWNER)
        repeat(50) { i ->
            s.openList(FaceToFaceHalf.PARTNER)
            s.pick(if (i % 2 == 0) es else fr, FaceToFaceHalf.PARTNER)
        }
        assertEquals(FaceToFaceSplit.Captions.Both(en, fr), fake.running)
        assertEquals("one start per change, none lost or doubled", 51, fake.started.size)
        assertFalse(s.split.isPaused)
    }

    @Test fun pickingWhilePausedStartsAndStartWhileListeningDoesNothing() {
        val (s, fake) = session()
        s.open(ready)
        s.pick(en, FaceToFaceHalf.OWNER)
        s.perform(FaceToFaceSplit.Control.START)
        assertEquals("already captioning", 1, fake.started.size)
        fake.endOnTheirOwn()
        s.openList(FaceToFaceHalf.OWNER)
        s.pick(en, FaceToFaceHalf.OWNER)
        assertEquals("a tap while paused always starts", 2, fake.started.size)
        assertFalse(s.split.isPaused)
    }

    @Test fun theBackGestureLeavesTheSplitAndOnlyThen() {
        val (s, fake) = session()
        assertFalse("not open: back is the screen's own", s.back())
        s.open(ready)
        s.pick(en, FaceToFaceHalf.OWNER)
        assertTrue(s.back())
        assertFalse(s.isOpen); assertNull(fake.running)
        assertFalse(s.back())
    }

    @Test fun leavingKeepsExactlyTheLinesTheSplitShowed() {
        val (s, fake) = session()
        s.open(ready)
        s.pick(en, FaceToFaceHalf.OWNER); s.pick(es, FaceToFaceHalf.PARTNER)
        s.voices = SpeakerSides(mapOf(0 to FaceToFaceHalf.PARTNER))
        fake.captionLines.addLine("Hola, buenas tardes", true, speaker = 0, lane = FaceToFaceHalf.PARTNER)
        fake.captionLines.addLine("Hola, when as tar this", true, speaker = 0, lane = FaceToFaceHalf.OWNER)
        assertEquals(listOf("Hola, buenas tardes"), s.shownLines().map { it.text })
        s.leave()
        assertEquals(listOf("Hola, buenas tardes"), fake.lines.map { it.text })
    }

    @Test fun captionsEndedOutsideTheSplitChangeNothing() {
        val (s, _) = session()
        s.captionsEnded()
        assertFalse(s.isOpen); assertEquals(FaceToFaceSplit(), s.split)
        s.pick(en, FaceToFaceHalf.OWNER); s.openList(FaceToFaceHalf.OWNER); s.perform(FaceToFaceSplit.Control.START)
        assertEquals(FaceToFaceSplit(), s.split)
    }

    @Test fun reopeningAfterLeavingStartsFresh() {
        val (s, fake) = session()
        s.open(ready); s.pick(en, FaceToFaceHalf.OWNER); s.pick(es, FaceToFaceHalf.PARTNER)
        fake.captionLines.addLine("Hi", true, speaker = 1)
        s.leave()
        assertTrue(s.open(ready))
        assertTrue(s.split.showsList(FaceToFaceHalf.OWNER)); assertTrue(s.split.showsList(FaceToFaceHalf.PARTNER))
        assertNull("the earlier lines show as said", s.half(fake.lines[0]))
        assertNotNull(fake.lines.firstOrNull())
    }
}

/** Apple's pushOut line breaks (the iPad's lines), which Compose lacks: the split moves one word down. */
class LineBreaksTest {
    private fun lines(text: String, vararg breaks: Int): Pair<List<Int>, List<Int>> {
        val starts = listOf(0) + breaks.toList(); val ends = breaks.toList() + text.length
        return starts to ends
    }

    @Test fun aLoneLastWordTakesTheWordBeforeItWithIt() {
        val t = "Here, at the machine. It takes cards."
        val (s, e) = lines(t, t.indexOf("cards"))
        assertEquals(t.indexOf(" takes"), LineBreaks.pushOut(t, s, e))
    }

    @Test fun theTranslateMarkIsNotAWord() {
        val t = "Here, at the machine. It takes cards.  \uFFFC"
        val (s, e) = lines(t, t.indexOf("cards"))
        assertEquals(t.indexOf(" takes"), LineBreaks.pushOut(t, s, e) { it == '\uFFFC' })
        assertNull("counted as a word, it would hide the orphan", LineBreaks.pushOut(t, s, e))
    }

    @Test fun nothingMovesWhenItNeedNot() {
        val t = "Do I buy the ticket here or on the train?"
        assertNull("one line", LineBreaks.pushOut(t, listOf(0), listOf(t.length)))
        val (s, e) = lines(t, t.indexOf("the train"))
        assertNull("two words already", LineBreaks.pushOut(t, s, e))
        val one = "Supercalifragilistic expialidocious"
        val (s1, e1) = lines(one, one.indexOf("expi"))
        assertNull("the line before is one word: nothing to bring", LineBreaks.pushOut(one, s1, e1))
    }

    @Test fun badLayoutsAreIgnoredNotThrown() {
        assertNull(LineBreaks.pushOut("", emptyList(), emptyList()))
        assertNull(LineBreaks.pushOut("a b", listOf(0, 2), listOf(2)))
        assertEquals(1, LineBreaks.pushOut("a b c", listOf(0, 4, 99), listOf(4, 99, 120)) ?: 1)
    }
}
