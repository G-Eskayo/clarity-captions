import CryptoKit
import Foundation

/// Where a Seal model pack comes from on this device (ADR 0029, ADR 0033 §4, #337). On iPhone, iPad and Mac App Store
/// builds it is Apple's Background Assets `AssetPackManager` (Apple hosts the pack; there is no server of ours). Tests
/// and screenshot demos use a fake. Each pack lives in one folder named after its id, at the root of the shared
/// asset-pack namespace: `<id>/pack.json` and the model's files beside it.
public protocol ModelPackSource: Sendable {
    /// Whether the system has the pack on the device now. Must not touch the network.
    func isLocal(_ id: String) -> Bool
    /// Downloads the pack (or returns at once if it's here), reporting progress from 0 to 1.
    func download(_ id: String, progress: @escaping @Sendable (Double) -> Void) async throws
    /// The pack's folder. Not on the main thread: Apple's lookup can block.
    func folder(_ id: String) throws -> URL
    /// Deletes the pack from the device.
    func remove(_ id: String) async throws
}

/// Why a pack couldn't be made ready.
public enum ModelPackError: Error, Equatable, Sendable {
    /// No network, and the pack isn't on the device.
    case offline
    /// Not enough free space for the download and its unpacking.
    case lowDisk(needed: Int64, free: Int64)
    /// The pack downloaded but failed its sha256 check twice in a row (each time it was deleted and asked for again).
    case corrupt(problems: [String])
    /// The pack needs a newer app than this one (`minAppBuild`).
    case needsNewerApp(minAppBuild: Int)
    /// A big pack on mobile data, not allowed yet (owner, #200 `cellular`): it waits for Wi-Fi.
    case mobileData(bytes: Int64)
    /// The pack has no readable `pack.json`.
    case noManifest

    /// The words the existing download line shows (ADR 0013). Low disk says so (the owner's
    /// words, PR #376); a bad pack or one for a newer app reads as the general failure.
    public var problem: DownloadProblem {
        switch self {
        case .offline: .offline
        case .lowDisk: .noSpace
        case .mobileData(let bytes): .mobileData(bytes: bytes)
        case .corrupt, .needsNewerApp, .noManifest: .failed
        }
    }
}

/// One Seal pack the app knows about: its asset-pack id and what it's for.
public struct ModelPackID: Sendable, Equatable {
    public let id: String
    /// The caption engine it holds; nil for the speaker labels.
    public let model: SealModel?
    /// The caption languages nothing else on the phone can caption: the language list offers them because of this pack.
    /// Parakeet captions more (its pack.json lists them all); in those Apple's engine works until the pack is here.
    public let languages: [String]
    /// The download size we expect, for the free-space check before asking (the real size is in `pack.json`).
    public let expectedBytes: Int64

    public init(id: String, model: SealModel?, languages: [String], expectedBytes: Int64) {
        self.id = id
        self.model = model
        self.languages = languages
        self.expectedBytes = expectedBytes
    }

    /// Hebrew captions (#220, #337): the ivrit.ai streaming zipformer, 4-bit Core ML, 38.6 MB. The id carries the format
    /// version: a model older builds can't load gets a new id, never a new version of this one (ADR 0029 §5).
    public static let hebrew = ModelPackID(id: "speech-he-zipformer-pal4-v1", model: .hebrewZipformer,
                                           languages: ["he-IL"], expectedBytes: 38_698_050)

    /// Greek captions (#331): the Greek fine-tune of Parakeet v3, 6-bit Core ML.
    public static let greek = ModelPackID(id: "speech-el-parakeet-pal6-v1", model: .parakeetGreek,
                                          languages: ["el-GR"], expectedBytes: 498_328_364)

    /// Hindi captions (#428): AI4Bharat's IndicConformer-hi (MIT), a FastConformer CTC model, Core ML 4-bit, 90 MB
    /// (FLEURS hi_in: 8.3% WER whole-file against Apple's 27.1%; docs/perf/hindi-live-vs-apple.md). Apple's live engine
    /// has no Hindi, so, like Hebrew, the language list offers it because of this pack and captions wait for it.
    public static let hindi = ModelPackID(id: "speech-hi-indicconformer-pal4-v1", model: .hindiFastConformer,
                                          languages: ["hi-IN"], expectedBytes: 90_000_447)

