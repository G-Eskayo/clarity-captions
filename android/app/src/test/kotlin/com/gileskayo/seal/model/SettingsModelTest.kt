package com.gileskayo.seal.model

import com.gileskayo.seal.packs.DownloadProblem
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

/** Settings' model (#440): saved choices that survive anything, sizes that stop at the ends, the quiet clock, the
 *  language switch and the words. Each test tries to break one promise the iPhone makes. */
class SettingsModelTest {
    private class Memory : KeyValues {
        val map = mutableMapOf<String, Any?>()
        override fun string(key: String) = map[key] as? String
        override fun int(key: String) = map[key] as? Int
        override fun put(key: String, value: String?) { if (value == null) map.remove(key) else map[key] = value }
        override fun put(key: String, value: Int) { map[key] = value }
    }

    // MARK: saved settings

    @Test fun aNewInstallStartsOnPaperOpenDyslexicMediumFiveMinutesFollowingThePhone() {
        val s = SettingsStore(Memory())
        assertEquals(CaptionStyle(Look.named("paper"), CaptionTextSize.MEDIUM, CaptionFont.OPEN_DYSLEXIC), s.style)
        assertEquals(IdleStopSetting.FIVE, s.idleStop)
        assertNull(s.captionLanguage)
        assertEquals(SerbianScript.CYRILLIC, s.serbianScript)
    }

    @Test fun everyChoiceComesBackAfterARestart() {
        val kv = Memory()
        SettingsStore(kv).apply {
            style = CaptionStyle(Look.named("harbor"), CaptionTextSize.LARGEST, CaptionFont.TYPEWRITER)
            idleStop = IdleStopSetting.NEVER; captionLanguage = Lang.of("sr-RS"); serbianScript = SerbianScript.LATIN
        }
        val again = SettingsStore(kv)
        assertEquals(CaptionStyle(Look.named("harbor"), CaptionTextSize.LARGEST, CaptionFont.TYPEWRITER), again.style)
        assertEquals(IdleStopSetting.NEVER, again.idleStop)
        assertEquals("sr-RS", again.captionLanguage?.tag)
        assertEquals(SerbianScript.LATIN, again.serbianScript)
    }

    @Test fun garbageSavedByAnotherBuildFallsBackOneSettingAtATime() {
        val kv = Memory()
        kv.map += mapOf(SettingsStore.LOOK to "midnight", SettingsStore.SIZE to 99, SettingsStore.FONT to "comicSans",
            SettingsStore.IDLE to "forever", SettingsStore.CAPTION to "123", SettingsStore.SERBIAN to "greek")
        val s = SettingsStore(kv)
        assertEquals(CaptionStyle(), s.style)
        assertEquals(IdleStopSetting.FIVE, s.idleStop)
        assertNull("a tag with no language is no choice", s.captionLanguage)
        assertEquals(SerbianScript.CYRILLIC, s.serbianScript)
        // One bad value never resets the good ones beside it.
        kv.map[SettingsStore.LOOK] = "night"; kv.map[SettingsStore.FONT] = "unknown"
        assertEquals("night", s.style.look.id)
        assertEquals(CaptionFont.OPEN_DYSLEXIC, s.style.font)
        kv.map[SettingsStore.CAPTION] = ""
        assertNull(s.captionLanguage)
        kv.map[SettingsStore.CAPTION] = "en_GB"
        assertEquals("en-GB", s.captionLanguage?.tag)
    }

    @Test fun clearingTheLanguageFollowsThePhoneAgain() {
        val s = SettingsStore(Memory())
        s.captionLanguage = Lang.of("de-DE"); s.captionLanguage = null
        assertNull(s.captionLanguage)
    }

    // MARK: look, size, lettering

    @Test fun aThemeChangesTheColoursOnly() {
        val s = CaptionStyle(Look.named("paper"), CaptionTextSize.SMALL, CaptionFont.SERIF).applying(Look.named("harbor"))
        assertEquals(CaptionStyle(Look.named("harbor"), CaptionTextSize.SMALL, CaptionFont.SERIF), s)
    }

