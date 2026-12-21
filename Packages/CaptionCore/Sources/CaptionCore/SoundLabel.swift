import Foundation

/// The sound captions Seal writes beside speech (ADR 0016). Domain vocabulary, not Apple's raw classifier strings.
///
/// The raw value is written into the conversation file on the phone: never rename one. Alarms, sirens and car horns are
/// left out on purpose: they were missed too often to show, and Seal must never be someone's only alarm (#394).
public enum SoundLabelKind: String, CaseIterable, Equatable, Sendable {
    case laughter, applause, doorbell, phoneRinging, knock
    case music, thunder, dogBarking, crying, glassBreaking, runningWater, coughing, sneezing
    // The end of a sound that goes on (owner, PR #389).
    case musicStops, cryingStops, runningWaterStops

    /// SoundAnalysis's SNClassifierIdentifier.version1 names for each sound, spelled as Apple spells them: a test checks
    /// each against the classifier's own list (#370: "doorbell" was never produced, Apple's name is "door_bell").
    var classifierIdentifiers: [String] {
        switch self {
        case .laughter: ["laughter"]
        case .applause: ["applause"]
        case .doorbell: ["door_bell"]
        case .phoneRinging: ["telephone_bell_ringing"]
        case .knock: ["knock"]
        case .music: ["music"]
        case .thunder: ["thunder"]
        case .dogBarking: ["dog", "dog_bark", "dog_bow_wow"]
        case .crying: ["crying_sobbing", "baby_crying"]
        case .glassBreaking: ["glass_breaking"]
        case .runningWater: ["water_tap_faucet", "sink_filling_washing"]
        case .coughing: ["cough"]
        case .sneezing: ["sneeze"]
        case .musicStops, .cryingStops, .runningWaterStops: []
        }
    }

    private static let byIdentifier = Dictionary(uniqueKeysWithValues: allCases.flatMap { kind in
        kind.classifierIdentifiers.map { ($0, kind) }
    })

    /// Maps a classifier name to our domain enum. Unknown names return nil (sound is ignored).
    public init?(classifierIdentifier: String) {
        guard let kind = Self.byIdentifier[classifierIdentifier] else { return nil }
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
        case .music: String(localized: "Music")
        case .thunder: String(localized: "Thunder")
        case .dogBarking: String(localized: "Dog barking")
        case .crying: String(localized: "Crying")
        case .glassBreaking: String(localized: "Glass breaking")
        case .runningWater: String(localized: "Running water")
        case .coughing: String(localized: "Coughing")
        case .sneezing: String(localized: "Sneezing")
        case .musicStops: String(localized: "Music stops")
        case .cryingStops: String(localized: "Crying stops")
        case .runningWaterStops: String(localized: "Running water stops")
        }
    }

    /// What VoiceOver reads, so a sound isn't mistaken for something somebody said.
    public var accessibilityText: String { isStop ? String(localized: "Sound: \(displayText)") : String(localized: "\(displayText) sound") }

    public var isStop: Bool { classifierIdentifiers.isEmpty }

    /// The line that says a lasting sound ended. Only for sounds that really go on and whose end is heard reliably:
    /// barking and thunder come and go, so their "stops" were often wrong, laughs last seconds, and a cough or a knock
    /// is over when it's heard (docs/perf/sound-captions-live.md).
    var stopLabel: SoundLabelKind? {
        switch self {
        case .music: .musicStops
        case .crying: .cryingStops
        case .runningWater: .runningWaterStops
        default: nil
        }
    }

    /// Seconds without a trace of the sound before it has stopped. A tap or a cry is hidden by talk for longer than music,
    /// and a late "stops" is better than a wrong one.
    var stopAfter: Double { self == .music ? 9 : 24 }

    /// Windows in a row (they step by 1.5 s) before it counts. Music fills at least 6 s: at one window it was captioned
    /// 11 times an hour in meetings, nearly all by mistake.
    var windowsNeeded: Int { self == .music ? 3 : 1 }

    /// For a sound with no stop line: how long it must go unheard before hearing it again is worth a new line. Short for
    /// sounds somebody makes again on purpose (a second ring at the door), long for ones that go on. Chosen, not measured.
    var quietGap: Double {
        switch self {
        case .doorbell, .knock, .glassBreaking: 6
        case .laughter, .phoneRinging: 10
        case .music: 60
        default: 30
        }
    }
}

/// Formats sound labels for broadcast captions: `"[Laughter]"` (shared by UI and tests).
public enum SoundLabelFormatter {
    public static func caption(for label: SoundLabelKind) -> String {
        "[\(label.displayText)]"
    }
}

/// Turns the classifier's windows into the sounds worth a caption (#394): each one when it starts, once, and for a sound
/// that goes on, once more when it stops. Every sound is remembered on its own, so two taking turns can't fill the
/// screen. A new session starts from nothing: when captions stop nobody knows when the music ended, so nothing is said.
struct SoundLabelDetector {
    private struct Memory { var firstHeard: Double, lastHeard: Double, lastTrace: Double, run = 0, shown = false }

    /// Minimum confidence (0.0–1.0) to show a sound. Conservative, so wrong labels stay rare.
    static let threshold = 0.65
    /// A sound already shown is still there down to this. Talk over music hides most of it, not all of it.
    static let traceThreshold = 0.15
    /// Shorter than this, a sound didn't last, and its end isn't worth a line.
    static let lasting = 6.0
    private var memory: [SoundLabelKind: Memory] = [:]

    /// One window's scores, at the audio time it ends. Returns the captions to write now, stops first.
    mutating func heard(_ scores: [(identifier: String, confidence: Double)], at time: Double) -> [SoundLabelKind] {
        var best: [SoundLabelKind: Double] = [:]
        for s in scores where s.confidence >= Self.traceThreshold {
            if let kind = SoundLabelKind(classifierIdentifier: s.identifier) { best[kind] = max(best[kind] ?? 0, s.confidence) }
        }
        var stops: [SoundLabelKind] = [], starts: [SoundLabelKind] = []
        for kind in SoundLabelKind.allCases where !kind.isStop {
            // A clock that went back is a new session's.
            if let m = memory[kind], time < m.lastTrace { memory[kind] = nil }
            let score = best[kind] ?? 0
            let silence = memory[kind].map { time - $0.lastTrace } ?? 0
            if let m = memory[kind], let stop = kind.stopLabel, m.shown, silence >= kind.stopAfter, m.lastTrace - m.firstHeard >= Self.lasting {
                stops.append(stop)
                memory[kind] = nil
            }
            if score > 0 { memory[kind]?.lastTrace = time }
            guard score >= Self.threshold else { memory[kind]?.run = 0; continue }
            var m = memory[kind] ?? Memory(firstHeard: time, lastHeard: time, lastTrace: time)
            if time - m.lastHeard >= kind.quietGap, kind.stopLabel == nil || silence >= kind.stopAfter {
                m = Memory(firstHeard: time, lastHeard: time, lastTrace: time)
            }
            m.lastHeard = time
            m.run += 1
            if !m.shown {
                if m.run == 1 { m.firstHeard = time }
                if m.run >= kind.windowsNeeded { m.shown = true; starts.append(kind) }
            }
            memory[kind] = m
        }
        return stops + starts
    }
}
