import Foundation

public struct CaptionWord: Equatable, Sendable {
    public let text: String
    public let emphasis: EmphasisLevel
}

/// One caption line: a paragraph of finalized speech plus, while someone is still talking, a volatile tail
/// that is revised in place. `id` stays stable throughout, so the UI doesn't flicker as text flows in.
public struct CaptionLine: Identifiable, Equatable, Sendable {
    /// How faded a line is while it is still being revised. The screen and the contrast test both use this, so they cannot drift apart.
    public static let volatileOpacity: Double = 0.6
    public let id: Int
    /// 0-based speaker slot within this session, nil until the diarizer has attributed it.
    public var speaker: Int?
    /// Sound label for non-speech lines (laughter, applause, etc.); nil for ordinary speech lines.
    public var soundLabel: SoundLabelKind?
    /// Face to face (#60): which half's language engine wrote this line. Nil for one-way captions.
    public var lane: FaceToFaceHalf?
    var committed: [CaptionWord]
    var tail: String?
    var tailRange: ClosedRange<Double>?
    var startTime: Double?
    var endTime: Double?

    init(id: Int, speaker: Int? = nil, soundLabel: SoundLabelKind? = nil, lane: FaceToFaceHalf? = nil, committed: [CaptionWord],
         tail: String? = nil, tailRange: ClosedRange<Double>? = nil, startTime: Double? = nil, endTime: Double? = nil) {
        self.id = id
        self.speaker = speaker
        self.soundLabel = soundLabel
        self.lane = lane
        self.committed = committed
        self.tail = tail
        self.tailRange = tailRange
        self.startTime = startTime
        self.endTime = endTime
    }

