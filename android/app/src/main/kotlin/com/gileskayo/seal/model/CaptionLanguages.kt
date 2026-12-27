package com.gileskayo.seal.model

/**
 * The iPhone's caption language rules, ported from CaptionCore (CaptionLanguageGrouping.swift, CaptionLanguage.swift,
 * CaptionAlphabet.swift, #419): one row per language, the phone's region picking the version behind it, and the
 * default and saved choices. CaptionCore needs full Foundation (ICU) for these, and Android's libSealCore is Foundation
 * Essentials only (#362's choice), so this is a Kotlin copy; CaptionLanguageParityTest checks it gives CaptionCore's
 * answers on the same inputs (android/tools/language-golden).
 */
object CaptionLanguageGrouping {
    /** What a row is: its name comes from this, never from the region behind it. */
    sealed interface Label {
        data class English(val british: Boolean) : Label
        data class Mandarin(val traditional: Boolean) : Label
        data object Cantonese : Label
        data class Portuguese(val portugal: Boolean) : Label
        /** Any other language, by its code ("de", "he", "sr", "uz-Cyrl"). */
        data class Language(val code: String) : Label
    }

    /** Phones here default to British spelling; everywhere else to American (owner, 2026-12-23). */
    val britishSpellingRegions = setOf("GB", "AU", "IE", "NZ", "IN", "ZA", "SG")

    fun label(l: Lang, region: String? = null): Label {
        val place = l.region ?: region
        return when (l.language) {
            "en" -> Label.English(place?.let { it in britishSpellingRegions } ?: false)
            "yue" -> Label.Cantonese
            "zh" -> if (l.fullScript == "Hant") {
                val r = l.region ?: LikelyScripts.mainRegion("zh", "Hant")
                if (r == "HK" || r == "MO") Label.Cantonese else Label.Mandarin(traditional = true)
            } else Label.Mandarin(traditional = false)
            "pt" -> Label.Portuguese(portugal = (l.region ?: "BR") != "BR")
            else -> {
                // A language written in two scripts is two rows (Serbian excepted: its script is a setting, #204). The
                // script is the locale's own or its likely one (pa-PK is Punjabi in Arabic letters), as Apple reads it.
                val script = l.fullScript
                if (isSerbian(l) || script == LikelyScripts.of(l.language, null)) Label.Language(l.language)
                else Label.Language(l.language + "-" + script)
            }
        }
    }

    /** One locale per row, in the order the rows first appear (by tag). */
    fun collapse(supported: List<Lang>, region: String?): List<Lang> {
        val order = mutableListOf<Label>()
        val members = mutableMapOf<Label, MutableList<Lang>>()
        for (l in supported.sortedBy { it.tag }) {
            val key = label(l)
            if (key !in members) { order += key; members[key] = mutableListOf() }
            val m = members.getValue(key)
            if (m.none { it.tag == l.tag }) m += l
        }
        return order.mapNotNull { pick(members[it] ?: emptyList(), it, region) }
    }

    /** The version behind a row, from the engine's list, or null when the engine has none of it. */
    fun representative(row: Label, supported: List<Lang>, region: String?): Lang? =
        pick(supported.filter { label(it) == row }.sortedBy { it.tag }, row, region)

    private fun pick(members: List<Lang>, row: Label, region: String?): Lang? {
        if (members.isEmpty()) return null
        fun named(ids: List<String>): Lang? = ids.firstNotNullOfOrNull { id -> members.firstOrNull { it.tag == id } }
        when (row) {
            is Label.Mandarin -> return named(if (row.traditional) listOf("zh-TW", "zh-Hant-TW") else listOf("zh-CN", "zh-Hans-CN")) ?: members[0]
            Label.Cantonese -> return named(listOf("zh-HK", "zh-Hant-HK", "yue-CN", "yue-Hant-HK", "yue-Hans-CN")) ?: members[0]
            is Label.Portuguese -> return named(listOf(if (row.portugal) "pt-PT" else "pt-BR")) ?: members[0]
            else -> Unit
        }
        if (region != null) members.firstOrNull { it.region == region }?.let { return it }
        val defaults = when {
            row is Label.English -> listOf(if (row.british) "en-GB" else "en-US")
            row == Label.Language("es") -> listOf("es-ES")
            else -> emptyList()
        }
        named(defaults)?.let { return it }
        // The language's main region (fr-FR, de-DE, it-IT), else the first there is.
        return members.firstOrNull { it.region != null && it.region == LikelyScripts.mainRegion(it.language, it.script) } ?: members[0]
    }

