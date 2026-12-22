import CoreML
import Foundation

public enum SpeakerModelError: Error, Equatable, CustomStringConvertible {
    case modelMissing(URL)

    public var description: String {
        switch self {
        case .modelMissing(let url):
            "The speaker-labeling model is missing from the app (expected at \(url.lastPathComponent)). Run scripts/fetch-diarizer-models.sh and rebuild."
        }
    }
}

/// Streaming speaker diarization (ADR 0008) on Sortformer, through Seal's own Core ML host (#340): 16 kHz mono Float32
/// in, speaker segments out. The model is a pre-compiled folder shipped inside the app (ADR 0014); nothing is ever
/// downloaded at runtime. `SortformerStream` is the same logic FluidAudio ran, ported (see SortformerHost.swift).
final class LiveDiarizer: @unchecked Sendable {
    private let modelURL: URL
    private let config: SortformerStreamConfig
    private let queue = DispatchQueue(label: "caption.diarizer")
    private let lock = NSLock()
    private var stream: SortformerStream?        // touched only on `queue`
    private var finished = false                 // on `queue`: audio after finish() is ignored, as FluidAudio did
    private var earlier: [SpeakerSegment] = []   // a re-prepared diarizer keeps what it already reported
    private var current: [SpeakerSegment] = []
    private var failure: Error?
    private var updates = 0
    private var speakersSeen = Set<Int>()
    private var latestEnd = 0.0
    /// Test seam: the model step without Core ML.
    var makeStep: (() throws -> SortformerStep)?

    /// `config` must match the model's streaming shape (the app ships fastV2_1, with our 6-bit pal6 weights, #271): a
    /// mismatch is refused by Core ML's input shapes. Other shapes are for measurement.
    init(modelURL: URL, config: SortformerStreamConfig = .fastV2_1) {
        self.modelURL = modelURL
        self.config = config
    }

    private func loadStep() async throws -> SortformerStep {
        if let makeStep { return try makeStep() }
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw SpeakerModelError.modelMissing(modelURL)
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        let model = try await MLModel.load(contentsOf: modelURL, configuration: configuration)
        return try SortformerCoreMLStep(model: model, config: config)
    }

    func prepare() async throws {
        let fresh = SortformerStream(step: try await loadStep(), config: config)
        queue.sync {
            lock.lock(); earlier += current; current = []; lock.unlock()
            stream = fresh
            finished = false
        }
    }

    /// Never blocks the audio thread: inference runs on a serial queue.
    func feed(_ samples: [Float]) {
        queue.async { [self] in
            guard !finished else { return }
            guard let stream else {
                lock.lock(); failure = SortformerHostError.notPrepared; lock.unlock()
                return
            }
            do {
                let before = stream.updates
                try stream.feed(samples)
                if stream.updates != before { merge(stream.segments) }
            } catch {
                lock.lock(); failure = error; lock.unlock()
            }
        }
    }

    /// Finalized segments are permanent; tentative ones are rebuilt every update.
    var segments: [SpeakerSegment] {
        lock.lock(); defer { lock.unlock() }
        return earlier + current
    }

    /// One line for the spike UI: is the diarizer running, how many distinct speakers has it reported?
    var diagnostics: String {
        lock.lock(); defer { lock.unlock() }
        let who = speakersSeen.sorted().map { String($0 + 1) }.joined(separator: ",")
        let err = failure.map { " ERR \($0)" } ?? ""
        return "diarizer: \(updates) updates · speakers [\(who)] · heard to \(String(format: "%.1f", latestEnd))s\(err)"
    }

    var lastError: Error? { lock.lock(); defer { lock.unlock() }; return failure }

    /// Ends the session. The segments stay as the last feed left them (the app never used FluidAudio's end-of-session
    /// pass, so neither do we); later audio is ignored until the next prepare().
    func finish() { queue.sync { finished = true } }

    /// Frees the model mid-session (#284: the phone is short of memory). What it already said stays; audio still on its
    /// way is ignored. Returns at once: the model goes when the chunk being worked on is done. Safe beside `feed`.
    func release() {
        queue.async { [self] in
            finished = true
            stream = nil
        }
    }

    var holdsModel: Bool { queue.sync { stream != nil } }

    /// Waits until every chunk fed so far has been processed. For replay measurements, which label captions
    /// against the segments the app would have had at that moment.
    func drain() { queue.sync {} }

    private func merge(_ all: [SpeakerSegment]) {
        lock.lock(); defer { lock.unlock() }
        updates += 1
        current = all
        for seg in all { speakersSeen.insert(seg.speaker); latestEnd = max(latestEnd, seg.end) }
    }
}
