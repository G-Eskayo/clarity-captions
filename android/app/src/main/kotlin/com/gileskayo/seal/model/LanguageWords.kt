package com.gileskayo.seal.model

import java.util.Locale

/**
 * The words Settings and the language list say about a caption language (the iPhone's LanguageSettingsState
 * captionName / captionOwnName / sample, #419). Names come from the phone's own language data, as the iPhone's come
 * from Apple's: `ui` is the language the names are written in (the phone's), passed in so tests are fixed.
 */
class LanguageWords(private val ui: Locale = Locale.getDefault(), val deviceWord: String = "phone") {
    private fun language(code: String): String = Locale.forLanguageTag(code).getDisplayLanguage(ui).ifEmpty { code }
    private fun region(code: String, fallback: String): String = Locale.Builder().setRegion(code).build().getDisplayCountry(ui).ifEmpty { fallback }

    /** A caption language by its row: one name per language, never the region behind it. */
    fun captionName(l: Lang): String = when (val label = CaptionLanguageGrouping.label(l)) {
        is CaptionLanguageGrouping.Label.English -> "${language("en")} · ${if (label.british) "British" else "American"} spelling"
        is CaptionLanguageGrouping.Label.Mandarin -> if (label.traditional) "Mandarin · traditional characters" else "Mandarin · simplified characters"
        CaptionLanguageGrouping.Label.Cantonese -> language("yue")
        is CaptionLanguageGrouping.Label.Portuguese -> "${language("pt")} · ${if (label.portugal) region("PT", "Portugal") else region("BR", "Brazil")}"
        is CaptionLanguageGrouping.Label.Language -> Locale.forLanguageTag(label.code).getDisplayName(ui).ifEmpty { label.code }
    }

    /** The row's second line starts with the language in its own words, so the person nearby can find theirs. */
    fun captionOwnName(l: Lang): String? {
        val own = when (val label = CaptionLanguageGrouping.label(l)) {
            is CaptionLanguageGrouping.Label.English -> if (label.british) "colour, organise" else "color, organize"
            is CaptionLanguageGrouping.Label.Mandarin ->
                if (label.traditional) "國語 · " + region("TW", "Taiwan") else "普通话 · mainland China"
            CaptionLanguageGrouping.Label.Cantonese -> "粵語 · traditional characters"
            is CaptionLanguageGrouping.Label.Portuguese -> if (label.portugal) "português europeu" else "português do Brasil"
            is CaptionLanguageGrouping.Label.Language -> Locale.forLanguageTag(label.code).let { it.getDisplayName(it) }
        }
        return if (own.isEmpty() || own == captionName(l)) null else own
    }

    /** "English" for a pack line: one pack for the whole language, so no region (owner, 2026-12-21). */
    fun packName(l: Lang): String = language(l.language)

    companion object {
        /** Settings' sample caption in the caption language: a short fixed table (the iPhone's). */
        fun sample(l: Lang): String? = when (l.language) {
            "en" -> "Let's book a table for seven."
            "es" -> "¿Reservamos una mesa para siete?"
            "fr" -> "On réserve une table pour sept ?"
            "de" -> "Reservieren wir einen Tisch für sieben?"
            "sr" -> if (l.script == "Latn") "Hoćemo li da rezervišemo sto za sedam?" else "Хоћемо ли да резервишемо сто за седам?"
            else -> null
        }
        const val FALLBACK_SAMPLE = "Let's book a table for seven."
    }
}
