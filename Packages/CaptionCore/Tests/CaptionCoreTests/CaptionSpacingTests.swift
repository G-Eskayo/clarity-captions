import XCTest
@testable import CaptionCore

/// Chinese and Japanese captions have no spaces between characters (#417). Seal's own engines hand over one word at a
/// time, and every join used to put a space between: Mandarin showed "这 里 几 乎". Only a join between two such
/// characters (or next to their full-width punctuation) loses its space; every other language is unchanged.
final class CaptionSpacingTests: XCTestCase {
    private func w(_ text: String, _ start: Double, _ end: Double) -> TimedWord { TimedWord(text: text, start: start, end: end) }

    /// Words a tenth of a second apart, so none of them is a pause.
    private func words(_ texts: [String]) -> [TimedWord] {
        texts.enumerated().map { i, t in w(t, Double(i) * 0.2, Double(i) * 0.2 + 0.1) }
    }

    private func emitted(_ texts: [String]) -> String {
        var emitter = ParakeetEmitter()
        return emitter.pieces(final: words(texts), volatile: []).map(\.text).joined()
    }

    // MARK: The rule

    func testChineseCharactersJoinWithNoSpace() {
        XCTAssertEqual(CaptionSpacing.join(["这", "里", "几", "乎"]), "这里几乎")
        XCTAssertEqual(CaptionSpacing.join(["說", "話"]), "說話", "Traditional characters too")
        XCTAssertEqual(CaptionSpacing.join(["二", "零", "二", "三", "年"]), "二零二三年", "numbers read as characters")
    }

    func testJapaneseKanaAndKanjiJoinWithNoSpace() {
        XCTAssertEqual(CaptionSpacing.join(["今日", "は", "カタカナ", "です"]), "今日はカタカナです")
    }

    func testAnEnglishWordInsideChineseKeepsItsSpaces() {
        XCTAssertEqual(CaptionSpacing.join(["我", "用", "iPhone", "打", "电", "话"]), "我用 iPhone 打电话")
        XCTAssertEqual(CaptionSpacing.join(["我用", "iPhone", "打电话"]), "我用 iPhone 打电话")
        XCTAssertEqual(CaptionSpacing.join(["买", "了", "两", "个", "APP"]), "买了两个 APP")
    }

    func testFullWidthPunctuationTakesNoSpaceEitherSide() {
        XCTAssertEqual(CaptionSpacing.join(["很安全", "，大部分"]), "很安全，大部分")
        XCTAssertEqual(CaptionSpacing.join(["你好", "。"]), "你好。")
        XCTAssertEqual(CaptionSpacing.join(["你好，", "iPhone"]), "你好，iPhone")
        XCTAssertEqual(CaptionSpacing.join(["「", "好", "」"]), "「好」")
    }

    func testLatinVietnameseHebrewGreekCyrillicAndKoreanAreUnchanged() {
        for (parts, want) in [
            (["hello", "there", "friend"], "hello there friend"),
            (["xin", "chào", "các", "bạn"], "xin chào các bạn"),
            (["שלום", "לכולם"], "שלום לכולם"),
            (["καλημέρα", "σας"], "καλημέρα σας"),
            (["привет", "мир"], "привет мир"),
            (["안녕", "하세요"], "안녕 하세요"),   // Korean writes spaces between words
            (["2023", "was", "fine."], "2023 was fine."),
        ] {
            XCTAssertEqual(CaptionSpacing.join(parts), want)
            XCTAssertEqual(CaptionSpacing.join(parts), parts.joined(separator: " "), "the old join, exactly")
        }
    }

    func testEmptyAndOddPiecesDoNotCrashOrAddSpaces() {
        XCTAssertEqual(CaptionSpacing.join([String]()), "")
        XCTAssertEqual(CaptionSpacing.join(["", "这"]), "这")
        XCTAssertEqual(CaptionSpacing.join(["这", ""]), "这")
        XCTAssertEqual(CaptionSpacing.join(["这", "😀", "里"]), "这 😀 里", "an emoji is not a Chinese character")
        XCTAssertEqual(CaptionSpacing.join(["a", "这"]), "a 这")
        XCTAssertEqual(CaptionSpacing.join(["𠀀", "𠀁"]), "𠀀𠀁", "characters outside the basic plane (extension B)")
    }

