import CryptoKit
import XCTest
@testable import CaptionCore

/// #337: the request → verify → delete flow for Apple-hosted packs, against a fake store that can be offline, cancel,
/// run out of room, or deliver a damaged pack.
final class ModelPacksTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var defaults: UserDefaults!
    private let pack = ModelPackID(id: "speech-xx-test-v1", model: .hebrewZipformer, languages: ["he-IL"], expectedBytes: 1000)

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("ModelPacksTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "ModelPacksTests-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    // MARK: Fake store

    /// A pack store in a temporary folder. `deliveries` says what each download leaves behind, in order.
    final class FakeStore: ModelPackSource, @unchecked Sendable {
        enum Delivery { case good, corrupt, partial, fails(Error) }
        let root: URL
        let files: [String: Data]
        let manifest: (Data) -> Data
        var deliveries: [Delivery]
        private(set) var downloads = 0
        private(set) var removals = 0
        var progressSteps: [Double] = [0.25, 0.5, 1]
        var onDownload: (() async -> Void)?

        init(root: URL, files: [String: Data], manifest: @escaping (Data) -> Data, deliveries: [Delivery]) {
            self.root = root; self.files = files; self.manifest = manifest; self.deliveries = deliveries
        }
        func isLocal(_ id: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(id).path) }
        func folder(_ id: String) throws -> URL { root.appendingPathComponent(id) }
        func remove(_ id: String) async throws {
            removals += 1
            try? FileManager.default.removeItem(at: root.appendingPathComponent(id))
        }
        func download(_ id: String, progress: @escaping @Sendable (Double) -> Void) async throws {
            downloads += 1
            await onDownload?()
            let delivery = deliveries.isEmpty ? .good : deliveries.removeFirst()
            if case .fails(let e) = delivery { throw e }
            let dir = root.appendingPathComponent(id)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for (i, (path, data)) in files.sorted(by: { $0.key < $1.key }).enumerated() {
                if case .partial = delivery, i == files.count - 1 { break }
                var bytes = data
                if case .corrupt = delivery, i == 0 { bytes = Data(repeating: 0x41, count: data.count) }
                let url = dir.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bytes.write(to: url)
            }
            try manifest(Data()).write(to: dir.appendingPathComponent(ModelPacks.manifestName))
            for p in progressSteps { progress(p) }
        }
    }

    private func sha(_ d: Data) -> String { Data(SHA256.hash(data: d)).map { String(format: "%02x", $0) }.joined() }

    private let modelFiles: [String: Data] = [
        "Encoder.mlmodelc/weights/weight.bin": Data("encoder weights".utf8),
        "tokens.txt": Data("a b c".utf8),
    ]

    private func manifestData(id: String? = nil, minAppBuild: Int = 1, files override: [String: Data]? = nil) -> Data {
        let files = (override ?? modelFiles).map { LanguagePack.File(path: $0.key, size: Int64($0.value.count), sha256: sha($0.value)) }
            .sorted { $0.path < $1.path }
        let p = LanguagePack(id: id ?? pack.id, kind: .speech, languages: ["he-IL"], engine: .zipformer, minAppBuild: minAppBuild,
                             sizeOnDisk: files.reduce(0) { $0 + $1.size }, files: files, credit: "test")
        return try! JSONEncoder().encode(p)
    }

    private func store(_ deliveries: [FakeStore.Delivery] = [.good], manifest: Data? = nil) -> FakeStore {
        let m = manifest ?? manifestData()
        return FakeStore(root: root, files: modelFiles, manifest: { _ in m }, deliveries: deliveries)
    }

    private func packs(_ s: FakeStore, appBuild: Int = 11, online: Bool = true, free: Int64? = 10_000_000_000) -> ModelPacks {
        ModelPacks(source: s, appBuild: appBuild, record: VerifiedPackRecord(defaults: defaults),
                   isOnline: { online }, freeBytes: { free })
    }

    // MARK: Request

    func testMissingPackIsNotReadyAndNeverDownloadsByItself() {
        let s = store()
        XCTAssertNil(packs(s).readyFolder(pack))
        XCTAssertEqual(s.downloads, 0, "looking must never start a download")
    }

    func testInstallDownloadsVerifiesAndReturnsTheFolder() async throws {
        let s = store()
        let seen = Box()
        let url = try await packs(s).install(pack) { seen.append($0) }
        XCTAssertEqual(url.lastPathComponent, pack.id)
        XCTAssertEqual(s.downloads, 1)
        XCTAssertEqual(seen.values.last, 1)
        XCTAssertEqual(seen.values, seen.values.sorted(), "progress only moves forward")
        XCTAssertNotNil(packs(s).readyFolder(pack))
    }

    func testAlreadyReadyPackDoesNotDownloadAgain() async throws {
        let s = store()
        try await packs(s).install(pack)
        try await packs(s).install(pack)
        XCTAssertEqual(s.downloads, 1)
    }

    // MARK: No network, cancel, low disk

    func testOfflineWithNoPackSaysOfflineAndDoesNotAsk() async {
        let s = store()
        await XCTAssertThrowsAsync(try await self.packs(s, online: false).install(self.pack)) {
            XCTAssertEqual($0 as? ModelPackError, .offline)
        }
        XCTAssertEqual(s.downloads, 0)
        XCTAssertEqual(ModelPackError.offline.problem, .offline)
    }

    func testOfflineAfterInstallStillCaptions() async throws {
        let s = store()
        try await packs(s).install(pack)
        // Airplane mode: the pack is on the device, so it is ready without any network.
        XCTAssertNotNil(packs(s, online: false).readyFolder(pack))
        let url = try await packs(s, online: false).install(pack)
        XCTAssertEqual(url.lastPathComponent, pack.id)
        XCTAssertEqual(s.downloads, 1)
    }

    func testLowDiskRefusesBeforeDownloading() async {
        let s = store()
        await XCTAssertThrowsAsync(try await self.packs(s, free: 50_000_000).install(self.pack)) { error in
            guard case ModelPackError.lowDisk(let needed, let free)? = error as? ModelPackError else { return XCTFail("\(error)") }
            XCTAssertEqual(free, 50_000_000)
            XCTAssertEqual(needed, 2 * 1000 + ModelPacks.spareBytes)
        }
        XCTAssertEqual(s.downloads, 0)
    }

    func testUnknownFreeSpaceStillTries() async throws {
        let s = store()
        try await packs(s, free: nil).install(pack)
        XCTAssertEqual(s.downloads, 1)
    }

    func testFailedDownloadPassesTheErrorUpAndLeavesNothingReady() async {
        let s = store([.fails(URLError(.networkConnectionLost))])
        await XCTAssertThrowsAsync(try await self.packs(s).install(self.pack)) {
            XCTAssertEqual(($0 as? URLError)?.code, .networkConnectionLost)
        }
        XCTAssertNil(packs(s).readyFolder(pack))
    }

    func testCancelledDownloadThrowsAndLeavesNothingReady() async {
        let s = store()
        s.onDownload = { try? await Task.sleep(nanoseconds: 2_000_000_000) }
        let p = packs(s), pk = pack
        let task = Task { try await p.install(pk) }
        try? await Task.sleep(nanoseconds: 50_000_000)
        task.cancel()
        let result = await task.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
    }

    func testCancelledBeforeAskingNeverDownloads() async {
        let s = store()
        let p = packs(s), pk = pack
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await p.install(pk)
        }
        let result = await task.result
        XCTAssertThrowsError(try result.get())
        XCTAssertEqual(s.downloads, 0)
    }

    // MARK: Verify: corrupt and partial packs

    func testCorruptPackIsDeletedAndAskedForAgain() async throws {
        let s = store([.corrupt, .good])
        let url = try await packs(s).install(pack)
        XCTAssertEqual(url.lastPathComponent, pack.id)
        XCTAssertEqual(s.downloads, 2)
        XCTAssertEqual(s.removals, 1)
    }

    func testPartialPackIsRefusedAndAskedForAgain() async throws {
        let s = store([.partial, .good])
        try await packs(s).install(pack)
        XCTAssertEqual(s.downloads, 2)
    }

    func testCorruptTwiceIsReportedNeverUsed() async {
        let s = store([.corrupt, .corrupt])
        await XCTAssertThrowsAsync(try await self.packs(s).install(self.pack)) { error in
            guard case ModelPackError.corrupt(let problems)? = error as? ModelPackError else { return XCTFail("\(error)") }
            XCTAssertTrue(problems.contains { $0.contains("SHA-256 mismatch") }, "\(problems)")
        }
        XCTAssertEqual(s.downloads, 2, "asks again once, not forever")
        XCTAssertNil(packs(s).readyFolder(pack))
        XCTAssertFalse(s.isLocal(pack.id), "a bad pack doesn't stay on the phone")
    }

    func testFileDamagedAfterVerifyIsCaughtAtNextLook() async throws {
        let s = store()
        let url = try await packs(s).install(pack)
        try Data("tampered!!".utf8).write(to: url.appendingPathComponent("tokens.txt"))
        XCTAssertNil(packs(s).readyFolder(pack), "a changed file changes the fingerprint, so it is hashed again")
    }

    func testVerifiedOncePerVersionNotEveryLaunch() async throws {
        let s = store()
        let url = try await packs(s).install(pack)
        // Same size and same modification time, different bytes: only a full hash would notice. It must not run again.
        let file = url.appendingPathComponent("tokens.txt")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        XCTAssertNotNil(packs(s).readyFolder(pack))   // checked, and remembered with this date
        try Data("x y z".utf8).write(to: file)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        XCTAssertNotNil(packs(s).readyFolder(pack))
    }

    func testMissingManifestIsRefused() async throws {
        let s = store()
        try await packs(s).install(pack)
        try fm.removeItem(at: root.appendingPathComponent(pack.id).appendingPathComponent(ModelPacks.manifestName))
        XCTAssertNil(packs(s).readyFolder(pack))
    }

    func testManifestForAnotherPackIsRefused() async {
        let s = store([.good, .good], manifest: manifestData(id: "speech-other-v1"))
        await XCTAssertThrowsAsync(try await self.packs(s).install(self.pack)) {
            XCTAssertNotNil($0 as? ModelPackError)
        }
    }

    func testPackForANewerAppIsNotUsedAndNotDeleted() async {
        let s = store(manifest: manifestData(minAppBuild: 99))
        await XCTAssertThrowsAsync(try await self.packs(s, appBuild: 11).install(self.pack)) {
            XCTAssertEqual($0 as? ModelPackError, .needsNewerApp(minAppBuild: 99))
        }
        XCTAssertNil(packs(s, appBuild: 11).readyFolder(pack))
        XCTAssertEqual(s.removals, 0)
    }

    func testPackUpdateIsCheckedAgain() async throws {
        let s = store()
        try await packs(s).install(pack)
        // The system swapped in a new version: new manifest and new bytes.
        let newFiles: [String: Data] = ["Encoder.mlmodelc/weights/weight.bin": Data("encoder v2".utf8), "tokens.txt": Data("a b c".utf8)]
        let dir = root.appendingPathComponent(pack.id)
        for (path, data) in newFiles { try data.write(to: dir.appendingPathComponent(path)) }
        try manifestData(files: newFiles).write(to: dir.appendingPathComponent(ModelPacks.manifestName))
        XCTAssertNotNil(packs(s).readyFolder(pack), "a good update passes")
        try Data("broken".utf8).write(to: dir.appendingPathComponent("tokens.txt"))
        XCTAssertNil(packs(s).readyFolder(pack))
    }

    // MARK: Delete

    func testRemoveFreesTheSpaceAndForgetsTheCheck() async throws {
        let s = store()
        try await packs(s).install(pack)
        try await packs(s).remove(pack)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent(pack.id).path))
        XCTAssertNil(packs(s).readyFolder(pack))
        XCTAssertNil(VerifiedPackRecord(defaults: defaults).fingerprint(for: pack.id))
    }

    func testRemovingAPackThatIsNotThereIsFine() async throws {
        let s = store()
        try await packs(s).remove(pack)
        XCTAssertEqual(s.removals, 0)
    }

    // MARK: Catalog

    func testHebrewIsTheFirstPack() {
        XCTAssertEqual(ModelPackID.forLanguage(Locale(identifier: "he-IL")), .hebrew)
        XCTAssertEqual(ModelPackID.forLanguage(Locale(identifier: "he")), .hebrew)
        XCTAssertNil(ModelPackID.forLanguage(Locale(identifier: "ja-JP")), "Apple's engine: no pack")
        XCTAssertNil(ModelPackID.forLanguage(Locale(identifier: "en-US")), "Parakeet is not a pack yet")
        XCTAssertEqual(ModelPackID.hebrew.id, "speech-he-zipformer-pal4-v1")
    }

    func testPackIDsAreUniqueAndCarryAFormatVersion() {
        let ids = ModelPackID.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in ids { XCTAssertNotNil(id.range(of: #"-v\d+$"#, options: .regularExpression), id) }
    }

    func testTheShippedHebrewManifestMatchesTheRepoSha256List() throws {
        // The pack.json the release step packs must list exactly the files in scripts/models/he-zipformer-pal4.sha256.
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sha = try String(contentsOf: repo.appendingPathComponent("scripts/models/he-zipformer-pal4.sha256"), encoding: .utf8)
        let rows = sha.split(separator: "\n").filter { !$0.hasPrefix("#") && !$0.isEmpty }.map { $0.split(separator: " ", omittingEmptySubsequences: true) }
        let json = try Data(contentsOf: repo.appendingPathComponent("scripts/models/packs/speech-he-zipformer-pal4-v1.pack.json"))
        let manifest = try JSONDecoder().decode(LanguagePack.self, from: json)
        XCTAssertEqual(manifest.id, ModelPackID.hebrew.id)
        XCTAssertEqual(manifest.files.map(\.path), rows.map { String($0[2]) })
        XCTAssertEqual(manifest.files.map(\.sha256), rows.map { String($0[0]) })
        XCTAssertEqual(manifest.files.map(\.size), rows.map { Int64($0[1])! })
        XCTAssertEqual(manifest.sizeOnDisk, manifest.files.reduce(0) { $0 + $1.size })
        XCTAssertEqual(manifest.languages, ModelPackID.hebrew.languages)
        XCTAssertLessThanOrEqual(abs(manifest.sizeOnDisk - ModelPackID.hebrew.expectedBytes), 1_000_000)
    }
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Double] = []
    func append(_ v: Double) { lock.withLock { stored.append(v) } }
    var values: [Double] { lock.withLock { stored } }
}

func XCTAssertThrowsAsync<T>(_ expression: @autoclosure () async throws -> T, file: StaticString = #filePath, line: UInt = #line,
                             _ handler: (Error) -> Void = { _ in }) async {
    do {
        _ = try await expression()
        XCTFail("expected an error", file: file, line: line)
    } catch { handler(error) }
}
