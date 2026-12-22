#if canImport(AppKit)
import AppKit
#endif
import CoreText
import XCTest
@testable import CaptionCore

/// #400: lettering that lacks the captions' alphabet is drawn as Standard, a whole line at a time.
final class CaptionAlphabetTests: XCTestCase {
    private func alphabet(_ id: String) -> CaptionAlphabet { CaptionAlphabet(Locale(identifier: id)) }

    // MARK: The font files

    private static let letters: [(CaptionAlphabet, String)] = [
        (.latin, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZáéíóúñüßàèìòùâêîôûäëïöçøåæœčćđšžąęłńśźżěřůťďňőűăîșțāēīūģķļņėįųūġħ¿¡?!.,'’“”…0123456789"),
        (.vietnamese, "ăâđêôơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ"),
        (.greek, "αβγδεζηθικλμνξοπρσςτυφχψωάέήίόύώϊΐΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ"),
        (.cyrillic, "абвгдеёжзийклмнопрстуфхцчшщъыьэюяґєіїђјљњћџАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЭЮЯҐЄІЇЂЈЉЊЋЏ"),
        (.hebrew, "אבגדהוזחטיכךלמםנןסעפףצץקרשת"),
        (.arabic, "ابتثجحخدذرزسشصضطظعغفقكلمنهوي"),
        (.other("Jpan"), "あアー漢字"),
        (.other("Thai"), "กขคงจ"),
    ]

    private func faces(_ font: CaptionFont) throws -> [CTFont] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let dir = root.appendingPathComponent("Apps/Spike/Resources/Fonts")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { ["otf", "ttf"].contains($0.pathExtension) }
        let all = files.flatMap { CTFontManagerCreateFontDescriptorsFromURL($0 as CFURL) as? [CTFontDescriptor] ?? [] }
            .map { CTFontCreateWithFontDescriptor($0, 20, nil) }
        let wanted = [(false, false), (true, false), (false, true), (true, true)].compactMap { font.postScriptName(bold: $0.0, italic: $0.1) }
        let found = wanted.compactMap { name in all.first { CTFontCopyPostScriptName($0) as String == name } }   // Regular first
        XCTAssertEqual(found.count, 4, "\(font): every face is read from the app's own files")
        return found
    }

    private func missing(_ text: String, in font: CTFont) -> String {
        String(text.filter { c in
            var units = Array(String(c).utf16), glyphs = [CGGlyph](repeating: 0, count: units.count)
            return !CTFontGetGlyphsForCharacters(font, &units, &glyphs, units.count)
        })
    }

    /// The table in `has` is what the font files say, both ways: a font update that adds or drops letters fails here.
    func testTheTableMatchesTheBundledFontFiles() throws {
        for font in [CaptionFont.openDyslexic, .atkinsonHyperlegible] {
            for face in try faces(font) {
                let slanted = CTFontGetSymbolicTraits(face).contains(.traitItalic) || (CTFontCopyPostScriptName(face) as String).contains("Italic")
                for (alphabet, letters) in Self.letters {
                    // OpenDyslexic's italics have no Greek. Only sound labels are italic, and those are in the app's
                    // language (English today), so the table answers for the upright letters.
                    if font == .openDyslexic, slanted, alphabet == .greek { XCTAssertNotEqual(missing(letters, in: face), ""); continue }
                    let gone = missing(letters, in: face)
                    XCTAssertEqual(gone.isEmpty, font.has(alphabet), "\(CTFontCopyPostScriptName(face)), \(alphabet): missing \(gone)")
                }
            }
        }
    }

    /// Every language Seal captions with its own engine: either the font has all its letters or it's drawn as Standard.
    /// Two languages miss one capital or rare letter in Atkinson Hyperlegible; the phone fills in that letter, as before.
    func testEveryCaptionLanguageHasItsLettersOrIsDrawnAsStandard() throws {
        let knownGaps = ["atkinsonHyperlegible tr": "İ", "atkinsonHyperlegible sk": "Ĺĺ"]
        for font in [CaptionFont.openDyslexic, .atkinsonHyperlegible] {
            let face = try faces(font)[0]
            for id in ["en", "es", "fr", "de", "it", "pt", "nl", "pl", "cs", "sk", "sl", "hr", "hu", "ro", "da", "sv", "nb", "fi", "et",
                       "lv", "lt", "mt", "tr", "ca", "sr-Latn", "vi", "ru", "uk", "bg", "sr", "el", "he", "ar"] {
                let set = try XCTUnwrap(Locale(identifier: id).exemplarCharacterSet, id)
                let letters = String(String.UnicodeScalarView((0x21...0x1FFF).compactMap(Unicode.Scalar.init).filter { set.contains($0) && $0.properties.isAlphabetic }))
                XCTAssertGreaterThan(letters.count, 20, id)
                if font.has(alphabet(id)) { XCTAssertEqual(missing(letters, in: face), knownGaps["\(font) \(id)", default: ""], "\(font), \(id)") }
            }
        }
    }

