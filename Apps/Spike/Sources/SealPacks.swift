import BackgroundAssets
import CaptionCore
import Foundation
import Network
import System

/// Seal's packs from Apple's servers (#337, ADR 0029, ADR 0033 §4). The Hebrew engine is the first: an on-demand
/// Apple-hosted Background Assets pack, downloaded when Hebrew is chosen as the caption language (in Settings or at
/// first run on a Hebrew phone) and deleted when another language replaces it. Captions never wait on it: until it is
/// here, they stay in the language they were in.
///
/// A build that carries the model inside the app (Debug and simulator runs with the model fetched, ADR 0029 §7) uses
/// that copy first; App Store and TestFlight archives carry none.
final class SealPacks: @unchecked Sendable {
    static let shared = SealPacks()

    /// Whether this build asks Apple for packs: the Info.plist keys are set (TestFlight and App Store need them).
    static let usesAppleHosting: Bool = Bundle.main.object(forInfoDictionaryKey: "BAUsesAppleHosting") as? Bool ?? false

    let packs: ModelPacks
    private let lock = NSLock()
    private var ready: [String: URL] = [:]

    init(packs: ModelPacks? = nil) {
        let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        var source: any ModelPackSource = AppleModelPackSource()
        #if DEBUG
        if let demo = DemoMode.pack { source = DemoPackSource(mode: demo) }
        #endif
        self.packs = packs ?? ModelPacks(source: source, appBuild: build, isOnline: NetworkCheck.isOnline)
    }

    /// The pack's model folder if it is here and checked. Fast and safe on any thread: reads what `refresh` found.
    func readyURL(_ pack: ModelPackID) -> URL? { lock.withLock { ready[pack.id] } }

    /// Whether this build can get the pack at all (it is offered in the language list).
    func offers(_ pack: ModelPackID) -> Bool {
        #if DEBUG
        if DemoMode.pack != nil { return true }
        #endif
        return Self.usesAppleHosting
    }

    /// Looks for every pack on the device and checks it (hashing once per version). Off the main thread. Called at
    /// launch, and again after an install, a removal, or a pack update.
    func refresh() async {
        await Task.detached(priority: .utility) { [self] in
            for pack in ModelPackID.all {
                let url = packs.readyFolder(pack)
                lock.withLock { ready[pack.id] = url }
            }
        }.value
    }

    /// Downloads the pack with progress, checks it, and makes it the ready copy.
    func install(_ pack: ModelPackID, progress: @escaping @Sendable (Double) -> Void) async throws {
        let url = try await packs.install(pack, progress: progress)
        lock.withLock { ready[pack.id] = url }
    }

    /// Deletes the pack (one caption engine at a time, ADR 0033 §4.2). A session already running keeps the model it
    /// loaded; the next Start can't pick it.
    func remove(_ pack: ModelPackID) async {
        lock.withLock { ready[pack.id] = nil }
        try? await packs.remove(pack)
    }

    /// Pack updates ship without an app update (#337): the system keeps downloaded packs current in the background.
    /// Asking at launch makes it look now. A new version changes `pack.json` or a file, so `refresh` checks it again,
    /// and the engine picks it up at the next Start, never mid-session (ADR 0029 §6).
    func checkForUpdates() async {
        guard Self.usesAppleHosting else { return }
        #if DEBUG
        if DemoMode.pack != nil { return }
        #endif
        _ = try? await AssetPackManager.shared.checkForUpdates()
        await refresh()
    }
}

/// Apple's Background Assets store (iOS 26): `AssetPackManager`. Each Seal pack is one folder named after its id.
struct AppleModelPackSource: ModelPackSource {
    func isLocal(_ id: String) -> Bool {
        guard SealPacks.usesAppleHosting else { return false }
        if #available(iOS 26.4, macOS 26.4, *) {
            return AssetPackManager.shared.assetPackIsAvailableLocally(withID: id)
        }
        // iOS 26.0 to 26.3 have no local-only question to ask (`status(ofAssetPackWithID:)` can go online), so look for
        // the pack's own pack.json: reading throws when the pack isn't here. ModelPacks still checks every file.
        let manifest = FilePath(id).appending(ModelPacks.manifestName)
        return (try? AssetPackManager.shared.contents(at: manifest, searchingInAssetPackWithID: id)) != nil
    }

    func download(_ id: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        let manager = AssetPackManager.shared
        let pack = try await manager.assetPack(withID: id)
        let watch = Task {
            for await update in manager.statusUpdates(forAssetPackWithID: id) {
                if case .downloading(_, let p) = update { progress(p.fractionCompleted) }
                if case .finished = update { progress(1); return }
                if case .failed = update { return }
            }
        }
        defer { watch.cancel() }
        try await withTaskCancellationHandler {
            try await manager.ensureLocalAvailability(of: pack)
        } onCancel: {
            watch.cancel()
        }
    }

    func folder(_ id: String) throws -> URL { try AssetPackManager.shared.url(for: FilePath(id)) }

    func remove(_ id: String) async throws { try await AssetPackManager.shared.remove(assetPackWithID: id) }
}

/// One look at the network path, so a phone in airplane mode hears "needs the internet" at once instead of waiting
/// out the stall timer.
enum NetworkCheck {
    static let isOnline: @Sendable () async -> Bool = {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            let monitor = NWPathMonitor()
            let once = Once()
            monitor.pathUpdateHandler = { path in
                if once.claim() { monitor.cancel(); done.resume(returning: path.status == .satisfied) }
            }
            monitor.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if once.claim() { monitor.cancel(); done.resume(returning: true) }   // unknown: let the download try
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func claim() -> Bool { lock.withLock { if used { return false }; used = true; return true } }
    }
}
