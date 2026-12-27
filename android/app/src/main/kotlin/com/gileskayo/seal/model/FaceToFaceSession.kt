package com.gileskayo.seal.model

/**
 * The face-to-face split's flow (#443), the iPhone's CaptionModel.startFaceToFace / pickFaceToFace /
 * openFaceToFaceList / performInSplit / leaveFaceToFace (ContentView.swift), over a [FaceToFaceSplit]. Pure Kotlin:
 * the captions it starts and stops are behind [Engines], so every rule is tested on the JVM.
 *
 * The owner's rules it keeps (#208, #245): the button opens the split only with two languages ready (else the setup);
 * nothing captions until a half picks; Stop leaves in every state, at once, never waiting on an engine; captions that
 * stop on their own leave it paused with Start in her half; leaving keeps exactly the lines the split showed.
 */
class FaceToFaceSession(private val features: SealFeatures, private val engines: Engines) {
    /** What the split starts and stops, and the conversation's lines it reads and trims. */
    interface Engines {
        val lines: List<CaptionLine>
        /** Stop whatever captions run (one-way or the split's). Returns at once; a stop it causes is not "on their own". */
        fun stop()
        /** Start captions for the split's [captions]. */
        fun start(captions: FaceToFaceSplit.Captions)
        fun remove(ids: Set<Long>)
    }

    /** From the Face to face button until Stop (only Stop, or Android's back gesture, leaves). */
    var isOpen = false
        private set
    var split = FaceToFaceSplit()
        private set
    /** The languages each half's list offers, read when the split opens. */
    var ready = FaceToFaceReadyLanguages.none
        private set
    /** Face to face was tapped with fewer than two languages ready: the screen opens the setup and clears this. */
    var needsSetup = false
    /** Which half each voice is; the engines set it as they match voices (the demo places them by hand). */
    var voices: VoiceHalves = SpeakerSides()
    private var stopping = false

    /** The Face to face button. One-way captions stop and the split opens with both lists; false when it didn't open. */
    fun open(readyLanguages: FaceToFaceReadyLanguages): Boolean {
        if (!features.offersFaceToFace || isOpen) return false
        if (readyLanguages.opening != FaceToFaceReadyLanguages.Opening.SPLIT) { needsSetup = true; return false }
        stopQuietly()
        ready = readyLanguages
        voices = SpeakerSides()
        split = FaceToFaceSplit.opening(engines.lines)
        isOpen = true
        return true
    }

    /** A language tapped in a half's list: that half starts (both picked: both restart in the new pair). */
    fun pick(l: Lang, half: FaceToFaceHalf) {
        if (!isOpen) return
        val p = split.pick(l, half)
        split = p.split
        if (p.restarts) restart()
    }

    /** A half's language name tapped at the middle line: its list again. Captions carry on. */
    fun openList(half: FaceToFaceHalf) {
        if (isOpen) split = split.openList(half)
    }

    /** Her half's control: Stop leaves; Start (paused) carries on with both halves' languages. */
    fun perform(control: FaceToFaceSplit.Control) = when (control) {
        FaceToFaceSplit.Control.START -> split.resume()?.let { split = it; restart() } ?: Unit
        FaceToFaceSplit.Control.STOP -> leave()
    }

    /** Never trapped: leaves in every state, at once. Keeps exactly the lines the split showed. */
    fun leave() {
        if (!isOpen) return
        stopQuietly()
        endSession()
        val hidden = engines.lines.filterNot { split.isShown(it, voices) }.map { it.id }.toSet()
        engines.remove(hidden)
        isOpen = false
        split = FaceToFaceSplit()
        voices = SpeakerSides()
    }

    /** Android's back gesture (the iPhone has none): leaves the split, as Stop does. True when it was used. */
    fun back(): Boolean {
        if (!isOpen) return false
        leave()
        return true
    }

    /** The captions ended (idle, failed, the quiet stop). Not caused by the split itself: it stays, paused. */
    fun captionsEnded() {
        if (!isOpen) return
        endSession()
        if (!stopping) split = split.stoppedOnTheirOwn()
    }

    /** The lines the split shows, and the half each belongs to. */
    fun shownLines(): List<CaptionLine> = split.shown(engines.lines, voices)
    fun half(line: CaptionLine): FaceToFaceHalf? = split.half(line, voices)

    private fun restart() {
        stopQuietly()
        if (!isOpen) return
        endSession()
        if (split.isPaused) return
        val captions = split.captions ?: return
        voices = SpeakerSides()
        split = split.sessionStarted()
        engines.start(captions)
    }

    private fun stopQuietly() {
        stopping = true
        try { engines.stop() } finally { stopping = false }
    }

    private fun endSession() {
        val ended = split.sessionEnded(engines.lines, voices)
        split = ended.split
        if (ended.gone.isNotEmpty()) engines.remove(ended.gone)
    }
}