    /** English and Portuguese rows differ only in spelling or accent; Chinese never stands in for itself. */
    fun neighbour(row: Label): Label? = when (row) {
        is Label.English -> Label.English(!row.british)
        is Label.Portuguese -> Label.Portuguese(!row.portugal)
        else -> null
    }

    fun isSerbian(l: Lang) = l.language == "sr"
}

/** CaptionCore's CaptionLanguage: the default and the saved caption language. */
object CaptionLanguage {
    sealed interface Choice {
        data class Use(val lang: Lang) : Choice
        /** First run asks (Android has no first-run question yet: the app settles it, as the Mac does). */
        data class Ask(val suggested: List<Lang>) : Choice
        /** The language to use, when there's no need to ask. */
        val used: Lang? get() = (this as? Use)?.lang
    }

    fun defaultChoice(preferred: List<String>, supported: List<Lang>, region: String? = null): Choice {
        for (id in preferred) {
            val wanted = Lang.of(id)
            val place = wanted.region ?: region
            val row = CaptionLanguageGrouping.label(wanted, region)
            CaptionLanguageGrouping.representative(row, supported, place)?.let { return Choice.Use(it) }
            CaptionLanguageGrouping.neighbour(row)?.let { other ->
                CaptionLanguageGrouping.representative(other, supported, place)?.let { return Choice.Use(it) }
            }
        }
        return Choice.Ask(emptyList())
    }

    fun resolve(saved: Lang?, preferred: List<String>, supported: List<Lang>, region: String? = null): Choice {
        if (saved != null) {
            if (supported.isEmpty()) return Choice.Use(saved)
            supported.firstOrNull { it.tag == saved.tag }?.let { return Choice.Use(it) }
            CaptionLanguageGrouping.representative(CaptionLanguageGrouping.label(saved), supported, region)?.let { return Choice.Use(it) }
        }
        return defaultChoice(preferred, supported, region)
    }

    /** Same language and script; the region may differ. Serbian's two scripts are one language (#204). */
    fun sameLanguage(a: Lang, b: Lang): Boolean = a.language == b.language && scriptOf(a) == scriptOf(b)
    private fun scriptOf(l: Lang): String? = if (CaptionLanguageGrouping.isSerbian(l)) null else l.fullScript

    /** Languages Seal captions with clearly more mistakes than the rest (owner, 2026-12-21): Serbian. */
    fun isEarly(l: Lang) = l.language == "sr"

    /** The Mac's rule when there is no first run to ask in (MacCaptionLanguage.settle). */
    fun settle(choice: Choice, fallback: Lang = Lang.of("en-US")): Lang = when (choice) {
        is Choice.Use -> choice.lang
        is Choice.Ask -> choice.suggested.firstOrNull { it.region == LikelyScripts.mainRegion(it.language, it.script) }
            ?: choice.suggested.firstOrNull() ?: fallback
    }
}

/** The list behind "Caption language" (CaptionLanguageList, translation off: 1.1 has none, ADR 0034). */
object CaptionLanguageList {
    data class Row(val lang: Lang, val isCurrent: Boolean, val onDevice: Boolean, val supported: Boolean) {
        val id: String get() = lang.tag
        val isEarly: Boolean get() = CaptionLanguage.isEarly(lang)
        val label: CaptionLanguageGrouping.Label get() = CaptionLanguageGrouping.label(lang)
    }

    /** The chosen language first, then one row for every other language the engine has, by tag. */
    fun rows(speech: List<Lang>, installed: List<Lang>, current: Lang, region: String? = null): List<Row> {
        val installedIds = installed.map { it.tag }.toSet()
        fun row(l: Lang, supported: Boolean) = Row(l, l.tag == current.tag, l.tag in installedIds, supported)
        val currentRow = CaptionLanguageGrouping.label(current)
        val others = CaptionLanguageGrouping.collapse(speech, region).filter { CaptionLanguageGrouping.label(it) != currentRow }.sortedBy { it.tag }
        val currentSupported = speech.any { it.tag == current.tag }
        return listOf(row(current, currentSupported)) + others.map { row(it, true) }
    }
}

/** CaptionCore's CaptionLanguageSwitch: captions keep the old language until the new one's pack is here. */
data class CaptionLanguageSwitch(val current: Lang, val phase: Phase = Phase.Ready) {
    sealed interface Phase {
        data object Ready : Phase
        data class Downloading(val lang: Lang, val progress: Double) : Phase
        data class Failed(val lang: Lang, val problem: com.gileskayo.seal.packs.DownloadProblem) : Phase
    }

