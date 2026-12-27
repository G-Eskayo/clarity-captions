package com.gileskayo.seal.model

import java.text.Collator
import java.util.Locale

/**
 * The face-to-face split (#443), ported from the iPhone's CaptionCore: FaceToFace.swift, FaceToFaceSplit.swift,
 * FaceToFaceStatus.swift, SaidFold.swift and SealFeatures.swift. Same rules, same words. Pure Kotlin, so every rule is
 * tested on the JVM. The screen is ui/FaceToFaceScreen.kt.
 *
 * Like the iPhone's, the split is part of translation (1.2, ADR 0034): a build without translation never offers it.
 */

/** ADR 0034 (#346): what one build offers. Android 1.1 is base captions only, as the iPhone's 1.1 is. */
data class SealFeatures(val translation: Boolean) {
    /** The two-way split on a tablet or an unfolded foldable (the iPhone's iPad and unfolded Duo). */
    val offersFaceToFace: Boolean get() = translation

    companion object {
        val captionsOnly = SealFeatures(translation = false)
        val withTranslation = SealFeatures(translation = true)
    }
}

/** #60: the two halves. The owner's half faces her; the partner's is turned 180° to face the person across from her. */
enum class FaceToFaceHalf {
    OWNER, PARTNER;

    /** The half across the middle line. */
    val other: FaceToFaceHalf get() = if (this == OWNER) PARTNER else OWNER
}

/**
 * One line as a half shows it: the words in that half's reader's language when known, and what was said when the
 * words shown are a translation (folded: just the translation and its mark; a tap shows what was said, #246).
 */
data class FaceToFaceEntry(
    val id: Long,
    /** The words shown at caption size. */
    val text: String,
    /** What was said, when [text] is its translation; null otherwise. */
    val said: String?,
    /** The half whose speaker said it; null while nobody knows. */
    val from: FaceToFaceHalf?,
    val isFinal: Boolean,
    val isSound: Boolean,
) {
    val isTranslated: Boolean get() = said != null
}

/**
 * Which half each voice belongs to, and which engine's words for it show. On the iPhone this is SpeakerLanguages: a
 * voice gets its half from the language its words are in, and in a two-language session only the engine of that
 * language shows its words. Android has no second engine or language matcher yet, so the screen is given this.
 */
interface VoiceHalves {
    /** The half a line's voice was matched to; null while it isn't. */
    fun half(line: CaptionLine): FaceToFaceHalf?
    /** In a two-language session, whether this line is its voice's own language's engine (lines with no lane: yes). */
    fun isShown(line: CaptionLine): Boolean
}

/** Voices placed by hand (the iPhone's FaceToFaceSides, which its demo uses): speaker number → half. */
class SpeakerSides(private val bySpeaker: Map<Int, FaceToFaceHalf> = emptyMap()) : VoiceHalves {
    override fun half(line: CaptionLine): FaceToFaceHalf? = line.speaker?.let { bySpeaker[it] }
    /** A line in an engine lane shows when it is its voice's own half's engine; before the voice is placed, both do. */
    override fun isShown(line: CaptionLine): Boolean {
        val lane = line.lane ?: return true
        val half = half(line) ?: return true
        return lane == half
    }
}

object FaceToFace {
    /**
     * The smallest screen side, in dp (the iPhone's points), that fits two readable halves. The iPad mini (744) and
     * the unfolded Duo (669) clear it; every plain phone (440 at most) and a folded foldable don't. Android's own line
     * between phone and tablet (smallestScreenWidthDp 600) is the same number.
     */
    const val MINIMUM_SHORT_SIDE = 600.0

    /** Whether the captions screen offers the Face to face button: big enough for two halves, translation on. */
    fun offersSplit(widthDp: Double, heightDp: Double, translationOn: Boolean): Boolean =
        translationOn && minOf(widthDp, heightDp) >= MINIMUM_SHORT_SIDE

    /** The language a half shows its name in: its own name, written in itself ("Español"), first letter capital. */
    fun nameInItself(l: Lang): String {
        val locale = Locale.forLanguageTag(l.tag)
        val name = locale.getDisplayLanguage(locale).ifEmpty { l.tag }
        return name.replaceFirstChar { if (it.isLowerCase()) it.titlecase(locale) else it.toString() }
    }

    /**
     * #208: the stacked list a half picks from. One row per language (regions of one language are one row, the first
     * kept), in the order of [name], without the language the other half chose.
     */
    fun choices(downloaded: List<Lang>, takenByOtherHalf: Lang?, name: (Lang) -> String = ::nameInItself,
                collator: Collator = Collator.getInstance(Locale.ROOT)): List<Lang> {
        val seen = HashSet<String>()
        takenByOtherHalf?.let { seen += it.language }
        val unique = downloaded.filter { seen.add(it.language) }
        return unique.sortedWith { a, b -> collator.compare(name(a), name(b)) }
    }