    /// Mandarin captions (#417): X-ASR's zh-en zipformer, 6-bit Core ML (PR #410: 5.0% CER on FLEURS against Apple's 6.8%),
    /// on the offline zipformer (#368). 6-bit, not the 4-bit build: the owner hasn't chosen, and 6-bit is recommended.
    /// No `languages`: Apple's engine has Mandarin, captions it until this is here, and needs its own speech files for it
    /// (pack.json still says zh-CN). Like Parakeet in English, it comes in the background (`PackKeeper`).
    public static let mandarin = ModelPackID(id: "speech-zh-xasr-pal6-v1", model: .mandarinZipformer,
                                             languages: [], expectedBytes: 141_251_880)

    /// Parakeet Ultra, 6-bit (#387): one pack for every language it won (`CaptionEngineRouting.parakeetLanguages`).
    public static let parakeet = ModelPackID(id: "speech-parakeet-ultra-pal6-v1", model: .parakeetUltra,
                                             languages: CaptionEngineRouting.sealOnlyLocales.map { $0.identifier(.bcp47) },
                                             expectedBytes: 498_047_025)

    /// Speaker labels (#387): Sortformer v2.1, 6-bit (#271). Everyone gets it.
    public static let speakerLabels = ModelPackID(id: "diarizer-sortformer-pal6-v1", model: nil, languages: [],
                                                  expectedBytes: 97_094_254)

    /// Every pack the app can ask Apple for. Each later language is one line here plus its pack folder.
    public static let all: [ModelPackID] = [.speakerLabels, .parakeet, .hebrew, .greek, .hindi, .mandarin]

    /// What a phone captioning in this language should hold (ADR 0029 §4): the speaker labels, then its engine if Seal
    /// has one. One caption engine at a time (ADR 0033 §4.2).
    public static func wanted(captions: Locale) -> [ModelPackID] { [.speakerLabels] + [forLanguage(captions)].compactMap { $0 } }

    public static func forModel(_ model: SealModel) -> ModelPackID? { all.first { $0.model == model } }

    public static func forLanguage(_ locale: Locale) -> ModelPackID? { SealModel.forLanguage(locale).flatMap(forModel) }
}

/// Remembers which pack contents already passed the sha256 check, so a pack is hashed once per version, not at every
/// launch (smallest-install §4). Keyed by a fingerprint of `pack.json` and each file's size and modification time, read
/// offline: a pack update changes it, and so does a file changed or replaced on disk.
public struct VerifiedPackRecord: @unchecked Sendable {
    private let defaults: UserDefaults
    private static let prefix = "modelPack.verified."

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func fingerprint(for id: String) -> String? { defaults.string(forKey: Self.prefix + id) }
    func record(_ fingerprint: String, for id: String) { defaults.set(fingerprint, forKey: Self.prefix + id) }
    func forget(_ id: String) { defaults.removeObject(forKey: Self.prefix + id) }
}

/// The one seam that turns a Seal pack into a model folder the engine can load (ADR 0029 §9.1, #337): request it,
/// follow its progress, check every file against `pack.json` before first use, and delete it. A pack that fails the
/// check is deleted and asked for once more; a second failure is reported, never used. Nothing here swaps a model under a
/// running session: the engine asks for the folder when it is built, at Start.
public final class ModelPacks: @unchecked Sendable {
    public static let manifestName = LanguagePack.manifestFileName
    /// Room kept free beyond the download and its unpacked copy, so a pack never fills the phone.
    public static let spareBytes: Int64 = 100_000_000

    private let source: any ModelPackSource
    private let appBuild: Int
    private let record: VerifiedPackRecord
    private let isOnline: @Sendable () async -> Bool
    private let onMobileData: @Sendable () async -> Bool
    private let freeBytes: @Sendable () -> Int64?
    private let fileManager: FileManager
    /// Bigger packs than this wait for Wi-Fi on mobile data until the user allows it (owner, #200 `cellular`).
    public static let bigBytes: Int64 = 50_000_000

