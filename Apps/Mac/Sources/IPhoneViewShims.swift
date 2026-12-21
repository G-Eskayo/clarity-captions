import AppKit
import CaptionCore
import SwiftUI

// The Mac shares the iPhone app's Settings, Saved and credits views instead of redrawing them (#172, owner ~10:10).
// These stand-ins give those shared files the few iPhone-only names they use, with the Mac's meaning.

/// The iPhone scales Settings' fixed sizes with its text-size setting; the Mac has no such setting, so sizes stay put.
struct UIFontMetrics {
    static let `default` = UIFontMetrics()
    func scaledValue(for value: CGFloat) -> CGFloat { value }
}

/// Copy goes to the Mac's clipboard.
enum UIPasteboard {
    static let general = MacPasteboard()

    final class MacPasteboard {
        var string: String? {
            get { NSPasteboard.general.string(forType: .string) }
            set {
                NSPasteboard.general.clearContents()
                if let newValue { NSPasteboard.general.setString(newValue, forType: .string) }
            }
        }
    }
}

/// Macs have no taptic feedback for these: they do nothing.
struct UISelectionFeedbackGenerator {
    func selectionChanged() {}
}

struct UINotificationFeedbackGenerator {
    enum FeedbackType { case success, warning, error }
    func notificationOccurred(_ type: FeedbackType) {}
}

/// The iPhone's debug demo flags (screenshots of set-up screens). None of them apply on the Mac.
enum DemoMode {
    static let isOn = false
    static let flow: String? = nil
    static let select = false
    static let veilCleared = false
    static let settingsPush: String? = nil
    static let languageRow: String? = nil
    static let pack: String? = nil
    static let packChoose: String? = nil
    /// Screenshots only (#209): `-MarvinSettingsSection language` opens Settings scrolled to that section.
    static var settingsSection: String? { UserDefaults.standard.string(forKey: "MarvinSettingsSection") }
    static let opensSettings = false
    static let asksLanguage = false
    static let language: String? = nil
    /// Screenshots only (#204): `-MarvinSerbianScript latin`.
    static var serbianScript: SerbianScript? { UserDefaults.standard.string(forKey: "MarvinSerbianScript").flatMap(SerbianScript.init(rawValue:)) }
    /// Debug builds: `-MarvinAudioFile <path>` captions a recording through the real engine, no microphone (#380).
    static var audioFile: URL? { UserDefaults.standard.string(forKey: "MarvinAudioFile").map { URL(fileURLWithPath: $0) } }
    static let translate: String? = nil
    static let fakeStore = false
    /// The Mac's Live Translation price in the screenshot mock-ups (`-SealTranslateMockup`), until the Mac's own StoreKit
    /// purchase is wired (#213) and shows its displayPrice. The only price in the Mac app's code: check-site.mjs (section
    /// 10) checks it is the Mac's price (PRICES.translationMac) and fails on any other.
    static let mockupPrice = "$1.99"
}

/// Beta feedback (ADR 0023) is iPhone-only for now, so Settings' "Test version" section never shows on the Mac.
final class BetaFeedbackCenter: ObservableObject {
    static let shared = BetaFeedbackCenter()
    let isOn = false
    let unsentCount = 0
}

/// The Mac doesn't capitalize as you type, so there's nothing to turn off.
enum MacAutocapitalization { case never, words, sentences, characters }

extension View {
    func textInputAutocapitalization(_ style: MacAutocapitalization?) -> some View { self }
}