    /**
     * What a half shows, in the stream's order. Its own speaker's words as said; the other person's finished words
     * translated into this half's language once the translation has arrived; anything still being spoken, not yet
     * translated, or from a voice with no half yet, as said. Blank lines are left out.
     */
    fun entries(half: FaceToFaceHalf, lines: List<CaptionLine>, lineHalf: (CaptionLine) -> FaceToFaceHalf?,
                translation: (CaptionLine, FaceToFaceHalf) -> String?): List<FaceToFaceEntry> =
        lines.mapNotNull { line ->
            if (line.text.isBlank()) return@mapNotNull null
            val from = if (line.isSound) null else lineHalf(line)
            val translated = if (from != null && from != half && line.isFinal) translation(line, half) else null
            if (translated != null) FaceToFaceEntry(line.id, translated, line.text, from, isFinal = true, isSound = false)
            else FaceToFaceEntry(line.id, line.text, null, from, line.isFinal, line.isSound)
        }

    /** The lines said on [half]: the ones its translator turns into the other half's language. */
    fun linesSaidOn(half: FaceToFaceHalf, lines: List<CaptionLine>, lineHalf: (CaptionLine) -> FaceToFaceHalf?): List<CaptionLine> =
        lines.filter { !it.isSound && lineHalf(it) == half }
}

/**
 * #208, the owner's answers on PR #216: the split's own state, apart from the engines.
 * - Each half picks its language from its list, and the tap starts that half. Nothing runs before the first pick.
 * - One half picked: that language's engine captions everything, as said, on that half. Nothing is translated.
 * - Both picked: voices are matched to halves by the language of their words, between those two only.
 * - Pick again: tap a half's language name; captions carry on until a different language is tapped.
 * - Stop is in her half from the moment the split opens, and leaves it. Captions that stop on their own leave it
 *   paused, lines kept, Start in her half; Start carries on with both halves' languages.
 *
 * When a session ends its lines are settled: they keep the half they had whatever the next session's voice numbers
 * say, and the other engine's try at the same words goes. Immutable: every change returns the next split.
 */
