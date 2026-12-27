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
