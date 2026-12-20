import Foundation

/// Whether the audio since the last decode could hold speech (#332). Replaces a fixed -50 dBFS line, which dropped every
/// word of a soft or distant voice: 18 of 60 quiet Ukrainian recordings came out with no captions, all below it, while
/// the model reads the same files well. Loud audio always counts. Quiet audio counts when it stands out from the
/// room: speech rises and falls by far more than `contrast` from one syllable to the next, a fan or a hum doesn't.
/// Levels are raw (not the meter's, which stops at -60 dBFS). O(1) memory, O(history) per question.
struct SpeechGate: Sendable {
    /// At or above this, always decode.
    static let loud = -50.0
    /// Below this there is nothing to read: digital silence, a covered or muted microphone.
    static let nothing = -75.0
    /// How far quiet audio must rise above the room's quietest recent moment, in dB.
    static let contrast = 10.0
    /// How far back "recent" goes, and how much must be heard before the room's level is trusted, in seconds.
    static let memory = 20.0
    static let settling = 2.0

    private var loudest = -Double.infinity
    /// The quietest buffer of each second, newest last.
    private var floors: [(second: Int, level: Double)] = []
    private var heard = 0.0

    static func level(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return -.infinity }
        let power = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
        return power > 0 ? 10 * log10(power) : -.infinity
    }

    mutating func hear(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        let level = Self.level(samples)
        loudest = max(loudest, level)
        let second = Int(heard)
        heard += Double(samples.count) / SampleWindow.rate
        // Muted audio says nothing about the room; counting it would make the hum after it look like speech.
        guard level >= Self.nothing - 15 else { return }
        if floors.last?.second == second { floors[floors.count - 1].level = min(floors[floors.count - 1].level, level) }
        else { floors.append((second, level)) }
        floors.removeAll { Double(second - $0.second) > Self.memory }
    }

    /// Asked once per decode turn; starts the next turn.
    mutating func worthDecoding() -> Bool {
        defer { loudest = -.infinity }
        if loudest >= Self.loud { return true }
        if loudest < Self.nothing { return false }
        // Too early to know the room: decode, rather than lose a soft first word.
        guard heard >= Self.settling, let room = floors.map(\.level).min() else { return true }
        return loudest - room >= Self.contrast
    }
}