data class FaceToFaceSplit(
    private val owner: Lang? = null,
    private val partner: Lang? = null,
    private val listOpen: Set<FaceToFaceHalf> = emptySet(),
    val isPaused: Boolean = false,
    /** The captions the running session was started with; null between sessions. */
    val running: Captions? = null,
    private val settledHalf: Map<Long, FaceToFaceHalf> = emptyMap(),
    private val settledAsSaid: Set<Long> = emptySet(),
) {
    /** What a captioning session in the split runs. */
    sealed interface Captions {
        /** Only this half has picked: one engine, in its language, everything on it. */
        data class One(val half: FaceToFaceHalf, val language: Lang) : Captions
        /** Both halves have picked: an engine per half, voices matched between the two. */
        data class Both(val owner: Lang, val partner: Lang) : Captions
    }

    /** Her half's one control. */
    enum class Control { STOP, START }

    fun language(half: FaceToFaceHalf): Lang? = if (half == FaceToFaceHalf.OWNER) owner else partner

    /** A half shows its list until it has picked, and again while it picks anew. */
    fun showsList(half: FaceToFaceHalf): Boolean = language(half) == null || half in listOpen

    /** The list a half picks from: the downloaded languages, without the one the other half picked. */
    fun choices(half: FaceToFaceHalf, downloaded: List<Lang>, name: (Lang) -> String = FaceToFace::nameInItself): List<Lang> =
        FaceToFace.choices(downloaded, language(half.other), name)

    /** What captions run in once started (paused or not); null before the first pick. */
    val captions: Captions? get() = when {
        owner != null && partner != null -> Captions.Both(owner, partner)
        owner != null -> Captions.One(FaceToFaceHalf.OWNER, owner)
        partner != null -> Captions.One(FaceToFaceHalf.PARTNER, partner)
        else -> null
    }

    /** The two picked languages, for matching voices and translating; null until both halves have picked. */
    val languagePair: Pair<Lang, Lang>? get() = if (owner != null && partner != null) owner to partner else null

    val control: Control get() = if (isPaused) Control.START else Control.STOP

    /** #245: a way out beside Start while paused; after a failure Start alone could fail again and again. */
    val offersLeaveBesideStart: Boolean get() = control == Control.START

    /**
     * A language tapped in a half's list. [Pick.restarts]: captions must start, or restart in the new languages (a new
     * language, or any tap while paused). The same language again while captioning only closes the list.
     */
    fun pick(l: Lang, half: FaceToFaceHalf): Pick {
        val same = language(half)?.language == l.language
        val picked = copy(owner = if (half == FaceToFaceHalf.OWNER) l else owner,
            partner = if (half == FaceToFaceHalf.PARTNER) l else partner, listOpen = listOpen - half)
        if (same && !isPaused) return Pick(picked, restarts = false)
        return Pick(picked.copy(isPaused = false), restarts = true)
    }

    data class Pick(val split: FaceToFaceSplit, val restarts: Boolean)

    /** Her language name tapped at the middle line: the half shows its list again. Nothing stops. */
    fun openList(half: FaceToFaceHalf): FaceToFaceSplit = if (language(half) == null) this else copy(listOpen = listOpen + half)

    /** Captions ended some way other than Stop (the quiet stop, an error): stay, paused. Nothing to pause before a pick. */
    fun stoppedOnTheirOwn(): FaceToFaceSplit = if (captions != null) copy(isPaused = true) else this

    /** Start in the paused split: the next split, or null when there is nothing to start. */
    fun resume(): FaceToFaceSplit? = if (isPaused && captions != null) copy(isPaused = false) else null

    /** A captioning session in the split started, in [captions]. */
    fun sessionStarted(): FaceToFaceSplit = copy(running = captions)

    /**
     * The session ended: its lines keep their half from now on. [Ended.gone]: the lines to take out, the other
     * engine's try at words a voice's own engine wrote. Nothing to do when no session was running.
     */
    fun sessionEnded(lines: List<CaptionLine>, voices: VoiceHalves): Ended {
        if (running == null) return Ended(this, emptySet())
        val gone = HashSet<Long>()
        val halves = HashMap(settledHalf)
        val asSaid = HashSet(settledAsSaid)
        for (line in lines) {
            if (isSettled(line)) continue
            if (!isShown(line, voices)) { gone += line.id; continue }
            val h = half(line, voices)
            if (h != null) halves[line.id] = h else asSaid += line.id
        }
        return Ended(copy(running = null, settledHalf = halves, settledAsSaid = asSaid), gone)
    }

    data class Ended(val split: FaceToFaceSplit, val gone: Set<Long>)

    /** The half a line belongs to: settled, else what the running session says. Sound labels, unmatched voices: none. */
    fun half(line: CaptionLine, voices: VoiceHalves): FaceToFaceHalf? {
        settledHalf[line.id]?.let { return it }
        if (line.id in settledAsSaid || line.isSound) return null
        return when (val r = running) {
            is Captions.One -> r.half
            is Captions.Both -> voices.half(line)
            null -> null
        }
    }

    /** Whether the split shows a line: settled lines always; in a two-language session, only each voice's own engine. */
    fun isShown(line: CaptionLine, voices: VoiceHalves): Boolean {
        if (isSettled(line)) return true
        if (running is Captions.Both) return voices.isShown(line)
        return true
    }

    fun shown(lines: List<CaptionLine>, voices: VoiceHalves): List<CaptionLine> = lines.filter { isShown(it, voices) }

    private fun isSettled(line: CaptionLine) = line.id in settledHalf || line.id in settledAsSaid

    companion object {
        /** The split just opened. Lines already on screen were one-way captions: they show as said on both halves. */
        fun opening(lines: List<CaptionLine>): FaceToFaceSplit = FaceToFaceSplit(settledAsSaid = lines.map { it.id }.toSet())
    }
}

/**
 * #245 item 3, the owner's rule: everything a language needs is set up up front, and the split never downloads. Its
 * lists offer only fully ready languages: the speech model on the device and a translation pair ready with at least
 * one other ready language. Fewer than two, and Face to face opens the setup instead of the split.
 */
class FaceToFaceReadyLanguages(candidates: List<Lang>, speechInstalled: List<Lang>, pairInstalled: (Lang, Lang) -> Boolean) {
    enum class Opening { SPLIT, SETUP }

    /** The ready languages, each as the region whose speech model is on the device, one per language. */
    val languages: List<Lang>
    private val pairs: Set<String>

    init {
        val seen = HashSet<String>()
        val onDevice = candidates.mapNotNull { readyLocale(it, speechInstalled) }.filter { seen.add(it.language) }
        val p = HashSet<String>()
        for (i in onDevice.indices) for (j in i + 1 until onDevice.size) {
            val a = onDevice[i]; val b = onDevice[j]
            if (pairInstalled(a, b) || pairInstalled(b, a)) p += pairKey(a, b)
        }
        pairs = p
        languages = onDevice.filter { a -> onDevice.any { b -> b.language != a.language && pairKey(a, b) in pairs } }
    }

