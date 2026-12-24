#if DEBUG
import CaptionCore
import CryptoKit
import Foundation

/// `-ClarityDemoPack hold|done|offline|lowdisk|mobile|corrupt` (#337): a pretend Apple pack store for the simulator, which can't
/// reach Apple's pack servers. It runs the real ModelPacks path (progress, sha256 check, delete) on a copy of the
/// models the Debug build carries, kept in Caches/DemoPacks. `hold` stops at 42% for a still screenshot; `done`
/// finishes in about four seconds; `offline` has no network; `lowdisk` is a full phone; `mobile` is on mobile data (#387); `corrupt` delivers a damaged pack once, then a good one.
/// With `-ClarityDemoPackChoose he-IL`, launch picks that caption language, as a tap in the list would.
final class DemoPackSource: ModelPackSource, @unchecked Sendable {
    let mode: String
    private let root: URL
    private let lock = NSLock()
    private var deliveries = 0

    init(mode: String) {
        self.mode = mode
        root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("DemoPacks")
        // Every demo launch starts without the pack, so the download is what's on screen.
        try? FileManager.default.removeItem(at: root)
    }

    func isLocal(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(id).appendingPathComponent(ModelPacks.manifestName).path)
    }

    func folder(_ id: String) throws -> URL { root.appendingPathComponent(id) }

    func remove(_ id: String) async throws { try FileManager.default.removeItem(at: root.appendingPathComponent(id)) }

    func download(_ id: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        if mode == "offline" { throw URLError(.notConnectedToInternet) }
        if mode == "lowdisk" { throw ModelPackError.lowDisk(needed: 2, free: 1) }
        let pack = ModelPackID.all.first { $0.id == id }
        if mode == "mobile" { throw ModelPackError.mobileData(bytes: pack?.expectedBytes ?? 0) }
        for step in 1...20 {
            let p = Double(step) / 20
            if mode == "hold" && p > 0.42 {
                progress(0.42)
                try await Task.sleep(for: .seconds(3600))
            }
            progress(p)
            try await Task.sleep(for: .milliseconds(200))
        }
        let name = pack == .parakeet ? "ParakeetUltra" : pack == .speakerLabels ? "Sortformer_v2.1.mlmodelc" : pack == .greek ? "ParakeetGreek"
            : pack == .hindi ? "HindiIndicConformer" : pack == .mandarin ? "MandarinXASR" : "HebrewZipformer"
        guard let model = Bundle.main.url(forResource: name, withExtension: nil) else {
            throw URLError(.fileDoesNotExist)
        }
        let dest = root.appendingPathComponent(id)
        let fm = FileManager.default
        try? fm.removeItem(at: dest)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.copyItem(at: model, to: dest)
        try Self.writeManifest(id: id, in: dest)
        let first = lock.withLock { deliveries += 1; return deliveries == 1 }
        if mode == "corrupt" && first, let file = try fm.contentsOfDirectory(at: dest, includingPropertiesForKeys: nil)
            .first(where: { !$0.hasDirectoryPath && $0.lastPathComponent != ModelPacks.manifestName }) {
            try Data("damaged".utf8).write(to: file)
        }
    }

    /// The same pack.json the release step writes (scripts/models/package-pack.sh), from the files themselves.
    private static func writeManifest(id: String, in folder: URL) throws {
        let fm = FileManager.default
        var files: [LanguagePack.File] = []
        let base = folder.resolvingSymlinksInPath().path + "/"
        for case let url as URL in fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])! {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let data = try Data(contentsOf: url)
            let rel = String(url.resolvingSymlinksInPath().path.dropFirst(base.count))
            let hash = Data(SHA256.hash(data: data)).map { String(format: "%02x", $0) }.joined()
            files.append(.init(path: rel, size: Int64(data.count), sha256: hash))
        }
        files.sort { $0.path < $1.path }
        let pack = LanguagePack(id: id, kind: .speech, languages: ["he-IL"], engine: .zipformer, minAppBuild: 1,
                                sizeOnDisk: files.reduce(0) { $0 + $1.size }, files: files, credit: "demo")
        try JSONEncoder().encode(pack).write(to: folder.appendingPathComponent(ModelPacks.manifestName))
    }
}
#endif
