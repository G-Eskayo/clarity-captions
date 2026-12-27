package com.gileskayo.seal.packs

import com.gileskayo.seal.model.CaptionLanguageList
import com.gileskayo.seal.model.CaptionLanguageSwitch
import com.gileskayo.seal.model.CaptionLanguageSwitch.Phase
import com.gileskayo.seal.model.Lang
import com.gileskayo.seal.model.LanguageWords
import com.gileskayo.seal.ui.detail
import com.gileskayo.seal.ui.orderedRows
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.text.Collator
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Choosing a caption language on Android (#440): a pack that's here switches at once, one that isn't downloads with
 *  real progress, and nothing a slow, failed or superseded download does can leave the wrong language on. */
class LanguageChooserTest {
    private val english = PackSpec("speech_en", "English", 100, Delivery.INSTALL_TIME)
    private val hebrew = PackSpec("speech_he", "Hebrew", 100, Delivery.ON_DEMAND)
    private val greek = PackSpec("speech_el", "Greek", 100, Delivery.ON_DEMAND)
    private val packs = LanguagePacks(listOf(english to listOf(Lang.of("en-US"), Lang.of("de-DE")),
        hebrew to listOf(Lang.of("he-IL")), greek to listOf(Lang.of("el-GR"))))

    /** A Play whose downloads the test drives by hand: each install waits for [release] and then does what it's told. */
    private inner class Rig {
        val here = mutableSetOf(english.id)
        val seen = mutableListOf<CaptionLanguageSwitch>()
        val queue = mutableListOf<Runnable>()
        val outcomes = mutableMapOf<String, () -> Unit>()
        val progressFor = mutableMapOf<String, (Double) -> Unit>()
        val stops = mutableMapOf<String, StopSignal>()
        val chooser = LanguageChooser(Lang.of("en-US"), packs, isReady = { it.id in here },
            install = { p, progress, stop -> progressFor[p.id] = progress; stops[p.id] = stop; outcomes.remove(p.id)?.invoke(); if (stop.stopped) throw stop.reason!! },
            background = { queue += it }, onChange = { seen += it })
        fun run() { val q = queue.toList(); queue.clear(); q.forEach { it.run() } }
        val now: CaptionLanguageSwitch get() = chooser.switch
    }

    @Test fun aLanguageWhosePackIsHereSwitchesAtOnceWithNoDownload() {
        val r = Rig()
        r.chooser.choose(Lang.of("de-DE"))
        assertEquals("de-DE", r.now.current.tag); assertEquals(Phase.Ready, r.now.phase)
        assertTrue(r.queue.isEmpty())
    }

    @Test fun aLanguageWhosePackIsntHereDownloadsThenSwitches() {
        val r = Rig()
        r.outcomes[hebrew.id] = { r.progressFor.getValue(hebrew.id)(0.4); r.progressFor.getValue(hebrew.id)(0.2) }
        r.chooser.choose(Lang.of("he-IL"))
        assertEquals("en-US", r.now.current.tag)
        assertEquals(Phase.Downloading(Lang.of("he-IL"), 0.0), r.now.phase)
        r.run()
        assertEquals("he-IL", r.now.current.tag); assertEquals(Phase.Ready, r.now.phase)
        // Captions stayed in English the whole time, and the bar never went back from 40%.
        val shown = r.seen.mapNotNull { (it.phase as? Phase.Downloading)?.progress }
        assertEquals(listOf(0.0, 0.4), shown)
        assertTrue(r.seen.dropLast(1).all { it.current.tag == "en-US" })
    }

    @Test fun aFailedDownloadSaysWhyKeepsTheOldLanguageAndTappingAgainRetries() {
        val r = Rig()
        r.outcomes[hebrew.id] = { throw PackError.Offline }
        r.chooser.choose(Lang.of("he-IL")); r.run()
        assertEquals("en-US", r.now.current.tag)
        assertEquals(Phase.Failed(Lang.of("he-IL"), DownloadProblem.Offline), r.now.phase)
        r.chooser.choose(Lang.of("he-IL")); r.run()
        assertEquals("he-IL", r.now.current.tag)
    }

    @Test fun anythingElseThrownIsAFailureNotACrash() {
        val r = Rig()
        r.outcomes[hebrew.id] = { throw IllegalStateException("Play went away") }
        r.chooser.choose(Lang.of("he-IL")); r.run()
        assertEquals(Phase.Failed(Lang.of("he-IL"), DownloadProblem.Failed), r.now.phase)
    }

    @Test fun choosingAnotherLanguageMidDownloadStopsTheFirstAndItsLateFinishIsIgnored() {
        val r = Rig()
        r.chooser.choose(Lang.of("he-IL"))
        val first = r.queue.removeAt(0)
        r.chooser.choose(Lang.of("el-GR"))
        first.run()   // Hebrew's download runs late, after the change of mind: it was stopped
        assertTrue(r.stops.getValue(hebrew.id).stopped)
        assertEquals(Phase.Downloading(Lang.of("el-GR"), 0.0), r.now.phase)
        r.run()
        assertEquals("el-GR", r.now.current.tag)
    }

    @Test fun goingBackToTheCurrentLanguageCancelsTheDownloadQuietly() {
        val r = Rig()
        r.chooser.choose(Lang.of("he-IL"))
        r.chooser.choose(Lang.of("en-US"))
        r.run()
        assertEquals("en-US", r.now.current.tag); assertEquals(Phase.Ready, r.now.phase)
        assertFalse("a cancelled download is not a failure", r.seen.any { it.phase is Phase.Failed })
    }

    @Test fun aLanguageWithNoPackIsTakenAsHere() {
        val r = Rig()
        r.chooser.choose(Lang.of("ja-JP"))
        assertEquals("ja-JP", r.now.current.tag)
    }

    @Test fun realThreadsProgressFromTheDownloadThreadIsSafe() {
        val done = CountDownLatch(1)
        var last: CaptionLanguageSwitch? = null
        val c = LanguageChooser(Lang.of("en-US"), packs, isReady = { it == english },
            install = { _, progress, _ -> for (i in 1..1000) progress(i / 1000.0) },
            background = { Thread(it).start() }, onChange = { last = it; if (it.phase == Phase.Ready) done.countDown() })
        c.choose(Lang.of("el-GR"))
        assertTrue(done.await(5, TimeUnit.SECONDS))
        assertEquals("el-GR", last?.current?.tag)
    }

    // MARK: the list Android shows

    private val words = LanguageWords(Locale.US)

    @Test fun androidsListIsItsOwnPacksTwentyOneLanguagesNoneMissingNoneDoubled() {
        val l = LanguagePacks.parakeet
        assertEquals(21, l.size)
        assertEquals(l.size, l.map { it.tag }.toSet().size)
        // Exactly the iPhone's Parakeet languages (CaptionEngineRouting.parakeetLanguages) plus nothing else.
        assertEquals(setOf("en", "es", "fr", "de", "it", "pt", "ru", "uk", "pl", "nl", "sk", "ro", "fi", "cs", "sv", "hu", "hr", "da", "sr"),
            l.map { it.language }.toSet())
        val rows = CaptionLanguageList.rows(l, l, Lang.of("en-US"), "US")
        assertEquals("one row each: two English, two Portuguese", 21, rows.size)
        for (lang in l) assertEquals(english, LanguagePacks.of(english).packFor(lang))
        assertNull(LanguagePacks.of(english).packFor(Lang.of("he-IL")))
    }

    @Test fun theChosenLanguageStaysFirstTheRestReadAlphabetically() {
        val l = LanguagePacks.parakeet
        val rows = orderedRows(CaptionLanguageList.rows(l, l, Lang.of("sr-RS"), "US"), words, Collator.getInstance(Locale.US))
        assertEquals("sr-RS", rows.first().id)
        val names = rows.drop(1).map { words.captionName(it.lang) }
        assertEquals(names.sortedWith(Collator.getInstance(Locale.US)), names)
        assertEquals("Croatian", names.first())
    }

    @Test fun eachRowSaysItsOwnNameThenWhatChoosingItMeansLeftToRightEvenForHebrew() {
        fun row(id: String, onDevice: Boolean = true, supported: Boolean = true) =
            CaptionLanguageList.Row(Lang.of(id), false, onDevice, supported)
        assertEquals("\u200Eעברית · Downloads once", detail(row("he-IL", onDevice = false), words))
        assertEquals("\u200Eсрпски · On this phone · early: more mistakes", detail(row("sr-RS"), words))
        assertEquals("\u200Ecolor, organize · Not on this phone any more", detail(row("en-US", supported = false), words))
        assertEquals("\u200EDeutsch · On this tablet", detail(row("de-DE"), LanguageWords(Locale.US, "tablet")))
        assertTrue(detail(row("he-IL"), words).startsWith("\u200E"))
    }

}
