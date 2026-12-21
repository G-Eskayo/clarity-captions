import XCTest
@testable import CaptionCore

/// Golden windows for Parakeet (#340 step 2, for #361): one window of real audio in, the tokens FluidAudio 0.17.5 gave
/// out. Our host has to give the same, and so does the Android port. Format: fixtures/golden/FORMAT.md. The model is
/// not in the repo (ADR 0014): the model test runs where `scripts/fetch-asr-models.sh` has run.
final class ParakeetGoldenTests: XCTestCase {
    static let folder = SpeakerGoldenTests.repo.appendingPathComponent("fixtures/golden/captions")
    static let model = SpeakerGoldenTests.repo.appendingPathComponent("Apps/Spike/Resources/Models/ParakeetUltra")

    func testEveryGoldenHasAudioWithASourceALicenceAndAnExpectedResult() throws {
        let all = try WindowGolden.all(in: Self.folder)
        XCTAssertGreaterThanOrEqual(all.count, 5)
        XCTAssertTrue(all.contains { $0.1.window.alphabetOf != nil })
        for (url, g) in all {
            let name = url.lastPathComponent
            XCTAssertEqual(g.format, WindowGolden.formatName, name)
            XCTAssertTrue(SpeakerGolden.licencesThatMayLiveHere.contains(g.audio.licence), name)
            XCTAssertFalse(g.audio.source.isEmpty, name)
            XCTAssertEqual(try SpeakerGolden.sha256(of: Self.folder.appendingPathComponent(g.audio.file)), g.audio.sha256, "\(name): audio changed")
            XCTAssertFalse(g.expected.isEmpty, "\(name): nothing expected")
            for e in g.expected.values {
                XCTAssertFalse(e.tokens.isEmpty, name)
                XCTAssertTrue(e.tokens.allSatisfy { $0.count == 3 && $0[2] > $0[1] }, name)
            }
        }
    }

    func testAnEmptyFolderFails() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        XCTAssertThrowsError(try WindowGolden.all(in: tmp))
    }

    func testTheComparisonCatchesAChangedWordOrTime() throws {
        for (url, g) in try WindowGolden.all(in: Self.folder) {
            let e = try XCTUnwrap(g.expected.values.first), name = url.lastPathComponent
            XCTAssertTrue(e.matches(e.tokens, g.tolerance), name)
            XCTAssertFalse(e.matches(e.tokens.map { [$0[0], $0[1] + 2, $0[2] + 2] }, g.tolerance), "\(name): late")
            XCTAssertFalse(e.matches([], g.tolerance), "\(name): silent")
            // A changed word is two tokens or more in a long window, or the only word in a short one.
            var changed = e.tokens
            for i in 0..<min(4, changed.count) { changed[i][0] += 1 }
            XCTAssertFalse(e.matches(changed, g.tolerance), "\(name): changed word")
            XCTAssertFalse(e.matches(e.tokens + e.tokens, g.tolerance), "\(name): said twice")
        }
    }

    /// Words right on real clips with their transcripts, one language: SEAL_WORDS_RIGHT=el=/folder/with/manifest.jsonl
    /// SEAL_PARAKEET=/model/folder: another model than Ultra (#331). SEAL_WORDS_OUT=/file.jsonl: the lines kept to the
    /// alphabet, as edacc_eval result rows.
    func testWordsRight() async throws {
        guard let e = ProcessInfo.processInfo.environment["SEAL_WORDS_RIGHT"]?.split(separator: "=", maxSplits: 1).map(String.init) else { throw XCTSkip("opt-in") }
        let env = ProcessInfo.processInfo.environment
        struct Clip: Decodable { let clip_id: String, file: String, reference: String, audio_seconds: Double }
        let folder = URL(fileURLWithPath: e[1]), host = try ParakeetHost(folder: env["SEAL_PARAKEET"].map { URL(fileURLWithPath: $0) } ?? Self.model)
        var lines: [String] = []
        let clips = try String(contentsOf: folder.appendingPathComponent("manifest.jsonl"), encoding: .utf8).split(separator: "\n")
            .map { try JSONDecoder().decode(Clip.self, from: Data($0.utf8)) }.filter { $0.audio_seconds <= 14.5 }
        func key(_ s: String) -> [String] {
            s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        var wrong = [0, 0], total = 0
        for c in clips {
            let audio = try ParakeetGoldenAudio.samples(folder.appendingPathComponent(c.file)), want = key(c.reference)
            total += want.count
            for (i, a) in [nil, ParakeetAlphabet(languageCode: e[0])].enumerated() {
                let text = ParakeetWords.words(from: try await host.tokens(audio, alphabet: a), vocabulary: host.vocabulary, windowStart: 0,
                                               restoresSigma: host.lacksFinalSigma).map(\.text).joined(separator: " ")
                if i == 1 {
                    let row: [String: Any] = ["clip_id": c.clip_id, "engine": "seal-host", "model": "alphabet", "hypothesis": text, "audio_seconds": c.audio_seconds]
                    lines.append(String(decoding: try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self))
                }
                let got = key(text)
                var row = Array(0...want.count)
                for (n, g) in got.enumerated() {
                    var d = row[0]; row[0] = n + 1
                    for j in want.indices { let up = row[j + 1]; row[j + 1] = min(up + 1, row[j] + 1, d + (g == want[j] ? 0 : 1)); d = up }
                }
                wrong[i] += row.last!
            }
        }
        if let out = env["SEAL_WORDS_OUT"] { try (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8) }
        print(String(format: "WORDS %@ %d clips, %d words: %.1f%% wrong without the alphabet, %.1f%% kept to it", e[0], clips.count, total,
                     100 * Double(wrong[0]) / Double(total), 100 * Double(wrong[1]) / Double(total)))
    }

    func testOurHostMatchesEveryGolden() async throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.model.path), "run scripts/fetch-asr-models.sh")
        let host = try ParakeetHost(folder: Self.model)
        var compared = 0
        for (url, g) in try WindowGolden.all(in: Self.folder) {
            guard let e = g.expected[ParakeetBackend.variant] else { continue }
            for run in 1...2 {   // twice: nothing is carried from one window to the next
                let got = try await host.tokens(try g.samples(in: Self.folder), alphabet: g.window.alphabetOf.flatMap(ParakeetAlphabet.init))
                let tokens = WindowGolden.tokens(ParakeetWords.spans(got, vocabulary: host.vocabulary), ids: got.map(\.id))
                XCTAssertTrue(e.matches(tokens, g.tolerance), "\(url.lastPathComponent) run \(run): \(tokens) vs \(e.tokens)")
                let words = ParakeetWords.words(from: got, vocabulary: host.vocabulary, windowStart: 0).map(\.text).joined(separator: " ")
                print("PARAKEET-GOLDEN \(url.lastPathComponent) run \(run): \(tokens == e.tokens ? "identical" : "within tolerance") \"\(words.prefix(70))\"")
            }
            if g.window.alphabetOf == "el" {
                let got = try await host.tokens(try g.samples(in: Self.folder), alphabet: .greek)
                let words = ParakeetWords.words(from: got, vocabulary: host.vocabulary, windowStart: 0).map(\.text)
                XCTAssertTrue(["πλήρως", "τις", "καθώς", "κυρίως"].allSatisfy(words.contains), "\(words)")
            }
            compared += 1
        }
        XCTAssertGreaterThan(compared, 0)
    }
}
