package com.gileskayo.seal

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.gileskayo.seal.model.CaptionAlphabet
import com.gileskayo.seal.model.CaptionLine
import com.gileskayo.seal.model.CaptionState
import com.gileskayo.seal.model.CaptionStyle
import com.gileskayo.seal.model.FaceToFace
import com.gileskayo.seal.model.FaceToFaceHalf
import com.gileskayo.seal.model.FaceToFaceReadyLanguages
import com.gileskayo.seal.model.FaceToFaceSession
import com.gileskayo.seal.model.FaceToFaceSplit
import com.gileskayo.seal.model.FaceToFaceStatus
import com.gileskayo.seal.model.Lang
import com.gileskayo.seal.model.PrimaryControl
import com.gileskayo.seal.model.SealFeatures
import com.gileskayo.seal.model.SpeakerSides
import com.gileskayo.seal.model.inSplit
import com.gileskayo.seal.ui.FaceToFaceHalfUi
import com.gileskayo.seal.ui.FaceToFaceUi
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The split on the phone (#443): a [FaceToFaceSession] over the captions controller, as Compose state. Android has no
 * second speech engine, voice matcher or translator yet (they come with translation, 1.2), so outside the debug demo the
 * session runs the one caption engine and translates nothing; a 1.1 build never opens the split (SealFeatures).
 *
 * The debug demo (--es facetoface <step>) plays the iPhone's own flow (CaptionModel.runFaceToFaceFlow and
 * runSplitDemo), with its stand-in engines' words, voices and translations, at the iPhone's timings.
 */
