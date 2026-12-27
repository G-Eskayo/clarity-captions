package com.gileskayo.seal.model

/**
 * The iPhone's caption look, number for number (CaptionCore CaptionStyle.swift, CaptionAlphabet.swift, IdleStop.swift):
 * lettering, text size, theme, and the one behaviour setting. Pure Kotlin, saved through [KeyValues].
 */
enum class CaptionFont(val id: String, val label: String) {
    OPEN_DYSLEXIC("openDyslexic", "OpenDyslexic"),
    ATKINSON("atkinsonHyperlegible", "Atkinson Hyperlegible"),
    STANDARD("system", "Standard"),
    ROUNDED("rounded", "Rounded"),
    SERIF("serif", "Serif"),
    TYPEWRITER("monospaced", "Typewriter");

    /** Whether this lettering has the alphabet's letters. Bundled fonts as the iPhone's test checks them; the system
     *  designs have every alphabet (Android falls back to its Noto fonts). */
    fun has(a: CaptionAlphabet): Boolean = when (this) {
        OPEN_DYSLEXIC -> a == CaptionAlphabet.Latin || a == CaptionAlphabet.Vietnamese || a == CaptionAlphabet.Greek
        ATKINSON -> a == CaptionAlphabet.Latin
        else -> true
    }

    /** The lettering a caption is really drawn in: this one, or Standard when it lacks the letters. */
    fun drawn(alphabet: CaptionAlphabet, text: String = ""): CaptionFont {
        if (!has(alphabet)) return STANDARD
        val own = CaptionAlphabet.ofFirstLetter(text)
        if (own != null && !has(own)) return STANDARD
        return this
    }

    /** Settings' line under Lettering while this choice can't show the captions' alphabet; null when it can. */
    fun missingLettersNote(a: CaptionAlphabet): String? {
        if (has(a)) return null
        if (a == CaptionAlphabet.Vietnamese) return "$label is missing some Vietnamese letters, so these captions use Standard."
        return "$label has no ${a.lettersName}, so these captions use Standard."
    }

    companion object {
        val standard = OPEN_DYSLEXIC
        /** A saved value this build doesn't know falls back to the default instead of failing. */
        fun of(id: String?): CaptionFont = entries.firstOrNull { it.id == id } ?: standard
    }
}

/** CaptionTextSize: five steps around 28 pt. Android's sp already follows the phone's font size, so the size here is
 *  the iPhone's at its default text size (`.large`), and the font scale does the rest. */
enum class CaptionTextSize(val id: Int, val relative: Double) {
    SMALLEST(0, 0.75), SMALL(1, 0.875), MEDIUM(2, 1.0), LARGE(3, 1.15), LARGEST(4, 1.35);

    /** sp for a caption at this step (phone). */
    val sp: Double get() = BASE * relative

    /** On a tablet captions are a quarter bigger (CaptionTextSize.padMultiplier, the iPad's 1.25). */
    fun sp(tablet: Boolean): Double = sp * if (tablet) TABLET_MULTIPLIER else 1.0

    fun larger(): CaptionTextSize = entries.getOrNull(ordinal + 1) ?: this
    fun smaller(): CaptionTextSize = entries.getOrNull(ordinal - 1) ?: this

    companion object {
        const val BASE = 28.0
        const val TABLET_MULTIPLIER = 1.25
        fun of(id: Int?): CaptionTextSize = entries.firstOrNull { it.id == id } ?: MEDIUM
    }
}

/** What the captions look like: a theme, a size, a lettering. A preset changes the colours only. */
data class CaptionStyle(val look: Look = Look.standard, val size: CaptionTextSize = CaptionTextSize.MEDIUM,
                        val font: CaptionFont = CaptionFont.standard) {
    fun applying(preset: Look) = copy(look = preset)
}

/** ADR 0019: how long captioning may go without captioned speech before it stops on its own. */
enum class IdleStopSetting(val id: String, val minutes: Int?, val shortTitle: String, val title: String) {
    FIVE("fiveMinutes", 5, "5 min", "5 minutes"),
    FIFTEEN("fifteenMinutes", 15, "15 min", "15 minutes"),
    THIRTY("thirtyMinutes", 30, "30 min", "30 minutes"),
    NEVER("never", null, "Never", "Never");

