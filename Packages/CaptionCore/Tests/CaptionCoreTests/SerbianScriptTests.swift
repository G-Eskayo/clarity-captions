import XCTest
@testable import CaptionCore

/// #204: Serbian Latin <-> Cyrillic. The same cases as scripts/engine-eval/tests/test_serbian.py, so the app and the
/// scorer (and Android, which reads the same table) agree. These try to break it.
final class SerbianScriptTests: XCTestCase {
    private typealias S = SerbianScript

    // MARK: The table is the shared file

    func testTableMatchesTheSharedFileRowForRow() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tables/serbian-script.tsv")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
            .filter { !$0.hasPrefix("#") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        XCTAssertTrue(rows.allSatisfy { $0.count == 3 })
        let letters = rows.filter { $0[0] == "letter" }.map { [$0[1], $0[2]] }
        let splits = rows.filter { $0[0] == "split" }.map { [$0[1], $0[2]] }
        XCTAssertEqual(letters, S.letters.map { [$0.cyrillic, $0.latin] })
        XCTAssertEqual(splits, S.splits.map { [$0.cyrillic, $0.latin] })
        XCTAssertEqual(letters.count, 30)
    }

    // MARK: Cyrillic -> Latin

    func testCyrillicToLatin() {
        let cases: [(String, String)] = [
            ("Љубав", "Ljubav"), ("ЉУБАВ", "LJUBAV"), ("Њујорк", "Njujork"), ("ЊЕГОШ", "NJEGOŠ"), ("Џеп", "Džep"),
            ("ЏЕП", "DŽEP"), ("ЉЉ", "LJLJ"), ("Љ", "Lj"), ("Љ.", "Lj."), ("ЉЉ.", "LJLJ."), ("ПЉ", "PLJ"),
            ("ђак ћуп чаша шума жаба", "đak ćup čaša šuma žaba"),
            ("Шенгенска зона, међутим", "Šengenska zona, međutim"),
        ]
        for (cyr, lat) in cases { XCTAssertEqual(S.toLatin(cyr), lat, cyr) }
    }

    func testDigitsPunctuationAndOtherScriptsPassThrough() {
        XCTAssertEqual(S.toLatin("COVID-19, 3.5 km - da!"), "COVID-19, 3.5 km - da!")
        XCTAssertEqual(S.toLatin("Rossija y ja"), "Rossija y ja")
        XCTAssertEqual(S.toLatin("smile Da"), "smile Da")
    }

    // MARK: Latin -> Cyrillic

    func testLatinToCyrillic() {
        let cases: [(String, String)] = [
            ("ljubav", "љубав"), ("Ljubav", "Љубав"), ("LJUBAV", "ЉУБАВ"), ("lJubav", "љубав"),
            ("njegoš", "његош"), ("NJEGOŠ", "ЊЕГОШ"), ("džep", "џеп"), ("DŽEP", "ЏЕП"), ("Džep", "Џеп"),
            ("odžak", "оџак"), ("nadžak", "наџак"),
            ("nadživeti", "надживети"), ("Nadživeti", "Надживети"), ("NADŽIVETI", "НАДЖИВЕТИ"),
            ("podžupan", "поджупан"), ("odžaliti", "оджалити"), ("nadžnjeti", "наджњети"),
            ("injekcija", "инјекција"), ("konjugacija", "конјугација"), ("konjunkcija", "конјункција"),
            ("vanjezički", "ванјезички"), ("konj", "коњ"), ("konja", "коња"),
            ("odjeća", "одјећа"), ("Djordje", "Дјордје"), ("đak", "ђак"),
        ]
        for (lat, cyr) in cases { XCTAssertEqual(S.toCyrillic(lat), cyr, lat) }
    }

    func testCombiningCaronIsComposedFirst() {
        XCTAssertEqual(S.toCyrillic("c\u{030C}"), "ч")
        XCTAssertEqual(S.toCyrillic("Z\u{030C}aba"), "Жаба")
    }

    func testLigatureCodePointsReadAsTwoLetters() {
        XCTAssertEqual(S.toCyrillic("\u{01C8}ubav \u{01CB}egoš \u{01C6}ep \u{01C4}"), "Љубав Његош џеп Џ")
    }

    func testForeignTokensStayLatinWhole() {
        for t in ["Washington", "Xbox", "New York", "Wi-Fi", "Häagen"] { XCTAssertEqual(S.toCyrillic(t), t) }
        XCTAssertEqual(S.toCyrillic("Idem u New York sutra"), "Идем у New York сутра")
    }

    func testForeignWordOfSerbianLettersIsTransliterated() {
        XCTAssertEqual(S.toCyrillic("Hello"), "Хелло")  // documented: no dictionary
    }

    func testEmailsAndLinksStayLatin() {
        for t in ["ana@gmail.com", "https://rts.rs/vesti", "www.b92.net"] {
            XCTAssertEqual(S.toCyrillic("piši \(t) danas"), "пиши \(t) данас")
        }
    }

    func testWhitespaceDigitsAndPunctuationAreUntouched() {
        XCTAssertEqual(S.toCyrillic("  Broj 42,\tdan\n\"Da!\"  "), "  Број 42,\tдан\n\"Да!\"  ")
        XCTAssertEqual(S.toCyrillic("B92 i COVID19"), "Б92 и ЦОВИД19")
    }

    func testRoundTrip() {
        for cyr in ["Љубав, Његош и Џеп иду у Ђаково.", "ЉУБАВ ЊЕГОШ ЏЕП", "надживети инјекција конјугација оџак",
                    "У том погледу Шенгенска зона, међутим, функционише слично као једна држава."] {
            XCTAssertEqual(S.toCyrillic(S.toLatin(cyr)), cyr)
        }
    }

    func testRoundTripEveryLetterPair() {
        // д+ж, н+ј, л+ј read in Latin exactly as џ, њ, љ: Latin cannot tell them apart without the split rows.
        let lossy = ["дж": "џ", "нј": "њ", "лј": "љ"]
        for c in S.letters.map(\.cyrillic) {
            for d in S.letters.map(\.cyrillic) {
                for w in [c + d, (c + d).uppercased(), c.uppercased() + d] {
                    if let merged = lossy[c + d] {
                        XCTAssertEqual(S.toCyrillic(S.toLatin(w)).lowercased(), merged, w)
                    } else {
                        XCTAssertEqual(S.toCyrillic(S.toLatin(w)), w, w)
                    }
                }
            }
        }
    }

    func testRenderAndEmpty() {
        XCTAssertEqual(S.latin.render("Џеп"), "Džep")
        XCTAssertEqual(S.cyrillic.render("Džep"), "Џеп")
        XCTAssertEqual(S.latin.render(""), "")
        XCTAssertEqual(S.cyrillic.render(""), "")
        XCTAssertEqual(SerbianScript(rawValue: "cyrillic"), .cyrillic)
    }

    // MARK: Default constant (owner decision 2026-12-19)

    func testDefaultIsCyrillic() {
        XCTAssertEqual(S.default, .cyrillic)
    }

    func testDefaultRenderMatchesCyrillic() {
        let text = "Džep i Ljubav"
        XCTAssertEqual(S.default.render(text), S.cyrillic.render(text))
    }

    func testDefaultRoundTripsAsCyrillic() {
        let encoded = try! JSONEncoder().encode(S.default)
        let decoded = try! JSONDecoder().decode(SerbianScript.self, from: encoded)
        XCTAssertEqual(decoded, .cyrillic)
        XCTAssertEqual(decoded.rawValue, "cyrillic")
    }
}
