import CryptoKit
import XCTest
@testable import CaptionCore

final class LanguagePackTests: XCTestCase {
    private let fm = FileManager.default

    func testCodingRoundtrip() throws {
        let pack = LanguagePack(
            id: "speech-en-parakeet-pal6-v1",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 498000000,
            files: [
                LanguagePack.File(path: "model.mlmodelc/weights/weight.bin", size: 498000000,
                                  sha256: "abcd1234")
            ],
            credit: "Parakeet by NVIDIA"
        )

        let encoded = try JSONEncoder().encode(pack)
        let decoded = try JSONDecoder().decode(LanguagePack.self, from: encoded)
        XCTAssertEqual(pack, decoded)
    }

    func testKindEquality() {
        XCTAssertEqual(LanguagePack.Kind.speech, .speech)
        XCTAssertEqual(LanguagePack.Kind.diarizer, .diarizer)
        XCTAssertEqual(LanguagePack.Kind.translation, .translation)
        XCTAssertNotEqual(LanguagePack.Kind.speech, .diarizer)
    }

    func testVerifySucceedsWithValidPack() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let filePath = tmpDir.appendingPathComponent("model.bin")
        let data = "test content".data(using: .utf8)!
        try data.write(to: filePath)
        let hash = Data(SHA256.hash(data: data)).map { String(format: "%02x", $0) }.joined()

        let pack = LanguagePack(
            id: "test-pack-v1",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: Int64(data.count),
            files: [LanguagePack.File(path: "model.bin", size: Int64(data.count), sha256: hash)],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        XCTAssertEqual(result, .ok)
    }