    fun pairReady(a: Lang, b: Lang) = pairKey(a, b) in pairs

    val opening: Opening get() = if (languages.size >= 2) Opening.SPLIT else Opening.SETUP

    /** A half's list: the ready languages, without the other half's pick, and only those that translate with it. */
    fun choices(half: FaceToFaceHalf, split: FaceToFaceSplit, name: (Lang) -> String = FaceToFace::nameInItself): List<Lang> {
        val other = split.language(half.other)
        return split.choices(half, languages, name).filter { l -> other?.let { pairReady(l, it) } ?: true }
    }

    companion object {
        /** The one line Settings shows when Face to face opened it instead of the split. */
        const val SETUP_REASON = "Face to face needs two languages ready on this device. Set them up here first."

        val none = FaceToFaceReadyLanguages(emptyList(), emptyList()) { _, _ -> false }

        /** One key per pair of languages, whatever the regions or the order. */
        fun pairKey(a: Lang, b: Lang): String = listOf(a.language, b.language).sorted().joinToString("|")

        /** The region of [l]'s language whose speech engine is on the device, the exact one first; null when none is. */
        fun readyLocale(l: Lang, speechInstalled: List<Lang>): Lang? =
            speechInstalled.firstOrNull { it.tag == l.tag } ?: speechInstalled.firstOrNull { it.language == l.language }
    }
}

/** #245 item 2, the owner's rule: the split never sits silent. What one half says is happening, in plain words. */
sealed interface FaceToFaceStatus {
    data object TapYourLanguage : FaceToFaceStatus
    data object TapToSwitch : FaceToFaceStatus
    data object Starting : FaceToFaceStatus
    data object Listening : FaceToFaceStatus
    data object ListeningWaitingForOther : FaceToFaceStatus
    data object Paused : FaceToFaceStatus
    data class Failed(val reason: String) : FaceToFaceStatus

    /** What [half] says. Only her half has Start, so only hers is told to tap it. */
    fun words(half: FaceToFaceHalf): String = when (this) {
        TapYourLanguage -> "Tap your language to start"
        TapToSwitch -> "Tap a language to switch"
        Starting -> "Starting…"
        Listening -> "Listening"
        ListeningWaitingForOther -> "Listening. Waiting for the other person to pick"
        Paused -> if (half == FaceToFaceHalf.OWNER) "Paused. Tap Start to carry on" else "Paused"
        is Failed -> if (half == FaceToFaceHalf.OWNER) "$reason. Tap Start to try again" else reason
    }

    companion object {
        /** What [half] says now: its list, then what the captions are doing. */
        fun of(half: FaceToFaceHalf, split: FaceToFaceSplit, state: CaptionState): FaceToFaceStatus {
            if (split.showsList(half)) return if (split.language(half) == null) TapYourLanguage else TapToSwitch
            if (state is CaptionState.Failed) return Failed(state.reason)
            if (split.isPaused) return Paused
            if (state != CaptionState.Listening) return Starting
            return if (split.languagePair == null) ListeningWaitingForOther else Listening
        }
    }
}

/**
 * #246 (owner, PR #255: look C, "Folded"): which translated lines show what was said underneath, by line id, for one
 * list of captions. A tap opens a folded line and folds an open one.
 */
data class SaidFold(val opened: Set<Long> = emptySet()) {
    fun isOpen(id: Long) = id in opened

    /** A tap on a translated line. While words are selected a tap only lets go of the selection: nothing changes. */
    fun tap(id: Long, selecting: Boolean = false): SaidFold = when {
        selecting -> this
        id in opened -> copy(opened = opened - id)
        else -> copy(opened = opened + id)
    }

    /** Folds the lines that are gone: line ids start again in a new conversation, and must not open the new one. */
    fun keepOnly(ids: Iterable<Long>): SaidFold = copy(opened = opened intersect ids.toSet())
}

/** Her half's control in the split (the iPhone's PrimaryControl.inSplit): the small Stop circle, or Start captions. */
fun PrimaryControl.Companion.inSplit(control: FaceToFaceSplit.Control): PrimaryControl = when (control) {
    FaceToFaceSplit.Control.STOP -> PrimaryControl("Stop", ControlAction.STOP, true, compact = true)
    FaceToFaceSplit.Control.START -> of(CaptionState.Idle)
}