    @Test fun textSizeStopsAtBothEndsAndMatchesTheIPhonesPoints() {
        assertEquals(CaptionTextSize.SMALLEST, CaptionTextSize.SMALLEST.smaller())
        assertEquals(CaptionTextSize.LARGEST, CaptionTextSize.LARGEST.larger())
        var s = CaptionTextSize.MEDIUM
        repeat(10) { s = s.larger() }
        assertEquals(CaptionTextSize.LARGEST, s)
        repeat(10) { s = s.smaller() }
        assertEquals(CaptionTextSize.SMALLEST, s)
        // CaptionTextSize.pointSize at .large: 28 × 0.75 / 0.875 / 1 / 1.15 / 1.35.
        assertEquals(listOf(21.0, 24.5, 28.0, 32.2, 37.8), CaptionTextSize.entries.map { Math.round(it.sp * 10) / 10.0 })
    }

    @Test fun sixLetteringsInTheIPhonesOrderOpenDyslexicFirst() {
        assertEquals(listOf("OpenDyslexic", "Atkinson Hyperlegible", "Standard", "Rounded", "Serif", "Typewriter"), CaptionFont.entries.map { it.label })
        assertEquals(CaptionFont.OPEN_DYSLEXIC, CaptionFont.standard)
    }

    @Test fun theMissingLettersLineIsTheIPhonesWords() {
        assertEquals("OpenDyslexic has no Cyrillic letters, so these captions use Standard.", CaptionFont.OPEN_DYSLEXIC.missingLettersNote(CaptionAlphabet.Cyrillic))
        assertEquals("Atkinson Hyperlegible is missing some Vietnamese letters, so these captions use Standard.",
            CaptionFont.ATKINSON.missingLettersNote(CaptionAlphabet.Vietnamese))
        assertEquals("Atkinson Hyperlegible has no Hebrew letters, so these captions use Standard.", CaptionFont.ATKINSON.missingLettersNote(CaptionAlphabet.Hebrew))
        assertEquals("OpenDyslexic has no Chinese letters, so these captions use Standard.", CaptionFont.OPEN_DYSLEXIC.missingLettersNote(CaptionAlphabet.of(Lang.of("zh-TW"))))
        assertNull(CaptionFont.OPEN_DYSLEXIC.missingLettersNote(CaptionAlphabet.Greek))
        for (f in listOf(CaptionFont.STANDARD, CaptionFont.ROUNDED, CaptionFont.SERIF, CaptionFont.TYPEWRITER))
            assertNull(f.missingLettersNote(CaptionAlphabet.Hebrew))
    }

    @Test fun aLineStartingInAnotherAlphabetIsDrawnWholeInStandard() {
        assertEquals(CaptionFont.STANDARD, CaptionFont.OPEN_DYSLEXIC.drawn(CaptionAlphabet.Latin, "Привет, Anna"))
        assertEquals(CaptionFont.OPEN_DYSLEXIC, CaptionFont.OPEN_DYSLEXIC.drawn(CaptionAlphabet.Latin, "Anna, привет"))
        assertEquals(CaptionFont.OPEN_DYSLEXIC, CaptionFont.OPEN_DYSLEXIC.drawn(CaptionAlphabet.Latin, "  42 … "))
        assertEquals(CaptionFont.STANDARD, CaptionFont.ATKINSON.drawn(CaptionAlphabet.Latin, "\uD835\uDC00"))   // 𝐀 (mathematical bold, outside every block)
    }

    // MARK: the quiet clock (IdleStopClockTests)

    @Test fun stopsAfterTheChosenMinutesOfQuietNotBefore() {
        val c = IdleStopClock(IdleStopSetting.FIVE)
        c.begin(0)
        assertFalse(c.shouldStop(5 * 60_000L - 1))
        assertTrue(c.shouldStop(5 * 60_000L))
    }

    @Test fun speechRestartsTheStretchAndNeverStops() {
        val c = IdleStopClock(IdleStopSetting.FIVE)
        c.begin(0); c.recordSpeech(4 * 60_000L)
        assertFalse(c.shouldStop(8 * 60_000L))
        assertTrue(c.shouldStop(9 * 60_000L))
        val never = IdleStopClock(IdleStopSetting.NEVER).apply { begin(0) }
        assertFalse(never.shouldStop(Long.MAX_VALUE / 2))
    }

