import CaptionCore
import Foundation
import Speech

/// The caption language (#37), shared by first run, Settings, the language list and the engine. Choosing a language
/// that isn't on the device downloads it with real progress; captions keep the old language until it's there. The Mac
/// shares it (#378); it has no first run, so it never asks (`MacCaptionLanguage`).
@MainActor
final class CaptionLanguageCenter: ObservableObject {
    #if os(macOS)
    static let shared = CaptionLanguageCenter(store: .forThisLaunch)
    #else
    static let shared = CaptionLanguageCenter()
    #endif

    @Published private(set) var change: CaptionLanguageSwitch
    /// Nothing picked yet: captions follow the device's language.
    @Published private(set) var followsDevice: Bool
    /// First run asks (#37): the device's language doesn't settle it and she hasn't picked one.
    @Published private(set) var needsChoice = false
    /// The engine's languages, read on this device; empty until the first `refresh()`.
    @Published private(set) var supported: [Locale] = []

    var current: Locale { change.current }

    /// What the engine is made with, readable from any thread (engine factories aren't on the main actor).
    nonisolated static var engineLocale: Locale { box.value }
    private nonisolated static let box = LocaleBox()

    private let store: CaptionLanguageStore
    private let preferred: [String]

    init(store: CaptionLanguageStore = CaptionLanguageStore(), preferred: [String] = Locale.preferredLanguages) {
        self.store = store
        self.preferred = preferred
        var saved = store.captionLanguage
        #if DEBUG
        if let id = DemoMode.language { saved = Locale(identifier: id) }
        #endif
        #if os(macOS)
        let start = saved ?? MacCaptionLanguage.beforeListed(preferred: preferred, bundled: CaptionEngineFactory.bundledLanguages)
        #else
        let start = saved ?? Locale(identifier: Locale(identifier: preferred.first ?? "en-US").identifier(.bcp47))
        #endif
        change = CaptionLanguageSwitch(current: start)
        followsDevice = saved == nil
        Self.box.set(start)
    }

    /// Reads the engine's languages and settles the caption language. Called at launch and by first run.
    func refresh() async {
        // Seal's packs on the device, checked (#337): a downloaded Hebrew pack makes Hebrew ready, with no network.
        await SealPacks.shared.refresh()
        CaptionEngineFactory.prefetchSpeakerLabelsIfNeeded()
        let list = CaptionLanguage.adding(CaptionEngineFactory.sealLanguages, to: await SpeechTranscriber.supportedLocales)
        supported = list
        #if os(macOS)
        // Nothing chosen: follow the Mac's languages, without asking (#378). A language downloading right now is a choice.
        if followsDevice, change.phase == .ready {
            let locale = MacCaptionLanguage.settle(CaptionLanguage.defaultChoice(preferred: preferred, supported: list))
            change = CaptionLanguageSwitch(current: locale)
            set(locale, chosen: false)
        }
        #else
        switch CaptionLanguage.resolve(saved: followsDevice ? nil : current, preferred: preferred, supported: list) {
        case .use(let locale):
            needsChoice = false
            if CaptionLanguage.bcp47(locale) != CaptionLanguage.bcp47(current) { set(locale, chosen: !followsDevice) }
        case .ask:
            needsChoice = followsDevice
        }
        #endif
        #if DEBUG
        if DemoMode.asksLanguage && followsDevice { needsChoice = true }
        if let id = DemoMode.packChoose, !Self.demoChose {
            Self.demoChose = true
            Task { await choose(Locale(identifier: id)) }
        }
        #endif
        // Pack updates arrive without an app update (#337): ask once per launch, after the list is settled.
        if !Self.askedForPackUpdates {
            Self.askedForPackUpdates = true
            Task.detached(priority: .background) { await SealPacks.shared.checkForUpdates() }
        }
    }
    private static var askedForPackUpdates = false
    #if DEBUG
    private static var demoChose = false
    #endif

    /// Settings, the language list or first run picked a language.
    /// A language Seal captions with its own Apple-hosted pack (#337, Hebrew) downloads that pack the same way, with the
    /// same progress line; captions keep the old language until it is here and checked.
    func choose(_ locale: Locale) async {
        let pack = CaptionEngineFactory.packToDownload(for: locale)
        let installed: Bool
        if CaptionEngineFactory.isBundled(locale) { installed = true }
        else if pack != nil { installed = false }
        else { installed = await SpeechModelInstaller.isInstalled(locale: locale) }
        let before = current
        guard let download = change.choose(locale, installed: installed) else {
            if CaptionLanguage.bcp47(current) != CaptionLanguage.bcp47(before) || followsDevice { set(current, chosen: true) }
            releasePack(leaving: before)
            return
        }
        let job = pack.map { pack in SpeechDownload(install: { progress in try await SealPacks.shared.install(pack, progress: progress) }) }
            ?? SpeechDownload.language(download)
        let outcome = await job.run { p in
            Task { @MainActor in self.change.progress(p, for: download) }
        }
        change.finished(outcome, for: download)
        if CaptionLanguage.bcp47(current) == CaptionLanguage.bcp47(download) {
            set(current, chosen: true)
            releasePack(leaving: before)
        }
    }

    /// First run's pick (#37): saved now, downloaded by first run's own download screen next.
    func pick(_ locale: Locale) {
        let before = current
        change = CaptionLanguageSwitch(current: locale)
        set(locale, chosen: true)
        releasePack(leaving: before)
    }

    /// One caption engine at a time (ADR 0033 §4.2, #337): once captions are in another language, the pack the old
    /// language used is deleted and its space freed. Choosing that language again downloads it again.
    private func releasePack(leaving old: Locale) {
        guard CaptionLanguage.bcp47(old) != CaptionLanguage.bcp47(current),
              let pack = ModelPackID.forLanguage(old), ModelPackID.forLanguage(current) != pack,
              SealPacks.shared.readyURL(pack) != nil else { return }
        Task { await SealPacks.shared.remove(pack) }
    }

    private func set(_ locale: Locale, chosen: Bool) {
        if chosen {
            store.captionLanguage = locale
            followsDevice = false
            needsChoice = false
        }
        Self.box.set(locale)
        #if os(iOS)
        // Translation starts from the caption language (#53): its session follows.
        TranslationCenter.shared.captionLanguageChanged()
        // An engine loaded ahead of Start was made for the old language.
        Task { await EngineWarmupHost.shared.release(); EngineWarmupHost.shared.prepareIfAllowed() }
        #endif
        objectWillChange.send()
    }

    private final class LocaleBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = Locale(identifier: "en-US")
        func set(_ l: Locale) { lock.withLock { stored = l } }
        var value: Locale { lock.withLock { stored } }
    }
}
