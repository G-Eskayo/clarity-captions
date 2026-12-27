package com.gileskayo.seal.packs

import com.gileskayo.seal.packs.PackFixtures.Damage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File

class PackManifestTest {
    @Test fun readsTheOnnxBuildListSortedWithItsTotal() {
        val m = PackManifest.parse(PackFixtures.manifest("p-v1", minAppBuild = 7))
        assertEquals("p-v1", m.id); assertEquals(7, m.minAppBuild)
        assertEquals(listOf("encoder.int8.onnx", "tokens.txt"), m.files.map { it.path })
        assertEquals(PackFixtures.files.values.sumOf { it.size.toLong() }, m.sizeOnDisk)
    }

    @Test fun fallsBackToFilesWhenThereIsNoOnnxList() {
        assertEquals(2, PackManifest.parse(PackFixtures.manifest("p-v1", onnx = false)).files.size)
    }

    @Test fun theOnnxListWinsOverTheAppleOne() {
        val text = """{"id":"p","files":[{"path":"Encoder.mlmodelc/x","size":1,"sha256":"${"a".repeat(64)}"}],
            "builds":{"coreml":[],"onnx":[{"path":"e.onnx","size":2,"sha256":"${"b".repeat(64)}"}]}}"""
        assertEquals(listOf("e.onnx"), PackManifest.parse(text).files.map { it.path })
    }

    private fun refused(text: String) {
        try { PackManifest.parse(text); fail("accepted: $text") } catch (_: IllegalArgumentException) {}
    }

    private fun one(path: String, size: Long = 1, sha: String = "a".repeat(64)) =
        """{"id":"p","files":[{"path":"$path","size":$size,"sha256":"$sha"}]}"""

    @Test fun refusesAnythingThatIsNotAWholePack() {
        refused("not json")
        refused("""{"files":[]}""")
        refused("""{"id":"p","files":[]}""")
        refused("""{"id":"p"}""")
        refused(one("../../etc/passwd"))
        refused(one("/abs"))
        refused(one("a//b"))
        refused(one("pack.json"))
        refused(one("x", size = -1))
        refused(one("x", sha = "A".repeat(64)))
        refused(one("x", sha = "a".repeat(63)))
        refused("""{"id":"p","files":[{"path":"x","size":1,"sha256":"${"a".repeat(64)}"},{"path":"x","size":1,"sha256":"${"a".repeat(64)}"}]}""")
    }
}

class PackCheckTest {
    private val id = "speech_test_v1"
    private val dir = File(PackFixtures.tempDir(), id)
    private val record = MemoryRecord()
    private fun check(appBuild: Int = 5) = PackCheck(appBuild, record)
    private fun corrupt(block: () -> Unit): List<String> {
        try { block(); fail("passed") } catch (e: PackError.Corrupt) { return e.problems }
        error("unreachable")
    }

    @Test fun aWholePackPassesAndIsRemembered() {
        PackFixtures.writePack(dir, id)
        check().check(id, PackPlace.Folder(dir))
        assertTrue(record.fingerprint(id) != null)
    }

    @Test fun oneChangedByteIsCaught() {
        PackFixtures.writePack(dir, id, Damage.CORRUPT)
        val problems = corrupt { check().check(id, PackPlace.Folder(dir)) }
        assertTrue(problems.toString(), problems.any { it.contains("SHA-256 mismatch") })
        assertNull(record.fingerprint(id))
    }

    @Test fun aMissingFileIsCaught() {
        PackFixtures.writePack(dir, id, Damage.PARTIAL)
        assertTrue(corrupt { check().check(id, PackPlace.Folder(dir)) }.any { it.contains("missing") })
    }

    @Test fun aFileCutShortIsCaughtBySize() {
        PackFixtures.writePack(dir, id, Damage.SHORT)
        assertTrue(corrupt { check().check(id, PackPlace.Folder(dir)) }.any { it.contains("size") })
    }

    @Test fun noManifestOrAnotherPacksManifestIsRefused() {
        PackFixtures.writePack(dir, id); File(dir, "pack.json").delete()
        corrupt { check().check(id, PackPlace.Folder(dir)) }
        PackFixtures.writePack(dir, id, manifest = PackFixtures.manifest("speech_other_v1"))
        assertTrue(corrupt { check().check(id, PackPlace.Folder(dir)) }.single().contains("speech_other_v1"))
        PackFixtures.writePack(dir, id, manifest = "{garbage")
        corrupt { check().check(id, PackPlace.Folder(dir)) }
    }

    @Test fun aPackForANewerAppIsRefusedNotCalledCorrupt() {
        PackFixtures.writePack(dir, id, manifest = PackFixtures.manifest(id, minAppBuild = 99))
        try { check(appBuild = 5).check(id, PackPlace.Folder(dir)); fail() } catch (e: PackError.NeedsNewerApp) { assertEquals(99, e.minAppBuild) }
    }

    @Test fun damageAfterTheCheckIsCaughtAtTheNextLook() {
        PackFixtures.writePack(dir, id)
        check().check(id, PackPlace.Folder(dir))
        File(dir, "tokens.txt").writeText("x y z")   // same length, new time: the fingerprint changes
        File(dir, "tokens.txt").setLastModified(System.currentTimeMillis() + 5_000)
        corrupt { check().check(id, PackPlace.Folder(dir)) }
    }

    @Test fun hashedOncePerVersionNotEveryLaunch() {
        PackFixtures.writePack(dir, id)
        val f = File(dir, "tokens.txt"); f.setLastModified(1_800_000_000_000)
        check().check(id, PackPlace.Folder(dir))
        // Same size and time, different bytes: only a full hash would see it, and it must not run again.
        f.writeText("x y z"); f.setLastModified(1_800_000_000_000)
        check().check(id, PackPlace.Folder(dir))
    }

    @Test fun aCancelledCheckStopsAndRemembersNothing() {
        PackFixtures.writePack(dir, id)
        try { check().check(id, PackPlace.Folder(dir)) { true }; fail() } catch (e: PackError) { assertEquals(PackError.Cancelled, e) }
        assertNull(record.fingerprint(id))
    }
}
