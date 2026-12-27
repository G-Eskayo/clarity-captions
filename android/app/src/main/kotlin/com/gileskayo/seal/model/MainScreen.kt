package com.gileskayo.seal.model

/**
 * The captions screen's state, words and single control, ported from the iPhone's
 * Packages/CaptionCore/Sources/CaptionCore/MainScreen.swift and FirstRun.swift. Same states, same words.
 */
sealed interface CaptionState {
    data object Idle : CaptionState
    data object Preparing : CaptionState
    data object Listening : CaptionState
    data class Failed(val reason: String) : CaptionState
    /** No microphone permission (Android asks on the captions screen; the iPhone asks during first run). */
    data class MicrophoneOff(val canAsk: Boolean) : CaptionState
    /** Settings' "Stop when it's quiet" ended it (ADR 0019): no captioned speech for [minutes]. */
    data class PausedQuiet(val minutes: Int) : CaptionState
}

enum class ControlAction { START, STOP, NONE, OPEN_SETTINGS }

/** The one control at the bottom (ADR 0013): a wide pill, or the small red Stop circle while captioning. */
data class PrimaryControl(val title: String, val action: ControlAction, val isEnabled: Boolean, val compact: Boolean = false) {
    /** What TalkBack says; the compact circle shows only an X, so it needs a real name. */
    val accessibilityLabel: String get() = if (compact) "Stop captions" else title

    companion object {
        const val COMPACT_DIAMETER_DP = 56f

        fun of(state: CaptionState): PrimaryControl = when (state) {
            CaptionState.Idle -> PrimaryControl("Start captions", ControlAction.START, true)
            CaptionState.Preparing -> PrimaryControl("Getting ready…", ControlAction.NONE, false)
            CaptionState.Listening -> PrimaryControl("Stop", ControlAction.STOP, true, compact = true)
            is CaptionState.Failed, is CaptionState.PausedQuiet -> PrimaryControl("Start again", ControlAction.START, true)
            // FirstRunCopy(.microphoneDenied).button. While Android can still show its own question, Start asks it.
            is CaptionState.MicrophoneOff ->
                if (state.canAsk) PrimaryControl("Start captions", ControlAction.START, true)
                else PrimaryControl("Open Settings", ControlAction.OPEN_SETTINGS, true)
        }
    }
}

/** Plain-language status (StatusWords). Technical reasons are the detail line, never the headline. */
object StatusWords {
    fun headline(state: CaptionState, hasConversation: Boolean): String = when (state) {
        CaptionState.Idle -> if (hasConversation) "Paused" else "Ready"
        CaptionState.Preparing -> "Getting ready…"
        CaptionState.Listening -> "Listening"
        is CaptionState.Failed -> "Captions stopped"
        is CaptionState.MicrophoneOff -> "The microphone is off."
        is CaptionState.PausedQuiet -> "Captions paused"
    }

    fun detail(state: CaptionState): String? = when (state) {
        is CaptionState.Failed -> state.reason
        is CaptionState.MicrophoneOff -> if (state.canAsk) "Seal needs the microphone. What it hears stays on this phone."
            else "Captions need it. Open Settings and turn on Microphone for Seal Speak."
        is CaptionState.PausedQuiet -> "No one talked for ${state.minutes} minutes"
        else -> null
    }

    /** While listening, what the room is doing changes the words (#438): the same for all but "can't hear". */
    fun headline(state: CaptionState, activity: ListeningActivity?, hasConversation: Boolean): String {
        if (state != CaptionState.Listening || activity == null) return headline(state, hasConversation)
        return if (activity == ListeningActivity.CANT_HEAR_ANYTHING) "I can't hear anything" else "Listening"
    }

    /** The second line: "No one is talking right now", or the microphone question; otherwise [detail]. */
    fun secondLine(state: CaptionState, activity: ListeningActivity?): String? {
        if (state != CaptionState.Listening || activity == null) return detail(state)
        return when (activity) {
            ListeningActivity.ACTIVELY_LISTENING -> null
            ListeningActivity.NO_ONE_TALKING -> "No one is talking right now"
            ListeningActivity.CANT_HEAR_ANYTHING -> "Is something covering the microphone?"
        }
    }

    /** What TalkBack announces when the activity changes (StatusWords.announcement(for:activity:)). */
    fun announcement(state: CaptionState, activity: ListeningActivity?, hasConversation: Boolean = false): String {
        val head = headline(state, activity, hasConversation)
        return secondLine(state, activity)?.let { "$head. $it" } ?: head
    }
}

/**
 * The microphone question on Android, which the iPhone asks in first run. Android shows its own question only until
 * the person says no twice (or "don't ask again"); after that only the app's page in Settings can turn it on, and the
 * screen must notice when they come back from there.
 */
object MicrophoneAccess {
    /** After Android's own question: granted starts captions; no shows why, and how to turn it on. */
    fun answered(granted: Boolean, canAskAgain: Boolean): CaptionState =
        if (granted) CaptionState.Preparing else CaptionState.MicrophoneOff(canAskAgain)

    /**
     * When the screen comes back to the front (perhaps from Settings): permission turned on there clears the message;
     * turned off there while captioning (Android kills the app then, but be safe) shows it. Otherwise nothing changes.
     */
    fun resumed(granted: Boolean, canAskAgain: Boolean, current: CaptionState): CaptionState = when {
        granted && current is CaptionState.MicrophoneOff -> CaptionState.Idle
        !granted && (current is CaptionState.Listening || current is CaptionState.Preparing) -> CaptionState.MicrophoneOff(canAskAgain)
        !granted && current is CaptionState.MicrophoneOff -> CaptionState.MicrophoneOff(canAskAgain)
        else -> current
    }
}
