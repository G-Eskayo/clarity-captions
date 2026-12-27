package com.gileskayo.seal.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MainScreenTest {
    @Test fun theControlSaysWhatTheIPhoneSays() {
        assertEquals("Start captions", PrimaryControl.of(CaptionState.Idle).title)
        assertEquals("Getting ready…", PrimaryControl.of(CaptionState.Preparing).title)
        assertFalse(PrimaryControl.of(CaptionState.Preparing).isEnabled)
        val stop = PrimaryControl.of(CaptionState.Listening)
        assertTrue(stop.compact); assertEquals(ControlAction.STOP, stop.action); assertEquals("Stop captions", stop.accessibilityLabel)
        assertEquals("Start again", PrimaryControl.of(CaptionState.Failed("x")).title)
    }

    @Test fun statusWords() {
        assertEquals("Ready", StatusWords.headline(CaptionState.Idle, hasConversation = false))
        assertEquals("Paused", StatusWords.headline(CaptionState.Idle, hasConversation = true))
        assertEquals("Listening", StatusWords.headline(CaptionState.Listening, true))
        assertEquals("Captions stopped", StatusWords.headline(CaptionState.Failed("why"), false))
        assertEquals("why", StatusWords.detail(CaptionState.Failed("why")))
    }

    /** Denied, denied for good, then turned on in Settings: the screen must follow every step. */
    @Test fun microphoneDeniedThenGrantedLaterFromSettings() {
        var s: CaptionState = CaptionState.Idle
        // First no: Android can still ask, so Start asks again.
        s = MicrophoneAccess.answered(granted = false, canAskAgain = true)
        assertEquals(CaptionState.MicrophoneOff(canAsk = true), s)
        assertEquals(ControlAction.START, PrimaryControl.of(s).action)
        // Second no: only Settings can turn it on now.
        s = MicrophoneAccess.answered(granted = false, canAskAgain = false)
        assertEquals(ControlAction.OPEN_SETTINGS, PrimaryControl.of(s).action)
        assertEquals("Open Settings", PrimaryControl.of(s).title)
        assertEquals("The microphone is off.", StatusWords.headline(s, false))
        // Back from Settings without turning it on: unchanged.
        s = MicrophoneAccess.resumed(granted = false, canAskAgain = false, current = s)
        assertEquals(ControlAction.OPEN_SETTINGS, PrimaryControl.of(s).action)
        // Turned on in Settings: ready to start, no leftover message.
        s = MicrophoneAccess.resumed(granted = true, canAskAgain = false, current = s)
        assertEquals(CaptionState.Idle, s)
        assertEquals(null, StatusWords.detail(s))
    }

    @Test fun grantedAtTheQuestionStartsCaptions() {
        assertEquals(CaptionState.Preparing, MicrophoneAccess.answered(granted = true, canAskAgain = false))
    }

    @Test fun permissionTakenAwayWhileCaptioningStops() {
        assertEquals(CaptionState.MicrophoneOff(false),
            MicrophoneAccess.resumed(granted = false, canAskAgain = false, current = CaptionState.Listening))
    }

    @Test fun resumingWithPermissionNeverInterruptsCaptioning() {
        assertEquals(CaptionState.Listening, MicrophoneAccess.resumed(true, false, CaptionState.Listening))
        assertEquals(CaptionState.Idle, MicrophoneAccess.resumed(false, false, CaptionState.Idle))   // never asked yet
    }
}
