import FluidAudio
import XCTest
@testable import CaptionCore

/// The same audio through FluidAudio's AsrManager and through our host (#340 step 2), token by token. Opt-in and local:
///   SEAL_COMPARE_AUDIO=/folder/of/wavs [SEAL_COMPARE_COUNT=200] swift test --filter ParakeetAgainstFluidAudio
/// `SEAL_COMPARE_AUDIO` may list several folders separated by `:`, each written `code=/path` to keep to that language's
/// alphabet. The app's own check is `ParakeetGoldenTests`, recorded from here.
final class ParakeetAgainstFluidAudioTests: XCTestCase {
    static let folder = SpeakersAgainstFluidAudioTests.repo.appendingPathComponent("Apps/Spike/Resources/Models/ParakeetUltra")

    static let goldens = SpeakersAgainstFluidAudioTests.repo.appendingPathComponent("fixtures/golden/captions")

    func testSameTokensTimesAndConfidences() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let list = env["SEAL_COMPARE_AUDIO"] else { throw XCTSkip("opt-in") }
        let each = Int(env["SEAL_COMPARE_COUNT"] ?? "") ?? 40
        let manager = AsrManager(config: .default)
        try await manager.loadModels(try AsrModels.loadLocal(from: Self.folder, version: .ultra))
        let host = try ParakeetHost(folder: Self.folder)
        var windows = 0, same = 0, tokens = 0, empty = 0, ours = 0.0, theirs = 0.0, worst: Float = 0
        var random = SystemRandomNumberGeneratorSeeded(seed: 340)
        for entry in list.split(separator: ":") {
            let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
            let code = parts.count == 2 ? parts[0] : nil
            let files = (FileManager.default.enumerator(at: URL(fileURLWithPath: parts.last!), includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "wav" } ?? []).sorted { $0.path < $1.path }
            XCTAssertFalse(files.isEmpty, "no audio in \(entry)")
            let stride = max(1, files.count / each)
            var differ = 0, n = 0
            for i in Swift.stride(from: 0, to: files.count, by: stride) {
                let all = try ParakeetGoldenAudio.samples(files[i])
                // The app's windows open and close anywhere, mid-word included.
                let length = min(all.count, Int.random(in: 4_800...232_000, using: &random))
                let start = Int.random(in: 0...(all.count - length), using: &random)
                var audio = Array(all[start..<(start + length)])
                if audio.count < 4_800 { audio += [Float](repeating: 0, count: 4_800 - audio.count) }
                let clock = ContinuousClock()
                var got: [ParakeetToken] = [], want: [TokenTiming] = []
                let a = try await clock.measure { got = try await host.tokens(audio, alphabet: code.flatMap(ParakeetAlphabet.init)) }
                let b = try await clock.measure {
                    var state = TdtDecoderState.make(decoderLayers: AsrModelVersion.ultra.decoderLayers)
                    want = try await manager.transcribe(audio, decoderState: &state, language: code.flatMap(Language.init)).tokenTimings ?? []
                }
                if n > 0 { ours += a / .milliseconds(1); theirs += b / .milliseconds(1) }
                let spans = ParakeetWords.spans(got, vocabulary: host.vocabulary)
                let words = ParakeetWords.words(from: got, vocabulary: host.vocabulary, windowStart: 0)
                let theirWords = buildWordTimings(from: want).map { TimedWord(text: GreekFinalSigma.restore($0.word), start: $0.startTime, end: $0.endTime) }
                let match = words == theirWords && got.map(\.id) == want.map(\.tokenId) && spans.map(\.start) == want.map(\.startTime) && spans.map(\.end) == want.map(\.endTime)
                worst = max(worst, zip(got, want).map { abs($0.probability - $1.confidence) }.max() ?? 0)
                if !match { differ += 1; print("DIFFER \(files[i].lastPathComponent) [\(start)+\(length)] ours \(got.map(\.id)) theirs \(want.map(\.tokenId))") }
                n += 1; windows += 1; same += match ? 1 : 0; tokens += want.count; empty += want.isEmpty ? 1 : 0
            }
            print("COMPARE \(entry.split(separator: "/").suffix(3).joined(separator: "/")): \(n - differ) of \(n) the same")
        }
        print(String(format: "COMPARE total: %d of %d windows the same, %d tokens, %d empty, largest confidence gap %.6f, ours %.1f ms, FluidAudio %.1f ms",
                     same, windows, tokens, empty, worst, ours / Double(windows), theirs / Double(windows)))
        XCTAssertEqual(same, windows)
        XCTAssertGreaterThan(tokens, 0)
    }

    /// Writes what FluidAudio gives into the golden windows: SEAL_RECORD_WINDOW_GOLDENS=1.
    func testRecordGoldens() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SEAL_RECORD_WINDOW_GOLDENS"] == "1", "opt-in")
        let manager = AsrManager(config: .default)
        try await manager.loadModels(try AsrModels.loadLocal(from: Self.folder, version: .ultra))
        for (url, var g) in try WindowGolden.all(in: Self.goldens) {
            var state = TdtDecoderState.make(decoderLayers: AsrModelVersion.ultra.decoderLayers)
            // FluidAudio's Greek filter throws away the unknowns that stand for final sigma, so Greek is recorded without it.
            let greek = g.window.alphabetOf == "el"
            let r = try await manager.transcribe(try g.samples(in: Self.goldens), decoderState: &state,
                                                 language: greek ? nil : g.window.alphabetOf.flatMap(Language.init))
            let t = r.tokenTimings ?? []
            g.expected[ParakeetBackend.variant] = WindowGolden.Expected(
                recordedWith: "FluidAudio 0.17.5 AsrManager\(greek ? " without its alphabet filter" : ""), model \(ParakeetBackend.variant)",
                tokens: WindowGolden.tokens(t.map { .init(text: $0.token, start: $0.startTime, end: $0.endTime) }, ids: t.map(\.tokenId)),
                text: r.text)
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try (e.encode(g) + Data("\n".utf8)).write(to: url)
            print("RECORDED \(url.lastPathComponent): \(r.text)")
        }
    }
}

/// The same windows on every run (SplitMix64).
struct SystemRandomNumberGeneratorSeeded: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