    private val wanted: Lang? get() = when (val p = phase) {
        Phase.Ready -> null
        is Phase.Downloading -> p.lang
        is Phase.Failed -> p.lang
    }

    /** The new switch, and the language to download (null when there's nothing to download). */
    fun choose(l: Lang, installed: Boolean): Pair<CaptionLanguageSwitch, Lang?> = when {
        l.tag == current.tag -> copy(phase = Phase.Ready) to null
        installed -> CaptionLanguageSwitch(l, Phase.Ready) to null
        else -> copy(phase = Phase.Downloading(l, 0.0)) to l
    }

    /** Progress only for the download running, and only forward. */
    fun progress(p: Double, l: Lang): CaptionLanguageSwitch {
        val d = phase as? Phase.Downloading ?: return this
        if (d.lang.tag != l.tag) return this
        return copy(phase = Phase.Downloading(d.lang, maxOf(d.progress, p.coerceAtMost(1.0))))
    }

    /** A finished download counts only if it is the newest choice. Null problem: installed. */
    fun finished(problem: com.gileskayo.seal.packs.DownloadProblem?, l: Lang): CaptionLanguageSwitch {
        val w = wanted ?: return this
        if (w.tag != l.tag || phase !is Phase.Downloading) return this
        return if (problem == null) CaptionLanguageSwitch(w, Phase.Ready) else copy(phase = Phase.Failed(w, problem))
    }
}

/** The letters captions are written in, as far as lettering cares (CaptionAlphabet, #400). */
sealed interface CaptionAlphabet {
    data object Latin : CaptionAlphabet
    data object Vietnamese : CaptionAlphabet
    data object Greek : CaptionAlphabet
    data object Cyrillic : CaptionAlphabet
    data object Hebrew : CaptionAlphabet
    data object Arabic : CaptionAlphabet
    data class Other(val script: String) : CaptionAlphabet

    /** "Cyrillic letters", for Settings' line under Lettering. */
    val lettersName: String get() = when (this) {
        Latin -> "Latin letters"; Vietnamese -> "Vietnamese letters"; Greek -> "Greek letters"
        Cyrillic -> "Cyrillic letters"; Hebrew -> "Hebrew letters"; Arabic -> "Arabic letters"
        is Other -> if (script == "Hans" || script == "Hant") "Chinese letters" else "${scriptName(script)} letters"
    }

    companion object {
        fun of(l: Lang): CaptionAlphabet = when (val s = l.fullScript) {
            "Latn" -> if (l.language == "vi") Vietnamese else Latin
            "Grek" -> Greek; "Cyrl" -> Cyrillic; "Hebr" -> Hebrew; "Arab" -> Arabic
            else -> Other(s)
        }

        /** By the first letter of `text`; null when it has none. */
        fun ofFirstLetter(text: String): CaptionAlphabet? {
            var i = 0
            while (i < text.length) {
                val cp = text.codePointAt(i)
                if (Character.isAlphabetic(cp)) return when (cp) {
                    in 0..0x02FF, in 0x1E00..0x1EFF, in 0x2C60..0x2C7F, in 0xA720..0xA7FF, in 0xAB30..0xAB6F, in 0xFB00..0xFB06 -> Latin
                    in 0x0370..0x03FF, in 0x1F00..0x1FFF -> Greek
                    in 0x0400..0x052F, in 0x1C80..0x1C8F, in 0x2DE0..0x2DFF, in 0xA640..0xA69F -> Cyrillic
                    in 0x0590..0x05FF, in 0xFB1D..0xFB4F -> Hebrew
                    in 0x0600..0x06FF, in 0x0750..0x077F, in 0x0870..0x08FF, in 0xFB50..0xFDFF, in 0xFE70..0xFEFF -> Arabic
                    else -> Other("Zyyy")
                }
                i += Character.charCount(cp)
            }
            return null
        }

        private fun scriptName(code: String): String = when (code) {
            "Jpan" -> "Japanese"; "Kore" -> "Korean"; "Deva" -> "Devanagari"; "Beng" -> "Bangla"; "Thai" -> "Thai"
            "Taml" -> "Tamil"; "Telu" -> "Telugu"; "Gujr" -> "Gujarati"; "Guru" -> "Gurmukhi"; "Knda" -> "Kannada"
            "Mlym" -> "Malayalam"; "Geor" -> "Georgian"; "Armn" -> "Armenian"; "Ethi" -> "Ethiopic"; "Khmr" -> "Khmer"
            "Laoo" -> "Lao"; "Mymr" -> "Myanmar"; "Sinh" -> "Sinhala"
            else -> code
        }
    }
}
