package com.gileskayo.seal.model

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The Kotlin port gives CaptionCore's answers (#440). caption-language-golden.json is what the shipped Swift code
 * (android/tools/language-golden) said on caption-language-cases.json; every case here runs the port on the same
 * inputs. A difference is a bug in the port, never a reason to edit the golden file by hand.
 */
class CaptionLanguageParityTest {
    private fun res(name: String) = JSONObject(javaClass.classLoader!!.getResource(name)!!.readText())
    private val cases = res("caption-language-cases.json")
    private val golden = res("caption-language-golden.json")

    private val regions: List<String?> = cases.getJSONArray("regions").let { a -> (0 until a.length()).map { if (a.isNull(it)) null else a.getString(it) } }
    private val ids = strings(cases.getJSONArray("ids"))
    private val lists: Map<String, List<String>> = cases.getJSONObject("lists").let { o -> o.keys().asSequence().associateWith { strings(o.getJSONArray(it)) } }
    private fun strings(a: JSONArray) = (0 until a.length()).map { a.getString(it) }
    private fun key(r: String?) = r ?: "-"

    private fun label(l: CaptionLanguageGrouping.Label) = when (l) {
        is CaptionLanguageGrouping.Label.English -> if (l.british) "english:british" else "english:american"
        is CaptionLanguageGrouping.Label.Mandarin -> if (l.traditional) "mandarin:traditional" else "mandarin:simplified"
        CaptionLanguageGrouping.Label.Cantonese -> "cantonese"
        is CaptionLanguageGrouping.Label.Portuguese -> if (l.portugal) "portuguese:portugal" else "portuguese:brazil"
        is CaptionLanguageGrouping.Label.Language -> "language:" + l.code
    }
    private fun choice(c: CaptionLanguage.Choice) = when (c) {
        is CaptionLanguage.Choice.Use -> "use:" + c.lang.tag
        is CaptionLanguage.Choice.Ask -> "ask:" + c.suggested.joinToString(",") { it.tag }
    }
    private fun alphabet(a: CaptionAlphabet) = when (a) {
        CaptionAlphabet.Latin -> "latin"; CaptionAlphabet.Vietnamese -> "vietnamese"; CaptionAlphabet.Greek -> "greek"
        CaptionAlphabet.Cyrillic -> "cyrillic"; CaptionAlphabet.Hebrew -> "hebrew"; CaptionAlphabet.Arabic -> "arabic"
        is CaptionAlphabet.Other -> "other:" + a.script
    }

    /** Collects every mismatch, so one run lists them all. */
    private class Diffs { val list = mutableListOf<String>()
        fun eq(what: String, swift: Any?, kotlin: Any?) { if (swift != kotlin) list += "$what: Swift $swift, Kotlin $kotlin" }
        fun assertNone() = assertTrue("${list.size} differences from CaptionCore:\n" + list.take(40).joinToString("\n"), list.isEmpty())
    }

    @Test fun androidsRegionalPreferencesExtensionIsTheSameLanguage() {
        assertEquals("en-US", Lang.of("en-US-u-fw-mon").tag)
        assertEquals("de-DE", Lang.of("de-DE-u-mu-celsius").tag)
        assertEquals("zh-Hant-TW", Lang.of("zh-Hant-TW-u-ca-roc").tag)
        assertEquals("he-IL", Lang.of("iw_IL").tag)
    }

    @Test fun theGoldenFileCoversEveryCase() {
        assertEquals(ids.size, golden.getJSONObject("tags").length())
        assertEquals(lists.size, golden.getJSONObject("collapse").length())
        assertTrue(golden.getJSONObject("defaultChoice").length() >= lists.size * regions.size)
        assertTrue(golden.getJSONObject("resolve").length() > 1000)
    }

    @Test fun tagsLabelsAlphabetsAndEarlyAreCaptionCores() {
        val d = Diffs()
        for (id in ids) {
            val l = Lang.of(id)
            // Apple keeps a variant in the tag (en-US-POSIX → en-US-u-va-posix); Seal never stores one, so only its rows
            // and answers have to match, checked below.
            if (!golden.getJSONObject("tags").getString(id).contains("-u-")) d.eq("tag $id", golden.getJSONObject("tags").getString(id), l.tag)
            d.eq("alphabet $id", golden.getJSONObject("alphabets").getString(id), alphabet(CaptionAlphabet.of(l)))
            d.eq("early $id", golden.getJSONObject("early").getBoolean(id), CaptionLanguage.isEarly(l))
            d.eq("serbian $id", golden.getJSONObject("serbian").getBoolean(id), CaptionLanguageGrouping.isSerbian(l))
            val byRegion = golden.getJSONObject("labels").getJSONObject(id)
            for (r in regions) d.eq("label $id in ${key(r)}", byRegion.getString(key(r)), label(CaptionLanguageGrouping.label(l, r)))
        }
        d.assertNone()
    }

