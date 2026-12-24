import AVFoundation
import XCTest
@testable import CaptionCore

/// The real Hindi build (#428), opt-in: the Swift path (front end, Core ML, greedy CTC, words) must write what the
/// scoring path (Python, coremltools, the same Core ML package) wrote for the same clips; and a pack deleted while a
/// session runs must not stop that session, only the next Start.
///
///     CAPTION_FASTCONFORMER=<pack folder> CAPTION_FASTCONFORMER_CASES=<cases.jsonl> \
///       swift test --package-path Packages/CaptionCore --filter FastConformerIntegration
///
/// cases.jsonl: one {"file": "<16 kHz mono wav>", "hypothesis": "<the scoring path's text>"} per line.
final class FastConformerIntegrationTests: XCTestCase {
    private struct Case: Decodable { let file: String; let hypothesis: String }

    private func setup() throws -> (URL, [Case]) {
        let env = ProcessInfo.processInfo.environment
        guard let folder = env["CAPTION_FASTCONFORMER"], let list = env["CAPTION_FASTCONFORMER_CASES"] else {
            throw XCTSkip("CAPTION_FASTCONFORMER and CAPTION_FASTCONFORMER_CASES not set")
        }
        let cases = try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n")
            .map { try JSONDecoder().decode(Case.self, from: Data($0.utf8)) }
        XCTAssertFalse(cases.isEmpty)
        return (URL(fileURLWithPath: folder), cases)
    }

    private func samples(_ path: String) throws -> [Float] {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path), commonFormat: .pcmFormatFloat32, interleaved: false)
        XCTAssertEqual(file.processingFormat.sampleRate, 16_000)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    private func words(_ s: String) -> [String] { s.precomposedStringWithCanonicalMapping.split(separator: " ").map(String.init) }

    private func edits(_ a: [String], _ b: [String]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var next = [i + 1] + [Int](repeating: 0, count: b.count)
            for (j, y) in b.enumerated() { next[j + 1] = min(row[j + 1] + 1, next[j] + 1, row[j] + (x == y ? 0 : 1)) }
            row = next
        }
        return row[b.count]
    }

    func testWholeClipsMatchTheScoringPath() throws {
        let (folder, cases) = try setup()
        let net = try CoreMLFastConformerCTC(folder: folder)
        var errors = 0, total = 0
        for c in cases {
            let got = try FastConformerCTCSearch.transcribe(try samples(c.file), network: net, vocab: net.vocab, windowStart: 0)
            errors += edits(got.map(\.text), words(c.hypothesis)); total += words(c.hypothesis).count
        }
        let rate = Double(errors) / Double(max(total, 1))
        print("fastconformer, whole clips: \(errors) of \(total) words differ from the scoring path (\(rate))")
        XCTAssertLessThanOrEqual(rate, 0.02)
    }

    /// Break it: the pack is deleted (Settings → storage, or the system reclaiming it) while a session runs. The loaded
    /// model keeps captioning to the end of that session; the next Start says the model is missing, so the app asks
    /// for the pack again instead of crashing.
    func testAPackDeletedMidSessionFinishesTheSessionAndTheNextStartSaysMissing() async throws {
        let (folder, cases) = try setup()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("hi-pack-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: folder, to: copy)
        let backend = FastConformerCTCBackend(modelURL: copy)
        try await backend.prepare()
        let stream = try await backend.start()
        let collected = Task { () -> [RecognizedPiece] in
            var out: [RecognizedPiece] = []
            for try await piece in stream { out.append(piece) }
            return out
        }
        let audio = try samples(cases[0].file)
        for (n, start) in stride(from: 0, to: audio.count, by: 1_600).enumerated() {
            if n == 20 { try FileManager.default.removeItem(at: copy) }   // two seconds in
            backend.feed(samples16k: Array(audio[start..<min(start + 1_600, audio.count)]), level: -20)
            try await Task.sleep(for: .seconds(0.1))
        }
        await backend.finish()
        let text = try await collected.value.filter(\.isFinal).flatMap { $0.words.map(\.text) }
        XCTAssertGreaterThan(text.count, words(cases[0].hypothesis).count / 2, "captions carried on after the delete")
        let next = FastConformerCTCBackend(modelURL: copy)
        do { try await next.prepare(); XCTFail("a deleted pack loaded") } catch let e as SpeechModelError {
            if case .modelMissing = e {} else { XCTFail("\(e)") }
        }
    }
}