    #if canImport(AppKit)
    /// Rounded, Serif and Typewriter really do have Cyrillic, Greek and Vietnamese of their own.
    func testTheSystemDesignsHaveTheirOwnLetters() throws {
        for design in [NSFontDescriptor.SystemDesign.default, .rounded, .serif, .monospaced] {
            let descriptor = try XCTUnwrap(NSFont.systemFont(ofSize: 20).fontDescriptor.withDesign(design))
            let font = try XCTUnwrap(NSFont(descriptor: descriptor, size: 20)) as CTFont
            for (alphabet, letters) in Self.letters where [.latin, .vietnamese, .greek, .cyrillic].contains(alphabet) {
                XCTAssertEqual(missing(letters, in: font), "", "\(design.rawValue), \(alphabet)")
            }
        }
    }
    #endif

    // MARK: What a language is written in

    func testLanguagesAndScripts() {
        for id in ["en-US", "es-ES", "pl-PL", "tr-TR", "hr-HR", "sr-Latn-RS", "ro-RO"] { XCTAssertEqual(alphabet(id), .latin, id) }
        for id in ["ru-RU", "uk-UA", "bg-BG", "sr-RS", "sr-Cyrl-RS", "sr"] { XCTAssertEqual(alphabet(id), .cyrillic, id) }
        XCTAssertEqual(alphabet("vi-VN"), .vietnamese)
        XCTAssertEqual(alphabet("el-GR"), .greek)
        XCTAssertEqual(alphabet("he-IL"), .hebrew)
        XCTAssertEqual(alphabet("ar-SA"), .arabic)
        XCTAssertEqual(alphabet("ja-JP"), .other("Jpan"))
        XCTAssertEqual(alphabet("zh-TW"), .other("Hant"))
        XCTAssertEqual(alphabet(""), .latin, "an unknown language changes nothing")
    }

    // MARK: The lettering drawn

    /// English and every other Latin language: the choice, whatever it is, on any text a Latin engine writes.
    func testLatinCaptionsAlwaysKeepTheChoice() {
        for font in CaptionFont.allCases {
            for id in ["en-US", "es-ES", "de-DE", "pl-PL", "sr-Latn-RS"] {
                for text in ["", "Let's book a table for seven.", "¿Reservamos?", "[Doorbell]", "42", "…", "Žao mi je", "🎵 la la", "ﬁne"] {
                    XCTAssertEqual(font.drawn(in: alphabet(id), text: text), font, "\(font) \(id) \(text)")
                }
                XCTAssertNil(font.missingLettersNote(for: alphabet(id)))
            }
        }
    }

    func testMissingAlphabetIsDrawnAsStandard() {
        for id in ["ru-RU", "uk-UA", "sr-RS", "he-IL", "ar-SA", "ja-JP"] {
            XCTAssertEqual(CaptionFont.openDyslexic.drawn(in: alphabet(id)), .system, id)
            XCTAssertEqual(CaptionFont.atkinsonHyperlegible.drawn(in: alphabet(id)), .system, id)
        }
        for id in ["el-GR", "vi-VN"] {
            XCTAssertEqual(CaptionFont.openDyslexic.drawn(in: alphabet(id)), .openDyslexic, id)
            XCTAssertEqual(CaptionFont.atkinsonHyperlegible.drawn(in: alphabet(id)), .system, id)
        }
    }

    func testTheSystemDesignsAlwaysStayAsChosenWithNoLine() {
        for font in [CaptionFont.system, .rounded, .serif, .monospaced] {
            for id in ["ru-RU", "sr-RS", "el-GR", "vi-VN", "he-IL", "ar-SA", "ja-JP", "th-TH"] {
                XCTAssertEqual(font.drawn(in: alphabet(id), text: "Привет שלום"), font)
                XCTAssertNil(font.missingLettersNote(for: alphabet(id)))
            }
        }
    }

