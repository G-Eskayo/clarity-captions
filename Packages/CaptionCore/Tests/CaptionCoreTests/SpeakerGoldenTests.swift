import AVFoundation
import CoreML
import CryptoKit
import FluidAudio
import XCTest
@testable import CaptionCore

/// Golden recordings for speaker labels (#361 format, built for #340): real audio in, the speaker segments today's
/// FluidAudio path produced out. Seal's own Sortformer host must reproduce them within the stated tolerance before it
/// replaces FluidAudio, and the Android port must pass the same files later. Format: fixtures/golden/FORMAT.md.
///
/// The model is not in the repo (ADR 0014), so the model test runs where `scripts/fetch-diarizer-models.sh` has run,
/// or with CAPTION_DIARIZER_MODEL=/path/Sortformer_v2.1.mlmodelc; each golden says which model build it was recorded
/// with, and a different build is skipped by name, never compared. To re-record from FluidAudio (until #340 removes it):
///   SEAL_RECORD_SPEAKER_GOLDENS=1 CAPTION_DIARIZER_MODEL=... swift test --filter SpeakerGoldenTests/testRecord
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

    /// Our mel front end is FluidAudio's to the bit on real audio (the model amplifies last-bit differences).
    func testOurMelFrontEndIsFluidAudiosBitForBit() throws {
        let (_, g) = try XCTUnwrap(try SpeakerGolden.all(in: Self.folder).first)
        let audio = Array(try g.samples(in: Self.folder).prefix(16000 * 20))
        let theirs = AudioMelSpectrogram().computeFlatTransposed(audio: audio, paddingMode: .center, expectedFrameCount: nil)
        let ours = SortformerMel().batch(audio)
        XCTAssertEqual(ours.count, theirs.melLength * 128)
        let differ = zip(ours, theirs.mel.prefix(ours.count)).filter { $0 != $1 }.count
        XCTAssertEqual(differ, 0, "\(differ) of \(ours.count) mel values differ from FluidAudio's")
    }

    // MARK: recording from FluidAudio (removed with FluidAudio, #340 step 4)

    func testRecordGoldensFromFluidAudio() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SEAL_RECORD_SPEAKER_GOLDENS"] == "1", "opt-in")
        let build = try SpeakerGolden.modelBuild(at: modelURL)
        for (url, var g) in try SpeakerGolden.all(in: Self.folder, allowUnrecorded: true) {
            let audio = try g.samples(in: Self.folder)
            let segments = try await FluidReference.segments(modelURL, g.input, audio)
            let count = Int((Double(g.input.totalSamples(audio.count)) / 16000 / 0.08).rounded(.up))
            g.expected[build] = SpeakerGolden.Expected(
                recordedWith: "FluidAudio 0.17.5 SortformerDiarizer through LiveDiarizer (main before #340), "
                    + "model \(build)",
                segments: segments, frames: SpeakerGolden.frames(segments, count: count))
            try g.write(to: url)
            print("RECORDED \(url.lastPathComponent) \(build): \(segments.count) segments, "
                  + "speakers \(Set(segments.map { $0[0] }).sorted())")
        }
    }
}

/// The speaker path as it was before #340 (FluidAudio's SortformerDiarizer inside LiveDiarizer), kept here only to
/// record goldens.
enum FluidReference {
    static func segments(_ modelURL: URL, _ input: SpeakerGolden.Input, _ audio: [Float]) async throws -> [[Int]] {
        let config = SortformerConfig.default
        let diarizer = SortformerDiarizer(config: config)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        let model = try await MLModel.load(contentsOf: modelURL, configuration: configuration)
        diarizer.initialize(models: try SortformerModels(config: config, main: model))
        var finalized: [DiarizerSegment] = [], tentative: [DiarizerSegment] = []
        var failure: Error?
        input.schedule(audio) { chunk in
            guard failure == nil else { return }
            do {
                diarizer.addAudio(chunk)
                if let u = try diarizer.process() {
                    finalized += u.finalizedSegments
                    tentative = u.tentativeSegments
                }
            } catch { failure = error }
        }
        if let failure { throw failure }
        return (finalized + tentative).map {
            [$0.speakerIndex, Int((Double($0.startTime) / 0.08).rounded()), Int((Double($0.endTime) / 0.08).rounded())]
        }
    }
}

/// One golden file (fixtures/golden/FORMAT.md). Segments are `[speaker, startFrame, endFrame)` in 0.08 s model frames;
/// `frames` is one hex digit per frame, bit s set when speaker s is talking.
struct SpeakerGolden: Codable {
    static let formatName = "seal-golden-speakers/1"
    static let licencesThatMayLiveHere: Set<String> = ["CC BY 4.0", "CC0 1.0", "public domain", "ours"]

    struct Audio: Codable {
        let file: String, sha256: String, sampleRate: Int, source: String, licence: String, url: String
        enum CodingKeys: String, CodingKey { case file, sha256, sampleRate = "sample_rate", source, licence, url }
    }

