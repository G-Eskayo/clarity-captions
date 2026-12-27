package com.gileskayo.seal

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.gileskayo.seal.engine.AudioSource
import com.gileskayo.seal.engine.FixtureSource
import com.gileskayo.seal.engine.LiveCaptioner
import com.gileskayo.seal.engine.ModelFiles
import com.gileskayo.seal.engine.MicSource
import com.gileskayo.seal.engine.ParakeetEngine
import com.gileskayo.seal.measure.CaptionWord
import com.gileskayo.seal.measure.ConversationMeter
import com.gileskayo.seal.measure.DeviceProbes
import com.gileskayo.seal.measure.EndedBy
import com.gileskayo.seal.model.CaptionLines
import com.gileskayo.seal.model.ConversationSession
import com.gileskayo.seal.model.PauseVeilHint
import com.gileskayo.seal.model.SavedConversationStore
import com.gileskayo.seal.model.CaptionState
import com.gileskayo.seal.model.DelayWindows
import com.gileskayo.seal.model.IdleStopClock
import com.gileskayo.seal.model.IdleStopSetting
import com.gileskayo.seal.model.AudioLevel
import com.gileskayo.seal.model.LineLabeler
import com.gileskayo.seal.model.ListeningActivity
import com.gileskayo.seal.model.ListeningActivityTracker
import java.io.File
import java.time.Instant
import java.util.concurrent.Executors

/** Recorded audio played in as the microphone (the emulator has none): intent extras, as the #341 test build. */
data class FixtureSpec(val file: File, val seconds: Double, val speed: Double)

/**
 * Runs captioning for the screen: loads the speech pack once, and per conversation wires the audio source, the live
 * caption loop (#341's LiveCaptioner: Parakeet + the shared TailCommitter/AdaptiveHop) and the ConversationMeter, so
 * every conversation is measured. State is Compose state, changed on the main thread only.
 */
