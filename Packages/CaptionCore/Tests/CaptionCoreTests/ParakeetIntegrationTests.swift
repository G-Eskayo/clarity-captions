import AVFoundation
import XCTest
@testable import CaptionCore

/// Opt-in, real model (design §8, test 9): CAPTION_PARAKEET=1 swift test --filter ParakeetIntegration
/// Needs scripts/fetch-asr-models.sh and scripts/fetch-diarizer-models.sh. Replays spoken audio through the whole
/// engine at real-time pace with ModelHub offline, and checks what a reader would see.
final class ParakeetIntegrationTests: XCTestCase {
    private var repo: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func speech(_ text: String, name: String, voice: String = "Samantha") throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("parakeet-it-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("\(name).wav")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        p.arguments = ["-v", voice, "-o", url.path, "--data-format=LEF32@16000", text]
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        return url
    }

    private static func words(_ s: String) -> [String] {
        s.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    func testReplayCaptionsTheWordsOnceInOrder() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        let said = "The quick brown fox jumps over the lazy dog. She sells seashells by the seashore. "
            + "How much wood would a woodchuck chuck if a woodchuck could chuck wood. "
            + "These pretzels are making me thirsty, and the weather is here."
        let audio = try speech(said, name: "speech")
        let engine = TranscriptionEngine(
            diarizerModelURL: repo.appendingPathComponent("Apps/Spike/Resources/Models/Sortformer_v2.1.mlmodelc"),
            recognizer: .parakeet(modelURL: repo.appendingPathComponent("Apps/Spike/Resources/Models/ParakeetUltra")))
        var stream = CaptionStream()
        var finals: [String] = []
        var lags: [Double] = []
        var volatileCount = 0
        for try await u in try await engine.startReplaying(fileURL: audio) {
            stream.apply(text: u.text, isFinal: u.isFinal, speaker: u.speaker,
                         range: u.startSeconds.flatMap { s in u.endSeconds.map { s...$0 } }, wordEmphasis: u.wordEmphasis)
            if u.isFinal { finals.append(u.text) } else { volatileCount += 1 }
            if let lag = u.lagSeconds { lags.append(lag) }
        }
        XCTAssertEqual(engine.engineName, "parakeet-ultra-pal6")
        XCTAssertNil(engine.fallbackReason)
        XCTAssertGreaterThan(volatileCount, 0, "words show as a volatile tail before they settle")
        let got = Self.words(finals.joined(separator: " ")), want = Self.words(said)
        let shown = Self.words(stream.lines.map(\.text).joined(separator: " "))
        XCTAssertEqual(shown, got, "the screen shows the finals, nothing extra left over")
        let errors = editDistance(got, want)
        print("PARAKEET-IT finals: \(finals.joined(separator: " | "))")
        print(String(format: "PARAKEET-IT word errors %d of %d (%.1f%%), lag median %.2f s over %d samples",
                     errors, want.count, 100 * Double(errors) / Double(want.count),
                     lags.sorted()[lags.count / 2], lags.count))
        XCTAssertLessThanOrEqual(Double(errors) / Double(want.count), 0.10)
    }