    @Test fun collapseKeepsTheSameRowsInTheSameOrder() {
        val d = Diffs()
        for ((name, list) in lists) for (r in regions) {
            val swift = strings(golden.getJSONObject("collapse").getJSONObject(name).getJSONArray(key(r)))
            d.eq("collapse $name in ${key(r)}", swift, CaptionLanguageGrouping.collapse(list.map(Lang::of), r).map { it.tag })
        }
        d.assertNone()
    }

    @Test fun defaultAndSavedChoicesAreCaptionCores() {
        val d = Diffs()
        val defaults = golden.getJSONObject("defaultChoice")
        val resolved = golden.getJSONObject("resolve")
        for (k in defaults.keys()) {
            val (list, pref, region) = k.split("|")
            val preferred = pref.split(",").filter { it.isNotEmpty() }
            val supported = lists.getValue(list).map(Lang::of)
            val r = region.takeIf { it != "-" }
            d.eq("default $k", defaults.getString(k), choice(CaptionLanguage.defaultChoice(preferred, supported, r)))
        }
        for (k in resolved.keys()) {
            val (list, pref, region, saved) = k.split("|")
            val preferred = pref.split(",").filter { it.isNotEmpty() }
            val supported = lists.getValue(list).map(Lang::of)
            d.eq("resolve $k", resolved.getString(k),
                choice(CaptionLanguage.resolve(saved.takeIf { it != "-" }?.let(Lang::of), preferred, supported, region.takeIf { it != "-" })))
        }
        d.assertNone()
    }

    @Test fun languageListRowsAreCaptionCores() {
        val d = Diffs()
        val rows = golden.getJSONArray("rows")
        for (i in 0 until rows.length()) {
            val spec = rows.getJSONObject(i)
            val speech = lists.getValue(spec.getString("speech")).map(Lang::of)
            val installed = strings(spec.getJSONArray("installed")).map(Lang::of)
            val current = Lang.of(spec.getString("current"))
            for (r in regions) {
                val swift = strings(spec.getJSONObject("rows").getJSONArray(key(r)))
                val kotlin = CaptionLanguageList.rows(speech, installed, current, r).map {
                    "${it.lang.tag}|current=${it.isCurrent}|onDevice=${it.onDevice}|supported=${it.supported}|early=${it.isEarly}|${label(it.label)}"
                }
                d.eq("rows ${spec.getString("speech")} current ${current.tag} in ${key(r)}", swift, kotlin)
            }
        }
        d.assertNone()
    }

    @Test fun letteringFallsBackToStandardWhereCaptionCoreDoes() {
        val d = Diffs()
        val drawn = strings(golden.getJSONArray("drawn"))
        val specs = cases.getJSONArray("drawn")
        for (i in 0 until specs.length()) {
            val s = specs.getJSONObject(i)
            val font = CaptionFont.of(s.getString("font"))
            val a = CaptionAlphabet.of(Lang.of(s.getString("language")))
            d.eq("drawn $i", drawn[i], "${s.getString("font")}|${s.getString("language")}|${s.getString("text")}|has=${font.has(a)}|drawn=${font.drawn(a, s.getString("text")).id}")
        }
        d.assertNone()
    }

    /** Answers from Locale(identifier:).identifier(.bcp47) on macOS 26 for tags the golden file doesn't hold. */
    @Test fun usualScriptsLeaveTheTagAsApplesDo() {
        val apple = mapOf(
            "sr-Cyrl-RS" to "sr-RS", "sr-Cyrl-ME" to "sr-ME", "sr-Cyrl" to "sr", "sr-Latn-RS" to "sr-Latn-RS",
            "uz-Latn" to "uz", "uz-Cyrl-UZ" to "uz-Cyrl-UZ", "az-Latn-AZ" to "az-AZ", "pa-Guru-IN" to "pa-IN",
            "pa-Arab-PK" to "pa-Arab-PK", "zh-Hans-CN" to "zh-Hans-CN", "zh-Hant-TW" to "zh-Hant-TW", "en-Latn-US" to "en-US",
            "ru-Cyrl-RU" to "ru-RU", "mn-Cyrl-MN" to "mn-MN", "ar-Arab-EG" to "ar-EG", "he-Hebr-IL" to "he-IL",
            "ja-Jpan-JP" to "ja-JP", "ko-Kore-KR" to "ko-Kore-KR", "sd-Arab-PK" to "sd-Arab-PK", "ks-Arab-IN" to "ks-Arab-IN",
        )
        for ((id, tag) in apple) assertEquals(id, tag, Lang.of(id).tag)
    }
}