    /// Words arrive one at a time: from the first letter to the last, a line never changes lettering.
    func testALiveLineNeverChangesLetteringAsWordsArrive() {
        let lines = ["Google объявил о новом iPhone", "Привет, John, как дела?", "«Привет», 5 минут", "[Doorbell]", "שלום John", "Hello Иван, how are you"]
        for font in CaptionFont.allCases {
            for id in ["ru-RU", "en-US", "he-IL"] {
                for line in lines {
                    let first = line.firstIndex { $0.isLetter }!
                    let seen = line.indices[first...].map { font.drawn(in: alphabet(id), text: String(line[...$0])) }
                    XCTAssertEqual(Set(seen).count, 1, "\(font) \(id) \(line)")
                    if !font.has(alphabet(id)) { XCTAssertEqual(font.drawn(in: alphabet(id), text: ""), seen[0], "nor when its first letter lands") }
                }
            }
        }
    }

    /// Russian lines still on screen after the captions go back to English.
    func testALineInAnotherAlphabetIsDrawnAsStandard() {
        XCTAssertEqual(CaptionFont.openDyslexic.drawn(in: .latin, text: "Привет, John"), .system)
        XCTAssertEqual(CaptionFont.openDyslexic.drawn(in: .latin, text: "Γεια σου"), .openDyslexic)
        XCTAssertEqual(CaptionFont.atkinsonHyperlegible.drawn(in: .latin, text: "Γεια σου"), .system)
        XCTAssertEqual(CaptionFont.openDyslexic.drawn(in: .latin, text: "— 7: שלום"), .system)
    }

    /// The choice itself is never touched, so it comes back with the language or the script.
    func testTheChoiceStaysSavedAndComesBack() throws {
        var style = CaptionStyle.standard
        style.font = .openDyslexic
        XCTAssertEqual(style.font.drawn(in: alphabet("sr-RS")), .system)
        XCTAssertEqual(try JSONDecoder().decode(CaptionStyle.self, from: JSONEncoder().encode(style)).font, .openDyslexic)
        XCTAssertEqual(style.font.drawn(in: alphabet("sr-Latn-RS")), .openDyslexic)
    }

    /// Every screen's lettering asks `CaptionLanguageCenter.alphabet(for:)`. Once Serbian's script is a setting (#204), that
    /// one line has to read it, or Serbian in Latin letters would be drawn as if it were Cyrillic.
    func testAPickedScriptReachesTheLettering() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("Apps/Spike/Sources/\(name).swift"), encoding: .utf8)
        }
        let line = try XCTUnwrap(source("CaptionLanguageCenter").components(separatedBy: "\n").first { $0.contains("func alphabet(for language: Locale)") })
        if try source("CaptionEngineFactory").contains("func inPickedScript") {
            XCTAssertTrue(line.contains("CaptionAlphabet(CaptionEngineFactory.inPickedScript(language))"), line)
        }
    }

    // MARK: Settings' line

    func testTheLineSaysWhichLettersAreMissing() {
        XCTAssertEqual(CaptionFont.openDyslexic.missingLettersNote(for: .cyrillic), "OpenDyslexic has no Cyrillic letters, so these captions use Standard.")
        XCTAssertEqual(CaptionFont.atkinsonHyperlegible.missingLettersNote(for: .greek), "Atkinson Hyperlegible has no Greek letters, so these captions use Standard.")
        XCTAssertEqual(CaptionFont.atkinsonHyperlegible.missingLettersNote(for: .vietnamese), "Atkinson Hyperlegible is missing some Vietnamese letters, so these captions use Standard.")
        XCTAssertEqual(CaptionFont.openDyslexic.missingLettersNote(for: alphabet("zh-CN")), "OpenDyslexic has no Chinese letters, so these captions use Standard.")
        XCTAssertNil(CaptionFont.openDyslexic.missingLettersNote(for: .greek))
    }

    /// The line and the lettering can't disagree.
    func testTheLineShowsExactlyWhenTheLetteringChanges() {
        for font in CaptionFont.allCases {
            for (alphabet, _) in Self.letters {
                XCTAssertEqual(font.missingLettersNote(for: alphabet) != nil, font.drawn(in: alphabet) != font, "\(font) \(alphabet)")
            }
        }
    }
}