    @Test fun nothingStopsBeforeStartOrAfterEnd() {
        val c = IdleStopClock(IdleStopSetting.FIVE)
        c.recordSpeech(0)
        assertFalse(c.shouldStop(60 * 60_000L))
        c.begin(0); c.end()
        assertFalse(c.shouldStop(60 * 60_000L))
    }

    @Test fun changingTheSettingInSettingsRestartsTheStretch() {
        val c = IdleStopClock(IdleStopSetting.THIRTY)
        c.begin(0)
        c.change(IdleStopSetting.FIVE, 20 * 60_000L)   // 20 quiet minutes already: not stopped the moment she picks 5
        assertFalse(c.shouldStop(20 * 60_000L))
        assertTrue(c.shouldStop(25 * 60_000L))
        c.change(IdleStopSetting.FIVE, 40 * 60_000L)    // the same setting again changes nothing
        assertTrue(c.shouldStop(40 * 60_000L))
    }

    @Test fun aClockJumpingBackwardsOrTimeInTheBackgroundIsNotSilence() {
        val c = IdleStopClock(IdleStopSetting.FIVE)
        c.begin(10 * 60_000L)
        assertFalse(c.shouldStop(0))
        assertFalse(c.shouldStop(4 * 60_000L))
        assertTrue(c.shouldStop(5 * 60_000L))
        val r = IdleStopClock(IdleStopSetting.FIVE).apply { begin(0) }
        r.resumed(60 * 60_000L)
        assertFalse(r.shouldStop(61 * 60_000L))
    }

    @Test fun pausedQuietSaysWhyAndOffersStartAgain() {
        val s = CaptionState.PausedQuiet(15)
        assertEquals("Captions paused", StatusWords.headline(s, hasConversation = true))
        assertEquals("No one talked for 15 minutes", StatusWords.detail(s))
        assertEquals(PrimaryControl("Start again", ControlAction.START, true), PrimaryControl.of(s))
    }

    // MARK: the language switch (CaptionLanguageSwitchTests)

    private val en = Lang.of("en-US"); private val de = Lang.of("de-DE"); private val he = Lang.of("he-IL")

    @Test fun aLanguageOnThePhoneSwitchesAtOnceOneThatIsntDownloadsFirst() {
        val (a, none) = CaptionLanguageSwitch(en).choose(de, installed = true)
        assertNull(none); assertEquals(de, a.current); assertEquals(CaptionLanguageSwitch.Phase.Ready, a.phase)
        val (b, get) = CaptionLanguageSwitch(en).choose(he, installed = false)
        assertEquals(he, get); assertEquals(en, b.current)
        assertEquals(CaptionLanguageSwitch.Phase.Downloading(he, 0.0), b.phase)
    }

    @Test fun progressOnlyMovesForwardAndOnlyForTheNewestChoice() {
        var s = CaptionLanguageSwitch(en).choose(he, false).first
        s = s.progress(0.5, he).progress(0.3, he).progress(7.0, he).progress(0.9, de)
        assertEquals(CaptionLanguageSwitch.Phase.Downloading(he, 1.0), s.phase)
    }

    @Test fun anOldDownloadFinishingLateChangesNothing() {
        var s = CaptionLanguageSwitch(en).choose(he, false).first
        s = s.choose(de, false).first
        assertEquals(s, s.finished(null, he))
        assertEquals(s, s.finished(DownloadProblem.Offline, he))
        s = s.finished(null, de)
        assertEquals(de, s.current); assertEquals(CaptionLanguageSwitch.Phase.Ready, s.phase)
    }

    @Test fun aFailedDownloadKeepsTheOldLanguageAndSaysWhy() {
        val s = CaptionLanguageSwitch(en).choose(he, false).first.finished(DownloadProblem.NoSpace, he)
        assertEquals(en, s.current)
        assertEquals(CaptionLanguageSwitch.Phase.Failed(he, DownloadProblem.NoSpace), s.phase)
        assertEquals(s, s.finished(null, he))   // a finish after the failure doesn't count
        val (again, get) = s.choose(he, false)
        assertEquals(he, get); assertTrue(again.phase is CaptionLanguageSwitch.Phase.Downloading)
        val (back, none) = s.choose(en, true)
        assertNull(none); assertEquals(CaptionLanguageSwitch.Phase.Ready, back.phase)
    }

