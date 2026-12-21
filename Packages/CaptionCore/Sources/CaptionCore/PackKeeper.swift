import Foundation

/// Keeps this phone's packs coming in the background (#387, ADR 0029 §4): the speaker labels for everyone, and the engine
/// the caption language uses. Captions never wait on it: Apple's engine captions, without speaker labels, until each pack
/// is here, and the next Start uses it.
///
/// Nothing here polls. The app calls `keep` at launch, on coming back to the front, when the caption language changes and
/// when the network does; each call starts what is missing and stops what is no longer wanted.
@MainActor
public final class PackKeeper {
    public enum State: Equatable, Sendable {
        case downloading(Double)
        /// Big, and on mobile data (owner, #200 `cellular`).
        case waitingForWiFi(bytes: Int64)
        case failed(DownloadProblem)
    }

    /// Packs on their way or stopped. A pack that is here, or not wanted, has no entry.
    public private(set) var states: [String: State] = [:] {
        didSet { if states != oldValue { onChange() } }
    }
    public var onChange: () -> Void = {}
    public private(set) var wanted: [ModelPackID] = []

    private let isReady: @Sendable (ModelPackID) -> Bool
    private let install: @Sendable (ModelPackID, @escaping @Sendable (Double) -> Void) async throws -> Void
    private let remove: @Sendable (ModelPackID) async -> Void
    private let arrived: @MainActor (ModelPackID) async -> Void
    private var running: [String: (id: UUID, task: Task<Void, Never>)] = [:]
    /// Damaged twice, or for a newer app: asking again would only spend the data again. Until the next launch.
    private var givenUp = Set<String>()

    public init(isReady: @escaping @Sendable (ModelPackID) -> Bool,
                install: @escaping @Sendable (ModelPackID, @escaping @Sendable (Double) -> Void) async throws -> Void,
                remove: @escaping @Sendable (ModelPackID) async -> Void,
                arrived: @escaping @MainActor (ModelPackID) async -> Void) {
        self.isReady = isReady
        self.install = install
        self.remove = remove
        self.arrived = arrived
    }

    /// Starts every wanted pack that isn't here or on its way, and stops the rest.
    public func keep(_ packs: [ModelPackID]) {
        wanted = packs
        let ids = Set(packs.map(\.id))
        for (id, run) in running where !ids.contains(id) {
            run.task.cancel()
            running[id] = nil
        }
        states = states.filter { ids.contains($0.key) }
        for pack in packs where running[pack.id] == nil && !givenUp.contains(pack.id) {
            if isReady(pack) { states[pack.id] = nil } else { start(pack) }
        }
    }

    private func start(_ pack: ModelPackID) {
        let id = UUID()
        if states[pack.id] == nil { states[pack.id] = .downloading(0) }
        let install = self.install
        running[pack.id] = (id, Task { [weak self] in
            var failure: Error?
            do {
                try await install(pack) { p in Task { @MainActor in self?.progress(p, pack: pack.id, run: id) } }
            } catch { failure = error }
            await self?.finished(pack, run: id, failure: failure)
        })
    }

    private func progress(_ p: Double, pack: String, run: UUID) {
        guard running[pack]?.id == run else { return }
        if case .downloading(let shown) = states[pack] { states[pack] = .downloading(max(shown, min(p, 1))) }
        else { states[pack] = .downloading(min(max(p, 0), 1)) }
    }

    private func finished(_ pack: ModelPackID, run: UUID, failure: Error?) async {
        guard running[pack.id]?.id == run else {
            // Finished after the language moved on: don't leave 498 MB nobody uses, unless it's wanted again.
            if failure == nil, !wanted.contains(pack) { await remove(pack) }
            return
        }
        running[pack.id] = nil
        switch failure {
        case nil:
            states[pack.id] = nil
            await arrived(pack)
        case ModelPackError.mobileData(let bytes)?: states[pack.id] = .waitingForWiFi(bytes: bytes)
        case ModelPackError.corrupt?, ModelPackError.needsNewerApp?, ModelPackError.noManifest?:
            givenUp.insert(pack.id)
            states[pack.id] = .failed(.failed)
        case let error?: states[pack.id] = .failed(DownloadProblem.from(error))
        }
    }

    /// The one line Settings shows (owner's words, 2026-12-21), or nil. Being offline or a failed try says nothing:
    /// captions still work and it tries again by itself.
    public enum Line: Equatable, Sendable {
        case downloading(ModelPackID, Double)
        case waitingForWiFi(bytes: Int64)
        case noSpace(ModelPackID)
    }

    public var line: Line? {
        let mine = wanted.compactMap { pack in states[pack.id].map { (pack, $0) } }
        let waiting = mine.reduce(Int64(0)) { if case .waitingForWiFi(let b) = $1.1 { return $0 + b }; return $0 }
        if waiting > 0 { return .waitingForWiFi(bytes: waiting) }
        // The caption language's engine first: it's the one people notice.
        for (pack, state) in mine.reversed() { if case .failed(.noSpace) = state { return .noSpace(pack) } }
        for (pack, state) in mine.reversed() { if case .downloading(let p) = state { return .downloading(pack, p) } }
        return nil
    }
}
