package com.gileskayo.seal.model

import com.gileskayo.seal.labels.ScriptedSpeakers
import com.gileskayo.seal.measure.CaptionWord
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.random.Random

/**
 * #438, "how we'll try to break it": the live speaker labels and sound labels on the lines, as the caption loop and the
 * engines feed them. Overlapping speakers, a speaker returning after a long silence, music, a TV in the background, one
 * speaker for 30 minutes, label churn; and the iPhone's sound timing cases (SoundLabelTimingTests.swift).
 */
class LiveLabelLinesTest {
    private var segs = ArrayList<SpeakerSegment>()
    private fun lines() = CaptionLines().also { c -> c.labeler = LineLabeler({ segs.toList() }) }

    private fun words(text: String, from: Double, to: Double): List<CaptionWord> {
        val w = text.split(' ')
        val step = (to - from) / w.size
        return w.mapIndexed { i, t -> CaptionWord(t, from + i * step, from + (i + 1) * step) }
    }
    private fun ms(s: Double) = (s * 1000).toLong()
    private fun CaptionLines.settle(text: String, from: Double, to: Double) = apply(words(text, from, to), emptyList(), ms(to))
    private fun CaptionLines.hear(text: String, from: Double, to: Double) = apply(emptyList(), words(text, from, to), ms(to))
    private val CaptionLines.shown get() = lines.map { l -> (if (l.isSound) "" else "${l.speaker?.let { "S${it + 1}" } ?: "?"}: ") + l.text }
    private fun CaptionLines.allWords() = lines.filter { !it.isSound }.flatMap { it.text.split(' ') }

