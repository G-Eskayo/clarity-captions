import Foundation

/// Turns the diarizer's raw speaker slots into the labels shown on screen (#91).
///
/// Measured on replayed speech (SpeakerStabilityReplayTests), labeling each live result by plain overlap
/// (`SpeakerAligner`) let sub-second segments of another slot relabel a line while it was being spoken, and showed
/// two people as "Speaker 1" and "Speaker 3" whenever the model used slots 0 and 2. This:
/// - ignores segments shorter than `minSegmentSeconds` when longer ones also cover the caption;
/// - keeps a live utterance on the speaker it was shown with until another slot holds `switchSeconds` of it
///   (a new utterance, or a final result, goes to whoever holds most of it, so real turns aren't delayed);
/// - numbers speakers in order of first appearance, and doesn't let a live scrap (only segments shorter than
///   `minSegmentSeconds`) of an unseen slot take a number;
/// - doesn't let an unsure line make a new person (the "ghost" Speaker 3, #91): while a slot nobody has been shown as
///   has less than `newSpeakerSeconds` of speech in the session, a line where a shown slot holds at least
///   `unsureShare` of what the new slot holds goes to that shown slot. A newcomer nobody talks over shows at once;
///   one who talks over someone shows once they have said `newSpeakerSeconds`;
/// - breaks ties in overlap deterministically: current speaker, then lowest display number (for consistency
///   across face-to-face), then lowest slot index (#275).
/// It does not stop the model putting a whole stretch of one voice in a new slot after a pitch or pace change:
/// timing alone can't tell that from a second person, and a "new speakers must prove themselves" rule measured
/// worse (it merged the next person's first words into the previous person's line). The settings were tuned on the
/// calibration meetings only (docs/perf/speaker-label-stability.md, "Real meetings").
/// One instance per session: slot numbers mean nothing across sessions (CONTEXT.md).
public struct SpeakerLabelSmoother: Sendable {
    public var minSegmentSeconds: Double
    public var switchSeconds: Double
    public var newSpeakerSeconds: Double
    public var unsureShare: Double

    private var current: Int?             // raw slot of the last label given
    private var currentStart: Double?     // where the caption that got it starts: same start = same utterance
    private var displayBySlot: [Int: Int] = [:]

    /// 0.25 s: the model works in 80 ms frames, so a 3-frame stretch is a blip and a 4-frame one (0.32 s) is evidence.
    public init(minSegmentSeconds: Double = 0.25, switchSeconds: Double = 1.0, newSpeakerSeconds: Double = 4.0,
                unsureShare: Double = 0.3) {
        self.minSegmentSeconds = minSegmentSeconds
        self.switchSeconds = switchSeconds
        self.newSpeakerSeconds = newSpeakerSeconds
        self.unsureShare = unsureShare
    }

    /// The display label (0-based, in order of appearance) for the caption covering `start...end`, given every
    /// segment the diarizer has produced so far. Nil until the diarizer has anything for that stretch.
    public mutating func label(start: Double, end: Double, segments: [SpeakerSegment], isFinal: Bool) -> Int? {
        var numbering = displayBySlot
        defer { displayBySlot = numbering }
        return label(start: start, end: end, segments: segments, isFinal: isFinal, numbering: &numbering)
    }

    /// The same, numbering slots in `numbering` instead of this smoother's own: face to face (#60) has one smoother per
    /// language engine, and the same voice must get the same number from both.
    public mutating func label(start: Double, end: Double, segments: [SpeakerSegment], isFinal: Bool,
                               numbering: inout [Int: Int]) -> Int? {
        guard let slot = chooseSlot(start: start, end: end, segments: segments, isFinal: isFinal, numbering: numbering) else { return nil }
        current = slot
        currentStart = start
        if let shown = numbering[slot] { return shown }
        let shown = numbering.count
        numbering[slot] = shown
        return shown
    }

    private func chooseSlot(start: Double, end: Double, segments: [SpeakerSegment], isFinal: Bool,
                            numbering displayBySlot: [Int: Int]) -> Int? {
        let slot = overlapSlot(start: start, end: end, segments: segments, isFinal: isFinal, numbering: displayBySlot)
        guard let slot, displayBySlot[slot] == nil, !displayBySlot.isEmpty else { return slot }
        // A slot nobody has been shown as: a new person, unless the line is unsure and the slot is still new.
        var overlap: [Int: Double] = [:]
        var spoken = 0.0
        for s in segments {
            if s.speaker == slot && s.start < end { spoken += min(s.end, end) - s.start }
            let o = min(end, s.end) - max(start, s.start)
            if o > 0 { overlap[s.speaker, default: 0] += o }
        }
        let shown = overlap.filter { displayBySlot[$0.key] != nil }
        guard spoken < newSpeakerSeconds, let most = shown.values.max(), most >= unsureShare * (overlap[slot] ?? 0) else {
            return slot
        }
        return SpeakerAligner.bestSlot(shown, current: current, numbering: displayBySlot)
    }

    private func overlapSlot(start: Double, end: Double, segments: [SpeakerSegment], isFinal: Bool,
                            numbering displayBySlot: [Int: Int]) -> Int? {
        let covering = segments.filter { min(end, $0.end) - max(start, $0.start) > 0 }
        if covering.isEmpty {
            // A zero-length caption range has no overlap; fall back to the segment containing it.
            guard end <= start else { return nil }
            return segments.last(where: { $0.start <= start && start < $0.end })?.speaker
        }
        let long = covering.filter { $0.end - $0.start >= minSegmentSeconds }
        let evidence = long.isEmpty ? covering : long
        var overlap: [Int: Double] = [:]
        for s in evidence { overlap[s.speaker, default: 0] += min(end, s.end) - max(start, s.start) }
        guard let bestKey = SpeakerAligner.bestSlot(overlap, current: current, numbering: displayBySlot) else {
            return current
        }
        // A live scrap of a slot nobody has been shown as can't create a person (it would take the next number);
        // wait for more of it, or for the final result.
        if long.isEmpty && !isFinal && displayBySlot[bestKey] == nil { return nil }
        guard let current, bestKey != current else { return bestKey }
        let sameUtterance = currentStart.map { abs($0 - start) < 0.05 } ?? false
        if !isFinal && sameUtterance && overlap[bestKey]! < switchSeconds { return current }
        return bestKey
    }
}