    /// One download of a pack, however many callers want it: the background keeper and a language pick can overlap.
    private struct Flight {
        let id: UUID
        let bytes: Int64
        var task: Task<URL, Error>?
        var waiters: [UUID: @Sendable (Double) -> Void]
        var progress = 0.0
        var stoppedForMobileData = false
    }
    private let lock = NSLock()
    private var flights: [String: Flight] = [:]
    private var mobileDataAllowed = Set<String>()

    public init(source: any ModelPackSource, appBuild: Int, record: VerifiedPackRecord = VerifiedPackRecord(),
                isOnline: @escaping @Sendable () async -> Bool = { true },
                onMobileData: @escaping @Sendable () async -> Bool = { false },
                freeBytes: @escaping @Sendable () -> Int64? = ModelPacks.deviceFreeBytes,
                fileManager: FileManager = .default) {
        self.source = source
        self.appBuild = appBuild
        self.record = record
        self.isOnline = isOnline
        self.onMobileData = onMobileData
        self.freeBytes = freeBytes
        self.fileManager = fileManager
    }

    /// The pack's model folder if it is on the device and passes the check; nil otherwise (missing, too new, or bad;
    /// a bad one is forgotten so the next `install` asks for it again). Never touches the network. Off the main thread.
    public func readyFolder(_ pack: ModelPackID) -> URL? {
        guard source.isLocal(pack.id), let folder = try? source.folder(pack.id) else { return nil }
        return try? check(pack, in: folder)
    }

    /// Makes the pack ready, downloading it if needed, and returns its model folder. Throws `ModelPackError` (or the
    /// source's error, e.g. a cancelled or failed download). Callers asking for the same pack share one download, which
    /// stops only when every one of them has cancelled.
    @discardableResult
    public func install(_ pack: ModelPackID, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        let waiter = UUID()
        let (task, soFar): (Task<URL, Error>, Double) = lock.withLock {
            if var flight = flights[pack.id], let task = flight.task {
                flight.waiters[waiter] = progress
                flights[pack.id] = flight
                return (task, flight.progress)
            }
            let id = UUID()
            let task = Task { [self] in
                do {
                    let url = try await fetch(pack) { p in self.report(p, pack: pack.id, flight: id) }
                    _ = end(pack.id, flight: id)
                    return url
                } catch {
                    if end(pack.id, flight: id) { throw ModelPackError.mobileData(bytes: pack.expectedBytes) }
                    throw error
                }
            }
            flights[pack.id] = Flight(id: id, bytes: pack.expectedBytes, task: task, waiters: [waiter: progress])
            return (task, 0)
        }
        if soFar > 0 { progress(soFar) }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { leave(pack.id, waiter: waiter) }
    }

    /// The user tapped "Use mobile data": this pack may download on any network until the app closes.
    public func allowMobileData(_ pack: ModelPackID) { lock.withLock { _ = mobileDataAllowed.insert(pack.id) } }

    /// Wi-Fi dropped to mobile data: big downloads nobody allowed there stop, and report `.mobileData`.
    public func switchedToMobileData() {
        let stopping: [Task<URL, Error>] = lock.withLock {
            flights.compactMap { id, flight in
                guard flight.bytes > Self.bigBytes, !mobileDataAllowed.contains(id) else { return nil }
                flights[id]?.stoppedForMobileData = true
                return flight.task
            }
        }
        for task in stopping { task.cancel() }
    }

    private func report(_ p: Double, pack: String, flight: UUID) {
        let listeners: [@Sendable (Double) -> Void] = lock.withLock {
            guard flights[pack]?.id == flight else { return [] }
            flights[pack]?.progress = p
            return flights[pack].map { Array($0.waiters.values) } ?? []
        }
        for listener in listeners { listener(p) }
    }

    /// Returns whether it was stopped because Wi-Fi went away.
    private func end(_ pack: String, flight: UUID) -> Bool {
        lock.withLock {
            guard let ended = flights[pack], ended.id == flight else { return false }
            flights[pack] = nil
            return ended.stoppedForMobileData
        }
    }

