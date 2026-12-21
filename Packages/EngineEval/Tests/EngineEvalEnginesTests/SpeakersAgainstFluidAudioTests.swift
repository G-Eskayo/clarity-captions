import AVFoundation
import CoreML
import FluidAudio
import XCTest
@testable import CaptionCore

/// Our speaker host against FluidAudio's (#340 step 1), and the way to record the speaker goldens again:
///   SEAL_RECORD_SPEAKER_GOLDENS=1 [CAPTION_DIARIZER_MODEL=...] swift test --filter SpeakersAgainstFluidAudio
final class SpeakersAgainstFluidAudioTests: XCTestCase {
    static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let folder = repo.appendingPathComponent("fixtures/golden/speakers")
    private var modelURL: URL {
        ProcessInfo.processInfo.environment["CAPTION_DIARIZER_MODEL"].map { URL(fileURLWithPath: $0) }
            ?? Self.repo.appendingPathComponent("Apps/Spike/Resources/Models/Sortformer_v2.1.mlmodelc")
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

    // MARK: recording from FluidAudio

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
