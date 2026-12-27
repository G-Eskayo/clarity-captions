package com.gileskayo.seal

import com.gileskayo.seal.model.CaptionLines

/**
 * The iPhone's demo conversation (Apps/Spike/Sources/DemoMode.swift, `-ClarityDemoStatic`), word for word, for
 * screenshots side by side with the iPhone simulator. Debug builds only (MainActivity checks BuildConfig.DEBUG):
 *   adb shell am start -n com.gileskayo.captions/com.gileskayo.seal.MainActivity --es demo static|paused --es theme paper|harbor
 * The speaker labels are drawn as the iPhone draws them; telling speakers apart live is plan step 4.
 */
object Demo {
    private sealed interface Step
    private data class Line(val speaker: Int, val text: String) : Step
    private data class Sound(val text: String) : Step

    private val script: List<Step> = listOf(
        Line(0, "Is it on? Say something so we can see."),
        Line(1, "Hi. My words are showing up on the screen."),
        Line(0, "It works in airplane mode too. Nothing leaves the phone."),
        Sound("[Laughter]"),
        Line(1, "And it starts a new line when someone else talks?"),
        Line(0, "When the voice changes, yes. It can mix up voices that sound alike."),
        Line(1, "Good to know. So what should we try first"),
    )

    /** Every line final but the last, as `-ClarityDemoStatic` plays it. */
    fun static(lines: CaptionLines) {
        script.forEachIndexed { i, step ->
            val final = i < script.size - 1
            when (step) {
                is Line -> lines.addLine(step.text, final, speaker = step.speaker)
                is Sound -> lines.addLine(step.text, final, isSound = true)
            }
        }
    }
}

/**
 * Debug screenshots only (--es languages iphone): the iPhone's own demo language list (CaptionLanguagePage.swift's
 * DemoLanguages, what Apple's engine reported on the Mini, plus Seal's own languages), so the language page can be
 * compared with the iPhone's row for row, a right-to-left language (Hebrew) included. A real Android build lists only
 * what its own packs caption ([com.gileskayo.seal.packs.LanguagePacks.parakeet]).
 */
object DemoLanguages {
    private val speech = listOf("de-AT", "de-CH", "de-DE", "en-AU", "en-CA", "en-GB", "en-IE", "en-IN", "en-NZ", "en-SG", "en-US",
        "en-ZA", "es-CL", "es-ES", "es-MX", "es-US", "fr-BE", "fr-CA", "fr-CH", "fr-FR", "it-CH", "it-IT",
        "ja-JP", "ko-KR", "pt-BR", "pt-PT", "yue-CN", "zh-CN", "zh-HK", "zh-TW")
    /** CaptionEngineRouting.sealOnlyLocales, then Hebrew and Greek (their packs, #337 / #331). */
    private val seal = listOf("cs-CZ", "da-DK", "fi-FI", "hr-HR", "hu-HU", "nl-NL", "pl-PL", "ro-RO", "ru-RU", "sk-SK", "sv-SE", "uk-UA",
        "sr-RS", "he-IL", "el-GR")
    /** A phone set to English with Spanish captions, plus Parakeet's languages in the Debug app; in the pack demo
     *  (-ClarityDemoPack) Seal's own pack isn't here yet, so only Apple's two are, as on the iPhone. */
    fun installed(packDemo: Boolean): List<com.gileskayo.seal.model.Lang> =
        (listOf("en-US", "es-ES") + if (packDemo) emptyList() else seal.dropLast(2)).map(com.gileskayo.seal.model.Lang::of)

    fun packs(english: com.gileskayo.seal.packs.PackSpec) =
        com.gileskayo.seal.packs.LanguagePacks(listOf(english to (speech + seal).map(com.gileskayo.seal.model.Lang::of)))
}
