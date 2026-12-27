package com.gileskayo.seal.packs

import com.gileskayo.seal.packs.FakePlay.Gives
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** #437: ask → download → check → delete, against a fake Google Play that can be offline, run out of room, hang, drop
 *  the connection halfway, or deliver a damaged pack. Ports CaptionCore's ModelPacksTests. */
class ModelPacksTest {
    private val root = PackFixtures.tempDir()
    private val pack = PackSpec("speech_test_v1", "English", 1_000, Delivery.ON_DEMAND)
    private val record = MemoryRecord()

    private fun packs(play: FakePlay, online: Boolean? = true, free: Long? = 10_000_000_000, stallMs: Long = 90_000) =
        ModelPacks(play, PackCheck(5, record), isOnline = { online }, freeBytes = { free }, stallMillis = stallMs, tickMillis = 10)

    private inline fun <reified E : PackError> fails(block: () -> Unit): E {
        try { block() } catch (e: PackError) {
            if (e is E) return e
            fail("threw $e, expected ${E::class.simpleName}")
        }
        fail("did not throw"); error("")
    }

    @Test fun lookingNeverDownloads() {
        val play = FakePlay(root)
        assertNull(packs(play).ready(pack))
        assertEquals(0, play.downloads)
    }

    @Test fun installDownloadsChecksAndProgressOnlyMovesForwardToOne() {
        val play = FakePlay(root).apply { progressSteps = listOf(0.2, 0.6, 0.4, 0.9, 1.0, 1.0) }
        val seen = mutableListOf<Double>()
        val place = packs(play).install(pack, { seen += it })
        assertTrue(place is PackPlace.Folder)
        assertEquals(1, play.downloads)
        assertEquals(seen.sorted(), seen); assertEquals(seen.distinct(), seen)
        assertEquals(1.0, seen.last(), 0.0)
        assertTrue("100% only after the check: $seen", seen.dropLast(1).all { it <= 0.99 })
        assertNotNull(packs(play).ready(pack))
    }

    @Test fun aReadyPackIsNotDownloadedAgainEvenOffline() {
        val play = FakePlay(root)
        packs(play).install(pack)
        packs(play, online = false).install(pack)
        assertEquals(1, play.downloads)
    }

    @Test fun offlineSaysSoWithoutAsking() {
        val play = FakePlay(root)
        fails<PackError.Offline> { packs(play, online = false).install(pack) }
        assertEquals(0, play.downloads)
        assertEquals(DownloadProblem.Offline, PackError.Offline.problem)
    }

    @Test fun unknownNetworkStillTries() {
        val play = FakePlay(root)
        packs(play, online = null).install(pack)
        assertEquals(1, play.downloads)
    }

    @Test fun networkCutMidDownloadReportsOfflineThenTryAgainWorks() {
        val play = FakePlay(root, mutableListOf(Gives.DropsHalfway, Gives.Good))
        val seen = mutableListOf<Double>()
        fails<PackError.Offline> { packs(play).install(pack, { seen += it }) }
        assertNull(packs(play).ready(pack))
        assertEquals(listOf(0.3, 0.5), seen)
        packs(play).install(pack, { seen += it })
        assertNotNull(packs(play).ready(pack))
    }

    @Test fun lowDiskRefusesBeforeDownloading() {
        val play = FakePlay(root)
        val e = fails<PackError.LowDisk> { packs(play, free = 50_000_000).install(pack) }
        assertEquals(2 * 1_000 + ModelPacks.SPARE_BYTES, e.needed)
        assertEquals(0, play.downloads)
        assertEquals(DownloadProblem.NoSpace, e.problem)
    }

    @Test fun playRunningOutOfRoomMidwayIsNoSpaceToo() {
        val play = FakePlay(root, mutableListOf(Gives.Fails(PackError.LowDisk(null, null))))
        assertEquals(DownloadProblem.NoSpace, fails<PackError.LowDisk> { packs(play).install(pack) }.problem)
    }

    @Test fun unknownFreeSpaceStillTries() {
        val play = FakePlay(root)
        packs(play, free = null).install(pack)
        assertEquals(1, play.downloads)
    }

    @Test fun aStrangeErrorFromPlayBecomesFailedNeverACrash() {
        val play = FakePlay(root, mutableListOf(Gives.Fails(IllegalStateException("binder died"))))
        val e = fails<PackError.Failed> { packs(play).install(pack) }
        assertTrue(e.why.contains("binder died"))
        assertEquals(DownloadProblem.Failed, e.problem)
    }

    @Test(timeout = 10_000) fun aDownloadThatNeverMovesIsGivenUpAsStalled() {
        val play = FakePlay(root, mutableListOf(Gives.Hangs))
        val started = System.nanoTime()
        fails<PackError.Stalled> { packs(play, stallMs = 150).install(pack) }
        assertTrue((System.nanoTime() - started) / 1_000_000 < 5_000)
        assertEquals(DownloadProblem.Stalled, PackError.Stalled.problem)
    }

    @Test(timeout = 10_000) fun theSameProgressOverAndOverIsStillAStall() {
        val play = FakePlay(root, mutableListOf(Gives.Repeats))
        fails<PackError.Stalled> { packs(play, stallMs = 150).install(pack) }
    }