    // MARK: Where words are joined

    func testSealsEngineEmitsMandarinWithNoSpaces() {
        XCTAssertEqual(emitted(["这", "里", "几", "乎", "都", "是", "沙", "滩"]), "这里几乎都是沙滩")
        XCTAssertEqual(emitted(["我", "用", "IPHONE", "打", "电", "话"]), "我用 IPHONE 打电话")
    }

    func testSealsEngineEmitsOtherLanguagesExactlyAsBefore() {
        for texts in [["hello", "there"], ["xin", "chào"], ["שלום", "לכולם"]] {
            XCTAssertEqual(emitted(texts), texts.joined(separator: " "))
        }
    }

    func testACaptionLineJoinsMandarinPiecesWithNoSpace() {
        var stream = CaptionStream()
        stream.apply(text: "这里几乎", isFinal: true, range: 0...1)
        stream.apply(text: "都是沙滩", isFinal: true, range: 1.1...2)
        stream.apply(text: "游泳很安全", isFinal: false, range: 2.1...3)
        XCTAssertEqual(stream.lines.map(\.text), ["这里几乎都是沙滩游泳很安全"])
        stream.apply(text: "游泳很安全", isFinal: true, range: 2.1...3)
        XCTAssertEqual(stream.lines.map(\.text), ["这里几乎都是沙滩游泳很安全"])
    }

    func testApplesSpacedMandarinPieceKeepsTheSpacesAroundEnglish() {
        var stream = CaptionStream()
        stream.apply(text: "我用 iPhone 打电话", isFinal: true, range: 0...2)
        XCTAssertEqual(stream.lines.map(\.text), ["我用 iPhone 打电话"])
        stream.apply(text: "这里几乎都是沙滩游泳很安全 ，大部分地方", isFinal: true, range: 2.1...4)
        XCTAssertEqual(stream.lines.map(\.text), ["我用 iPhone 打电话这里几乎都是沙滩游泳很安全，大部分地方"])
    }

    func testACaptionLineInOtherLanguagesIsUnchanged() {
        var stream = CaptionStream()
        stream.apply(text: "xin chào", isFinal: true, range: 0...1)
        stream.apply(text: "các bạn", isFinal: false, range: 1.1...2)
        XCTAssertEqual(stream.lines.map(\.text), ["xin chào các bạn"])
        var hebrew = CaptionStream()
        hebrew.apply(text: "שלום", isFinal: true, range: 0...1)
        hebrew.apply(text: "לכולם", isFinal: true, range: 1.1...2)
        XCTAssertEqual(hebrew.lines.map(\.text), ["שלום לכולם"])
    }

    func testEndToEndOfflineZipformerWordsBecomeAnUnspacedLine() {
        // The X-ASR build's pieces: every Chinese character a "▁" piece, English in upper-case word pieces.
        let table = [0: "<blk>", 1: "▁这", 2: "▁里", 3: "▁我", 4: "▁用", 5: "▁I", 6: "PH", 7: "ONE", 8: "▁打"]
        let found = OfflineZipformerWords.words(from: [(1, 0), (2, 0.2), (3, 0.4), (4, 0.6), (5, 0.8), (6, 0.84), (7, 0.88),
                                                       (8, 1.0)], table: table, windowStart: 0)
        var emitter = ParakeetEmitter()
        var stream = CaptionStream()
        for p in emitter.pieces(final: found, volatile: []) {
            stream.apply(text: p.text, isFinal: p.isFinal, range: p.start.flatMap { s in p.end.map { s...$0 } })
        }
        XCTAssertEqual(stream.lines.map(\.text), ["这里我用 IPHONE 打"])
    }

