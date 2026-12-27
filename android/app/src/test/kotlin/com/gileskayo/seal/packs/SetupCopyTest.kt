package com.gileskayo.seal.packs

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The iPhone's first-run words (CaptionCore FirstRunCopy / DownloadProblem), word for word where Android allows. */
class SetupCopyTest {
    @Test fun downloadingIsTheIphonesLearningStep() {
        val c = SetupCopy.of(SetupState.Downloading(0.42))
        assertEquals("Learning English", c.title)
        assertEquals("A one-time download. Please keep Wi-Fi on. It only happens once.", c.message)
        assertNull("no button while it downloads", c.button)
    }

    @Test fun checkingIsGettingReady() {
        assertEquals("Getting ready", SetupCopy.of(SetupState.Checking).title)
        assertNull(SetupCopy.of(SetupState.Checking).button)
    }

    @Test fun everyStopHasItsReasonAndAButton() {
        val problems = listOf(DownloadProblem.Offline, DownloadProblem.Stalled, DownloadProblem.Failed, DownloadProblem.NoSpace,
            DownloadProblem.MobileData(671_607_391), DownloadProblem.Reinstall)
        for (p in problems) {
            val c = SetupCopy.of(SetupState.Stopped(p))
            assertEquals(p.message("English"), c.message)
            assertTrue(c.button != null)
        }
        assertEquals("The download didn't finish.", SetupCopy.of(SetupState.Stopped(DownloadProblem.Offline)).title)
        assertEquals("Try again", SetupCopy.of(SetupState.Stopped(DownloadProblem.Stalled)).button)
    }

    @Test fun theIphonesExactReasons() {
        assertEquals("The download stopped moving. Check that Wi-Fi is on and try again.", DownloadProblem.Stalled.message())
        assertEquals("Seal couldn't finish the download. Check that Wi-Fi is on and try again.", DownloadProblem.Failed.message())
        assertEquals("Not enough space for English. Free up some space and try again.", DownloadProblem.NoSpace.message())
        assertEquals("Seal needs the internet once, for its Greek speech files. Turn on Wi-Fi and try again.",
            DownloadProblem.Offline.message("Greek"))
    }

    @Test fun waitingForWifiKeepsTheStepTitleAndOffersMobileData() {
        val c = SetupCopy.of(SetupState.Stopped(DownloadProblem.MobileData(671_607_391)))
        assertEquals("Learning English", c.title)
        assertEquals("Waiting for Wi-Fi · 672 MB", c.message)
        assertEquals("Use mobile data", c.button)
    }

    @Test fun sizesAreWholeMegabytesThenGigabytes() {
        assertEquals("1 MB", DownloadProblem.size(1))
        assertEquals("672 MB", DownloadProblem.size(671_607_391))
        assertEquals("999 MB", DownloadProblem.size(999_400_000))
        assertEquals("1 GB", DownloadProblem.size(999_600_000))
        assertEquals("1.5 GB", DownloadProblem.size(1_500_000_000))
    }

    @Test fun percentRoundsDownSo100MeansDone() {
        assertEquals("0%", SetupCopy.percent(0.0)); assertEquals("42%", SetupCopy.percent(0.429))
        assertEquals("99%", SetupCopy.percent(0.999)); assertEquals("42%", SetupCopy.percent(0.42f.toDouble())); assertEquals("100%", SetupCopy.percent(1.0))
        assertEquals("0%", SetupCopy.percent(-3.0)); assertEquals("100%", SetupCopy.percent(7.0))
    }
}
