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

    /**
     * `-ClarityDemoSounds` (#394, #438): the calls the live engines make, in their order and at their times, through the
     * real line, label and sound paths. The doorbell rings while "Did you want more coffee" is still being said. The
     * speaker engine is a stand-in that knows who said what (slot 0 and slot 1), as the iPhone's demo passes speakers.
     */
    fun sounds(lines: CaptionLines) {
        val said = listOf(
            Triple(0, "Oh, I love this one.", 1.0 to 2.5), Triple(1, "We danced to it at your wedding.", 3.0 to 5.0),
            Triple(0, "Did you want more coffee, or are you all right for now?", 6.0 to 10.0),
            Triple(1, "I'm fine. Who's at the door?", 10.5 to 12.0), Triple(0, "I'll go and see", 16.0 to 17.0),
        )
        val segments = said.map { (who, _, r) -> com.gileskayo.seal.model.SpeakerSegment(who, r.first, r.second) }
        lines.labeler = com.gileskayo.seal.model.LineLabeler({ segments })
        fun ms(s: Double) = (s * 1000).toLong()
        fun words(text: String, from: Double, to: Double): List<com.gileskayo.seal.measure.CaptionWord> {
            val w = text.split(' ')
            val step = (to - from) / w.size
            return w.mapIndexed { i, t -> com.gileskayo.seal.measure.CaptionWord(t, from + i * step, from + (i + 1) * step) }
        }
        fun say(i: Int, isFinal: Boolean, text: String = said[i].second, to: Double = said[i].third.second) {
            val ws = words(text, said[i].third.first, to)
            if (isFinal) lines.apply(ws, emptyList(), ms(to)) else lines.apply(emptyList(), ws, ms(to))
        }
        lines.hearSound(com.gileskayo.seal.model.SoundLabelKind.MUSIC, ms(0.0))
        say(0, true)
        say(1, true)
        say(2, false, "Did you want more coffee,", 8.0)
        lines.hearSound(com.gileskayo.seal.model.SoundLabelKind.DOORBELL, ms(8.2))
        say(2, true)
        say(3, true)
        lines.hearSound(com.gileskayo.seal.model.SoundLabelKind.MUSIC_STOPS, ms(15.0))
        say(4, false)
    }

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

/**
 * Debug screenshots only (--es saved ...): the iPhone's seedDemoSaved (ContentView.swift), the three saved
 * conversations of mock-up round2/02, word for word and at the same times; and the states the pairs need beyond it.
 */
object DemoSaved {
    private val iphone = listOf(
        Triple(-1, 19 to 12, "Speaker 1: So we finally tried the new place on Fifth, Luigi's.\nSpeaker 2: Oh, how was it? I heard the pasta is homemade."),
        Triple(0, 8 to 55, "Speaker 2: It's catching every word, even from across the table.\nSpeaker 1: That's the idea."),
        Triple(0, 8 to 56, "Speaker 1: Happy birthday, Mom. Watch the screen while we talk.\nSpeaker 2: Oh, I can read all of it!"),
    )
    /** Right-to-left words: Hebrew, then Arabic, as Seal would save them. */
    const val RTL = "Speaker 1: שלום, מה שלומך היום?\nSpeaker 2: טוב מאוד, תודה. אני קוראת הכול על המסך.\nSpeaker 1: مرحبا، كيف حالك؟\nSpeaker 2: بخير، شكرا. أستطيع قراءة كل شيء."

    fun seed(store: com.gileskayo.seal.model.SavedConversationStore, kind: String, now: java.time.Instant) {
        store.deleteAll()
        val zone = java.time.ZoneId.systemDefault()
        val today = now.atZone(zone).toLocalDate()
        fun at(days: Int, hm: Pair<Int, Int>) = today.plusDays(days.toLong()).atTime(hm.first, hm.second).atZone(zone).toInstant()
        fun put(whenAt: java.time.Instant, text: String) =
            store.save(com.gileskayo.seal.model.SavedConversation(com.gileskayo.seal.model.SavedConversation.newId(), whenAt, whenAt, text))
        when (kind) {
            "empty" -> Unit
            "rtl" -> { for ((d, hm, text) in iphone.take(2)) put(at(d, hm), text); put(at(0, 8 to 56), RTL) }
            "huge" -> put(at(0, 8 to 56), buildString { repeat(40_000) { append("Speaker ${it % 2 + 1}: Line ${it + 1} of a very long conversation.\n") } })
            else -> {
                for ((d, hm, text) in iphone) put(at(d, hm), text)
                if (kind == "corrupt") java.io.File(store.directory, "${com.gileskayo.seal.model.SavedConversation.newId()}.json").writeText("{\"id\": \"cut off mid-wr")
            }
        }
    }

}

/**
 * Debug only (--es facetoface choose|one|both|repick|paused|resumed, the iPhone's -ClarityDemoFaceToFaceUntil): the
 * iPhone's #208 flow, word for word, through the real split and its session: her half picks English, the other half
 * Español, they talk at a ticket counter, she opens her list and keeps English, captions stop on their own, and Start
 * carries on. Only the engines' words and the translations are stand-ins (DemoMode.faceToFaceScript), as on the
 * simulator. Speaker 0 is the other person (Spanish), speaker 1 her (English).
 */
object DemoFaceToFace {
    data class Said(val speaker: Int, val said: String, val translated: String)

    val script = listOf(
        Said(0, "Hola, buenas tardes. ¿En qué le puedo ayudar?", "Hi, good afternoon. How can I help you?"),
        Said(1, "I need the train to the airport.", "Necesito el tren al aeropuerto."),
        Said(0, "Sale del andén cuatro, cada veinte minutos.", "It leaves from platform four, every twenty minutes."),
        Said(1, "Do I buy the ticket here or on the train?", "¿Compro el billete aquí o en el tren?"),
        Said(0, "Aquí, en la máquina. Acepta tarjeta.", "Here, at the machine. It takes cards."),
        Said(1, "Great, thank you so much", "Genial, muchas gracias"),
    )
    /** What she says while only her half has picked (the other person is still finding theirs). */
    val opening = Said(0, "Hi! Could you tap your language up there?", "¡Hola! ¿Puede tocar su idioma ahí arriba?")
    /** After Start in the paused split, the conversation carries on. */
    val resumed = listOf(
        Said(0, "¿Necesita algo más para el viaje?", "Do you need anything else for the trip?"),
        Said(1, "No, that's everything. Thanks again!", "No, eso es todo. ¡Gracias de nuevo!"),
    )

    enum class Step { CHOOSE, ONE, BOTH, REPICK, PAUSED, RESUMED }

    /** The stand-in translation of a line, or null (DemoMode.faceToFaceTranslation). */
    fun translation(of: String): String? =
        (listOf(opening) + script + resumed).firstOrNull { it.said.startsWith(of) || of.startsWith(it.said) }?.translated

    /** The iPad's ready languages (the owner's example on #199), every pair downloaded. one: only English is ready. */
    fun ready(onlyOne: Boolean): com.gileskayo.seal.model.FaceToFaceReadyLanguages {
        val all = listOf("en-US", "fr-FR", "es-ES").map(com.gileskayo.seal.model.Lang::of)
        return com.gileskayo.seal.model.FaceToFaceReadyLanguages(all, if (onlyOne) all.take(1) else all) { _, _ -> true }
    }
}
