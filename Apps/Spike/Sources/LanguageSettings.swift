import CaptionCore
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// What Settings shows for the caption language (#37) and translation (#53).
struct LanguageSettingsState: Equatable {
    var captions: Locale
    /// No language picked yet: captions follow the device's language.
    var followsDevice: Bool
    /// #204: the script Serbian captions are written in; nil when captions are in any other language.
    var serbianScript: SerbianScript?
    var translationOn: Bool
    var target: Locale?
    /// #213, the Mac only: what the other people on calls speak. Set, translation has two From rows, the room's (the
    /// caption language) and the calls'; nil on the iPhone, which has one.
    var callCaptions: Locale?
    /// The caption language's own download (#37), while one runs or after one failed.
    var captionDownload: CaptionLanguageSwitch.Phase = .ready
    /// #387: Parakeet or the speaker labels on their way in the background, or waiting for Wi-Fi.
    var packs: PackKeeper.Line?
    /// #245: Into's own speech model, downloading or failed (it's set up here, never when a feature starts).
    var intoSpeech: CaptionLanguageSwitch.Phase = .ready
    /// #245: Face to face opened Settings because fewer than two languages are ready; the one line saying so.
    var setupReason: String?
    /// The translation language pack for this pair: nil when it's on the device, else 0...1 while it downloads. Apple's
    /// download sheet reports no progress, so a real download shows `translationPreparing` instead (demo screens only).
    var downloadProgress: Double?
    /// Apple's language pack download for this pair is open or running (#53).
    var translationPreparing = false
    /// The pair can't be translated (Cantonese): said plainly, not hidden (#53).
    var unsupportedPair = false
    /// Translation is a one-time in-app purchase (owner, #171).
    var translationOwned = false
    /// The App Store's price for it, as StoreKit shows it; nil until the store answers.
    var translationPrice: String?
    /// A purchase or restore is open: the buttons don't take a second tap.
    var purchaseBusy = false
    /// Live Translation in your ear (#233): offered on this device, and what it's doing.
    var earOffered = false
    var ear: EarState = .off
    /// Sound like the speaker (#247, PR #254), under it.
    var earMatch: EarMatchState = .off
    /// A plain line from the purchase (Ask to Buy, nothing to restore, didn't go through), or nil.
    var purchaseMessage: String?

    #if os(iOS)
    /// The saved choices, with the device's language filling in what hasn't been picked. The Mac has its own (#209).
    @MainActor
    static func current(languages: CaptionLanguageCenter = .shared, translation: TranslationCenter = .shared,
                        ear: EarCenter = .shared, preferred: [String] = Locale.preferredLanguages) -> LanguageSettingsState {
        let captions = languages.current
        var state = LanguageSettingsState(captions: captions, followsDevice: languages.followsDevice,
                                          translationOn: translation.isOn, target: translation.target, callCaptions: nil)
        state.serbianScript = SerbianScript.isSerbian(captions) ? languages.serbianScript : nil
        state.captionDownload = languages.change.phase
        state.packs = languages.packs.line
        state.translationOwned = translation.purchase.isOwned
        state.translationPrice = translation.price
        state.translationPreparing = translation.preparing
        state.unsupportedPair = translation.unsupportedPair
        state.intoSpeech = translation.intoSpeech
        state.purchaseBusy = [.buying, .restoring].contains(translation.purchase.activity)
        state.purchaseMessage = translation.purchase.message
        state.earOffered = EarCenter.offered
        state.ear = ear.state
        state.earMatch = ear.matchState
        #if DEBUG
        if let id = DemoMode.language { state.followsDevice = id == preferred.first }
        if let p = DemoMode.translateProgress { state.downloadProgress = p }
        if let p = DemoMode.intoSpeechProgress, let target = state.target { state.intoSpeech = .downloading(target, progress: p) }
        #endif
        return state
    }
    #endif

    static func name(_ locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    /// A caption language by its row (#419): one name per language, never the Apple region behind it ("English · British
    /// spelling", not "English (Australia)"). Translation's Into list keeps `name`: there zh-HK is written Chinese.
    static func captionName(_ locale: Locale) -> String {
        func language(_ code: String) -> String { Locale.current.localizedString(forLanguageCode: code) ?? code }
        switch CaptionLanguageGrouping.label(locale) {
        case .english(let british):
            return String(format: british ? String(localized: "%@ · British spelling") : String(localized: "%@ · American spelling"), language("en"))
        case .mandarin(let traditional):
            return traditional ? String(localized: "Mandarin · traditional characters") : String(localized: "Mandarin · simplified characters")
        case .cantonese:
            return language("yue")
        case .portuguese(let portugal):
            return String(format: String(localized: "%@ · %@"), language("pt"),
                          Locale.current.localizedString(forRegionCode: portugal ? "PT" : "BR") ?? (portugal ? "Portugal" : "Brazil"))
        case .language(let code):
            return Locale.current.localizedString(forIdentifier: code) ?? name(locale)
        }
    }

    /// The row's second line starts with the language in its own words, so the person around her can find theirs
    /// (#419 mockup). English says what its spelling looks like. Nil when it would only repeat the name.
    static func captionOwnName(_ locale: Locale) -> String? {
        let own: String
        switch CaptionLanguageGrouping.label(locale) {
        case .english(let british): own = british ? "colour, organise" : "color, organize"
        case .mandarin(let traditional):
            own = traditional ? "國語 · " + (Locale.current.localizedString(forRegionCode: "TW") ?? "Taiwan")
                              : "普通话 · " + String(localized: "mainland China")
        case .cantonese: own = "粵語 · " + String(localized: "traditional characters")
        case .portuguese(let portugal): own = portugal ? "português europeu" : "português do Brasil"
        case .language(let code): own = Locale(identifier: code).localizedString(forIdentifier: code) ?? ""
        }
        return own.isEmpty || own == captionName(locale) ? nil : own
    }

    /// "iPad", "iPhone" or "Mac", for "matches this iPad".
    static var deviceWord: String {
        #if os(iOS)
        UIDevice.current.model
        #else
        String(localized: "Mac")
        #endif
    }

    /// Settings' sample caption in the caption language, and its translation. A short fixed table: the real
    /// captions are translated live, this is only the preview line.
    static func sample(_ locale: Locale) -> String? {
        switch locale.language.languageCode?.identifier {
        case "en": String(localized: "Let's book a table for seven.")
        case "es": "¿Reservamos una mesa para siete?"
        case "fr": "On réserve une table pour sept ?"
        case "de": "Reservieren wir einen Tisch für sieben?"
        case "sr": SerbianScript(locale: locale)?.render("Хоћемо ли да резервишемо сто за седам?")
        default: nil
        }
    }

    /// Warning when the caption language doesn't match the device's preferred language (#289).
    func languageLineWarning(devicePreferred: [String] = Locale.preferredLanguages) -> String? {
        CaptionLanguageMatch.check(captions: captions, devicePreferred: devicePreferred).warning(deviceWord: Self.deviceWord)
    }
}
