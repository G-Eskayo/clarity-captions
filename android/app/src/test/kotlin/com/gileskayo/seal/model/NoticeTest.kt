package com.gileskayo.seal.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The Android licence page (#440): every work the APK carries is credited in full, and the sections both apps
 *  share are NOTICE.md's own words (android/tools/make_notice.py copies them; this catches a stale copy). */
class NoticeTest {
    // Gradle runs unit tests in the module folder (android/app).
    private val page = File("src/main/assets/NOTICE.md").readText()
    private val repoNotice = File("../../NOTICE.md").readText()

    private fun sections(text: String): Map<String, String> {
        val out = linkedMapOf<String, String>()
        var title: String? = null; val buf = StringBuilder()
        for (line in text.lines()) {
            if (line.startsWith("## ")) { title?.let { out[it] = buf.toString().trimEnd() }; title = line.removePrefix("## ").trim(); buf.clear() }
            if (title != null) buf.append(line).append('\n')
        }
        title?.let { out[it] = buf.toString().trimEnd() }
        return out
    }

    @Test fun everyCreditAndEveryBundledWorkHasItsSection() {
        val headings = sections(page).keys
        for (e in CreditsEntry.all) assertTrue("${e.name} → ${e.notice}", e.notice in headings)
        for (h in CreditsEntry.coveredByFullLicenseTexts) assertTrue(h, h in headings)
        assertEquals("nothing on the page that isn't on the list", headings - "Apache License 2.0",
            (CreditsEntry.all.map { it.notice } + CreditsEntry.coveredByFullLicenseTexts).toSet())
    }

    @Test fun everyNativeLibraryInTheApkIsCovered() {
        // app/build.gradle.kts copyNativeLibs: what each .so is, and the section that credits it.
        val gradle = File("build.gradle.kts").readText()
        val libs = Regex("""arm64-v8a/(lib[\w+-]+\.so)""").findAll(gradle).map { it.groupValues[1] }.toSet()
        val credited = mapOf("libSealCore.so" to "Swift standard library and runtime", "libc++_shared.so" to "LLVM libc++",
            "libsherpa-onnx-jni.so" to "sherpa-onnx", "libonnxruntime.so" to "ONNX Runtime")
        assertEquals(credited.keys, libs)
        for ((lib, section) in credited) assertTrue("$lib → $section", section in sections(page).keys)
    }

    @Test fun theSharedSectionsAreNoticeMdWordForWord() {
        val ios = sections(repoNotice); val android = sections(page)
        for (t in listOf("OpenDyslexic (font)", "Atkinson Hyperlegible (font)")) assertEquals(t, ios[t], android[t])
        val apache = Regex("""### Apache License 2\.0 Text\n\n```\n.*?\n```""", RegexOption.DOT_MATCHES_ALL)
        assertEquals(apache.find(repoNotice)!!.value, apache.find(page)!!.value)
    }

    @Test fun theBundledFontsAreTheIPhonesFiles() {
        val ios = File("../../Apps/Spike/Resources/Fonts")
        assertTrue(File(ios, "OpenDyslexic-Regular.otf").readBytes().contentEquals(File("src/main/res/font/opendyslexic_regular.otf").readBytes()))
        assertTrue(File(ios, "AtkinsonHyperlegible-Regular.ttf").readBytes().contentEquals(File("src/main/res/font/atkinson_hyperlegible_regular.ttf").readBytes()))
        assertTrue(File(ios, "AtkinsonHyperlegible-Italic.ttf").readBytes().contentEquals(File("src/main/res/font/atkinson_hyperlegible_italic.ttf").readBytes()))
    }
}