    companion object {
        val standard = FIVE
        fun of(id: String?): IdleStopSetting = entries.firstOrNull { it.id == id } ?: standard
    }
}

/**
 * The quiet clock (IdleStopClock): time since the last captioned speech, or since Start. Times in milliseconds from
 * any monotonic clock, passed in, so every rule is tested without waiting.
 */
class IdleStopClock(setting: IdleStopSetting) {
    var setting: IdleStopSetting = setting
        private set
    private var quietSince: Long? = null

    fun begin(now: Long) { quietSince = now }
    fun end() { quietSince = null }
    fun recordSpeech(now: Long) { if (quietSince != null) quietSince = now }
    /** Time away (the app in the background) isn't silence the app heard: start the stretch again. */
    fun resumed(now: Long) { if (quietSince != null) quietSince = now }

    /** A different setting applies at once and restarts the stretch, so she isn't stopped while still in Settings. */
    fun change(to: IdleStopSetting, now: Long) {
        if (to == setting) return
        setting = to
        if (quietSince != null) quietSince = now
    }

    fun shouldStop(now: Long): Boolean {
        val since = quietSince ?: return false
        val minutes = setting.minutes ?: return false
        if (now < since) { quietSince = now; return false }   // the clock jumped backwards: restart from here
        return now - since >= minutes * 60_000L
    }
}

/** Where settings are saved: SharedPreferences on the phone, a map in tests. */
interface KeyValues {
    fun string(key: String): String?
    fun int(key: String): Int?
    fun put(key: String, value: String?)
    fun put(key: String, value: Int)
}

/**
 * Every Settings choice, saved between launches under the iPhone's own names where it has them. Unreadable or unknown
 * saved values never block the app: each falls back to its default on its own.
 */
class SettingsStore(private val kv: KeyValues) {
    var style: CaptionStyle
        get() = CaptionStyle(Look.namedOrNull(kv.string(LOOK)) ?: Look.standard, CaptionTextSize.of(kv.int(SIZE)), CaptionFont.of(kv.string(FONT)))
        set(s) { kv.put(LOOK, s.look.id); kv.put(SIZE, s.size.id); kv.put(FONT, s.font.id) }

    var idleStop: IdleStopSetting
        get() = IdleStopSetting.of(kv.string(IDLE))
        set(v) = kv.put(IDLE, v.id)

    /** Null: none picked, captions follow the phone's language. */
    var captionLanguage: Lang?
        get() = kv.string(CAPTION)?.takeIf { it.isNotBlank() }?.let(Lang::of)?.takeIf { it.language.length in 2..3 && it.language.all(Char::isLetter) }
        set(v) = kv.put(CAPTION, v?.tag)

    var serbianScript: SerbianScript
        get() = SerbianScript.chosen(kv.string(SERBIAN))
        set(v) = kv.put(SERBIAN, v.id)

    companion object {
        const val LOOK = "captionStyle.look"; const val SIZE = "captionStyle.size"; const val FONT = "captionStyle.font"
        const val IDLE = "idleStop"; const val CAPTION = "captionLanguage"; const val SERBIAN = "serbianScript"
    }
}

/** #204: Serbian captions in Cyrillic or Latin, a setting beside the language. */
enum class SerbianScript(val id: String) {
    CYRILLIC("cyrillic"), LATIN("latin");

    /** The caption language with this script written in (sr-RS → sr-Latn-RS); any other language untouched. */
    fun applied(to: Lang): Lang = if (!CaptionLanguageGrouping.isSerbian(to)) to
        else Lang("sr", if (this == LATIN) "Latn" else "Cyrl", to.region ?: "RS")

    companion object {
        val standard = CYRILLIC
        fun chosen(saved: String?): SerbianScript = entries.firstOrNull { it.id == saved } ?: standard
        fun of(l: Lang): SerbianScript? = if (!CaptionLanguageGrouping.isSerbian(l)) null else if (l.script == "Latn") LATIN else CYRILLIC
    }
}