    func testVerifyFailsWithEmptyManifest() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let pack = LanguagePack(
            id: "empty-pack",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 0,
            files: [],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("empty") || $0.contains("no files") })
    }

    func testVerifyFailsWithDuplicatePaths() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let pack = LanguagePack(
            id: "dup-paths",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 100,
            files: [
                LanguagePack.File(path: "model.bin", size: 50, sha256: "abc"),
                LanguagePack.File(path: "model.bin", size: 50, sha256: "def")
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("Duplicate") })
    }

    func testVerifyFailsWithMissingFile() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let pack = LanguagePack(
            id: "missing-file",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 100,
            files: [
                LanguagePack.File(path: "missing.bin", size: 100, sha256: "abc123")
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("missing.bin") || $0.contains("not found") })
    }

    func testVerifyFailsWithUnexpectedFile() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        try "unexpected".data(using: .utf8)!.write(to: tmpDir.appendingPathComponent("extra.bin"))

        let pack = LanguagePack(
            id: "extra-file",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 0,
            files: [],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("extra.bin") || $0.contains("unexpected") })
    }

    func testVerifyFailsWithSizeMismatch() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let data = "test".data(using: .utf8)!
        try data.write(to: tmpDir.appendingPathComponent("model.bin"))

        let pack = LanguagePack(
            id: "size-mismatch",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 999,
            files: [
                LanguagePack.File(path: "model.bin", size: 999, sha256: "abc")
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("model.bin") && ($0.contains("size") || $0.contains("999")) })
    }

    func testVerifyFailsWithHashMismatch() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let data = "test content".data(using: .utf8)!
        try data.write(to: tmpDir.appendingPathComponent("model.bin"))

        let pack = LanguagePack(
            id: "hash-mismatch",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: Int64(data.count),
            files: [
                LanguagePack.File(path: "model.bin", size: Int64(data.count), sha256: "wronghash123")
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("model.bin") && ($0.contains("sha256") || $0.contains("hash")) })
    }

    func testVerifyProblemsAreSorted() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let pack = LanguagePack(
            id: "multi-error",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 100,
            files: [
                LanguagePack.File(path: "z.bin", size: 50, sha256: "abc"),
                LanguagePack.File(path: "a.bin", size: 50, sha256: "def")
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssertEqual(problems, problems.sorted())
    }

    func testVerifyWithNestedPaths() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let nestedDir = tmpDir.appendingPathComponent("model.mlmodelc/weights")
        try fm.createDirectory(at: nestedDir, withIntermediateDirectories: true)

        let filePath = nestedDir.appendingPathComponent("weight.bin")
        let data = "nested test".data(using: .utf8)!
        try data.write(to: filePath)
        let hash = Data(SHA256.hash(data: data)).map { String(format: "%02x", $0) }.joined()

        let pack = LanguagePack(
            id: "nested-pack",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: Int64(data.count),
            files: [
                LanguagePack.File(path: "model.mlmodelc/weights/weight.bin", size: Int64(data.count), sha256: hash)
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        XCTAssertEqual(result, .ok)
    }

    func testVerifyRejectsPathTraversalWithDotDot() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let pack = LanguagePack(
            id: "path-traversal-test",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 100,
            files: [
                LanguagePack.File(path: "../outside.bin", size: 100, sha256: "abc")
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("path traversal") || $0.contains("..") || $0.contains("rejected") })
    }

    func testVerifyRejectsAbsolutePath() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let pack = LanguagePack(
            id: "absolute-path-test",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: 100,
            files: [
                LanguagePack.File(path: "/etc/passwd", size: 100, sha256: "abc")
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        guard case .failed(let problems) = result else { XCTFail("Expected failed verification"); return }
        XCTAssert(problems.contains { $0.contains("path traversal") || $0.contains("absolute") || $0.contains("rejected") })
    }

    func testVerifyRejectsUnknownEngine() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let jsonData = """
        {
          "id": "test-pack",
          "kind": "speech",
          "languages": ["en-US"],
          "engine": "unknown-engine-xyz",
          "minAppBuild": 7,
          "sizeOnDisk": 100,
          "files": [],
          "credit": "Test"
        }
        """.data(using: .utf8)!

        XCTAssertThrowsError(try JSONDecoder().decode(LanguagePack.self, from: jsonData))
    }

    func testVerifyWithLargeFilesUsesChunkedHashing() throws {
        let tmpDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let filePath = tmpDir.appendingPathComponent("large.bin")
        let chunkSize = 1024 * 1024
        let chunkCount = 10
        var hasher = SHA256()

        let chunk = Data(repeating: 0x42, count: chunkSize)
        for _ in 0..<chunkCount {
            hasher.update(data: chunk)
        }
        let expectedHash = Data(hasher.finalize()).map { String(format: "%02x", $0) }.joined()

        try fm.createFile(atPath: filePath.path, contents: nil)
        let fileHandle = try FileHandle(forWritingTo: filePath)
        for _ in 0..<chunkCount {
            try fileHandle.write(contentsOf: chunk)
        }
        try fileHandle.close()

        let pack = LanguagePack(
            id: "large-file-pack",
            kind: .speech,
            languages: ["en-US"],
            engine: .parakeet,
            minAppBuild: 7,
            sizeOnDisk: Int64(chunkSize * chunkCount),
            files: [
                LanguagePack.File(path: "large.bin", size: Int64(chunkSize * chunkCount), sha256: expectedHash)
            ],
            credit: "Test"
        )

        let result = pack.verify(in: tmpDir)
        XCTAssertEqual(result, .ok)
    }
}

/// #337: the per-runtime builds map (cross-device-backend §3.4) and pack.json sitting in the folder it describes.
final class LanguagePackBuildsTests: XCTestCase {
    private let fm = FileManager.default

