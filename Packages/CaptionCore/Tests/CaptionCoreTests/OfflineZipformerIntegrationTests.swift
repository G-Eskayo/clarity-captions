import AVFoundation
import XCTest
@testable import CaptionCore

/// The real offline builds (#368), opt-in: the Swift path must write what the scoring path (Python, coremltools,
/// the same Core ML files) wrote for the same clips, and the live path must stay close to it.
///
///     CAPTION_OFFLINE_ZIPFORMER=<pack folder> CAPTION_OFFLINE_ZIPFORMER_CASES=<cases.jsonl> \
///       swift test --package-path Packages/CaptionCore --filter OfflineZipformerIntegration
///
/// cases.jsonl: one {"file": "<16 kHz mono wav>", "hypothesis": "<the scoring path's text>"} per line.
final class OfflineZipformerIntegrationTests: XCTestCase {
    private struct Case: Decodable { let file: String; let hypothesis: String }

    private func setup() throws -> (CoreMLOfflineZipformer, [Case]) {
        let env = ProcessInfo.processInfo.environment
        guard let folder = env["CAPTION_OFFLINE_ZIPFORMER"], let list = env["CAPTION_OFFLINE_ZIPFORMER_CASES"] else {
            throw XCTSkip("CAPTION_OFFLINE_ZIPFORMER and CAPTION_OFFLINE_ZIPFORMER_CASES not set")
        }
        let net = try CoreMLOfflineZipformer(folder: URL(fileURLWithPath: folder))
        let cases = try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n")
            .map { try JSONDecoder().decode(Case.self, from: Data($0.utf8)) }
        XCTAssertFalse(cases.isEmpty)
        return (net, cases)
    }

    private func samples(_ path: String) throws -> [Float] {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path), commonFormat: .pcmFormatFloat32, interleaved: false)
        XCTAssertEqual(file.processingFormat.sampleRate, 16_000)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    /// Characters, spaces dropped: the scoring path joins pieces with spaces, and CJK text has none.
    private func chars(_ s: String) -> [Character] { s.filter { !$0.isWhitespace } .map { $0 } }

    private func edits(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var next = [i + 1] + [Int](repeating: 0, count: b.count)
            for (j, y) in b.enumerated() { next[j + 1] = min(row[j + 1] + 1, next[j] + 1, row[j] + (x == y ? 0 : 1)) }
            row = next
        }
        return row[b.count]
    }

    func testWholeClipsMatchTheScoringPath() throws {
        let (net, cases) = try setup()
        var errors = 0, total = 0
        for c in cases {
            let words = try OfflineZipformerSearch.transcribe(try samples(c.file), network: net, table: net.tokens, windowStart: 0)
            let got = chars(words.map(\.text).joined()), want = chars(c.hypothesis)
            errors += edits(got, want); total += want.count
        }
        let rate = Double(errors) / Double(max(total, 1))
        print("offline zipformer, whole clips: \(errors) of \(total) characters differ from the scoring path (\(rate))")
        XCTAssertLessThanOrEqual(rate, 0.01)
    }

    func testTheLivePathStaysCloseToTheWholeClip() async throws {
        let (net, cases) = try setup()
        var errors = 0, total = 0
        for c in cases.prefix(5) {
            let audio = try samples(c.file)
            let backend = OfflineZipformerBackend(network: net, table: net.tokens)
            let stream = try await backend.start()
            let collected = Task { () -> [RecognizedPiece] in
                var out: [RecognizedPiece] = []
                for try await piece in stream { out.append(piece) }
                return out
            }
            for start in stride(from: 0, to: audio.count, by: 1_600) {
                backend.feed(samples16k: Array(audio[start..<min(start + 1_600, audio.count)]), level: -20)
                try await Task.sleep(for: .seconds(0.1))
            }
            await backend.finish()
            let text = try await collected.value.filter(\.isFinal).flatMap { $0.words.map(\.text) }.joined()
            errors += edits(chars(text), chars(c.hypothesis)); total += chars(c.hypothesis).count
        }
        let rate = Double(errors) / Double(max(total, 1))
        print("offline zipformer, live path: \(errors) of \(total) characters differ from the whole clip (\(rate))")
        XCTAssertLessThanOrEqual(rate, 0.15)
    }
}