class FaceToFaceHost(
    private val features: SealFeatures,
    private val controller: CaptionsController,
    private val scope: CoroutineScope,
    /** Debug demos only: the stand-in engines and translations, and how fast the flow plays (0: at once). */
    private val demo: Boolean,
    private val demoSpeed: Double = 1.0,
) {
    /** Bumped after every change, so Compose reads the session again. */
    private var version by mutableStateOf(0)
    private var player: Job? = null
    private var round = 0

    private val engines: FaceToFaceSession.Engines = object : FaceToFaceSession.Engines {
        override val lines: List<CaptionLine> get() = controller.lines
        override fun stop() {
            if (demo) {
                player?.cancel(); player = null
                val was = controller.state == CaptionState.Listening || controller.state == CaptionState.Preparing
                controller.state = CaptionState.Idle
                // As the controller's own stop: words on screen get the dim, seen once the split is left.
                controller.veilShown = controller.lines.isNotEmpty()
                if (was) session.captionsEnded()
            } else if (controller.isRunning) controller.stop()
        }
        override fun start(captions: FaceToFaceSplit.Captions) {
            if (demo) play(captions) else controller.start()
        }
        override fun remove(ids: Set<Long>) = controller.removeLines(ids)
    }

    val session: FaceToFaceSession = FaceToFaceSession(features, engines)

    val isOpen: Boolean get() { version; return session.isOpen }
    val needsSetup: Boolean get() { version; return session.needsSetup }

    private fun changed() { version++ }

    /** The languages ready for the split: none on Android until it has a translator (1.2); the demo has the iPad's. */
    private fun readyLanguages(): FaceToFaceReadyLanguages = if (demo) DemoFaceToFace.ready(onlyOne = false) else FaceToFaceReadyLanguages.none

    fun open(ready: FaceToFaceReadyLanguages = readyLanguages()) { session.open(ready); changed() }
    fun pick(half: FaceToFaceHalf, index: Int) {
        val list = choices(half) ?: return
        list.getOrNull(index)?.let { session.pick(it, half) }
        changed()
    }
    fun pickAgain(half: FaceToFaceHalf) { session.openList(half); changed() }
    fun perform() { session.perform(session.split.control); changed() }
    fun leave() { session.leave(); changed() }
    fun back(): Boolean = session.back().also { changed() }
    fun setupShown() { session.needsSetup = false; changed() }

    /** The captions stopped (the controller's state left Listening): not the split's own stop, so it stays, paused. */
    fun captionsEnded() { session.captionsEnded(); changed() }

    private fun choices(half: FaceToFaceHalf): List<Lang>? =
        if (session.split.showsList(half)) session.ready.choices(half, session.split) else null

    /** A line's words in the language of the half that reads them; nothing until both halves have picked. */
    private fun translation(line: CaptionLine, @Suppress("UNUSED_PARAMETER") into: FaceToFaceHalf): String? =
        if (demo && session.split.languagePair != null) DemoFaceToFace.translation(line.text) else null

    fun ui(style: CaptionStyle, state: CaptionState, tablet: Boolean, reduceMotion: Boolean, demoOpensNewestSaid: Boolean): FaceToFaceUi {
        version
        val split = session.split
        val lines = session.shownLines()
        fun half(h: FaceToFaceHalf) = FaceToFaceHalfUi(
            entries = FaceToFace.entries(h, lines, session::half, ::translation),
            language = split.language(h)?.let(FaceToFace::nameInItself) ?: "",
            alphabet = CaptionAlphabet.of(split.language(h) ?: Lang.of("en-US")),
            choices = choices(h)?.map(FaceToFace::nameInItself),
            status = FaceToFaceStatus.of(h, split, state).words(h),
        )
        return FaceToFaceUi(style, half(FaceToFaceHalf.OWNER), half(FaceToFaceHalf.PARTNER), PrimaryControl.inSplit(split.control),
            split.offersLeaveBesideStart, tablet, reduceMotion, demoOpensNewestSaid)
    }

    // MARK: the debug demo

    private suspend fun pause(seconds: Double) { if (demoSpeed > 0) delay((seconds * 1000 / demoSpeed).toLong()) }

    /** The iPhone's runSplitDemo: one half picked, her opening line, as said; both, the ticket-counter conversation. */
    private fun play(captions: FaceToFaceSplit.Captions) {
        controller.state = CaptionState.Preparing
        controller.state = CaptionState.Listening
        val thisRound = round++
        player = scope.launch {
            pause(0.9)
            if (captions !is FaceToFaceSplit.Captions.Both) {
                say(listOf(DemoFaceToFace.opening), lane = false, chunkSeconds = 0.45)
                return@launch
            }
            // The stand-in voices: matched by hand, as the iPhone's demo places its two speakers.
            session.voices = SpeakerSides(mapOf(0 to FaceToFaceHalf.PARTNER, 1 to FaceToFaceHalf.OWNER))
            changed()
            say(if (thisRound <= 1) DemoFaceToFace.script else DemoFaceToFace.resumed, lane = true, chunkSeconds = 0.55)
        }
    }

    private suspend fun say(lines: List<DemoFaceToFace.Said>, lane: Boolean, chunkSeconds: Double) {
        for (line in lines) {
            val words = line.said.split(' ')
            val stops = (3 until words.size step 3).toList() + words.size
            for (n in stops) {
                val half = if (lane) (if (line.speaker == 0) FaceToFaceHalf.PARTNER else FaceToFaceHalf.OWNER) else null
                controller.demoSplitWords(words.take(n).joinToString(" "), n == words.size, line.speaker, half)
                changed()
                pause(chunkSeconds)
            }
        }
    }

    /**
     * The iPhone's runFaceToFaceFlow: the taps two people make, held once [until] has played out. Each step waits for
     * the engines' words to finish, as the iPhone's `reached` does.
     */
    fun runFlow(until: DemoFaceToFace.Step?) = scope.launch {
        suspend fun reached(step: DemoFaceToFace.Step): Boolean { player?.join(); return step == until }
        val english = Lang.of("en-US"); val spanish = Lang.of("es-ES")
        pause(1.5)
        open()
        if (reached(DemoFaceToFace.Step.CHOOSE) || !session.isOpen) return@launch
        pause(2.5)
        session.pick(english, FaceToFaceHalf.OWNER); changed()
        if (reached(DemoFaceToFace.Step.ONE)) return@launch
        pause(2.0)
        session.pick(spanish, FaceToFaceHalf.PARTNER); changed()
        if (reached(DemoFaceToFace.Step.BOTH)) return@launch
        pause(2.0)
        pickAgain(FaceToFaceHalf.OWNER)
        if (reached(DemoFaceToFace.Step.REPICK)) return@launch
        pause(2.5)
        session.pick(english, FaceToFaceHalf.OWNER); changed()   // the same language: the list closes, nothing restarts
        pause(2.0)
        controller.state = CaptionState.PausedQuiet(5)   // the quiet stop, as the controller reports it
        captionsEnded()
        if (reached(DemoFaceToFace.Step.PAUSED)) return@launch
        pause(3.0)
        perform()
        reached(DemoFaceToFace.Step.RESUMED)
    }
}