    func testAnEnglishPieceWithoutAWordStartAfterChineseStillStartsAWord() {
        // Replayed "我们开一个 Zoom 会议": X-ASR wrote 个 then "Z" (no "▁") then "OOM", which glued ZOOM onto 个.
        let table = [1: "▁个", 2: "Z", 3: "OOM", 4: "▁会", 5: "▁I", 6: "PH", 7: "ONE"]
        let found = OfflineZipformerWords.words(from: [(1, 0), (2, 0.2), (3, 0.24), (4, 0.4), (5, 0.6), (6, 0.64), (7, 0.68)],
                                                table: table, windowStart: 0)
        XCTAssertEqual(found.map(\.text), ["个", "ZOOM", "会", "IPHONE"])
        var emitter = ParakeetEmitter()
        XCTAssertEqual(emitter.pieces(final: found, volatile: []).map(\.text), ["个 ZOOM 会 IPHONE"])
        // Within a Latin word, continuation pieces still continue it; Vietnamese and Latin builds are unaffected.
        let latin = OfflineZipformerWords.words(from: [(1, 0), (2, 0.1), (3, 0.2)], table: [1: "▁xin", 2: "ch", 3: "ào"], windowStart: 0)
        XCTAssertEqual(latin.map(\.text), ["xinchào"])
    }

    // MARK: Line breaks (#417): a transducer marks each character at one 40 ms frame, so the gap before a late last
    // character read as a pause and put it on a line of its own ("…来回变" / "动" in the simulator replay).

    private func lines(_ final: [TimedWord], _ volatile: [TimedWord] = []) -> [String] {
        var emitter = ParakeetEmitter(characterSpan: OfflineZipformerWords.characterSpan)
        var stream = CaptionStream()
        for p in emitter.pieces(final: final, volatile: volatile) {
            // The words keep the model's own times (lag and speaker labels read them).
            XCTAssertTrue(p.words.allSatisfy { w in (final + volatile).contains { $0.start == w.range?.lowerBound && $0.end == w.range?.upperBound } })
            stream.apply(text: p.text, isFinal: p.isFinal, range: p.start.flatMap { s in p.end.map { s...$0 } })
        }
        return stream.lines.map(\.text)
    }

    func testALateLastCharacterStaysOnItsSentencesLine() {
        let said = [w("来", 10.0, 10.04), w("回", 10.3, 10.34), w("变", 10.6, 10.64)]
        XCTAssertEqual(lines(said + [w("动", 11.9, 11.94)]), ["来回变动"], "1.26 s after 变 was marked")
        XCTAssertEqual(lines(said, [w("动", 11.9, 11.94)]), ["来回变动"], "the late one still open")
    }

    func testARealPauseStillStartsANewLine() {
        let said = [w("撒", 20.0, 20.04), w("谎", 20.3, 20.34)]
        XCTAssertEqual(lines(said + [w("我", 22.2, 22.24), w("用", 22.5, 22.54)]), ["撒谎", "我用"], "1.9 s of quiet")
    }

    func testSpannedNeverOverlapsTheNextWordOrRunsBackwards() {
        let got = OfflineZipformerWords.spanned([w("a", 0, 0.04), w("b", 0.1, 0.14), w("c", 3, 3.04), w("d", 2.9, 2.94)])
        XCTAssertEqual(got.map(\.end), [0.1, 0.1 + OfflineZipformerWords.characterSpan, 3.04, 2.9 + OfflineZipformerWords.characterSpan])
        XCTAssertEqual(got.map(\.start), [0, 0.1, 3, 2.9])
        XCTAssertTrue(OfflineZipformerWords.spanned([]).isEmpty)
    }

    func testParakeetsLineBreaksAreUnchanged() {
        var emitter = ParakeetEmitter()
        let pieces = emitter.pieces(final: [w("yes", 0, 0.3), w("no", 1.5, 1.8)], volatile: [])
        XCTAssertEqual(pieces.map(\.text), ["yes", "no"], "1.2 s apart: two lines, as before")
        XCTAssertEqual(pieces.map(\.end), [0.3, 1.8])
    }
}

