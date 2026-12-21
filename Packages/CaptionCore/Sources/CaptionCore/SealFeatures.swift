/// ADR 0034 (#346): what one build offers. 1.1 is base captions only. Translation (one-way and Live Translation with its
/// purchase, face to face, the voice in her headphones, Mac call translation and the translation language settings)
/// stays in the code for 1.2 and is hidden by one build flag, `SEAL_TRANSLATION` in `Apps/Features.xcconfig`. The apps
/// read it as `SealFeatures.build`; this package has no build flags of its own, so the choice is passed in.
public struct SealFeatures: Equatable, Sendable {
    public var translation: Bool

    public init(translation: Bool) {
        self.translation = translation
    }

    /// 1.1: base captions only.
    public static let captionsOnly = SealFeatures(translation: false)
    /// 1.2: translation back on.
    public static let withTranslation = SealFeatures(translation: true)

    /// Every place a translation feature shows or starts (ADR 0034, decision 4).
    public enum Surface: CaseIterable, Sendable {
        /// Settings' "Translate captions" section: on/off, From and Into, and its notes.
        case translateCaptionsSettings
        /// The one-time purchase: the App Store price, Unlock and Restore, and the entitlement listener.
        case translationPurchase
        /// Captions translated live, Apple's Translation session and its language pack sheet.
        case liveTranslation
        /// The two-way split on iPad and the unfolded Duo.
        case faceToFace
        /// The translation spoken into her headphones (#233).
        case ear
        /// The Mac's Room and Calls translation rows (#213).
        case macCallTranslation
    }

    public func offers(_ surface: Surface) -> Bool { translation }

    /// Whether captions are translated now. Choices saved by an earlier build (bought, left on) are kept for 1.2 and
    /// never acted on while translation is hidden.
    public func translates(owned: Bool, on: Bool) -> Bool { translation && owned && on }

    /// Whether the voice in her headphones runs: the saved switch, on a device that has it, in a build with translation.
    public func speaksIntoEar(savedOn: Bool, deviceOffers: Bool) -> Bool { translation && savedOn && deviceOffers }
}
