package com.gileskayo.seal.model

/**
 * One line on the Credits page (CaptionCore CreditsEntry, #120): a name and one short line. The full licence texts
 * (assets/NOTICE.md, written by android/tools/make_notice.py) are one tap further and carry every notice.
 *
 * Android ships different code from the iPhone, so the entries differ: sherpa-onnx takes Apple Speech's place, and
 * there is no FluidAudio or Sortformer yet (speaker labels are plan step 4). The fonts are the same.
 */
data class CreditsEntry(val name: String, val line: String, /** The NOTICE.md heading this entry credits. */ val notice: String) {
    companion object {
        const val INTRO = "Seal is built on free, open work by these people."

        val all = listOf(
            CreditsEntry("sherpa-onnx", "Speech to text, on this phone. Apache 2.0.", "sherpa-onnx"),
            CreditsEntry("OpenDyslexic", "Abbie Gonzalez. Bitstream Vera license.", "OpenDyslexic (font)"),
            CreditsEntry("Atkinson Hyperlegible", "Braille Institute. SIL Open Font License.", "Atkinson Hyperlegible (font)"),
        )

        /** Bundled works credited only in the full licence texts, as the iPhone does for its speech models (#150). */
        val coveredByFullLicenseTexts = listOf(
            "Parakeet TDT 0.6B v3 (speech model)", "ONNX Runtime", "Swift standard library and runtime", "LLVM libc++",
            "AndroidX, Jetpack Compose and Kotlin", "Play Asset Delivery",
        )
    }
}