    func testMissingModelFallsBackToAppleAndStillCaptions() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        let audio = try speech("Captions keep flowing when the model is missing.", name: "fallback")
        let engine = TranscriptionEngine(
            diarizerModelURL: repo.appendingPathComponent("Apps/Spike/Resources/Models/Sortformer_v2.1.mlmodelc"),
            recognizer: .parakeet(modelURL: URL(fileURLWithPath: "/nonexistent/ParakeetUltra")))
        var text = ""
        for try await u in try await engine.startReplaying(fileURL: audio) where u.isFinal { text += " " + u.text }
        XCTAssertEqual(engine.fallbackReason, .loadFailed)
        XCTAssertEqual(engine.engineName, "apple-speechanalyzer")
        XCTAssertTrue(text.lowercased().contains("captions"), text)
    }

    /// #387: a new phone before its speaker labels arrive, and one whose downloaded model won't load. Captions either way.
    func testCaptionsWithoutTheSpeakerModel() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        let audio = try speech("Captions keep flowing without the speaker labels.", name: "unlabelled")
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("broken-\(UUID().uuidString).mlmodelc")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: broken) }
        for model in [nil, broken, URL(fileURLWithPath: "/nonexistent/Sortformer_v2.1.mlmodelc")] {
            let engine = TranscriptionEngine(diarizerModelURL: model,
                recognizer: .parakeet(modelURL: repo.appendingPathComponent("Apps/Spike/Resources/Models/ParakeetUltra")))
            var text = ""
            for try await u in try await engine.startReplaying(fileURL: audio) {
                XCTAssertNil(u.speaker)
                if u.isFinal { text += " " + u.text }
            }
            XCTAssertTrue(text.lowercased().contains("captions"), "\(String(describing: model)): \(text)")
            XCTAssertFalse(engine.labelsSpeakers)
            XCTAssertNil(engine.fallbackReason, "the caption engine is fine")
        }
    }

    func testASecondMemoryWarningSwitchesToAppleAndCaptionsKeepFlowing() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        let said = "The birch canoe slid on the smooth planks. Glue the sheet to the dark blue background. "
            + "It is easy to tell the depth of a well. These days a chicken leg is a rare dish. "
            + "Rice is often served in round bowls. The juice of lemons makes fine punch."
        let audio = try speech(said, name: "switch")
        let engine = TranscriptionEngine(
            diarizerModelURL: repo.appendingPathComponent("Apps/Spike/Resources/Models/Sortformer_v2.1.mlmodelc"),
            recognizer: .parakeet(modelURL: repo.appendingPathComponent("Apps/Spike/Resources/Models/ParakeetUltra")))
        let counted = Counter()
        engine.onFallback = { _ in counted.bump() }
        var finals: [(engine: String, text: String)] = []
        var lastEnd = -1.0
        let started = Date()
        var fired = 0
        let steps = Steps()
        engine.onMemoryStep = { steps.add($0.action) }
        for try await u in try await engine.startReplaying(fileURL: audio) {
            if u.isFinal {
                finals.append((u.engine, u.text))
                if let s = u.startSeconds { XCTAssertGreaterThanOrEqual(s, lastEnd - 1.5, "finals move forward in time") }
                lastEnd = max(lastEnd, u.endSeconds ?? lastEnd)
            }
            let elapsed = Date().timeIntervalSince(started)
            if fired == 0, elapsed > 3 {
                fired = 1
                engine.handle(.memoryWarning)
                XCTAssertEqual(engine.note, .namesPaused)
                XCTAssertNil(engine.fallbackReason, "the first warning only gives up the speaker labels (#284)")
            }
            if fired == 1, elapsed > 6.5 {
                fired = 2
                engine.handle(.memoryWarning)
                engine.handle(.memoryWarning)   // another during the switch changes nothing
            }
        }
        print("PARAKEET-IT switch: " + finals.map { "[\($0.engine)] \($0.text)" }.joined(separator: " "))
        XCTAssertEqual(engine.fallbackReason, .memoryWarning)
        XCTAssertEqual(engine.engineName, "apple-speechanalyzer")
        XCTAssertEqual(steps.all, [.speakerLabelsPaused, .switchedToApple])
        XCTAssertEqual(counted.value, 1, "one fallback counts once toward the daily pin")
        XCTAssertTrue(finals.contains { $0.engine == "parakeet-ultra-pal6" }, "Parakeet's words before the switch were kept as final")
        let after = finals.filter { $0.engine == "apple-speechanalyzer" }.map(\.text).joined(separator: " ").lowercased()
        XCTAssertTrue(after.contains("lemons") || after.contains("punch"), "Apple captioned the rest: \(after)")
    }

    private final class Steps: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [MemoryStep.Action] = []
        func add(_ a: MemoryStep.Action) { lock.withLock { list.append(a) } }
        var all: [MemoryStep.Action] { lock.withLock { list } }
    }

    /// #284: what giving up the speaker labels frees, with the real models. This process's own memory plus what the
    /// Neural Engine holds for it, which the usual footprint leaves out.
    func testPausingTheLabelsFreesTheSpeakerModelsMemory() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        func now() -> (foot: Double, neural: Double, resident: Double) {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            _ = withUnsafeMutablePointer(to: &info) { p in
                p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
            }
            return (Double(info.phys_footprint) / 1e6,
                    Double(info.ledger_tag_neural_footprint + info.ledger_tag_neural_nofootprint) / 1e6, Double(info.resident_size) / 1e6)
        }
        let diarizer = LiveDiarizer(modelURL: repo.appendingPathComponent("Apps/Spike/Resources/Models/Sortformer_v2.1.mlmodelc"))
        let noise = (0..<160_000).map { _ in Float.random(in: -0.1...0.1) }
        var held: [Double] = [], left: [Double] = []
        for round in 0..<4 {
            let before = now()
            try await diarizer.prepare()
            diarizer.feed(noise); diarizer.drain()
            let loaded = now()
            diarizer.release(); diarizer.drain()
            try await Task.sleep(for: .seconds(1))
            let after = now()
            print(String(format: "MEMORY-284 round %d (MB) footprint %.0f -> %.0f -> %.0f, neural %.0f -> %.0f -> %.0f, resident %.0f -> %.0f -> %.0f",
                         round, before.foot, loaded.foot, after.foot, before.neural, loaded.neural, after.neural,
                         before.resident, loaded.resident, after.resident))
            held.append(loaded.foot); left.append(after.foot)
        }
        XCTAssertLessThan(left[3], held[3], "the model's memory comes back")
        XCTAssertLessThan(left[3] - left[0], 40, "and nothing piles up over four rounds")
    }

    // MARK: #234: a language Parakeet won, end to end

    /// The engine the app would make for a caption language (CaptionEngineFactory.make, without the app target).
    private func engine(for id: String) -> TranscriptionEngine {
        let plan = CaptionEnginePlan.make(captionLanguage: Locale(identifier: id), choice: .parakeet, now: Date(),
                                          recentFallbacks: [], availableMemory: .max, modelPresent: true)
        let models = repo.appendingPathComponent("Apps/Spike/Resources/Models")
        let recognizer: SpeechRecognizerSetup = plan.selection.engine == .parakeet
            ? .parakeet(modelURL: models.appendingPathComponent("ParakeetUltra")) : .apple
        return TranscriptionEngine(locale: plan.locale, diarizerModelURL: models.appendingPathComponent("Sortformer_v2.1.mlmodelc"),
                                   recognizer: recognizer, startReason: plan.selection.reason)
    }

    func testSpanishCaptionsRunOnParakeetAndComeOutSpanish() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        let said = "El tren sale de la estación a las ocho de la mañana. Mi hermana vive en una casa pequeña cerca "
            + "del río. Los niños juegan en el parque cuando hace buen tiempo. Mañana vamos a comer con nuestros abuelos."
        let audio = try speech(said, name: "es", voice: "Eddy (Spanish (Spain))")
        let engine = engine(for: "es-ES")
        var finals: [String] = []
        for try await u in try await engine.startReplaying(fileURL: audio) where u.isFinal { finals.append(u.text) }
        XCTAssertEqual(engine.engineName, "parakeet-ultra-pal6")
        XCTAssertNil(engine.fallbackReason)
        let got = Self.words(finals.joined(separator: " ")), want = Self.words(said)
        let errors = editDistance(got, want)
        print("PARAKEET-IT es finals: \(finals.joined(separator: " | "))")
        print(String(format: "PARAKEET-IT es word errors %d of %d (%.1f%%)", errors, want.count,
                     100 * Double(errors) / Double(want.count)))
        XCTAssertLessThanOrEqual(Double(errors) / Double(want.count), 0.15)
    }

    func testAMemoryWarningInSpanishFallsBackToAppleInSpanish() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        let said = "El tren sale de la estación a las ocho de la mañana. Mi hermana vive en una casa pequeña cerca "
            + "del río. Los niños juegan en el parque cuando hace buen tiempo. Mañana vamos a comer con nuestros abuelos. "
            + "El zumo de limón es muy bueno para la garganta."
        let audio = try speech(said, name: "es-switch", voice: "Eddy (Spanish (Spain))")
        let engine = engine(for: "es-ES")
        var finals: [(engine: String, text: String)] = []
        let started = Date()
        var fired = 0
        for try await u in try await engine.startReplaying(fileURL: audio) {
            if u.isFinal { finals.append((u.engine, u.text)) }
            let elapsed = Date().timeIntervalSince(started)
            if fired == 0, elapsed > 3 { fired = 1; engine.handle(.memoryWarning) }
            if fired == 1, elapsed > 6.5 { fired = 2; engine.handle(.memoryWarning) }
        }
        print("PARAKEET-IT es switch: " + finals.map { "[\($0.engine)] \($0.text)" }.joined(separator: " "))
        XCTAssertEqual(engine.fallbackReason, .memoryWarning)
        XCTAssertEqual(engine.engineName, "apple-speechanalyzer")
        XCTAssertTrue(finals.contains { $0.engine == "parakeet-ultra-pal6" })
        let after = finals.filter { $0.engine == "apple-speechanalyzer" }.map(\.text).joined(separator: " ").lowercased()
        // Apple's engine was made in Spanish, not English: Spanish words come out, not an English guess at them.
        XCTAssertTrue(after.contains("limón") || after.contains("garganta") || after.contains("abuelos"),
                      "Apple captioned the rest in Spanish: \(after)")
    }

    // MARK: #332: languages Apple's live engine doesn't have

    private static let russian = "Поезд отправляется со станции в восемь часов утра. Моя сестра живёт в маленьком доме у реки. "
        + "Дети играют в парке, когда стоит хорошая погода."
    private static let ukrainian = "Потяг відправляється зі станції о восьмій годині ранку. Моя сестра живе в маленькому будинку біля річки. "
        + "Діти граються в парку, коли гарна погода."
    private static let polish = "Pociąg odjeżdża ze stacji o ósmej rano. Moja siostra mieszka w małym domu nad rzeką. "
        + "Dzieci bawią się w parku, kiedy jest ładna pogoda."

    /// The same file `db` decibels quieter.
    private func quieter(_ url: URL, by db: Double) throws -> URL {
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let gain = Float(pow(10, -db / 20)), ch = try XCTUnwrap(buffer.floatChannelData)
        for i in 0..<Int(buffer.frameLength) { ch[0][i] *= gain }
        let out = url.deletingLastPathComponent().appendingPathComponent("quiet.wav")
        try AVAudioFile(forWriting: out, settings: file.fileFormat.settings).write(from: buffer)
        return out
    }

    private func errorRate(_ id: String, _ audio: URL, _ said: String, memoryWarningAt: Double? = nil) async throws -> Double {
        let engine = engine(for: id)
        var finals: [String] = []
        let started = Date()
        var fired = false
        for try await u in try await engine.startReplaying(fileURL: audio) {
            if u.isFinal { finals.append(u.text) }
            if let at = memoryWarningAt, !fired, Date().timeIntervalSince(started) > at { fired = true; engine.handle(.memoryWarning) }
        }
        XCTAssertEqual(engine.engineName, "parakeet-ultra-pal6", id)
        XCTAssertNil(engine.fallbackReason, id)
        let want = Self.words(said), errors = editDistance(Self.words(finals.joined(separator: " ")), want)
        print("PARAKEET-IT \(id) word errors \(errors) of \(want.count): \(finals.joined(separator: " | "))")
        return Double(errors) / Double(want.count)
    }

    func testRussianUkrainianAndPolishCaptionOnTheShippedPath() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        for (id, voice, said) in [("ru-RU", "Milena", Self.russian), ("uk-UA", "Lesya", Self.ukrainian),
                                  ("pl-PL", "Zosia", Self.polish)] {
            let rate = try await errorRate(id, try speech(said, name: id, voice: voice), said)
            XCTAssertLessThanOrEqual(rate, 0.15, id)
        }
    }

    func testAMemoryWarningInRussianKeepsCaptioning() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        let audio = try speech(Self.russian, name: "ru-memory", voice: "Milena")
        let rate = try await errorRate("ru-RU", audio, Self.russian, memoryWarningAt: 4)
        XCTAssertLessThanOrEqual(rate, 0.15)
    }

    func testAVerySoftVoiceIsCaptioned() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        // Peaks near -55 dBFS: under the fixed line that used to drop every word (18 of 60 real Ukrainian recordings).
        let en = "My sister lives in a small house near the river. The children play in the park when the weather is nice."
        for (id, voice, said) in [("uk-UA", "Lesya", Self.ukrainian), ("en-US", "Samantha", en)] {
            let audio = try quieter(try speech(said, name: id, voice: voice), by: 42)
            let rate = try await errorRate(id, audio, said)
            XCTAssertLessThanOrEqual(rate, 0.15, id)
        }
    }

    func testAnEmptyNoisyRoomSaysNothing() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CAPTION_PARAKEET"] == "1", "opt-in")
        // 30 s of room noise that swells by 15 dB, so the gate lets the model hear it: it must not make up words.
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let n = 30 * 16_000
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)))
        buffer.frameLength = AVAudioFrameCount(n)
        var low: Float = 0, seed: UInt64 = 332
        for i in 0..<n {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            low += 0.05 * (Float(Int32(truncatingIfNeeded: seed >> 32)) / Float(Int32.max) - low)
            let swell = pow(10, Float(-62 + 15 * max(0, sin(Double(i) / 16_000))) / 20)
            buffer.floatChannelData![0][i] = low * swell * 9
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("parakeet-it-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("room.wav")
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        for id in ["en-US", "ru-RU"] {
            var said: [String] = []
            for try await u in try await engine(for: id).startReplaying(fileURL: url) where !u.text.isEmpty { said.append(u.text) }
            XCTAssertEqual(said, [], id)
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func bump() { lock.withLock { n += 1 } }
        var value: Int { lock.withLock { n } }
    }

    private func editDistance(_ a: [String], _ b: [String]) -> Int {
        var row = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var prev = row[0]; row[0] = i
            for j in 1...max(b.count, 1) where !b.isEmpty {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = cur
            }
        }
        return a.isEmpty ? b.count : row[b.count]
    }
}