    private func leave(_ pack: String, waiter: UUID) {
        let last: Task<URL, Error>? = lock.withLock {
            guard var flight = flights[pack], flight.waiters.removeValue(forKey: waiter) != nil else { return nil }
            flights[pack] = flight.waiters.isEmpty ? nil : flight   // a later caller starts afresh, never on a cancelled one
            return flight.waiters.isEmpty ? flight.task : nil
        }
        last?.cancel()
    }

    private func fetch(_ pack: ModelPackID, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        if let ready = readyFolder(pack) { progress(1); return ready }
        var lastProblems: [String] = []
        for attempt in 0..<2 {
            if !source.isLocal(pack.id) {
                guard await isOnline() else { throw ModelPackError.offline }
                if pack.expectedBytes > Self.bigBytes, !lock.withLock({ mobileDataAllowed.contains(pack.id) }), await onMobileData() {
                    throw ModelPackError.mobileData(bytes: pack.expectedBytes)
                }
                let needed = pack.expectedBytes * 2 + Self.spareBytes
                if let free = freeBytes(), free < needed { throw ModelPackError.lowDisk(needed: needed, free: free) }
                try Task.checkCancellation()
                try await source.download(pack.id, progress: { p in progress(min(max(p, 0), 1)) })
                try Task.checkCancellation()
            }
            let folder = try source.folder(pack.id)
            do {
                let ready = try check(pack, in: folder)
                progress(1)
                return ready
            } catch let ModelPackError.corrupt(problems) {
                lastProblems = problems
                // Partial or damaged: delete it so the system downloads it whole, then ask once more.
                try? await source.remove(pack.id)
                if attempt == 0 { continue }
            }
        }
        throw ModelPackError.corrupt(problems: lastProblems)
    }

    /// Deletes the pack and its verified mark (the user left the language: one caption engine at a time, ADR 0033).
    public func remove(_ pack: ModelPackID) async throws {
        record.forget(pack.id)
        guard source.isLocal(pack.id) else { return }
        try await source.remove(pack.id)
    }

    /// Reads `pack.json`, refuses a pack for a newer app, and checks every file once per fingerprint.
    /// Returns the folder, or throws: `.corrupt` for bad files, `.needsNewerApp`, `.noManifest`.
    private func check(_ pack: ModelPackID, in folder: URL) throws -> URL {
        let manifestURL = folder.appendingPathComponent(Self.manifestName)
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(LanguagePack.self, from: data) else {
            record.forget(pack.id)
            throw ModelPackError.corrupt(problems: ["\(Self.manifestName) missing or unreadable"])
        }
        guard manifest.id == pack.id else {
            record.forget(pack.id)
            throw ModelPackError.corrupt(problems: ["\(Self.manifestName) is for \(manifest.id), not \(pack.id)"])
        }
        guard manifest.minAppBuild <= appBuild else { throw ModelPackError.needsNewerApp(minAppBuild: manifest.minAppBuild) }
        let print = fingerprint(manifest: data, files: manifest.files(for: .coreml), in: folder)
        if let print, record.fingerprint(for: pack.id) == print { return folder }
        switch manifest.verify(in: folder, runtime: .coreml, fileManager: fileManager) {
        case .ok:
            if let print { record.record(print, for: pack.id) }
            return folder
        case .failed(let problems):
            record.forget(pack.id)
            throw ModelPackError.corrupt(problems: problems)
        }
    }

    private func fingerprint(manifest: Data, files: [LanguagePack.File], in folder: URL) -> String? {
        var hasher = SHA256()
        hasher.update(data: manifest)
        for file in files.sorted(by: { $0.path < $1.path }) {
            guard let attrs = try? fileManager.attributesOfItem(atPath: folder.appendingPathComponent(file.path).path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value else { return nil }
            let modified = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            hasher.update(data: Data("\(file.path)|\(size)|\(modified)\n".utf8))
        }
        return Data(hasher.finalize()).map { String(format: "%02x", $0) }.joined()
    }

    /// Free space the system would let an app use for something the user asked for.
    public static let deviceFreeBytes: @Sendable () -> Int64? = {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}
