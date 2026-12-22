import CaptionCore
import Foundation

extension LanguageSettingsState {
    /// The Mac's caption language is the iPhone's setting (#378), from the same center. Translation isn't on the Mac until
    /// #213 adds it with its own purchase (ADR 0028, #176), so those rows stay hidden (`callCaptions` nil).
    @MainActor
    static func current() -> LanguageSettingsState {
        let languages = CaptionLanguageCenter.shared
        var state = LanguageSettingsState(captions: languages.current, followsDevice: languages.followsDevice,
                                          translationOn: false, target: nil, callCaptions: nil)
        state.serbianScript = SerbianScript.isSerbian(languages.current) ? languages.serbianScript : nil
        state.captionDownload = languages.change.phase
        return state
    }
}

extension CaptionLanguageStore {
    /// Screenshot scenes never read or change the owner's saved language.
    @MainActor static var forThisLaunch: CaptionLanguageStore {
        guard MarvinScene.isOn, let throwaway = UserDefaults(suiteName: "marvin-scene") else { return CaptionLanguageStore() }
        // `-MarvinKeepLanguage YES`: the language an earlier scene chose, to check it survives a relaunch.
        if !UserDefaults.standard.bool(forKey: "MarvinKeepLanguage") { throwaway.removePersistentDomain(forName: "marvin-scene") }
        return CaptionLanguageStore(defaults: throwaway)
    }
}