    // MARK: the words

    private val words = LanguageWords(Locale.US)

    @Test fun oneNamePerLanguageNeverTheRegion() {
        assertEquals("English · American spelling", words.captionName(Lang.of("en-US")))
        assertEquals("English · American spelling", words.captionName(Lang.of("en-CA")))
        assertEquals("English · British spelling", words.captionName(Lang.of("en-AU")))
        assertEquals("Portuguese · Portugal", words.captionName(Lang.of("pt-PT")))
        assertEquals("Portuguese · Brazil", words.captionName(Lang.of("pt-BR")))
        assertEquals("Mandarin · traditional characters", words.captionName(Lang.of("zh-TW")))
        assertEquals("Mandarin · simplified characters", words.captionName(Lang.of("zh-CN")))
        assertEquals("Cantonese", words.captionName(Lang.of("zh-HK")))
        assertEquals("German", words.captionName(Lang.of("de-CH")))
        assertEquals("Spanish", words.captionName(Lang.of("es-MX")))
        assertEquals("Serbian", words.captionName(Lang.of("sr-Latn-RS")))
        assertEquals("Hebrew", words.captionName(Lang.of("iw-IL")))
    }

    @Test fun theSecondLineStartsWithTheLanguageInItsOwnWords() {
        assertEquals("עברית", words.captionOwnName(Lang.of("he-IL")))
        assertEquals("Deutsch", words.captionOwnName(Lang.of("de-DE")))
        assertEquals("colour, organise", words.captionOwnName(Lang.of("en-GB")))
        assertEquals("português europeu", words.captionOwnName(Lang.of("pt-PT")))
        assertEquals("國語 · Taiwan", words.captionOwnName(Lang.of("zh-TW")))
        // On a German phone "Deutsch" would only repeat the name: no second name.
        assertNull(LanguageWords(Locale.GERMAN).captionOwnName(Lang.of("de-DE")))
    }

    @Test fun theSampleIsInTheCaptionLanguageAndItsScript() {
        assertEquals("Хоћемо ли да резервишемо сто за седам?", LanguageWords.sample(Lang.of("sr-RS")))
        assertEquals("Hoćemo li da rezervišemo sto za sedam?", LanguageWords.sample(SerbianScript.LATIN.applied(Lang.of("sr-RS"))))
        assertNull(LanguageWords.sample(Lang.of("he-IL")))
        assertEquals("Let's book a table for seven.", LanguageWords.sample(Lang.of("en-GB")))
    }

    @Test fun serbianScriptIsASettingBesideTheLanguage() {
        assertEquals("sr-Latn-RS", SerbianScript.LATIN.applied(Lang.of("sr-RS")).tag)
        assertEquals("sr-Cyrl-RS", SerbianScript.CYRILLIC.applied(Lang.of("sr-Latn-RS")).tag)
        assertEquals("sr-Latn-RS", SerbianScript.LATIN.applied(Lang.of("sr")).tag)
        assertEquals("hr-HR", SerbianScript.LATIN.applied(Lang.of("hr-HR")).tag)
        assertNull(SerbianScript.of(Lang.of("hr-HR")))
        assertEquals(SerbianScript.CYRILLIC, SerbianScript.of(Lang.of("sr-RS")))
    }

    @Test fun androidSettlesWhatTheIPhoneWouldAskInFirstRun() {
        val android = listOf("en-US", "en-GB", "de-DE").map(Lang::of)
        assertEquals("en-US", CaptionLanguage.settle(CaptionLanguage.resolve(null, listOf("ja-JP"), android)).tag)
        assertEquals("en-GB", CaptionLanguage.settle(CaptionLanguage.resolve(null, listOf("en-IE"), android)).tag)
        assertEquals("de-DE", CaptionLanguage.settle(CaptionLanguage.resolve(null, listOf("de-AT"), android)).tag)
        assertEquals("en-US", CaptionLanguage.settle(CaptionLanguage.resolve(null, emptyList(), android)).tag)
        // A saved language this build can't caption moves to the phone's, never to nothing.
        assertEquals("de-DE", CaptionLanguage.settle(CaptionLanguage.resolve(Lang.of("he-IL"), listOf("de-DE"), android)).tag)
    }
}
