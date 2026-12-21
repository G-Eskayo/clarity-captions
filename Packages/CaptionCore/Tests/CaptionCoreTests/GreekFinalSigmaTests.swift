import FluidAudio
import XCTest
@testable import CaptionCore

/// Final sigma (#331). Parakeet's vocabulary has no `ς`, so the Core ML decoder writes `<unk>` where it belongs
/// (`της` comes out `τη<unk>`), and now and then a plain `σ`. Greek spelling has one rule for it: lower-case sigma at
/// the end of a word is `ς`, anywhere else `σ`. These try to break that rule.
final class GreekFinalSigmaTests: XCTestCase {
    private func r(_ s: String) -> String { GreekFinalSigma.restore(s) }

    func testUnknownAtTheEndOfAGreekWordIsFinalSigma() {
        XCTAssertEqual(r("τη<unk> εποχή<unk>"), "της εποχής")
        XCTAssertEqual(r("τη<unk>"), "της")
    }

    func testPunctuationAfterTheWordStillEndsIt() {
        XCTAssertEqual(r("τη<unk>. του<unk>, αυτού<unk>: εκεί<unk>; πόλη<unk>!"), "της. τους, αυτούς: εκείς; πόλης!")
        XCTAssertEqual(r("(τη<unk>) «τη<unk>» τη<unk>-"), "(της) «της» της-")
    }

    func testPlainSigmaAtAWordEndBecomesFinal() {
        XCTAssertEqual(r("εωσ το τέλοσ."), "εως το τέλος.")
    }

    func testSigmaInsideAWordStays() {
        XCTAssertEqual(r("σήμερα ήσουν κόσμος"), "σήμερα ήσουν κόσμος")
        XCTAssertEqual(r("σ"), "σ", "a lone σ is no word ending")
    }

    func testElisionKeepsSigma() {
        // σ' = σε before a vowel: the apostrophe marks a cut word, not its end.
        XCTAssertEqual(r("σ' αγαπώ, σ’ ενοχλούμε"), "σ' αγαπώ, σ’ ενοχλούμε")
        XCTAssertEqual(r("έκανεσ' το"), "έκανεσ' το")
    }

    func testCapitalsAreNeverTouched() {
        XCTAssertEqual(r("ΤΗΣ ΑΘΗΝΑΣ ΣΑΣ Σ"), "ΤΗΣ ΑΘΗΝΑΣ ΣΑΣ Σ")
    }

    func testLatinTextIsLeftAlone() {
        // An unknown token after Latin letters is not a Greek ending; keep it for whoever handles unknowns.
        XCTAssertEqual(r("the <unk> is Mr<unk> ok"), "the <unk> is Mr<unk> ok")
        XCTAssertEqual(r("iPhoneσ"), "iPhoneσ", "σ after a Latin letter is not inside a Greek word")
        XCTAssertEqual(r("το iPhone τη<unk> Apple"), "το iPhone της Apple")
    }

    func testAnUnknownInsideAWordIsNotASigma() {
        XCTAssertEqual(r("Ε<unk>νος"), "Ε<unk>νος")
        XCTAssertEqual(r("<unk>Η"), "<unk>Η")
        XCTAssertEqual(r("<unk>"), "<unk>")
    }

    func testTwoUnknownsInARowAreNotTwoSigmas() {
        // Two unknown pieces in a row are not one missing letter: no guess, left as they were.
        XCTAssertEqual(r("τη<unk><unk>"), "τη<unk><unk>")
    }

    func testAccentedAndUpperLowerMixedWords() {
        XCTAssertEqual(r("Ελλάδα<unk> Νίκο<unk> ΐ<unk>"), "Ελλάδας Νίκος ΐς")
        XCTAssertEqual(r("Παρισιού<unk>"), "Παρισιούς")
    }

    func testDigitsAndCombiningMarksContinueTheWord() {
        XCTAssertEqual(r("σ2"), "σ2")
        XCTAssertEqual(r("ασ\u{0308} x"), "ασ\u{0308} x", "σ with a combining mark is another character")
    }

    func testAbbreviationDotIsTreatedAsTheWordEnd() {
        // Parakeet writes whole words; a dot after σ is a sentence end far more often than an abbreviation.
        XCTAssertEqual(r("της Αθήνασ."), "της Αθήνας.")
    }

    func testTextWithNothingToDoIsUnchanged() {
        for s in ["", " ", "hello world", "Καλημέρα", "123", "ς", "τηςς"] { XCTAssertEqual(r(s), s) }
    }

    // The app's path: Parakeet's sub-word tokens to caption words.
    func testParakeetWordsRestoreTheSigma() {
        func tok(_ s: String, _ a: Double) -> TokenTiming { TokenTiming(token: s, tokenId: 0, startTime: a, endTime: a + 0.1, confidence: 1) }
        let words = ParakeetWords.words(from: [tok("▁τη", 0), tok("<unk>", 0.1), tok("▁εποχή", 0.3), tok("<unk>", 0.4), tok(".", 0.5)], windowStart: 0)
        XCTAssertEqual(words.map(\.text), ["της", "εποχής."])
    }
}