class CaptionsController(
    private val ctx: Context,
    private val fixture: () -> FixtureSpec?,
    /** The speech pack's files, once setup has it ready (#437): inside the app, or downloaded by Google Play. */
    private val model: () -> ModelFiles,
    /** After every stop, once the conversation's numbers are saved (on the main thread). */
    private val onStopped: () -> Unit = {},
    /** Settings' "Stop when it's quiet", read every tick so a change applies mid-conversation (ADR 0019). */
    private val idleStop: () -> IdleStopSetting = { IdleStopSetting.NEVER },
    /** Where [ Save ] writes (#442); null in a build without one. Saving runs off the main thread. */
    private val saved: SavedConversationStore? = null,
    /** Hint counts kept across launches (the iPhone's UserDefaults): "pauseVeilHintCount". */
    private val hintCount: (String) -> Int = { 0 },
    private val setHintCount: (String, Int) -> Unit = { _, _ -> },
    /** The speaker engine for a new conversation, or null: no speaker labels (#438). Called off the main thread. */
    private val speakerEngine: () -> com.gileskayo.seal.labels.SpeakerEngine? = { null },
    /** The sound classifier for a new conversation, or null: no sound labels (#438). Called off the main thread. */
    private val soundClassifier: () -> com.gileskayo.seal.labels.SoundClassifier? = { null },
) {
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor { r -> Thread(r, "seal-session") }
    private val captionLines = CaptionLines()

    var state by mutableStateOf<CaptionState>(CaptionState.Idle)
    var lines by mutableStateOf(captionLines.lines)
        private set
    var veilShown by mutableStateOf(false)
    var askingNew by mutableStateOf(false)
    /** The conversation on screen as a saved one sees it (#442): its id, when it began, what was last saved. */
    var conversation by mutableStateOf(ConversationSession())
        private set
    /** [ ✔ ] between [ Save ] and [ Saved ]. */
    var showingSaveCheck by mutableStateOf(false)
        private set
    /** "Hold on empty space to bring back Save and New". */
    var veilHint by mutableStateOf(false)
        private set
    private val saveWork = Executors.newSingleThreadExecutor { r -> Thread(r, "seal-saved") }

    val saveButton: ConversationSession.SaveButton get() = conversation.saveButton(lines)

    private class Session(val meter: ConversationMeter, val captioner: LiveCaptioner, val source: AudioSource, val startedAt: Long,
                          val speakers: com.gileskayo.seal.labels.SpeakerEngine?, val sounds: com.gileskayo.seal.labels.SoundLabels?,
                          val soundWork: java.util.concurrent.ExecutorService?)

    /** What the room is doing while listening (#438): the Listening light and "No one is talking right now". */
    var activity by mutableStateOf<ListeningActivity?>(null)
        private set
    /** The room's level in dBFS for the Listening light, several times a second while listening. */
    var roomLevelDbfs by mutableStateOf<Double?>(null)
        private set
    /** Speaker labels run in this conversation: lines without one say "Speaker" / "Speaker unknown" (#387). */
    var labelsSpeakers by mutableStateOf(false)
        private set
    private var tracker = ListeningActivityTracker()
    @Volatile private var latestLevel: Double? = null
    /** The room level, waiting sounds and the line being spoken's speaker, a few times a second (the iPhone's
     *  onAudioLevel), and the activity once a second (its activity loop). */
    private val labelTick = object : Runnable {
        override fun run() {
            if (session == null) return
            roomLevelDbfs = latestLevel
            val now = SystemClock.elapsedRealtime()
            if (captionLines.hasWaitingSounds) captionLines.settleSounds(now)
            captionLines.refreshSpeakers()
            if (captionLines.lines != lines) lines = captionLines.lines
            main.postDelayed(this, LABEL_TICK_MS)
        }
    }
    private fun updateActivity() {
        val a = tracker.activity(SystemClock.elapsedRealtime(), latestLevel)
        if (a != activity) { activity = a; Log.i(TAG, "ACTIVITY ${a.name}") }
    }
    private var session: Session? = null
    private var engine: ParakeetEngine? = null
    private var firstCaptionLogged = false
    /** Caption delay per 5 minutes, logged (numbers only) so a long run shows whether it grows. */
    private var delayWindows = DelayWindows()

    val isRunning: Boolean get() = session != null

    /** The quiet clock and its once-a-second check while captioning (CaptionSessionController.tick). */
    private var idleClock = IdleStopClock(IdleStopSetting.NEVER)
    private val idleTick = object : Runnable {
        override fun run() {
            if (session == null) return
            val now = SystemClock.elapsedRealtime()
            idleClock.change(idleStop(), now)
            updateActivity()
            val minutes = idleClock.setting.minutes
            if (minutes != null && idleClock.shouldStop(now)) {
                Log.i(TAG, "IDLE_STOP minutes=$minutes")
                quietMinutes = minutes
                stop(EndedBy.STOPPED)
                return
            }
            main.postDelayed(this, 1_000)
        }
    }
    private var quietMinutes: Int? = null

    /** Back from the background: time away isn't silence the app heard. */
    fun resumed() = idleClock.resumed(SystemClock.elapsedRealtime())

    /** Debug builds: where the #411 emulator script pushes the pack with adb. */
    fun pushedPackDir(): File = File(ctx.getExternalFilesDir(null), "packs/${ParakeetEngine.PACK_ID}")

    /** Start captions (or resume: a stopped conversation continues on a new line, as the iPhone's does). */
    fun start() {
        if (session != null || state == CaptionState.Preparing) return
        state = CaptionState.Preparing
        veilShown = false; askingNew = false; veilHint = false
        conversation = conversation.captioningStarted(Instant.now())
        if (!captionLines.isEmpty) { captionLines.breakLine(); lines = captionLines.lines }
        val fx = fixture()
        work.execute {
            try {
                val engine = engine ?: ParakeetEngine(model()).also { engine = it }
                val meter = ConversationMeter.start(ctx, ParakeetEngine.PACK_ID, engine.threads, engine.provider)
                val startedAt = SystemClock.elapsedRealtime()
                firstCaptionLogged = false
                delayWindows = DelayWindows()
                val captioner = LiveCaptioner(engine, meter, { DeviceProbes.thermalStatus(ctx) }) { f, v -> main.post { show(f, v, startedAt) } }
                val source: AudioSource = if (fx != null) FixtureSource(fx.file, fx.seconds, fx.speed) else MicSource()
                val speakers = try { speakerEngine() } catch (t: Throwable) { Log.e(TAG, "speaker engine failed", t); null }
                val sounds = try { soundClassifier()?.let { com.gileskayo.seal.labels.SoundLabels(it) } } catch (t: Throwable) { Log.e(TAG, "sound engine failed", t); null }
                // The classifier runs on its own thread, never the audio thread (the iPhone's SoundLabeler queue).
                val soundWork = sounds?.let { Executors.newSingleThreadExecutor { r -> Thread(r, "seal-sounds") } }
                val s = Session(meter, captioner, source, startedAt, speakers, sounds, soundWork)
                captioner.start()
                source.start(onChunk = { chunk ->
                    captioner.feed(chunk)
                    latestLevel = AudioLevel.rmsDbfs(chunk)
                    speakers?.feed(chunk)
                    if (sounds != null) soundWork?.execute {
                        val heard = sounds.feed(chunk)
                        if (heard.isNotEmpty()) main.post {
                            if (session !== s) return@post
                            for (k in heard) { Log.i(TAG, "SOUND ${k.savedName}"); captionLines.hearSound(k, SystemClock.elapsedRealtime()) }
                            lines = captionLines.lines
                        }
                    }
                }, onEnd = { main.post { if (session === s) stop(EndedBy.STOPPED) } })
                main.post {
                    session = s; state = CaptionState.Listening
                    labelsSpeakers = speakers != null
                    captionLines.labeler = speakers?.let { LineLabeler(it) }
                    tracker = ListeningActivityTracker(); latestLevel = null; roomLevelDbfs = null
                    updateActivity()
                    main.removeCallbacks(labelTick); main.postDelayed(labelTick, LABEL_TICK_MS)
                    quietMinutes = null
                    idleClock = IdleStopClock(idleStop()).also { it.begin(SystemClock.elapsedRealtime()) }
                    main.removeCallbacks(idleTick); main.postDelayed(idleTick, 1_000)
                }
                Log.i(TAG, "CONVERSATION_STARTED")
            } catch (t: Throwable) {
                Log.e(TAG, "start failed", t)
                main.post { state = CaptionState.Failed(reasonFor(t)) }
            }
        }
    }

    private fun reasonFor(t: Throwable): String = when {
        t.message?.contains("speech pack") == true -> "The speech pack isn't on this phone yet."
        t.message?.contains("microphone") == true -> "The microphone stopped. Tap Start again to try again."
        else -> "Something went wrong. Tap Start again to try again."
    }

    private fun show(final: List<CaptionWord>, volatile: List<CaptionWord>, startedAt: Long) {
        val nowMs = SystemClock.elapsedRealtime()
        if ((final + volatile).any { it.text.isNotBlank() }) { idleClock.recordSpeech(nowMs); tracker.recordSpeech(nowMs) }
        captionLines.apply(final, volatile, nowMs)
        lines = captionLines.lines
        val now = (SystemClock.elapsedRealtime() - startedAt) / 1000.0
        for (w in delayWindows.shown(final + volatile, now)) logWindow(w)
        if (!firstCaptionLogged && (final.isNotEmpty() || volatile.isNotEmpty())) {
            firstCaptionLogged = true
            Log.i(TAG, "FIRST_CAPTION ms=${SystemClock.elapsedRealtime() - startedAt}")
        }
    }

    private fun logWindow(w: DelayWindows.Window) = Log.i(TAG, "DELAY_WINDOW n=${w.index} words=${w.words} " +
        "median_ms=${w.medianMs.toInt()} p95_ms=${w.p95Ms.toInt()} rss_mb=${DeviceProbes.rssBytes() / 1_048_576}")

    /** Stop: settles the open words, saves the conversation's numbers, and shows the dim with [ New ]. */
    fun stop(endedBy: EndedBy = EndedBy.STOPPED) {
        val s = session ?: return
        session = null
        main.removeCallbacks(idleTick); idleClock.end()
        main.removeCallbacks(labelTick)
        activity = null; roomLevelDbfs = null
        work.execute {
            s.source.stop()
            s.captioner.stop()
            s.soundWork?.shutdown()
            try { s.speakers?.close() } catch (t: Throwable) { Log.w(TAG, "speaker engine close", t) }
            s.soundWork?.awaitTermination(2, java.util.concurrent.TimeUnit.SECONDS)
            try { s.sounds?.close() } catch (t: Throwable) { Log.w(TAG, "sound engine close", t) }
            main.post { delayWindows.finish()?.let(::logWindow) }
            val rec = s.meter.stop(endedBy)
            Log.i(TAG, "CONVERSATION_DONE seconds=${rec?.number("conversation_seconds")}")
            main.post {
                // The last words are in: the line being spoken gets its final speaker, and waiting sounds show.
                if (captionLines.labeler != null) captionLines.breakLine() else captionLines.releaseSounds()
                captionLines.labeler = null
                lines = captionLines.lines
                state = quietMinutes?.let { CaptionState.PausedQuiet(it) } ?: CaptionState.Idle
                veilShown = !captionLines.isEmpty
                onStopped()
            }
        }
    }

    /** [ New ]: asks first, in place, only when the conversation isn't saved as it stands (NewConversationQuestion). */
    fun requestNew() {
        if (conversation.hasUnsavedChanges(lines)) askingNew = true else startNew()
    }

    fun answerNew(startNew: Boolean) {
        askingNew = false
        if (startNew) startNew()
    }

    private fun startNew() {
        captionLines.clear(); lines = captionLines.lines; veilShown = false; veilHint = false
        conversation = ConversationSession(); showingSaveCheck = false; saveGeneration++
    }

    private var saveGeneration = 0

    /**
     * [ Save ]: writes the conversation to the saved list (kept 30 days); saving again updates the same one. [ ✔ ]
     * shows for saveCheckHold (0.7 s), then eases into [ Saved ]. If writing fails, the session goes back to unsaved,
     * so [ Save ] comes back and [ New ] still asks: nothing is lost silently.
     */
    fun save(now: Instant = Instant.now()) {
        val before = conversation
        val (saving, after) = conversation.makeSaved(lines, now) ?: return
        conversation = after
        showingSaveCheck = true
        val generation = saveGeneration
        saveWork.execute {
            val ok = try {
                saved?.save(saving)
                saved?.purgeExpired(Instant.now())
                true
            } catch (t: Throwable) { Log.e(TAG, "save failed", t); false }
            main.post { if (!ok && generation == saveGeneration && conversation == after) conversation = before }
        }
        main.postDelayed({ if (generation == saveGeneration) showingSaveCheck = false }, SAVE_CHECK_HOLD_MS)
    }

    /** A tap on the dim clears it (and answers a pending question like [ Keep it ]: nothing is lost). The first
     *  three times, a hint says how to bring it back. */
    fun clearVeil() {
        askingNew = false
        if (!veilShown) return
        veilShown = false
        val shown = hintCount(HINT_KEY)
        if (PauseVeilHint.shows(shown)) { setHintCount(HINT_KEY, shown + 1); veilHint = true }
    }

    /** Press and hold on the captions, paused with the dim cleared: the dim and [ Save ] / [ New ] come back. */
    fun holdOnEmptySpace() {
        if (state == CaptionState.Listening || state == CaptionState.Preparing || captionLines.isEmpty || veilShown) return
        veilShown = true; veilHint = false
    }

    /** Demo mode only: the scripted conversation, straight onto the screen. */
    fun demoShow(build: CaptionLines.() -> Unit, listening: Boolean) {
        captionLines.clear(); captionLines.build(); lines = captionLines.lines
        state = if (listening) CaptionState.Listening else CaptionState.Idle
        veilShown = !listening
        conversation = ConversationSession()
    }

    /** Demo mode only: the room as the iPhone's -ClarityDemoShow listening / canthear draws it. */
    fun demoRoom(activity: ListeningActivity?, levelDbfs: Double?) { this.activity = activity; roomLevelDbfs = levelDbfs }

    /** Demo mode only (-ClarityDemoSounds): the calls the live engines make, in their order and at their times. */
    fun demoLines(build: CaptionLines.() -> Unit) {
        captionLines.clear(); captionLines.build(); lines = captionLines.lines
        state = CaptionState.Listening; veilShown = false; labelsSpeakers = captionLines.labeler != null
        conversation = ConversationSession()
    }

    /** The face-to-face split (#443): takes out the other engine's try at the same words. */
    fun removeLines(ids: Set<Long>) {
        captionLines.remove(ids); lines = captionLines.lines
    }

    /** Demo mode only (the split's stand-in engines): a line growing a few words at a time, as an engine writes it. */
    fun demoSplitWords(text: String, isFinal: Boolean, speaker: Int, lane: com.gileskayo.seal.model.FaceToFaceHalf?) {
        captionLines.updateLast(text, isFinal, speaker, lane); lines = captionLines.lines
    }

    /** For the emulator runs: run [block] on the session thread after everything queued there (the stop's save). */
    fun afterWork(block: () -> Unit) = work.execute(block)

    companion object {
        const val TAG = "SealSpeak"
        /** FluidTiming.saveCheckHold. */
        const val SAVE_CHECK_HOLD_MS = 700L
        const val HINT_KEY = "pauseVeilHintCount"
        /** How often the room level, waiting sounds and the spoken line's speaker are looked at. */
        const val LABEL_TICK_MS = 200L
    }
}
