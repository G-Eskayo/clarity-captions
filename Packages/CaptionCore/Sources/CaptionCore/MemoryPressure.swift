import Foundation

/// What Seal does when the phone runs short of memory (#284, owner on #296): give up the speaker labels first and stay on
/// Seal's engine; Apple's less accurate engine only on a second warning. Pure: the engine asks, then carries it out.
///
/// - A step that frees nothing is skipped, never counted as done: without labels loaded, the first warning changes
///   nothing, and the second switches. (Live Translation's in-ear voice, hidden in 1.1, becomes a step between the two
///   in 1.2, only when something can really be paused.)
/// - Warnings often come in bursts, and freeing a model takes a moment, so a warning within `settle` of the last step
///   waits: when the time is up it counts only if the system hasn't said memory is fine again.
/// - A language Apple can't caption stays on Seal's engine however many warnings come: switching would end the captions.
struct MemoryPressureLadder: Sendable, Equatable {
    static let settle = 3.0

    enum Decision: Sendable, Equatable {
        case nothing
        case pauseLabels
        /// A warning with nothing left to do about it: noted in the beta report, captions untouched.
        case stay
        case switchToApple
        /// Ask `recheck` again after this many seconds.
        case recheck(after: Double)
    }

    private var steps = 0
    private var lastStep: Double?
    private var waiting = false

    mutating func warning(at now: Double, running: CaptionEngineChoice, appleAvailable: Bool, labelsLoaded: Bool) -> Decision {
        guard running == .parakeet else { return .nothing }
        if let lastStep, now - lastStep < Self.settle {
            if waiting { return .nothing }
            waiting = true
            return .recheck(after: Self.settle - (now - lastStep))
        }
        waiting = false
        return step(at: now, appleAvailable: appleAvailable, labelsLoaded: labelsLoaded)
    }

    /// The system says memory is fine again: a warning still waiting is answered.
    mutating func eased() { waiting = false }

    mutating func recheck(at now: Double, running: CaptionEngineChoice, appleAvailable: Bool, labelsLoaded: Bool) -> Decision {
        guard waiting else { return .nothing }
        waiting = false
        guard running == .parakeet else { return .nothing }
        return step(at: now, appleAvailable: appleAvailable, labelsLoaded: labelsLoaded)
    }

    private mutating func step(at now: Double, appleAvailable: Bool, labelsLoaded: Bool) -> Decision {
        steps += 1
        lastStep = now
        if labelsLoaded { return .pauseLabels }
        return steps > 1 && appleAvailable ? .switchToApple : .stay
    }
}

/// One thing Seal did about a memory warning, for the beta report (docs/beta/metrics-schema.md).
public struct MemoryStep: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable {
        case speakerLabelsPaused, switchedToApple, stayed
    }
    public var action: Action
    public var reason: String
    /// Seconds of audio into the session.
    public var atSeconds: Double
    public init(action: Action, reason: String = FallbackReason.memoryWarning.rawValue, atSeconds: Double) {
        self.action = action
        self.reason = reason
        self.atSeconds = atSeconds
    }
}

/// The one line under the status when a session isn't at its best (#284): a downgrade is never silent.
public enum CaptionNote: Equatable, Sendable {
    case namesPaused
    case backupEngine(FallbackReason)

    /// `fallback`: why the session is on Apple's engine, nil on Seal's. Reasons that aren't a downgrade say nothing: the
    /// language's own best engine is Apple's (`locale`), or Seal's is still downloading, which Settings shows (#387).
    public static func current(fallback: FallbackReason?, labelsPaused: Bool) -> CaptionNote? {
        switch fallback {
        case .loadFailed?, .lowMemory?, .repeatedFallbacks?, .noWordsFromSpeech?, .memoryWarning?, .thermalCritical?:
            return .backupEngine(fallback!)
        case .modelMissing?, .locale?, nil:
            return labelsPaused ? .namesPaused : nil
        }
    }

    public var words: String {
        switch self {
        case .namesPaused: String(localized: "Low on memory: speaker names paused")
        case .backupEngine(.memoryWarning), .backupEngine(.lowMemory):
            String(localized: "Low on memory: captions may be less accurate")
        case .backupEngine(.thermalCritical): String(localized: "Too hot: captions may be less accurate")
        case .backupEngine: String(localized: "Captions may be less accurate right now")
        }
    }
}

/// The system's memory-pressure notices as triggers: a warning, and memory being fine again.
enum MemoryPressureWatch {
    static func start(_ report: @escaping @Sendable (FallbackTrigger) -> Void) -> DispatchSourceMemoryPressure {
        let warnings = EngineFallbackPolicy.memoryPressureEvents
        let source = DispatchSource.makeMemoryPressureSource(eventMask: warnings.union(.normal), queue: .global(qos: .utility))
        source.setEventHandler { [weak source] in
            guard let event = source?.data else { return }
            if let trigger = trigger(for: event) { report(trigger) }
        }
        source.resume()
        return source
    }

    static func trigger(for event: DispatchSource.MemoryPressureEvent) -> FallbackTrigger? {
        if !event.isDisjoint(with: EngineFallbackPolicy.memoryPressureEvents) { return .memoryWarning }
        return event.contains(.normal) ? .memoryEased : nil
    }
}
