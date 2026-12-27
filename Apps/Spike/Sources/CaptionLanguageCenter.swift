import CaptionCore
import Foundation
import os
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
    /// #204: the script Serbian captions are written in, readable from any thread like the language.
    nonisolated static var engineScript: SerbianScript { scriptBox.withLock { $0 } }
    private nonisolated static let scriptBox = OSAllocatedUnfairLock(initialState: SerbianScript.standard)
    @Published private(set) var serbianScript: SerbianScript

    /// The letters captions in this language are written in, for the lettering (#400). Every screen asks here, so a
    /// language written in a picked script (Serbian, #204) is right everywhere once it is right here.
    nonisolated static func alphabet(for language: Locale) -> CaptionAlphabet { CaptionAlphabet(CaptionEngineFactory.inPickedScript(language)) }

    private let store: CaptionLanguageStore
    private let preferred: [String]
    /// The device's region (#419): it picks the Apple version behind each row of the language list.
    private var region: String? { Locale.current.region?.identifier }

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
        var script = store.serbianScript
        #if DEBUG
        if let demo = DemoMode.serbianScript { script = demo }
        #endif
        serbianScript = script
        Self.scriptBox.withLock { $0 = script }
        change = CaptionLanguageSwitch(current: start)
        followsDevice = saved == nil
        Self.box.set(start)
    }

    /// Reads the engine's languages and settles the caption language. Called at launch and by first run.
    func refresh() async {
        // Seal's packs on the device, checked (#337): a downloaded Hebrew pack makes Hebrew ready, with no network.
        await SealPacks.shared.refresh()
        let list = CaptionLanguage.adding(CaptionEngineFactory.sealLanguages, to: await SpeechTranscriber.supportedLocales)
        supported = list
        #if os(macOS)
        // Nothing chosen: follow the Mac's languages, without asking (#378). A language downloading right now is a choice.
        if followsDevice, change.phase == .ready {
            let locale = MacCaptionLanguage.settle(CaptionLanguage.defaultChoice(preferred: preferred, supported: list, region: region))
            change = CaptionLanguageSwitch(current: locale)
            set(locale, chosen: false)
        } else if !followsDevice, change.phase == .ready,
                  let moved = CaptionLanguage.resolve(saved: current, preferred: preferred, supported: list, region: region).locale,
                  CaptionLanguage.bcp47(moved) != CaptionLanguage.bcp47(current) {
            // A saved region the engine no longer has moves to its row, like the iPhone (#419).
            change = CaptionLanguageSwitch(current: moved)
            set(moved, chosen: true)
        }
        #else
        // One row per language (#419): a saved region the engine no longer has moves to its row without asking.
        switch CaptionLanguage.resolve(saved: followsDevice ? nil : current, preferred: preferred, supported: list, region: region) {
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
        keepPacks()
        // Pack updates arrive without an app update (#337): ask once per launch, after the list is settled.
        if !Self.askedForPackUpdates {
            Self.askedForPackUpdates = true
            dropLeftoverPacks()
            watchNetwork()
            Task.detached(priority: .background) { await SealPacks.shared.checkForUpdates() }
        }
    }
    private static var askedForPackUpdates = false

    // MARK: Packs in the background (#387)

    /// Parakeet and the speaker labels on their way: Settings shows its one line. Captions run meanwhile.
    private(set) lazy var packs: PackKeeper = {
        let keeper = PackKeeper(
            isReady: { CaptionEngineFactory.modelURL($0) != nil },
            install: { try await SealPacks.shared.install($0, progress: $1) },
            remove: { await SealPacks.shared.remove($0) },
            arrived: { [weak self] in await self?.arrived($0) })
        keeper.onChange = { [weak self] in self?.objectWillChange.send() }
        return keeper
    }()

    /// Called at launch, on coming back to the front, and when the language or the network changes.
    private func keepPacks() {
        guard !needsChoice else { return }   // the language isn't settled yet, and it decides which engine
        packs.keep(ModelPackID.wanted(captions: current).filter { SealPacks.shared.offers($0) })
    }

    /// The next Start uses the new pack (ADR 0029 §6). Core ML compiles a model for the phone once, which takes a while, so
    /// that happens now, and only then is the engine that's waiting for Start swapped. During a session there is none
    /// waiting: nothing is loaded beside it.
    private func arrived(_ pack: ModelPackID) async {
        #if os(iOS)
        let host = EngineWarmupHost.shared
        guard host.state != .idle else { return }
        do {
            if pack.model?.isParakeet == true { try await CaptionEngineFactory.warmUpSpeechModel() }
            if pack == .speakerLabels, let url = CaptionEngineFactory.speakerModelURL { try await TranscriptionEngine.warmUp(diarizerModelURL: url) }
        } catch { NSLog("[packs] %@ didn't warm up: %@", pack.id, "\(error)") }
        guard host.state != .idle else { return }   // Start was tapped meanwhile
        await host.release()
        host.prepareIfAllowed()
        #endif
    }

    /// "Use mobile data": what's waiting may download now, and so may a language waiting to be switched to.
    func useMobileData() {
        for pack in packs.wanted { SealPacks.shared.packs.allowMobileData(pack) }
        if case .failed(let locale, .mobileData) = change.phase {
            if let pack = ModelPackID.forLanguage(locale) { SealPacks.shared.packs.allowMobileData(pack) }
            Task { await choose(locale) }
        }
        keepPacks()
    }

    /// Once per launch: an engine whose language was left while it was still downloading.
    private func dropLeftoverPacks() {
        guard change.phase == .ready, !needsChoice else { return }
        let wanted = ModelPackID.wanted(captions: current)
        for pack in ModelPackID.all where !wanted.contains(pack) && SealPacks.shared.readyURL(pack) != nil {
            Task { await SealPacks.shared.remove(pack) }
        }
    }

    private func watchNetwork() {
        guard SealPacks.shared.offers(.speakerLabels) else { return }
        NetworkCheck.watch { online, mobileData in
            if mobileData { SealPacks.shared.packs.switchedToMobileData() }
            guard online else { return }
            Task { @MainActor in
                let center = CaptionLanguageCenter.shared
                if !mobileData, case .failed(let locale, .mobileData) = center.change.phase { await center.choose(locale) }
                center.keepPacks()
            }
        }
    }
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

    /// Settings picked Serbian's script (#204). Like a language change, the next Start writes it; captions already on
    /// screen or saved keep the one they were written in.
    func choose(_ script: SerbianScript) {
        guard script != serbianScript else { return }
        serbianScript = script
        store.serbianScript = script
        Self.scriptBox.withLock { $0 = script }
        #if os(iOS)
        guard SerbianScript.isSerbian(current) else { return }
        Task { await EngineWarmupHost.shared.release(); EngineWarmupHost.shared.prepareIfAllowed() }
        #endif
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
        keepPacks()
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
