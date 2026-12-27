package com.gileskayo.seal.model

/**
 * A language tag as CaptionCore reads one (Swift's `Locale` / `Locale.Language`), without java.util.Locale's quirks
 * (old Android turns "he" into "iw"; JVM and phone disagree on likely scripts). Pure, so the JVM tests and the phone
 * give the same answers, and CaptionLanguageParityTest holds them to the Swift ones (#440).
 */
data class Lang(val language: String, val script: String? = null, val region: String? = null) {
    /** CaptionLanguage.bcp47: "zh-Hant-TW", "en-US", "sr-Latn-RS". */
    val tag: String get() = listOfNotNull(language, script, region).joinToString("-")

    /** The script it is written in: its own, else the likely one (Swift's `maximalIdentifier`). */
    val fullScript: String get() = script ?: LikelyScripts.of(language, region)

    override fun toString() = tag

    companion object {
        /** "en_GB", "en-GB", "zh-Hant-TW"; variants and extensions are dropped ("en-US-u-fw-mon", Android 14's regional
         *  preferences, is en-US). Legacy codes become today's (iw → he, tl → fil), as Apple's do. */
        fun of(id: String): Lang {
            val parts = id.replace('_', '-').split('-').filter { it.isNotEmpty() }
            val language = LEGACY[parts.firstOrNull()?.lowercase() ?: ""] ?: parts.firstOrNull()?.lowercase() ?: ""
            var script: String? = null
            var region: String? = null
            for (p in parts.drop(1)) {
                if (p.length == 1) break   // "-u-...", "-x-...": an extension, nothing after it is a subtag of ours
                when {
                    script == null && region == null && p.length == 4 && p.all(Char::isLetter) ->
                        script = p.lowercase().replaceFirstChar(Char::uppercaseChar)
                    region == null && ((p.length == 2 && p.all(Char::isLetter)) || (p.length == 3 && p.all(Char::isDigit))) ->
                        region = p.uppercase()
                }
            }
            // Apple writes a language's usual script out of the tag (sr-Cyrl-RS → sr-RS, uz-Latn → uz, ja-Jpan-JP →
            // ja-JP) but keeps it for a few (zh-Hans-CN, ko-Kore-KR, sd-Arab-PK); checked on macOS 26 for #440.
            if (script != null && language !in KEEPS_SCRIPT && script == LikelyScripts.of(language, null)) script = null
            return Lang(language, script, region)
        }

        private val KEEPS_SCRIPT = setOf("zh", "yue", "ko", "ks", "sd", "shi")
        private val LEGACY = mapOf("iw" to "he", "in" to "id", "ji" to "yi", "jw" to "jv", "tl" to "fil")
    }
}

/**
 * The script a language is usually written in, by CLDR's likely subtags (what Swift's `maximalIdentifier` uses), for
 * the languages Seal can meet. Anything not listed is Latin. Checked against the Swift answers by the parity test.
 */
object LikelyScripts {
    private val byLanguage = mapOf(
        "ru" to "Cyrl", "uk" to "Cyrl", "be" to "Cyrl", "bg" to "Cyrl", "mk" to "Cyrl", "kk" to "Cyrl", "ky" to "Cyrl",
        "tg" to "Cyrl", "mn" to "Cyrl", "sr" to "Cyrl", "el" to "Grek", "he" to "Hebr", "yi" to "Hebr", "ar" to "Arab",
        "fa" to "Arab", "ur" to "Aran", "ps" to "Arab", "sd" to "Arab", "ug" to "Arab", "hi" to "Deva", "mr" to "Deva",
        "ne" to "Deva", "bn" to "Beng", "as" to "Beng", "ta" to "Taml", "te" to "Telu", "gu" to "Gujr", "pa" to "Guru",
        "kn" to "Knda", "ml" to "Mlym", "or" to "Orya", "si" to "Sinh", "th" to "Thai", "lo" to "Laoo", "km" to "Khmr",
        "my" to "Mymr", "ka" to "Geor", "hy" to "Armn", "am" to "Ethi", "ti" to "Ethi", "ja" to "Jpan", "ko" to "Kore",
        "zh" to "Hans", "yue" to "Hant", "dv" to "Thaa", "bo" to "Tibt",
    )

    fun of(language: String, region: String?): String = when (language) {
        "zh" -> if (region == "TW" || region == "HK" || region == "MO") "Hant" else "Hans"
        "yue" -> if (region == "CN") "Hans" else "Hant"
        "sr" -> if (region == "ME" || region == "XK") "Latn" else "Cyrl"
        "pa" -> if (region == "PK") "Aran" else "Guru"
        "uz" -> if (region == "AF") "Arab" else "Latn"
        "az" -> if (region == "IR" || region == "IQ") "Arab" else "Latn"
        else -> byLanguage[language] ?: "Latn"
    }

    /** The region a language is mainly spoken in (the `maximalIdentifier`'s region), for "the language's main region". */
    fun mainRegion(language: String, script: String?): String? = when (language) {
        "zh" -> if (script == "Hant") "TW" else "CN"
        "yue" -> if (script == "Hans") "CN" else "HK"
        "en" -> "US"; "es" -> "ES"; "fr" -> "FR"; "de" -> "DE"; "it" -> "IT"; "pt" -> "BR"; "nl" -> "NL"; "sv" -> "SE"
        "da" -> "DK"; "nb", "nn", "no" -> "NO"; "fi" -> "FI"; "pl" -> "PL"; "cs" -> "CZ"; "sk" -> "SK"; "hu" -> "HU"
        "ro" -> "RO"; "hr" -> "HR"; "sr" -> if (script == "Latn") "RS" else "RS"; "bs" -> "BA"; "sl" -> "SI"; "ru" -> "RU"
        "uk" -> "UA"; "be" -> "BY"; "bg" -> "BG"; "mk" -> "MK"; "el" -> "GR"; "he" -> "IL"; "ar" -> "EG"; "fa" -> "IR"
        "ur" -> "PK"; "hi" -> "IN"; "bn" -> "BD"; "ta" -> "IN"; "te" -> "IN"; "mr" -> "IN"; "gu" -> "IN"; "pa" -> if (script == "Arab" || script == "Aran") "PK" else "IN"
        "ja" -> "JP"; "ko" -> "KR"; "th" -> "TH"; "vi" -> "VN"; "id" -> "ID"; "ms" -> "MY"; "fil" -> "PH"; "sw" -> "TZ"
        "tr" -> "TR"; "ca" -> "ES"; "eu" -> "ES"; "gl" -> "ES"; "cy" -> "GB"; "ga" -> "IE"; "et" -> "EE"; "lv" -> "LV"
        "lt" -> "LT"; "is" -> "IS"; "mt" -> "MT"; "af" -> "ZA"; "zu" -> "ZA"; "xh" -> "ZA"; "kk" -> "KZ"; "uz" -> if (script == "Arab") "AF" else "UZ"
        "az" -> "AZ"; "ka" -> "GE"; "hy" -> "AM"; "am" -> "ET"; "km" -> "KH"; "lo" -> "LA"; "my" -> "MM"; "si" -> "LK"
        "ne" -> "NP"; "kn" -> "IN"; "ml" -> "IN"; "yo" -> "NG"; "ha" -> "NG"; "ig" -> "NG"; "so" -> "SO"
        else -> null
    }
}
