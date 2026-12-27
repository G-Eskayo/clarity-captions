package com.gileskayo.seal.packs

/** Where getting the caption language ready stands (the iPhone's first-run speech-model step, #437). */
sealed class SetupState {
    /** Looking for the pack and checking it (the first look at a new version hashes every file). */
    object Checking : SetupState()
    data class Downloading(val progress: Double) : SetupState()
    data class Stopped(val problem: DownloadProblem) : SetupState()
    data class Ready(val place: PackPlace) : SetupState()
}

/** What the setup screen says (CaptionCore `FirstRunCopy`): title, message, and its one button if it has one. */
data class SetupCopy(val title: String, val message: String, val button: String?) {
    companion object {
        fun of(state: SetupState, language: String = "English"): SetupCopy = when (state) {
            // The iPhone's "Getting ready" step: a moment, once.
            SetupState.Checking, is SetupState.Ready ->
                SetupCopy("Getting ready", "Seal is setting up on this phone. It takes a moment, once.", null)
            is SetupState.Downloading ->
                SetupCopy("Learning $language", "A one-time download. Please keep Wi-Fi on. It only happens once.", null)
            is SetupState.Stopped -> when (val p = state.problem) {
                // Waiting for Wi-Fi isn't a failure: the step's own title, the size, and Use mobile data.
                is DownloadProblem.MobileData -> SetupCopy("Learning $language", p.message(language), p.button)
                // Android only: an install-time pack that isn't whole. Nothing to download; reinstalling fixes it.
                DownloadProblem.Reinstall -> SetupCopy("Seal couldn't get ready.", p.message(language), p.button)
                else -> SetupCopy("The download didn't finish.", p.message(language), p.button)
            }
        }

        /** "42%": whole percent, rounded down, so 100% only shows when it is done. */
        fun percent(progress: Double): String = "${(progress.coerceIn(0.0, 1.0) * 100 + 1e-4).toInt()}%"   // 0.42f is 0.4199999…
    }
}
