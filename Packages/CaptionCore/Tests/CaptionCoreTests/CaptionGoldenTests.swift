import AVFoundation
import CryptoKit
import XCTest
@testable import CaptionCore

/// Golden recordings for caption engines (#361): real audio in, the words the engine produced out. Seal's own
/// Zipformer and Parakeet engines must reproduce them within the stated tolerance. Format: fixtures/golden/FORMAT.md.
///
/// The models are not in the repo (ADR 0014), so the model tests run where `scripts/fetch-asr-models.sh` has run,
/// or with CAPTION_ZIPFORMER_MODEL=/path/zipformer and CAPTION_PARAKEET_MODEL=/path/parakeet; each golden says
/// which engine and model build it was recorded with, and a different build is skipped by name, never compared.
///
/// To set up and record the golden fixtures (one-time setup):
/// 1. Generate WAV audio files:
///    ./scripts/generate-caption-goldens-audio.sh
/// 2. Fetch caption models:
///    SEAL_ASR_MODEL=hebrew ./scripts/fetch-asr-models.sh
/// 3. Record golden results:
///    SEAL_RECORD_CAPTION_GOLDENS=1 cd Packages/CaptionCore && swift test --filter CaptionGoldenTests/testRecord
final class CaptionGoldenTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let folder = repo.appendingPathComponent("fixtures/golden/captions")

    private var zipformerModelURL: URL {
        ProcessInfo.processInfo.environment["CAPTION_ZIPFORMER_MODEL"].map { URL(fileURLWithPath: $0) }
            ?? Self.repo.appendingPathComponent("Apps/Spike/Resources/Models/Zipformer")
    }

    private var parakeetModelURL: URL {
        ProcessInfo.processInfo.environment["CAPTION_PARAKEET_MODEL"].map { URL(fileURLWithPath: $0) }
            ?? Self.repo.appendingPathComponent("Apps/Spike/Resources/Models/Parakeet")
    }

    // MARK: the files themselves

    func testEveryGoldenHasAudioWithASourceALicenceAndAnExpectedResult() throws {
        do {
            try CaptionGoldenFixtures.ensureFixturesExist()
        } catch {
            print("WARNING: Could not generate caption fixtures: \(error)")
            throw XCTSkip("Caption fixtures unavailable: \(error)")
        }
        let goldens = try CaptionGolden.all(in: Self.folder, allowUnrecorded: true)
        XCTAssertGreaterThanOrEqual(goldens.count, 2, "at least speech and settle/cancel tests")
        for (url, g) in goldens {
            let name = url.lastPathComponent
            XCTAssertEqual(g.format, CaptionGolden.formatName, name)
            XCTAssertFalse(g.audio.source.isEmpty, name)
            XCTAssertTrue(CaptionGolden.licencesThatMayLiveHere.contains(g.audio.licence), "\(name): \(g.audio.licence)")
            let audio = Self.folder.appendingPathComponent(g.audio.file)
            XCTAssertTrue(FileManager.default.fileExists(atPath: audio.path), "\(name): audio file missing")
            XCTAssertEqual(try CaptionGolden.sha256(of: audio), g.audio.sha256, "\(name): audio changed")
            for (build, e) in g.expected {
                XCTAssertFalse(e.pieces.isEmpty, "\(name) \(build): no pieces")
            }
        }
    }

    func testAMissingOrEmptyGoldenFailsInsteadOfPassing() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        XCTAssertThrowsError(try CaptionGolden.all(in: tmp), "an empty folder is an error")
        try Data().write(to: tmp.appendingPathComponent("empty.json"))
        XCTAssertThrowsError(try CaptionGolden.all(in: tmp), "an empty file is an error")
    }

    func testTheComparisonCatchesAChangedWord() throws {
        try CaptionGoldenFixtures.ensureFixturesExist()
        let goldens = try CaptionGolden.all(in: Self.folder, allowUnrecorded: true)
        let (_, g) = try XCTUnwrap(goldens.first)
        try XCTSkipUnless(!g.expected.isEmpty, "run the recording test first to populate expected data")
        let (_, e) = try XCTUnwrap(g.expected.first)
        let r = e.compare(e.pieces, tolerance: g.tolerance)
        XCTAssertTrue(r.passes, "comparing expected against itself should pass")
        // A changed word on one piece.
        var changed = e.pieces
        if !changed.isEmpty {
            let first = changed[0]
            changed[0] = CaptionGolden.Piece(text: "WRONG-TEXT", isFinal: first.isFinal, start: first.start, end: first.end)
            let r = e.compare(changed, tolerance: g.tolerance)
            XCTAssertFalse(r.passes, "a changed word must fail")
        }
    }

    // MARK: our engines against the goldens

    func testOurZipformerHostMatchesEveryGoldenWhereRecorded() async throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: zipformerModelURL.path), "run SEAL_ASR_MODEL=hebrew scripts/fetch-asr-models.sh")
        let build = try CaptionGolden.engineBuild(engine: "zipformer", modelURL: zipformerModelURL)
        var compared = 0
        for (url, g) in try CaptionGolden.all(in: Self.folder) where g.name.contains("zipformer") {
            guard let e = g.expected[build] else { continue }
            let audio = try g.samples(in: Self.folder)
            for run in 1...2 {
                let got = try await Self.ourZipformerHost(zipformerModelURL, g.input, audio)
                let r = e.compare(got, tolerance: g.tolerance)
                print(String(format: "CAPTION-GOLDEN %@ %@ run %d: %.2f%% accuracy",
                             url.lastPathComponent, build, run, r.accuracy * 100))
                XCTAssertTrue(r.passes, "\(url.lastPathComponent) \(build): \(r)")
            }
            compared += 1
        }
        if compared == 0 { throw XCTSkip("no Zipformer golden was recorded with the model build \(build)") }
    }

    func testOurParakeetHostMatchesEveryGoldenWhereRecorded() async throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: parakeetModelURL.path), "Parakeet model missing")
        let build = try CaptionGolden.engineBuild(engine: "parakeet", modelURL: parakeetModelURL)
        var compared = 0
        for (url, g) in try CaptionGolden.all(in: Self.folder) where g.name.contains("parakeet") {
            guard let e = g.expected[build] else { continue }
            let audio = try g.samples(in: Self.folder)
            for run in 1...2 {
                let got = try await Self.ourParakeetHost(parakeetModelURL, g.input, audio)
                let r = e.compare(got, tolerance: g.tolerance)
                print(String(format: "CAPTION-GOLDEN %@ %@ run %d: %.2f%% accuracy",
                             url.lastPathComponent, build, run, r.accuracy * 100))
                XCTAssertTrue(r.passes, "\(url.lastPathComponent) \(build): \(r)")
            }
            compared += 1
        }
        if compared == 0 { throw XCTSkip("no Parakeet golden was recorded with the model build \(build)") }
    }

    /// Our Zipformer host: ZipformerBackend fed at the input's buffer size with settle/cancel at scheduled times.
    static func ourZipformerHost(_ model: URL, _ input: CaptionGolden.Input, _ audio: [Float]) async throws -> [CaptionGolden.Piece] {
        let backend = ZipformerBackend(modelURL: model)
        try await backend.prepare()
        let stream = try await backend.start()
        var pieces: [CaptionGolden.Piece] = []
        var cancelled = false
        input.schedule(audio,
            { samples in
                backend.feed(samples16k: samples, level: AudioLevel.rmsDBFS(samples))
            },
            {
                backend.settle()
            },
            {
                Task { await backend.cancel() }
                cancelled = true
            }
        )

        if !cancelled { await backend.finish() }

        for try await piece in stream {
            pieces.append(CaptionGolden.Piece(text: piece.text, isFinal: piece.isFinal,
                                              start: piece.start ?? 0, end: piece.end))
        }
        return pieces
    }

    /// Our Parakeet host: ParakeetBackend fed at the input's buffer size with settle/cancel at scheduled times.
    static func ourParakeetHost(_ model: URL, _ input: CaptionGolden.Input, _ audio: [Float]) async throws -> [CaptionGolden.Piece] {
        let backend = ParakeetBackend(modelURL: model)
        try await backend.prepare()
        let stream = try await backend.start()
        var pieces: [CaptionGolden.Piece] = []
        var cancelled = false
        input.schedule(audio,
            { samples in
                backend.feed(samples16k: samples, level: AudioLevel.rmsDBFS(samples))
            },
            {
                backend.settle()
            },
            {
                Task { await backend.cancel() }
                cancelled = true
            }
        )

        if !cancelled { await backend.finish() }

        for try await piece in stream {
            pieces.append(CaptionGolden.Piece(text: piece.text, isFinal: piece.isFinal,
                                              start: piece.start ?? 0, end: piece.end))
        }
        return pieces
    }

    // MARK: recording from our engines (opt-in test)

    func testRecordCaptionGoldensFromOurEngines() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SEAL_RECORD_CAPTION_GOLDENS"] == "1", "opt-in")

        for (url, var g) in try CaptionGolden.all(in: Self.folder, allowUnrecorded: true) {
            let audio = try g.samples(in: Self.folder)

            if g.name.contains("zipformer"), FileManager.default.fileExists(atPath: zipformerModelURL.path) {
                let build = try CaptionGolden.engineBuild(engine: "zipformer", modelURL: zipformerModelURL)
                let pieces = try await Self.ourZipformerHost(zipformerModelURL, g.input, audio)
                g.expected[build] = CaptionGolden.Expected(
                    recordedWith: "ZipformerBackend (main), model \(build)",
                    pieces: pieces
                )
                try g.write(to: url)
                print("RECORDED \(url.lastPathComponent) \(build): \(pieces.count) pieces, "
                      + "\(pieces.filter(\.isFinal).count) final")
            }

            if g.name.contains("parakeet"), FileManager.default.fileExists(atPath: parakeetModelURL.path) {
                let build = try CaptionGolden.engineBuild(engine: "parakeet", modelURL: parakeetModelURL)
                let pieces = try await Self.ourParakeetHost(parakeetModelURL, g.input, audio)
                g.expected[build] = CaptionGolden.Expected(
                    recordedWith: "ParakeetBackend (main), model \(build)",
                    pieces: pieces
                )
                try g.write(to: url)
                print("RECORDED \(url.lastPathComponent) \(build): \(pieces.count) pieces, "
                      + "\(pieces.filter(\.isFinal).count) final")
            }
        }
    }
}