    @Test fun slowButMovingIsNotStalled() {
        val play = object : PackSource by FakePlay(root) {
            val inner = FakePlay(root)
            override fun download(id: String, progress: (Double) -> Unit, stop: StopSignal) {
                for (i in 1..10) { Thread.sleep(40); progress(i / 20.0) }   // 400 ms in all, never 150 ms still
                inner.download(id, progress, stop)
            }
        }
        ModelPacks(play, PackCheck(5, record), { true }, { null }, stallMillis = 150, tickMillis = 10).install(pack)
    }

    @Test(timeout = 10_000) fun stoppingADownloadEndsItAsCancelled() {
        val play = FakePlay(root, mutableListOf(Gives.Hangs))
        val stop = StopSignal()
        val done = CountDownLatch(1)
        var error: Throwable? = null
        thread { try { packs(play).install(pack, stop = stop) } catch (e: Throwable) { error = e }; done.countDown() }
        Thread.sleep(50); stop.stop()
        assertTrue(done.await(5, TimeUnit.SECONDS))
        assertEquals(PackError.Cancelled, error)
        assertNull(packs(play).ready(pack))
    }

    @Test fun stoppedBeforeAskingNeverDownloads() {
        val play = FakePlay(root)
        val stop = StopSignal().apply { stop() }
        fails<PackError.Cancelled> { packs(play).install(pack, stop = stop) }
        assertEquals(0, play.downloads)
    }

    @Test fun aCorruptPackIsDeletedAndAskedForOnceMore() {
        val play = FakePlay(root, mutableListOf(Gives.Corrupt, Gives.Good))
        packs(play).install(pack)
        assertEquals(2, play.downloads); assertEquals(1, play.removals)
    }

    @Test fun aPartialPackIsRefusedAndAskedForAgain() {
        val play = FakePlay(root, mutableListOf(Gives.Partial, Gives.Good))
        packs(play).install(pack)
        assertEquals(2, play.downloads)
    }

    @Test fun corruptTwiceIsReportedNeverUsedAndNotLeftOnThePhone() {
        val play = FakePlay(root, mutableListOf(Gives.Corrupt, Gives.Corrupt, Gives.Good))
        val e = fails<PackError.Corrupt> { packs(play).install(pack) }
        assertTrue(e.problems.toString(), e.problems.any { it.contains("SHA-256 mismatch") })
        assertEquals("asks again once, not forever", 2, play.downloads)
        assertFalse(File(root, pack.id).exists())
        assertEquals(DownloadProblem.Failed, e.problem)
    }

    @Test fun aWrongChecksumInThePackItselfFailsTwiceThenStops() {
        // pack.json says one thing and every delivery holds another: Play's copy is wrong, so retrying can't help.
        val play = FakePlay(root).apply { manifestFor = { PackFixtures.manifest(it).replace(Regex("[0-9a-f]{64}"), "0".repeat(64)) } }
        fails<PackError.Corrupt> { packs(play).install(pack) }
        assertEquals(2, play.downloads)
    }

    @Test fun aPackForANewerAppIsNotUsedAndNotDeleted() {
        val play = FakePlay(root).apply { manifestFor = { PackFixtures.manifest(it, minAppBuild = 99) } }
        fails<PackError.NeedsNewerApp> { packs(play).install(pack) }
        assertEquals(0, play.removals)
        assertNull(packs(play).ready(pack))
    }

    @Test fun aDamagedInstallTimePackAsksForAReinstallAndIsNeverDeleted() {
        val play = FakePlay(root).apply { installTime = true }
        PackFixtures.writePack(File(root, pack.id), pack.id, PackFixtures.Damage.CORRUPT)
        val e = fails<PackError.Reinstall> { packs(play).install(pack) }
        assertEquals(DownloadProblem.Reinstall, e.problem)
        assertEquals(0, play.removals); assertEquals(0, play.downloads)
    }

    @Test fun aMissingInstallTimePackAsksForAReinstall() {
        val play = FakePlay(root).apply { installTime = true }
        fails<PackError.Reinstall> { packs(play).install(pack) }
        assertEquals(0, play.downloads)
    }

    @Test fun appKilledMidDownloadThenOpenedAgainFinishes() {
        // The first process died with a half-written folder (local testing extracts in the app's process): the next
        // launch finds it, it fails the check, so it is deleted and fetched whole.
        val play = FakePlay(root)
        PackFixtures.writePack(File(root, pack.id), pack.id, PackFixtures.Damage.PARTIAL)
        assertNull(packs(play).ready(pack))
        packs(play).install(pack)
        assertEquals(1, play.removals); assertEquals(1, play.downloads)
    }

    @Test fun twoCallersShareTheWorkOneDownload() {
        val play = FakePlay(root).apply { progressSteps = List(50) { (it + 1) / 50.0 } }
        val p = packs(play)
        val a = thread { p.install(pack) }; val b = thread { p.install(pack) }
        a.join(); b.join()
        assertEquals(1, play.downloads)
    }

    @Test fun removeDeletesADownloadedPackButNeverAnInstallTimeOne() {
        val play = FakePlay(root)
        packs(play).install(pack); packs(play).remove(pack)
        assertFalse(File(root, pack.id).exists())
        packs(play).remove(pack)   // already gone: fine
        assertEquals(1, play.removals)
    }
}