    struct Input: Codable {
        let leadingSilenceSeconds: Double, trailingSilenceSeconds: Double, feedSamples: Int, stopAtSeconds: Double?
        enum CodingKeys: String, CodingKey {
            case leadingSilenceSeconds = "leading_silence_s", trailingSilenceSeconds = "trailing_silence_s"
            case feedSamples = "feed_samples", stopAtSeconds = "stop_at_s"
        }

        func totalSamples(_ audio: Int) -> Int {
            let all = Int(leadingSilenceSeconds * 16000) + audio + Int(trailingSilenceSeconds * 16000)
            return stopAtSeconds.map { min(all, Int($0 * 16000)) } ?? all
        }

        /// Silence, the audio, silence; cut at `stop_at_s` (which may fall mid-buffer and mid-chunk); fed in buffers.
        func schedule(_ audio: [Float], _ feed: ([Float]) -> Void) {
            let all = [Float](repeating: 0, count: Int(leadingSilenceSeconds * 16000)) + audio
                + [Float](repeating: 0, count: Int(trailingSilenceSeconds * 16000))
            let end = totalSamples(audio.count)
            var i = 0
            while i < end { feed(Array(all[i..<min(i + feedSamples, end)])); i += feedSamples }
        }
    }

    struct Expected: Codable {
        let recordedWith: String
        let segments: [[Int]]
        let frames: String
        enum CodingKeys: String, CodingKey { case recordedWith = "recorded_with", segments, frames }

        struct Result: CustomStringConvertible {
            let frameAgreement: Double, speakers: Int, expectedSpeakers: Int, passes: Bool
            var description: String {
                String(format: "%.2f%% of frames agree, %d speakers (expected %d)", frameAgreement * 100, speakers,
                       expectedSpeakers)
            }
        }

        func compare(_ got: [[Int]], tolerance: Tolerance) -> Result {
            let mine = SpeakerGolden.frames(got, count: frames.count)
            let same = zip(mine, frames).filter { $0 == $1 }.count
            let agreement = frames.isEmpty ? 0 : Double(same) / Double(frames.count)
            let speakers = Set(got.map { $0[0] }).count, expectedSpeakers = Set(segments.map { $0[0] }).count
            let ok = agreement >= tolerance.minFrameAgreement && (!tolerance.sameSpeakerCount || speakers == expectedSpeakers)
            return Result(frameAgreement: agreement, speakers: speakers, expectedSpeakers: expectedSpeakers, passes: ok)
        }
    }

    struct Tolerance: Codable {
        let minFrameAgreement: Double, sameSpeakerCount: Bool
        enum CodingKeys: String, CodingKey { case minFrameAgreement = "min_frame_agreement", sameSpeakerCount = "same_speaker_count" }
    }

    let format: String
    let name: String
    let about: String
    let audio: Audio
    let input: Input
    let tolerance: Tolerance
    var expected: [String: Expected]

    static func frames(_ segments: [[Int]], count: Int) -> String {
        var mask = [Int](repeating: 0, count: count)
        for s in segments where s.count == 3 {
            for f in max(0, s[1])..<max(max(0, s[1]), min(count, s[2])) { mask[f] |= 1 << s[0] }
        }
        return String(mask.map { Character(String($0, radix: 16)) })
    }

    static func all(in folder: URL, allowUnrecorded: Bool = false) throws -> [(URL, SpeakerGolden)] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path]) }
        return try files.map { url in
            let g = try JSONDecoder().decode(SpeakerGolden.self, from: Data(contentsOf: url))
            if !allowUnrecorded && g.expected.isEmpty { throw CocoaError(.coderValueNotFound, userInfo: [NSFilePathErrorKey: url.path]) }
            return (url, g)
        }
    }

    func write(to url: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try (e.encode(self) + Data("\n".utf8)).write(to: url)
    }

    static func sha256(of url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    /// Which build of the model this is, by its weights' program: `pal6` / `fp16` when known, else a digest prefix.
    static func modelBuild(at url: URL) throws -> String {
        let digest = try sha256(of: url.appendingPathComponent("model1/model.mil"))
        return knownBuilds[digest] ?? "sortformer-\(digest.prefix(12))"
    }

    static let knownBuilds: [String: String] = [
        "42f42882549ba1e3df7b74daee5d53f181c82e1475c551cc46aced242550ce38": "fp16",   // FluidInference v3 fp16 (main)
        "7368851b79ae5e04225e11876642cf1c26b514a771329958a4482259ebd3d33b": "pal6",   // models-sortformer-pal6 (#354)
    ]

    func samples(in folder: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: folder.appendingPathComponent(audio.file))
        guard file.processingFormat.sampleRate == 16000, file.processingFormat.channelCount == 1 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buf)
        return Array(UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength)))
    }
}
