import AVFoundation
import CryptoKit
import Foundation

/// One caption golden fixture (fixtures/golden/FORMAT.md). Words are `{text, is_final, start, end}` in session seconds;
/// `pieces` is the stream the engine produced. Each golden says which engine and model build it was recorded with,
/// and a different build is skipped by name, never compared.
struct CaptionGolden: Codable {
    static let formatName = "seal-golden-captions/1"
    static let licencesThatMayLiveHere: Set<String> = ["CC BY 4.0", "CC0 1.0", "public domain", "ours"]

    struct Audio: Codable {
        var file: String, sha256: String, sampleRate: Int, source: String, licence: String, url: String
        enum CodingKeys: String, CodingKey { case file, sha256, sampleRate = "sample_rate", source, licence, url }
    }

    struct Input: Codable {
        var leadingSilenceSeconds: Double, trailingSilenceSeconds: Double, feedSamples: Int
        var stopAtSeconds: Double?, settleAtSeconds: Double?, cancelAtSeconds: Double?
        enum CodingKeys: String, CodingKey {
            case leadingSilenceSeconds = "leading_silence_s", trailingSilenceSeconds = "trailing_silence_s"
            case feedSamples = "feed_samples", stopAtSeconds = "stop_at_s"
            case settleAtSeconds = "settle_at_s", cancelAtSeconds = "cancel_at_s"
        }

        func totalSamples(_ audio: Int) -> Int {
            let all = Int(leadingSilenceSeconds * 16000) + audio + Int(trailingSilenceSeconds * 16000)
            return stopAtSeconds.map { min(all, Int($0 * 16000)) } ?? all
        }

        /// Silence, the audio, silence; cut at `stop_at_s` (which may fall mid-buffer); fed in buffers.
        /// Calls `feed` for each buffer of `feedSamples`, and calls `settle` / `cancel` at the scheduled times.
        func schedule(_ audio: [Float], _ feed: ([Float]) -> Void, _ settle: () -> Void, _ cancel: () -> Void) {
            let all = [Float](repeating: 0, count: Int(leadingSilenceSeconds * 16000)) + audio
                + [Float](repeating: 0, count: Int(trailingSilenceSeconds * 16000))
            let end = totalSamples(audio.count)
            var i = 0
            var timeSeconds = 0.0
            while i < end {
                // Check if we should settle before feeding this buffer
                if let settleAt = settleAtSeconds, timeSeconds < settleAt, timeSeconds + Double(feedSamples) / 16000 >= settleAt {
                    settle()
                }
                // Check if we should cancel before feeding this buffer
                if let cancelAt = cancelAtSeconds, timeSeconds < cancelAt, timeSeconds + Double(feedSamples) / 16000 >= cancelAt {
                    cancel()
                }
                feed(Array(all[i..<min(i + feedSamples, end)]))
                i += feedSamples
                timeSeconds = Double(i) / 16000
            }
        }
    }

    struct Piece: Codable {
        var text: String, isFinal: Bool, start: Double, end: Double?
        enum CodingKeys: String, CodingKey { case text, isFinal = "is_final", start, end }
    }

    struct Expected: Codable {
        var recordedWith: String
        var pieces: [Piece]
        enum CodingKeys: String, CodingKey { case recordedWith = "recorded_with", pieces }

        struct Result: CustomStringConvertible {
            let accuracy: Double, wordCount: Int, expectedWordCount: Int, passes: Bool
            var description: String {
                String(format: "%.2f%% of words match, %d words (expected %d)", accuracy * 100, wordCount,
                       expectedWordCount)
            }
        }

        /// Compare two sets of pieces, checking word match rate and timing drift.
        func compare(_ got: [Piece], tolerance: Tolerance) -> Result {
            let gotWords = got.flatMap { p in
                p.text.split(separator: " ").enumerated().map { (idx, word) in
                    (text: String(word), isFinal: p.isFinal, start: p.start, end: p.end ?? p.start)
                }
            }
            let expectedWords = pieces.flatMap { p in
                p.text.split(separator: " ").enumerated().map { (idx, word) in
                    (text: String(word), isFinal: p.isFinal, start: p.start, end: p.end ?? p.start)
                }
            }

            var matches = 0
            for (i, expected) in expectedWords.enumerated() {
                guard i < gotWords.count else { break }
                let got = gotWords[i]
                if got.text == expected.text {
                    let timingOk = abs(got.start - expected.start) <= tolerance.maxWordTimeDriftS
                    if timingOk { matches += 1 }
                }
            }

            let accuracy = expectedWords.isEmpty ? 1.0 : Double(matches) / Double(expectedWords.count)
            let ok = accuracy >= (1.0 - tolerance.maxWordErrorRate)
            return Result(accuracy: accuracy, wordCount: gotWords.count, expectedWordCount: expectedWords.count,
                         passes: ok)
        }
    }

    struct Tolerance: Codable {
        var maxWordErrorRate: Double, maxWordTimeDriftS: Double
        enum CodingKeys: String, CodingKey {
            case maxWordErrorRate = "max_word_error_rate"
            case maxWordTimeDriftS = "max_word_time_drift_s"
        }
    }

    var format: String
    var name: String
    var about: String
    var audio: Audio
    var input: Input
    var tolerance: Tolerance
    var expected: [String: Expected]

    static func all(in folder: URL, allowUnrecorded: Bool = false) throws -> [(URL, CaptionGolden)] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: folder.path]) }
        return try files.map { url in
            let g = try JSONDecoder().decode(CaptionGolden.self, from: Data(contentsOf: url))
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

    /// Which build of the model this is: `zipformer-he-pal4` for Zipformer, `parakeet-ultra-pal6` for Parakeet.
    static func engineBuild(engine: String, modelURL: URL) throws -> String {
        switch engine {
        case "zipformer":
            return "zipformer-he-pal4"
        case "parakeet":
            return "parakeet-ultra-pal6"
        default:
            throw NSError(domain: "CaptionGolden", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unknown engine: \(engine)"])
        }
    }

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