    private func folder(_ files: [String: Data]) throws -> URL {
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for (path, data) in files {
            let url = dir.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        return dir
    }

    private func entry(_ path: String, _ data: Data) -> LanguagePack.File {
        .init(path: path, size: Int64(data.count), sha256: Data(SHA256.hash(data: data)).map { String(format: "%02x", $0) }.joined())
    }

    func testOldPackJSONWithoutBuildsStillDecodesAndUsesFiles() throws {
        let json = #"{"id":"p-v1","kind":"speech","languages":["he-IL"],"engine":"zipformer","minAppBuild":1,"sizeOnDisk":1,"files":[{"path":"a","size":1,"sha256":"x"}],"credit":"c"}"#
        let pack = try JSONDecoder().decode(LanguagePack.self, from: Data(json.utf8))
        XCTAssertNil(pack.builds)
        XCTAssertEqual(pack.files(for: .coreml).map(\.path), ["a"])
        XCTAssertEqual(pack.files(for: .onnx).map(\.path), ["a"])
    }

    func testBuildsMapDecodesWithRuntimeKeys() throws {
        let json = #"{"id":"p-v1","kind":"speech","languages":["he-IL"],"engine":"zipformer","minAppBuild":1,"sizeOnDisk":1,"files":[],"credit":"c","builds":{"coreml":[{"path":"m.mlmodelc/w","size":1,"sha256":"x"}],"onnx":[{"path":"m.onnx","size":2,"sha256":"y"}]}}"#
        let pack = try JSONDecoder().decode(LanguagePack.self, from: Data(json.utf8))
        XCTAssertEqual(pack.files(for: .coreml).map(\.path), ["m.mlmodelc/w"])
        XCTAssertEqual(pack.files(for: .onnx).map(\.path), ["m.onnx"])
        XCTAssertEqual(try JSONDecoder().decode(LanguagePack.self, from: JSONEncoder().encode(pack)), pack)
    }

    func testVerifyChecksOnlyTheRuntimesFiles() throws {
        let coreml = Data("core ml".utf8), onnx = Data("onnx".utf8)
        let dir = try folder(["w.bin": coreml])
        defer { try? fm.removeItem(at: dir) }
        let pack = LanguagePack(id: "p-v1", kind: .speech, languages: [], engine: .zipformer, minAppBuild: 1, sizeOnDisk: 0,
                                files: [], credit: "", builds: [.coreml: [entry("w.bin", coreml)], .onnx: [entry("m.onnx", onnx)]])
        XCTAssertEqual(pack.verify(in: dir, runtime: .coreml), .ok)
        XCTAssertNotEqual(pack.verify(in: dir, runtime: .onnx), .ok)
    }

    func testPackJSONAtTheRootIsNotAnUnexpectedFile() throws {
        let data = Data("w".utf8)
        let dir = try folder(["w.bin": data, "pack.json": Data("{}".utf8)])
        defer { try? fm.removeItem(at: dir) }
        let pack = LanguagePack(id: "p-v1", kind: .speech, languages: [], engine: .zipformer, minAppBuild: 1, sizeOnDisk: 1,
                                files: [entry("w.bin", data)], credit: "")
        XCTAssertEqual(pack.verify(in: dir), .ok)
    }

    func testPackJSONDeeperDownIsStillUnexpected() throws {
        let data = Data("w".utf8)
        let dir = try folder(["w.bin": data, "sub/pack.json": Data("{}".utf8)])
        defer { try? fm.removeItem(at: dir) }
        let pack = LanguagePack(id: "p-v1", kind: .speech, languages: [], engine: .zipformer, minAppBuild: 1, sizeOnDisk: 1,
                                files: [entry("w.bin", data)], credit: "")
        XCTAssertEqual(pack.verify(in: dir), .failed(problems: ["Unexpected file in pack: sub/pack.json"]))
    }

    func testDownloadProblemReadsPackErrors() {
        XCTAssertEqual(DownloadProblem.from(ModelPackError.offline), .offline)
        XCTAssertEqual(DownloadProblem.from(ModelPackError.lowDisk(needed: 2, free: 1)), .noSpace)
        XCTAssertEqual(DownloadProblem.from(ModelPackError.corrupt(problems: [])), .failed)
    }
}
