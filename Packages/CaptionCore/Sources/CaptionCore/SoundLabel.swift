import Foundation
import SoundAnalysis

/// One of the five ambient sounds recognized in captions. Domain vocabulary, not Apple's raw classifier strings.
public enum SoundLabelKind: Equatable, Sendable {
    case laughter
    case applause
    case doorbell
    case phoneRinging
    case knock

    /// SoundAnalysis's SNClassifierIdentifier.version1 names for our five sounds. Spelled as Apple spells them: a test
    /// checks each against the classifier's own list (#370: "doorbell" was never produced, Apple's name is "door_bell").
    static let classifierIdentifiers: [String: SoundLabelKind] = [
        "laughter": .laughter,
        "applause": .applause,
        "door_bell": .doorbell,
        "telephone_bell_ringing": .phoneRinging,
        "knock": .knock,
    ]

    /// Maps a classifier name to our domain enum. Unknown names return nil (sound is ignored).
    public init?(classifierIdentifier: String) {
        guard let kind = Self.classifierIdentifiers[classifierIdentifier] else { return nil }
        self = kind
    }

    /// Display text for the user: "Laughter", "Applause", etc. (for broadcast-caption-style brackets).
    public var displayText: String {
        switch self {
        case .laughter: String(localized: "Laughter")
        case .applause: String(localized: "Applause")
        case .doorbell: String(localized: "Doorbell")
        case .phoneRinging: String(localized: "Phone ringing")
        case .knock: String(localized: "Knocking")
        }
    }
}

/// Formats sound labels for broadcast captions: `"[Laughter]"` (shared by UI and tests).
public enum SoundLabelFormatter {
    public static func caption(for label: SoundLabelKind) -> String {
        "[\(label.displayText)]"
    }
}

/// Applies the confidence threshold and debounce rule to sound-classification events,
/// producing only the sounds that should be shown to the user.
public struct SoundLabelDetector {
    /// Minimum confidence (0.0–1.0) to emit a sound label. Conservative default keeps false positives rare.
    let threshold: Double
    /// Debounce window: sounds identical to the last one within this duration are suppressed.
    let debounceSeconds: Double
    /// Last emitted label (kind + emission time).
    private(set) var lastEmitted: (kind: SoundLabelKind, time: Double)?

    public init(threshold: Double = 0.65, debounceSeconds: Double = 3.0) {
        self.threshold = threshold
        self.debounceSeconds = debounceSeconds
    }

    /// Consumes a classifier identifier and confidence value (at a given audio time).
    /// Returns a `SoundLabelKind` if the sound should be emitted (passes threshold and debounce),
    /// or nil if it should be suppressed. Updates `lastEmitted` on emission.
    mutating func label(identifier: String, confidence: Double, at audioTime: Double) -> SoundLabelKind? {
        guard confidence >= threshold else { return nil }
        guard let kind = SoundLabelKind(classifierIdentifier: identifier) else { return nil }

        if let (lastKind, lastTime) = lastEmitted {
            if kind == lastKind && audioTime - lastTime < debounceSeconds {
                return nil
            }
        }

        lastEmitted = (kind, audioTime)
        return kind
    }
}
