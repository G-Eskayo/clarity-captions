import Foundation
import XCTest
@testable import CaptionCore

/// Opt-in, real model (#285): Parakeet's live loop on recorded conversations with a simulated clock, so hours of talk
/// take minutes. The window, silence gate, word settling and pieces are the app's own (`ParakeetBackend.run`'s parts, in
/// its order); only the waiting is left out. scripts/system-replay/check-live-gap.sh runs it and scores the result.
///
/// LIVE_CONVERSATIONS (replay.py stitch), LIVE_MODEL, LIVE_OUT. LIVE_PART/LIVE_PARTS split the list between processes.
/// LIVE_LEFT, LIVE_MARGIN, LIVE_PAUSE and LIVE_ACROSS try other `TailCommitter.Config` values.
final class LivePathReplayTests: XCTestCase {
    private struct Conversation: Decodable { let id: String; let file16k: String }
    /// The iPhone microphone's buffer: 4096 frames at 48 kHz, here at 16 kHz.
    private static let bufferFrames = 1365
    /// How long a decode takes in the simulation (the M4's, measured in #340).
    private static let decodeSeconds = 0.07

    private static func samples(_ url: URL) throws -> [Float] {
        try Data(contentsOf: url).dropFirst(44).withUnsafeBytes { raw in
            stride(from: 0, to: raw.count - 1, by: 2).map { Float(raw.loadUnaligned(fromByteOffset: $0, as: Int16.self)) / 32768 }
        }
    }

    private static func config(_ env: [String: String]) -> TailCommitter.Config {
        var c = TailCommitter.Config()
        if let v = env["LIVE_LEFT"].flatMap(Double.init) { c.leftContext = v }
        if let v = env["LIVE_MARGIN"].flatMap(Double.init) { c.stabilityMargin = v }
        if let v = env["LIVE_PAUSE"].flatMap(Double.init) { c.pause = v }
        if let v = env["LIVE_ACROSS"].flatMap(Double.init) { c.contextAcrossPause = v }
        return c
    }

    func testReplay() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let list = env["LIVE_CONVERSATIONS"], let model = env["LIVE_MODEL"], let out = env["LIVE_OUT"] else { throw XCTSkip("opt-in") }
        let host = try ParakeetHost(folder: URL(fileURLWithPath: model))
        let folder = URL(fileURLWithPath: list).deletingLastPathComponent()
        let conversations = try String(contentsOfFile: list, encoding: .utf8).split(separator: "\n")
            .map { try JSONDecoder().decode(Conversation.self, from: Data($0.utf8)) }
        let part = env["LIVE_PART"].flatMap(Int.init) ?? 0, parts = env["LIVE_PARTS"].flatMap(Int.init) ?? 1
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for (n, c) in conversations.enumerated() where n % parts == part {
            let log = try await Self.replay(Self.samples(folder.appendingPathComponent(c.file16k)), host: host, config: Self.config(env))
            try JSONSerialization.data(withJSONObject: log, options: [.sortedKeys]).write(to: URL(fileURLWithPath: "\(out)/\(c.id).json"))
        }
    }

    private static func replay(_ audio: [Float], host: ParakeetHost, config: TailCommitter.Config) async throws -> [String: Any] {
        var committer = TailCommitter(config: config), emitter = ParakeetEmitter()
        var gate = SpeechGate(), window = SampleWindow()
        var fed = 0, now = 0.0, stopped = false, decodes = 0
        var turns: [[String: Any]] = [], finals: [[String: Any]] = [], text: [String] = []
        while !stopped {
            now += AdaptiveHop.floor
            let heard = Int(now * SampleWindow.rate)
            stopped = heard >= audio.count
            let end = stopped ? audio.count : heard / bufferFrames * bufferFrames
            while fed < end {
                let buffer = Array(audio[fed..<min(fed + bufferFrames, end)])
                window.append(buffer, level: SpeechGate.level(buffer))
                gate.hear(buffer)
                fed += buffer.count
            }
            let shot = window.take(from: committer.windowStart(audioEnd: window.endTime))
            let length = shot.end - shot.start
            var final: [TimedWord] = [], open: [TimedWord] = []
            if !stopped, !gate.worthDecoding(), committer.isSettled {
                _ = committer.ingest(decode: [], windowStart: shot.start, audioEnd: shot.end)
            } else {
                let padding = [Float](repeating: 0, count: max(0, ParakeetHost.minimumSamples - shot.samples.count))
                let words = ParakeetWords.words(from: try await host.tokens(shot.samples + padding), vocabulary: host.vocabulary, windowStart: 0)
                    .filter { $0.start < length }.map { TimedWord(text: $0.text, start: $0.start, end: min($0.end, length)) }
                decodes += 1
                now += decodeSeconds
                if stopped { final = committer.finish(decode: words, windowStart: shot.start) }
                else { (final, open) = committer.ingest(decode: words, windowStart: shot.start, audioEnd: shot.end) }
                turns.append(["at": now, "start": shot.start, "end": shot.end, "heard": words.map(\.text).joined(separator: " "),
                              "final": final.map(\.text).joined(separator: " "), "open": open.map(\.text).joined(separator: " ")])
            }
            window.trim(before: committer.windowStart(audioEnd: shot.end))
            text += emitter.pieces(final: final, volatile: open).filter(\.isFinal).map(\.text)
            finals += final.map { ["text": $0.text, "start": $0.start, "end": $0.end, "at": now, "window": shot.start] }
        }
        return ["lines": [["text": text.joined(separator: " ")]], "decodes": decodes, "turns": turns, "finals": finals]
    }
}
