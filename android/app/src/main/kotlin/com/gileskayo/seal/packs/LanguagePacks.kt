package com.gileskayo.seal.packs

import com.gileskayo.seal.model.CaptionLanguage
import com.gileskayo.seal.model.CaptionLanguageSwitch
import com.gileskayo.seal.model.Lang

/**
 * Which caption languages this Android build can caption, and the pack behind each (#440). Android has no Apple engine
 * to fall back on, so the list is exactly what Seal's own Android packs hear: today one pack, Parakeet v3, for English
 * and the European languages Parakeet won on the iPhone (CaptionEngineRouting.parakeetLanguages, the same 19 codes).
 * Each later language is one line here plus its asset-pack module (#437).
 */
class LanguagePacks(private val packs: List<Pair<PackSpec, List<Lang>>>) {
    /** Every language with a pack, one version per language (the list's rows collapse regions anyway). */
    val languages: List<Lang> get() = packs.flatMap { it.second }

    fun packFor(l: Lang): PackSpec? = packs.firstOrNull { (_, langs) -> langs.any { CaptionLanguage.sameLanguage(it, l) } }?.first

    companion object {
        /** Parakeet v3's languages that the iPhone gives to Parakeet (EngineFallbackPolicy.swift), with American and
         *  British English and both Portuguese rows, each at its main region. */
        val parakeet: List<Lang> = listOf(
            "en-US", "en-GB", "es-ES", "fr-FR", "de-DE", "it-IT", "pt-BR", "pt-PT", "ru-RU", "uk-UA", "pl-PL", "nl-NL",
            "sk-SK", "ro-RO", "fi-FI", "cs-CZ", "sv-SE", "hu-HU", "hr-HR", "da-DK", "sr-RS",
        ).map(Lang::of)

        fun of(english: PackSpec) = LanguagePacks(listOf(english to parakeet))
    }
}

/**
 * Choosing a caption language (CaptionLanguageSwitch, #37) on Android: a language whose pack is here switches at once;
 * one whose pack isn't downloads it first with real progress, and captions keep the old language until it is ready.
 * A failed download changes nothing and says why; only the newest choice counts. Pure: the pack calls and the thread
 * they run on are passed in, and every change is reported through [onChange] (the app posts it to the main thread).
 */
class LanguageChooser(
    start: Lang,
    private val packs: LanguagePacks,
    private val isReady: (PackSpec) -> Boolean,
    private val install: (PackSpec, (Double) -> Unit, StopSignal) -> Unit,
    private val background: (Runnable) -> Unit,
    private val onChange: (CaptionLanguageSwitch) -> Unit,
) {
    var switch = CaptionLanguageSwitch(start)
        private set
    private var running: StopSignal? = null

    /** Tapping a language row (tapping a failed one again tries again). */
    @Synchronized fun choose(l: Lang) {
        val pack = packs.packFor(l)
        val here = pack == null || isReady(pack)
        val (next, download) = switch.choose(l, installed = here)
        running?.stop(); running = null
        set(next)
        if (download == null || pack == null) return
        val stop = StopSignal().also { running = it }
        background(Runnable {
            val problem: DownloadProblem? = try {
                install(pack, { p -> progress(p, download, stop) }, stop); null
            } catch (e: PackError) { if (e == PackError.Cancelled) return@Runnable else e.problem
            } catch (t: Throwable) { DownloadProblem.Failed }
            finished(problem, download, stop)
        })
    }

    @Synchronized private fun progress(p: Double, l: Lang, stop: StopSignal) {
        if (stop.stopped) return
        set(switch.progress(p, l))
    }

    @Synchronized private fun finished(problem: DownloadProblem?, l: Lang, stop: StopSignal) {
        if (stop.stopped) return
        if (running === stop) running = null
        set(switch.finished(problem, l))
    }

    private fun set(s: CaptionLanguageSwitch) { if (s != switch) { switch = s; onChange(s) } }
}
