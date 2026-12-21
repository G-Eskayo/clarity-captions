import AVFoundation
import CryptoKit
import XCTest
@testable import CaptionCore

// The golden file formats (fixtures/golden/FORMAT.md). Packages/EngineEval links to this file to record them.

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

/// One golden window (fixtures/golden/FORMAT.md, `seal-golden-window/1`). Tokens are `[id, start frame, end frame)`.
struct WindowGolden: Codable {
    static let formatName = "seal-golden-window/1"
    struct Window: Codable {
        let fromSample: Int, toSample: Int, alphabetOf: String?
        enum CodingKeys: String, CodingKey { case fromSample = "from_sample", toSample = "to_sample", alphabetOf = "alphabet_of" }
    }
    struct Tolerance: Codable {
        let minTokenAgreement: Double, maxFrameShift: Int
        enum CodingKeys: String, CodingKey { case minTokenAgreement = "min_token_agreement", maxFrameShift = "max_frame_shift" }
    }
    struct Expected: Codable {
        let recordedWith: String, tokens: [[Int]], text: String
        enum CodingKeys: String, CodingKey { case recordedWith = "recorded_with", tokens, text }

        /// The share of tokens in the same order and place (longest common run of matches) against the longer list.
        func matches(_ got: [[Int]], _ t: Tolerance) -> Bool {
            var row = [Int](repeating: 0, count: tokens.count + 1)
            for g in got {
                var diagonal = 0
                for (j, e) in tokens.enumerated() {
                    let up = row[j + 1]
                    let same = g[0] == e[0] && abs(g[1] - e[1]) <= t.maxFrameShift && abs(g[2] - e[2]) <= t.maxFrameShift
                    row[j + 1] = same ? diagonal + 1 : max(up, row[j])
                    diagonal = up
                }
            }
            return Double(row.last!) >= t.minTokenAgreement * Double(max(got.count, tokens.count, 1))
        }
    }
    let format: String, name: String, about: String
    let audio: SpeakerGolden.Audio
    let window: Window
    let tolerance: Tolerance
    var expected: [String: Expected]

    static func tokens(_ spans: [ParakeetWords.Span], ids: [Int]) -> [[Int]] {
        zip(ids, spans).map { [$0, Int(($1.start / 0.08).rounded()), Int(($1.end / 0.08).rounded())] }
    }

    static func all(in folder: URL) throws -> [(URL, WindowGolden)] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path]) }
        return try files.map { ($0, try JSONDecoder().decode(WindowGolden.self, from: Data(contentsOf: $0))) }
    }

    func samples(in folder: URL) throws -> [Float] {
        Array(try ParakeetGoldenAudio.samples(folder.appendingPathComponent(audio.file))[window.fromSample..<window.toSample])
    }
}

enum ParakeetGoldenAudio {
    static func samples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        XCTAssertEqual(file.processingFormat.sampleRate, 16_000, url.lastPathComponent)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }
}