    public var text: String {
        let committedText = committed.map(\.text).joined(separator: " ")
        return [committedText, tail ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
    public var styledWords: [(text: String, emphasis: EmphasisLevel)] {
        committed.map { (text: $0.text, emphasis: $0.emphasis) }
    }
    public var isFinal: Bool { tail == nil }
    public var isSoundLabel: Bool { soundLabel != nil }
}

/// The live caption transcript. Pure value type -- no audio, no UI, no platform APIs -- so it is tested
/// on the host and shared by every platform target.
///
/// With audio times, speech flows into one line and breaks only at a real pause or a speaker change
/// (a wall of text and a line per fragment are both wrong). Without times, each finished result closes its line.
public struct CaptionStream: Sendable {
    /// A silence this long, in seconds of audio, starts a new line. One setting, tuned on real conversation.
    public static let defaultPauseSeconds: Double = 1.2

    public let pauseSeconds: Double
    /// How long nobody has said a word before a waiting sound shows. Longer than a pause: words reach the screen late.
    static let soundQuietSeconds: Double = 2
    /// A sound that has waited this long takes the end of a sentence; past the cap it shows wherever the talk is (#394).
    static let soundSentenceSeconds: Double = 5
    static let soundCapSeconds: Double = 10

    public private(set) var lines: [CaptionLine] = []
    private var nextID = 0
    /// Sounds heard while somebody was talking, in the order heard, and since when the first has waited.
    private var waiting: [SoundLabelKind] = []
    private var waitingSince = Date.distantPast
    /// When each lane's words last changed (one-way captions have the one lane, nil).
    private var lastSpoke: [FaceToFaceHalf?: Date] = [:]

    public init(pauseSeconds: Double = CaptionStream.defaultPauseSeconds) {
        self.pauseSeconds = pauseSeconds
    }

    private static func captionWords(from text: String, emphasis: [EmphasisLevel]) -> [CaptionWord] {
        let words = text.components(separatedBy: CharacterSet.whitespacesAndNewlines).filter { !$0.isEmpty }
        return words.enumerated().map { (i, word) in
            let wordEmphasis = i < emphasis.count ? emphasis[i] : .normal
            return CaptionWord(text: word, emphasis: wordEmphasis)
        }
    }

    public mutating func apply(text: String, isFinal: Bool, speaker: Int? = nil, range: ClosedRange<Double>? = nil, wordEmphasis: [EmphasisLevel] = [],
                               lane: FaceToFaceHalf? = nil, at now: Date = Date()) {
        let piece = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else {
            // Face to face (#60): an engine's revision that now has none of its own words takes back its open words.
            if let lane, let i = lines.lastIndex(where: { $0.lane == lane }), lines[i].tail != nil {
                if lines[i].committed.isEmpty { lines.remove(at: i) } else { lines[i].tail = nil; lines[i].tailRange = nil }
            }
            return
        }

        lastSpoke[lane] = now
        let words = Self.captionWords(from: piece, emphasis: wordEmphasis)
        // Face to face (#60): each engine continues its own lines; another engine's line in between is skipped, and a
        // sound label still breaks the line. One-way captions (no lane) only ever continue the last line.
        let index = lane == nil ? lines.indices.last.flatMap { lines[$0].lane == nil ? $0 : nil }
            : lines.lastIndex { $0.lane == lane || $0.isSoundLabel }
        if let index {
            var last = lines[index]
            // Never merge speech into a line marked as a sound label.
            guard !last.isSoundLabel else {
                // Breaking away: close whatever was still open on the previous line (should already be final for sound labels).
                if let stale = last.tail {
                    last.committed = Self.joinWords(last.committed, stale); last.tail = nil; last.tailRange = nil
                    lines[index] = last
                }
                makeRoomForALine(in: lane, at: now)
                lines.append(CaptionLine(
                    id: newID(), speaker: speaker, lane: lane,
                    committed: isFinal ? words : [], tail: isFinal ? nil : piece,
                    tailRange: isFinal ? nil : range, startTime: range?.lowerBound, endTime: range?.upperBound))
                return
            }

            // A revision of the segment still being spoken replaces the tail. Without timing, any result
            // arriving while a tail is open is a revision; with timing, it must start before the tail ends.
            if last.tail != nil {
                let revises: Bool
                if let r = range, let tr = last.tailRange { revises = r.lowerBound < tr.upperBound } else { revises = true }
                if revises {
                    // The words being revised joined this line before their speaker was known, and belong to
                    // someone else: give them their own line instead of relabeling the earlier words (#91).
                    if let speaker, let lineSpeaker = last.speaker, speaker != lineSpeaker, !last.committed.isEmpty {
                        let tailStart = last.tailRange?.lowerBound ?? range?.lowerBound
                        last.tail = nil; last.tailRange = nil
                        lines[index] = last
                        makeRoomForALine(in: lane, at: now)
                        lines.append(CaptionLine(
                            id: newID(), speaker: speaker, lane: lane,
                            committed: isFinal ? words : [], tail: isFinal ? nil : piece,
                            tailRange: isFinal ? nil : range, startTime: tailStart, endTime: range?.upperBound))
                        return
                    }
                    if isFinal { last.committed = Self.joinWords(last.committed, piece); last.tail = nil; last.tailRange = nil }
                    else { last.tail = piece; last.tailRange = range ?? last.tailRange }
                    if let r = range { last.endTime = r.upperBound }
                    last.speaker = speaker ?? last.speaker
                    lines[index] = last
                    return
                }
            }
            if last.tail == nil, range == nil {
                // No timing information: each finished result closes its line.
            } else if let r = range, let end = last.endTime ?? last.tailRange?.upperBound {
                let changed = last.speaker != nil && speaker != last.speaker && (speaker != nil || labelsPaused)
                if r.lowerBound - end < pauseSeconds && !changed {
                    if let stale = last.tail { last.committed = Self.joinWords(last.committed, stale); last.tail = nil; last.tailRange = nil }
                    if isFinal { last.committed = Self.joinWords(last.committed, piece) }
                    else { last.tail = piece; last.tailRange = r }
                    last.endTime = r.upperBound
                    last.speaker = speaker ?? last.speaker
                    lines[index] = last
                    return
                }
            }
            // Breaking away: close whatever was still open on the previous line.
            if let stale = last.tail {
                last.committed = Self.joinWords(last.committed, stale); last.tail = nil; last.tailRange = nil
                lines[index] = last
            }
        }

        makeRoomForALine(in: lane, at: now)
        lines.append(CaptionLine(
            id: newID(), speaker: speaker, lane: lane,
            committed: isFinal ? words : [], tail: isFinal ? nil : piece,
            tailRange: isFinal ? nil : range, startTime: range?.lowerBound, endTime: range?.upperBound))
    }

    /// Lines written while the speaker labels were paused (#284), as id ranges; the last is open while they are.
    private var unlabelled: [Range<Int>] = []
    private var labelsPaused: Bool { unlabelled.last?.upperBound == .max }

    /// #284: the speaker labels stop mid-session. Words already on a line stay there; new ones, which nobody can put a name
    /// to, never join a named person's line.
    public mutating func pauseLabels() {
        guard !labelsPaused else { return }
        unlabelled.append(nextID..<Int.max)
    }

    /// The labels are back (the next Start).
    public mutating func resumeLabels() {
        guard labelsPaused, let open = unlabelled.popLast(), open.lowerBound < nextID else { return }
        unlabelled.append(open.lowerBound..<nextID)
    }

    /// False for a line written while the labels were paused: it shows no label rather than "Speaker unknown".
    public func offersLabel(_ line: CaptionLine) -> Bool { line.speaker != nil || !unlabelled.contains { $0.contains(line.id) } }

    /// Leaving the face-to-face split (#60): drops the lines it didn't show. Ids are kept, and never reused.
    public mutating func removeLines(where shouldRemove: (CaptionLine) -> Bool) {
        lines.removeAll(where: shouldRemove)
    }

    /// Ends the last line, so the next result starts a new one. Called when captioning resumes after a pause (#102):
    /// the new engine session's audio clock starts again at zero, which would otherwise read as a short pause and
    /// merge into the line spoken before it. Face to face, each engine's lane continues its own last line, so each
    /// lane's last line is ended (#208: Start in the paused split).
    public mutating func breakLine() {
        var ended: Set<FaceToFaceHalf?> = []
        for i in lines.indices.reversed() where !lines[i].isSoundLabel && ended.insert(lines[i].lane).inserted {
            var line = lines[i]
            if let stale = line.tail { line.committed = Self.joinWords(line.committed, stale); line.tail = nil }
            line.tailRange = nil
            line.endTime = nil
            lines[i] = line
            if ended.count == 3 { break }
        }
        releaseSounds()
    }

    // MARK: Sounds (ADR 0016, #394)

    /// A sound was heard. In a quiet moment it shows at once; while somebody is talking it waits for the next break
    /// (`settleSounds`, or the next new line), so it never cuts a sentence. Captions of speech never wait for it.
    public mutating func hearSound(_ label: SoundLabelKind, at now: Date = Date()) {
        if waiting.isEmpty, !isTalking(at: now) { insertSoundLabel(label); return }
        if waiting.isEmpty { waitingSince = now }
        waiting.append(label)
    }

    /// True while a heard sound isn't on screen yet: call `settleSounds` until it is.
    public var hasWaitingSounds: Bool { !waiting.isEmpty }

    /// Shows waiting sounds if the talk has paused, or they have waited long enough. Call it a few times a second.
    public mutating func settleSounds(at now: Date = Date()) {
        guard !waiting.isEmpty else { return }
        // A clock set back mustn't hold them.
        waitingSince = min(waitingSince, now)
        lastSpoke = lastSpoke.mapValues { min($0, now) }
        let waited = now.timeIntervalSince(waitingSince)
        if !isTalking(at: now) || waited >= Self.soundCapSeconds || (waited >= Self.soundSentenceSeconds && atSentenceEnd(at: now)) {
            releaseSounds()
        }
    }

    /// Shows waiting sounds now: captions stopped, or the conversation is about to be saved or left.
    public mutating func releaseSounds() {
        let labels = waiting
        waiting = []
        for label in labels { insertSoundLabel(label) }
    }

    /// Adds a finished sound line at the end. Words still being revised move below it, so their next revision finds
    /// them: closing them here would show them twice.
    public mutating func insertSoundLabel(_ label: SoundLabelKind) {
        let open = lines.filter { $0.tail != nil }
        if !open.isEmpty {
            lines.removeAll { $0.tail != nil && $0.committed.isEmpty }
            for i in lines.indices where lines[i].tail != nil {
                lines[i].endTime = lines[i].tailRange?.lowerBound ?? lines[i].endTime
                lines[i].tail = nil; lines[i].tailRange = nil
            }
        }
        let words = Self.captionWords(from: SoundLabelFormatter.caption(for: label), emphasis: [])
        lines.append(CaptionLine(id: newID(), soundLabel: label, committed: words))
        for line in open {
            // A line moved whole keeps its id, so it doesn't flicker; one split in two needs an id for the new part.
            lines.append(line.committed.isEmpty ? line : CaptionLine(
                id: newID(), speaker: line.speaker, lane: line.lane, committed: [], tail: line.tail, tailRange: line.tailRange,
                startTime: line.tailRange?.lowerBound ?? line.startTime, endTime: line.endTime))
        }
    }

    private mutating func newID() -> Int { defer { nextID += 1 }; return nextID }

    /// A new line of speech is a break in the talk, so waiting sounds go above it, unless the other half of a
    /// face-to-face is mid-sentence.
    private mutating func makeRoomForALine(in lane: FaceToFaceHalf?, at now: Date) {
        if !waiting.isEmpty, !lastSpoke.keys.contains(where: { $0 != lane && isTalking($0, at: now) }) { releaseSounds() }
    }

    private func isTalking(at now: Date) -> Bool { lastSpoke.keys.contains { isTalking($0, at: now) } }

    private func isTalking(_ lane: FaceToFaceHalf?, at now: Date) -> Bool {
        if let spoke = lastSpoke[lane], now.timeIntervalSince(spoke) < Self.soundQuietSeconds { return true }
        return lastLine(of: lane)?.tail != nil
    }

    private func lastLine(of lane: FaceToFaceHalf?) -> CaptionLine? { lines.last { !$0.isSoundLabel && $0.lane == lane } }

    /// Whether everyone talking has just finished a sentence, so a line can end there.
    private func atSentenceEnd(at now: Date) -> Bool {
        lastSpoke.keys.filter { isTalking($0, at: now) }.allSatisfy { lane in
            guard let word = lastLine(of: lane)?.committed.last?.text, let first = word.first, let mark = word.last else { return false }
            if "?!…。？！؟".contains(mark) { return true }
            // "Dr.", "J.", "U.S.": a short capitalized word with a dot is more likely a title or initials.
            return mark == "." && !(first.isUppercase && word.count <= 4)
        }
    }

    private static func joinWords(_ a: [CaptionWord], _ b: String) -> [CaptionWord] {
        let bWords = captionWords(from: b, emphasis: [])
        return a.isEmpty ? bWords : a + bWords
    }

    private static func join(_ a: String, _ b: String) -> String { a.isEmpty ? b : a + " " + b }
}
