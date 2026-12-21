import XCTest
@testable import CaptionCore

/// Golden recordings for speaker labels (#361 format, built for #340): real audio in, the speaker segments today's
/// FluidAudio path produced out. Seal's own Sortformer host must reproduce them within the stated tolerance before it
/// replaces FluidAudio, and the Android port must pass the same files later. Format: fixtures/golden/FORMAT.md.
///
/// The model is not in the repo (ADR 0014), so the model test runs where `scripts/fetch-diarizer-models.sh` has run,
/// or with CAPTION_DIARIZER_MODEL=/path/Sortformer_v2.1.mlmodelc; each golden says which model build it was recorded
/// with, and a different build is skipped by name, never compared. To re-record: `SpeakersAgainstFluidAudioTests` in Packages/EngineEval.
final class SpeakerGoldenTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let folder = repo.appendingPathComponent("fixtures/golden/speakers")

    private var modelURL: URL {
        ProcessInfo.processInfo.environment["CAPTION_DIARIZER_MODEL"].map { URL(fileURLWithPath: $0) }
            ?? Self.repo.appendingPathComponent("Apps/Spike/Resources/Models/Sortformer_v2.1.mlmodelc")
    }

    // MARK: the files themselves

    func testEveryGoldenHasAudioWithASourceALicenceAndAnExpectedResult() throws {
        let goldens = try SpeakerGolden.all(in: Self.folder)
        XCTAssertGreaterThanOrEqual(goldens.count, 3, "overlap, silence and a stop mid-chunk")
        for (url, g) in goldens {
            let name = url.lastPathComponent
            XCTAssertEqual(g.format, SpeakerGolden.formatName, name)
            XCTAssertFalse(g.audio.source.isEmpty, name)
            XCTAssertTrue(SpeakerGolden.licencesThatMayLiveHere.contains(g.audio.licence), "\(name): \(g.audio.licence)")
            let audio = Self.folder.appendingPathComponent(g.audio.file)
            XCTAssertEqual(try SpeakerGolden.sha256(of: audio), g.audio.sha256, "\(name): audio changed")
            XCTAssertFalse(g.expected.isEmpty, "\(name): nothing expected")
            for (build, e) in g.expected {
                XCTAssertFalse(e.segments.isEmpty, "\(name) \(build): no segments")
                XCTAssertEqual(e.frames, SpeakerGolden.frames(e.segments, count: e.frames.count), "\(name) \(build)")
            }
        }
    }

    func testAMissingOrEmptyGoldenFailsInsteadOfPassing() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        XCTAssertThrowsError(try SpeakerGolden.all(in: tmp), "an empty folder is an error")
        try Data().write(to: tmp.appendingPathComponent("empty.json"))
        XCTAssertThrowsError(try SpeakerGolden.all(in: tmp), "an empty file is an error")
    }

    func testTheComparisonCatchesAChangedSpeakerOrTime() throws {
        let (_, g) = try XCTUnwrap(try SpeakerGolden.all(in: Self.folder).first)
        let (_, e) = try XCTUnwrap(g.expected.first)
        XCTAssertTrue(e.compare(e.segments, tolerance: g.tolerance).passes)
        // A different speaker on one segment of a second or more.
        let i = try XCTUnwrap(e.segments.firstIndex { $0[2] - $0[1] >= 13 })
        var relabeled = e.segments
        relabeled[i][0] = (relabeled[i][0] + 1) % 4
        XCTAssertFalse(e.compare(relabeled, tolerance: g.tolerance).passes, "a changed speaker must fail")
        // Every segment half a second late.
        let late = e.segments.map { [$0[0], $0[1] + 6, $0[2] + 6] }
        XCTAssertFalse(e.compare(late, tolerance: g.tolerance).passes, "a changed time must fail")
        XCTAssertFalse(e.compare([], tolerance: g.tolerance).passes, "no output must fail")
    }

    // MARK: our host against the goldens

    func testOurSortformerHostMatchesFluidAudioOnEveryGolden() async throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: modelURL.path), "run scripts/fetch-diarizer-models.sh")
        let build = try SpeakerGolden.modelBuild(at: modelURL)
        var compared = 0
        for (url, g) in try SpeakerGolden.all(in: Self.folder) {
            guard let e = g.expected[build] else { continue }
            let audio = try g.samples(in: Self.folder)
            for run in 1...2 {   // twice: not flaky
                let got = try await Self.ourHost(modelURL, g.input, audio)
                let r = e.compare(got, tolerance: g.tolerance)
                print(String(format: "SPEAKER-GOLDEN %@ %@ run %d: %.2f%% of frames agree, speakers %d vs %d",
                             url.lastPathComponent, build, run, r.frameAgreement * 100, r.speakers, r.expectedSpeakers))
                XCTAssertTrue(r.passes, "\(url.lastPathComponent) \(build): \(r)")
            }
            compared += 1
        }
        if compared == 0 { throw XCTSkip("no golden was recorded with the model build \(build)") }
    }

    /// The app's path: LiveDiarizer fed at the input's buffer size, drained, then finished.
    static func ourHost(_ model: URL, _ input: SpeakerGolden.Input, _ audio: [Float]) async throws -> [[Int]] {
        let d = LiveDiarizer(modelURL: model)
        try await d.prepare()
        input.schedule(audio) { d.feed($0); d.drain() }
        d.finish()
        if let e = d.lastError { throw e }
        return d.segments.map { [$0.speaker, Int(($0.start / 0.08).rounded()), Int(($0.end / 0.08).rounded())] }
    }
}