    @Test fun twoPeopleTakingTurnsGetTwoLinesAndTheirOwnNumbers() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 2.0); segs += SpeakerSegment(1, 2.5, 4.5)
        c.settle("Is it on?", 0.0, 2.0)
        c.settle("Yes it works.", 2.5, 4.5)   // only half a second later: no pause, but someone else
        assertEquals(listOf("S1: Is it on?", "S2: Yes it works."), c.shown)
    }

    @Test fun withoutASpeakerEngineNothingIsLabelledAndNothingSplits() {
        val c = CaptionLines()
        c.settle("Is it on?", 0.0, 2.0); c.settle("Yes it works.", 2.5, 4.5)
        assertEquals(listOf("?: Is it on? Yes it works."), c.shown)
        assertEquals(SpeakerLabelState.None, SpeakerLabelState.of(c.lines[0], available = false))
    }

    @Test fun wordsTheDiarizerHasntReachedArePendingThenLabelled() {
        val c = lines()
        c.hear("Good morning everyone", 0.0, 1.5)
        assertNull(c.lines.single().speaker)
        assertEquals(SpeakerLabelState.Pending, SpeakerLabelState.of(c.lines.single(), true))
        segs += SpeakerSegment(2, 0.0, 1.5)
        c.refreshSpeakers()
        assertEquals(listOf("S1: Good morning everyone"), c.shown)
    }

    @Test fun aLineTheDiarizerNeverReachedIsSpeakerUnknown() {
        val c = lines()
        c.settle("Hello", 0.0, 0.5)
        c.settle("Again", 5.0, 5.5)
        assertEquals(SpeakerLabelState.Unknown, SpeakerLabelState.of(c.lines[0], true))
    }

    /** Overlap: B talks over the end of A's sentence. A's words stay A's, B's go to B's line, nothing twice or lost. */
    @Test fun overlappingSpeakersSplitWhereTheSecondBeganAndLoseNothing() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 4.0)
        c.settle("I was going to say that we", 0.0, 3.5)
        c.hear("should leave now", 3.5, 4.0)
        segs += SpeakerSegment(1, 3.4, 6.5)
        c.settle("should leave now", 3.5, 4.0)
        c.hear("wait wait I need my coat", 4.1, 6.5)
        c.settle("wait wait I need my coat", 4.1, 6.5)
        c.breakLine()
        assertEquals("I was going to say that we should leave now wait wait I need my coat".split(' '), c.allWords())
        assertEquals("S1", c.shown.first().substringBefore(':'))
        assertTrue(c.shown.toString(), c.shown.last().startsWith("S2: ") && c.shown.last().endsWith("I need my coat"))
        assertEquals(2, c.labeler!!.speakersShown)
    }

    @Test fun aSpeakerReturningAfterAMinuteOfSilenceKeepsTheirNumber() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 3.0); segs += SpeakerSegment(1, 3.5, 6.0)
        c.settle("First the plan.", 0.0, 3.0); c.settle("Sounds good.", 3.5, 6.0)
        segs += SpeakerSegment(0, 70.0, 73.0)
        c.settle("Sorry I'm back.", 70.0, 73.0)
        c.breakLine()
        assertEquals(listOf("S1: First the plan.", "S2: Sounds good.", "S1: Sorry I'm back."), c.shown)
    }

    /** One person for 30 minutes, with the diarizer's blips (under 0.25 s) and short pitch changes (0.7 s) in another
     *  slot: always Speaker 1, never a second person, and every word once. */
    @Test fun oneSpeakerForThirtyMinutesIsAlwaysSpeakerOne() {
        val c = lines()
        val rng = Random(438)
        var t = 0.0
        var n = 0
        while (t < 1800) {
            val len = 2.0 + rng.nextDouble() * 6
            segs += SpeakerSegment(0, t, t + len)
            if (rng.nextInt(4) == 0) segs += SpeakerSegment(1, t + len / 2, t + len / 2 + rng.nextDouble() * 0.24)
            if (rng.nextInt(10) == 0) segs += SpeakerSegment(3, t + 0.5, t + 1.2)   // a 0.7 s pitch change mid-sentence
            val ws = (0 until (len * 2.5).toInt()).map { "w${n++}" }
            val step = len / ws.size
            for ((i, w) in ws.withIndex()) {
                c.apply(listOf(CaptionWord(w, t + i * step, t + (i + 1) * step)), emptyList(), ms(t + (i + 1) * step))
            }
            t += len + 0.3 + rng.nextDouble() * 2.5
        }
        c.breakLine()
        val speakers = c.lines.map { it.speaker }.toSet()
        assertEquals(setOf<Int?>(0), speakers)
        assertEquals(1, c.labeler!!.speakersShown)
        assertEquals((0 until n).map { "w$it" }, c.allWords())
    }

    /** Label churn: the diarizer's tentative tail flips between two slots every update for the line being spoken.
     *  The line's label may change once at most, never back and forth. */
    @Test fun aFlickeringTentativeTailDoesNotMakeTheLabelFlicker() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 10.0); segs += SpeakerSegment(1, 10.5, 20.0)
        c.settle("first person talks a while", 0.0, 10.0); c.settle("second person replies", 10.5, 20.0)
        c.breakLine()
        val firm = ArrayList(segs)
        val shownLabels = ArrayList<Int?>()
        var t = 21.0
        for (k in 0 until 40) {
            segs = ArrayList(firm + SpeakerSegment(0, 21.0, 21.0 + 0.3 * (k + 1) - 0.25) +
                SpeakerSegment(if (k % 2 == 0) 1 else 0, 21.0 + 0.3 * (k + 1) - 0.25, 21.0 + 0.3 * (k + 1)))
            c.hear((0..k).joinToString(" ") { "x$it" }, 21.0, 21.0 + 0.3 * (k + 1))
            shownLabels += c.lines.last().speaker
            t += 0.3
        }
        val changes = shownLabels.zipWithNext().count { (a, b) -> a != b }
        assertTrue("labels: $shownLabels", changes <= 1)
        assertEquals(0, shownLabels.last())
    }

    /**
     * Someone joins in over the end of a sentence while its speaker is still heard (the golden AMI minute at 22 s, "It
     * doesn't look quite like what I want it to be."): the iPhone keeps that result whole under its speaker, and so does
     * this; the line is not cut in two.
     */
    @Test fun anotherVoiceOverTheEndOfASentenceIsOverlapNotATurn() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 2.1); segs += SpeakerSegment(1, 1.9, 3.6); segs += SpeakerSegment(0, 2.6, 3.3)
        c.settle("It doesn't look quite like what I", 0.0, 2.0)
        c.settle("want it to be.", 2.4, 3.5)
        c.breakLine()
        assertEquals(listOf("S1: It doesn't look quite like what I want it to be."), c.shown)
    }

    /** A one-word reply after a breath is its own line, as a new result is on the iPhone. */
    @Test fun aShortReplyAfterABreathIsItsOwnLine() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 1.5); segs += SpeakerSegment(1, 1.9, 2.3)
        c.settle("Are you coming?", 0.0, 1.5); c.settle("Yes.", 1.9, 2.3)
        c.breakLine()
        assertEquals(listOf("S1: Are you coming?", "S2: Yes."), c.shown)
    }

    /** "Mm-hm" over someone's sentence (the diarizer hears both): no split, no new line, no lost words. */
    @Test fun aBackchannelOverSomeonesSentenceDoesNotSplitIt() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 6.0); segs += SpeakerSegment(1, 2.0, 2.4)
        c.settle("so the plan is mm-hm that we leave at noon", 0.0, 6.0)
        c.breakLine()
        assertEquals(listOf("S1: so the plan is mm-hm that we leave at noon"), c.shown)
    }

    /** Words that settle before the diarizer has reached them don't count as anyone's turn. */
    @Test fun wordsTheDiarizerHasntReachedNeverSplitALine() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 2.0)
        c.settle("one two three four", 0.0, 2.0)
        c.settle("five six seven eight", 2.1, 4.5)   // no segment yet
        assertEquals(listOf("S1: one two three four five six seven eight"), c.shown)
        segs += SpeakerSegment(0, 2.1, 4.5)
        c.refreshSpeakers(); c.breakLine()
        assertEquals(listOf("S1: one two three four five six seven eight"), c.shown)
    }

    /** Rapid back and forth with half-second gaps: every turn its own line, in order. */
    @Test fun rapidTurnsAreEachTheirOwnLine() {
        val c = lines()
        var t = 0.0
        for (i in 0 until 10) {
            segs += SpeakerSegment(i % 2, t, t + 1.5)
            c.settle("turn$i a b c", t, t + 1.5)
            t += 2.0
        }
        c.breakLine()
        assertEquals((0 until 10).map { "S${it % 2 + 1}: turn$it a b c" }, c.shown)
    }

    /** A four-person meeting through the real golden recording's segments (fixtures/golden, the iPhone engine's): every
     *  line gets the speaker who holds most of it, nobody gets a fifth number, no word is lost. */
    @Test fun theGoldenMeetingLabelsEveryLineWithAtMostFourPeople() {
        val golden = File("../../fixtures/golden/speakers/speakers-ami-overlap.json").readText()
        val all = ScriptedSpeakers.fromGolden(golden, loopSeconds = 60.0).let { e -> e.feed(ShortArray(16_000 * 62)); e.segments() }
        // Words every 0.3 s wherever anyone is talking, fed as the audio arrives (the engine lags by its latency).
        val fresh = ScriptedSpeakers.fromGolden(golden, loopSeconds = 60.0)
        val d = CaptionLines().also { it.labeler = LineLabeler(fresh) }
        var n = 0; var t = 0.0
        while (t < 60) {
            fresh.feed(ShortArray(4800))
            if (all.any { it.start <= t && t < it.end }) d.apply(listOf(CaptionWord("w${n++}", t, t + 0.25)), emptyList(), ms(t))
            else d.refreshSpeakers()
            t += 0.3
        }
        d.breakLine()
        assertTrue(n > 100)
        assertEquals((0 until n).map { "w$it" }, d.allWords())
        val shown = d.lines.mapNotNull { it.speaker }.toSet()
        assertTrue("$shown", shown.size in 2..4)
        assertTrue("almost every line labelled: ${d.lines.count { it.speaker == null }} of ${d.lines.size}",
            d.lines.count { it.speaker == null } <= 1)
    }

    // Scripted engine (debug runs): segments show as the audio passes them, and loop with the fixture.

    @Test fun theScriptedEngineRevealsSegmentsAsTheAudioArrivesAndLoops() {
        val e = ScriptedSpeakers(listOf(SpeakerSegment(0, 0.0, 2.0), SpeakerSegment(1, 3.0, 5.0)), loopSeconds = 6.0, latencySeconds = 1.0)
        assertEquals(emptyList<SpeakerSegment>(), e.segments())
        e.feed(ShortArray(16_000 * 2))
        assertEquals(listOf(SpeakerSegment(0, 0.0, 1.0)), e.segments())
        e.feed(ShortArray(16_000 * 3))
        assertEquals(listOf(SpeakerSegment(0, 0.0, 2.0), SpeakerSegment(1, 3.0, 4.0)), e.segments())
        e.feed(ShortArray(16_000 * 4))   // 9 s fed, 8 s known: the second loop has begun
        assertEquals(listOf(SpeakerSegment(0, 0.0, 2.0), SpeakerSegment(1, 3.0, 5.0), SpeakerSegment(0, 6.0, 8.0)), e.segments())
    }

    @Test fun theGoldenFileReadsAsTheIphoneEnginesSegments() {
        val j = org.json.JSONObject(File("../../fixtures/golden/speakers/speakers-ami-silence.json").readText())
        val lead = j.getJSONObject("input").getDouble("leading_silence_s")
        assertEquals(4.0, lead, 0.0)
        val e = ScriptedSpeakers.fromGolden(j.toString(), loopSeconds = 60.0, build = "fp16")
        e.feed(ShortArray(16_000 * 61))   // one pass of the minute, plus the engine's latency
        val s = e.segments()
        assertTrue(s.isNotEmpty())
        assertTrue(s.toString(), s.all { it.start >= 0 && it.end > it.start && it.end <= 60.0 })
        assertTrue(s.map { it.speaker }.toSet().size >= 3)
        // The silence the case adds before the audio is gone: the first segment starts where the first person does.
        val raw = j.getJSONObject("expected").getJSONObject("fp16").getJSONArray("segments").getJSONArray(0)
        assertEquals(raw.getInt(1) * 0.08 - lead, s.first().start, 1e-9)
    }

    // Sounds on the lines (SoundLabelTimingTests.swift: a sound never cuts a sentence, and is never lost).

    private val noLabels get() = CaptionLines()

    @Test fun inAQuietRoomASoundShowsAtOnce() {
        val c = noLabels
        c.hearSound(SoundLabelKind.DOORBELL, ms(1.0))
        assertEquals(listOf("[Doorbell]"), c.lines.map { it.text })
        assertEquals(SoundLabelKind.DOORBELL, c.lines.single().sound)
        assertTrue(c.lines.single().isSound)
    }

    @Test fun midSentenceItWaitsAndTheSentenceStaysWhole() {
        val c = noLabels
        c.hear("Did you want more", 0.0, 2.0)
        c.hearSound(SoundLabelKind.DOG_BARKING, ms(2.1))
        assertTrue(c.hasWaitingSounds)
        assertEquals(listOf("Did you want more"), c.lines.map { it.text })
        c.settle("Did you want more coffee?", 0.0, 3.0)
        c.settleSounds(ms(3.5))
        assertEquals(listOf("Did you want more coffee?"), c.lines.map { it.text })
        c.settleSounds(ms(5.1))
        assertEquals(listOf("Did you want more coffee?", "[Dog barking]"), c.lines.map { it.text })
        assertFalse(c.hasWaitingSounds)
    }

    @Test fun itGoesBetweenTwoSpeakers() {
        val c = lines()
        segs += SpeakerSegment(0, 0.0, 2.0); segs += SpeakerSegment(1, 2.3, 4.0)
        c.settle("Are you all right for now?", 0.0, 2.0)
        c.hearSound(SoundLabelKind.DOG_BARKING, ms(2.1))
        c.settle("Who's at the door?", 2.3, 4.0)
        assertEquals(listOf("S1: Are you all right for now?", "[Dog barking]", "S2: Who's at the door?"), c.shown)
    }

    @Test fun itGoesAtAPauseInOneVoice() {
        val c = noLabels
        c.settle("First thing.", 0.0, 2.0)
        c.hearSound(SoundLabelKind.LAUGHTER, ms(2.5))
        c.settle("Second thing", 3.5, 5.0)
        assertEquals(listOf("First thing.", "[Laughter]", "Second thing"), c.lines.map { it.text })
    }

    @Test fun afterFiveSecondsTheEndOfASentenceIsEnough() {
        val c = noLabels
        c.settle("I went to the shop.", 0.0, 2.0)
        c.hearSound(SoundLabelKind.MUSIC, ms(2.1))
        c.hear("Then I", 2.2, 3.0)
        c.settleSounds(ms(4.0))
        assertEquals(listOf("I went to the shop. Then I"), c.lines.map { it.text })
        c.settle("Then I came home.", 2.2, 7.0)
        c.settleSounds(ms(7.2))
        assertEquals(listOf("I went to the shop. Then I came home.", "[Music]"), c.lines.map { it.text })
    }

    @Test fun aTitleOrInitialIsNotTheEndOfASentence() {
        val c = noLabels
        c.settle("I saw Dr.", 0.0, 2.0)
        c.hearSound(SoundLabelKind.KNOCK, ms(2.0))
        c.hear("Smith and he", 2.0, 7.5)
        c.settleSounds(ms(7.5))
        assertEquals(listOf("I saw Dr. Smith and he"), c.lines.map { it.text })
    }

    /** Someone who never pauses can't hide a doorbell past 10 s, and no word is said twice or lost. */
    @Test fun aTalkerWhoNeverPausesCantHideItPastTheCap() {
        val c = noLabels
        c.settle("and then we went", 0.0, 1.0)
        c.hearSound(SoundLabelKind.DOORBELL, ms(1.0))
        for (i in 1 until 24) { c.settle("and on", i * 0.5, i * 0.5 + 0.5); c.settleSounds(ms(i * 0.5 + 0.5)) }
        assertEquals(1, c.lines.count { it.isSound })
        assertFalse(c.hasWaitingSounds)
        assertEquals(("and then we went" + " and on".repeat(23)).split(' '), c.allWords())
    }

    @Test fun atTheCapWordsStillBeingHeardMoveBelowAndAreNeverSaidTwice() {
        val c = noLabels
        c.hear("One long sentence with", 0.0, 1.0)
        c.hearSound(SoundLabelKind.DOORBELL, ms(1.0))
        c.hear("One long sentence with no end", 0.0, 12.0)
        c.settleSounds(ms(12.0))
        assertEquals(listOf("[Doorbell]", "One long sentence with no end"), c.lines.map { it.text })
        c.settle("One long sentence with no end at all.", 0.0, 13.0)
        assertEquals(listOf("[Doorbell]", "One long sentence with no end at all."), c.lines.map { it.text })
    }

    @Test fun stopNewAndSaveNeverLoseItAndResumingReleasesItFirst() {
        val c = noLabels
        c.settle("Bye", 0.0, 1.0)
        c.hearSound(SoundLabelKind.KNOCK, ms(1.1))
        c.breakLine()
        c.breakLine()
        c.settle("Hello again", 0.0, 1.0)
        assertEquals(listOf("Bye", "[Knocking]", "Hello again"), c.lines.map { it.text })
    }

    @Test fun aStopWaitsTooAndStaysBehindItsStart() {
        val c = noLabels
        c.hear("Listen to me for a moment", 0.0, 1.0)
        c.hearSound(SoundLabelKind.MUSIC, ms(1.0)); c.hearSound(SoundLabelKind.MUSIC_STOPS, ms(2.0)); c.hearSound(SoundLabelKind.KNOCK, ms(2.5))
        c.settleSounds(ms(2.6))
        assertEquals(listOf("Listen to me for a moment"), c.lines.map { it.text })
        c.settle("Listen to me for a moment.", 0.0, 3.0)
        c.settleSounds(ms(5.1))
        assertEquals(listOf("Listen to me for a moment.", "[Music]", "[Music stops]", "[Knocking]"), c.lines.map { it.text })
    }

    @Test fun aClockSetBackDoesNotHoldASoundForever() {
        val c = noLabels
        c.settle("talking", 0.0, 100.0)
        c.hearSound(SoundLabelKind.KNOCK, ms(100.0))
        c.settleSounds(ms(5.0)); c.settleSounds(ms(16.0))
        assertEquals(listOf("talking", "[Knocking]"), c.lines.map { it.text })
    }

    /** Music under a whole conversation, a TV in the background: the words never wait for sounds, every word once,
     *  every sound once and in order, whatever the order things arrive in. */
    @Test fun randomSessionsLoseAndRepeatNothing() {
        val rng = Random(394)
        repeat(300) {
            segs = ArrayList()
            val c = if (rng.nextBoolean()) lines() else CaptionLines()
            var clock = 0.0; var n = 0
            val spoken = ArrayList<String>(); val heard = ArrayList<SoundLabelKind>()
            fun hear() { val k = SoundLabelKind.entries.random(rng); heard += k; c.hearSound(k, ms(clock)) }
            repeat(30) {
                when (rng.nextInt(4)) {
                    0 -> hear()
                    1 -> { clock += rng.nextDouble() * 3; c.settleSounds(ms(clock)) }
                    else -> {
                        val start = clock
                        val ws = (0 until rng.nextInt(1, 5)).map { i -> "w${n + i}" + if (rng.nextBoolean()) "." else "" }
                        n += ws.size
                        val who = rng.nextInt(3)
                        for (k in 1..ws.size) {
                            val from = clock
                            clock += 0.2 + rng.nextDouble() * 3.8
                            segs += SpeakerSegment(who, from, clock)
                            c.apply(listOf(CaptionWord(ws[k - 1], from, clock)), emptyList(), ms(clock))
                            if (rng.nextBoolean()) c.settleSounds(ms(clock))
                            if (rng.nextInt(4) == 0) hear()
                        }
                        spoken += ws
                        check(start <= clock)
                    }
                }
            }
            c.releaseSounds()
            c.breakLine()
            assertEquals(spoken, c.allWords())
            assertEquals(heard, c.lines.mapNotNull { it.sound })
            assertEquals(c.lines.size, c.lines.map { it.id }.toSet().size)
        }
    }

    /** The sounds demo (-ClarityDemoSounds), through the real paths: the iPhone's lines, in its order. */
    @Test fun theSoundsDemoDrawsTheIphonesLines() {
        val c = CaptionLines()
        com.gileskayo.seal.Demo.sounds(c)
        assertEquals(listOf("[Music]", "S1: Oh, I love this one.", "S2: We danced to it at your wedding.",
            "S1: Did you want more coffee, or are you all right for now?", "[Doorbell]", "S2: I'm fine. Who's at the door?",
            "[Music stops]", "S1: I'll go and see"), c.shown)
        assertEquals(listOf(true, true, true, true, true, true, true, false), c.lines.map { it.isFinal })
    }
}
