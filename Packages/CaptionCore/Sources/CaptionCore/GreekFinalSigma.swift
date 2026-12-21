import Foundation

/// Greek final sigma (#331). Parakeet's 8,192-piece vocabulary has no `ς`, so its Core ML decoder writes `<unk>`
/// where one belongs (`της` comes out `τη<unk>`, 854 times in 300 FLEURS Greek clips), and once in a while a plain
/// `σ`. Greek spelling decides it with one rule: lower-case sigma at the end of a word is `ς`, anywhere else `σ`.
///
/// So, after a Greek letter and before a word end (anything but a letter, a digit, an apostrophe or another
/// `<unk>`), `<unk>` and `σ` become `ς`. An apostrophe keeps `σ` (`σ' αγαπώ` is a cut `σε`, not a word end). Capitals,
/// Latin words and unknowns anywhere else are left alone. Script-based, so it needs no language setting: it can only
/// fire inside Greek words. Deterministic, no model.
///
/// O(n) time and space in the characters.
public enum GreekFinalSigma {
    static let unknown: [Character] = Array("<unk>")

    public static func restore(_ text: String) -> String {
        guard text.contains("<unk>") || text.contains("σ") else { return text }
        let chars = Array(text)
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let isUnknown = startsUnknown(chars, at: i)
            let width = isUnknown ? unknown.count : 1
            if isUnknown || chars[i] == "σ",
               let before = out.last, isGreekLetter(before),
               endsWord(chars, after: i + width) {
                out.append("ς")
            } else {
                out.append(contentsOf: chars[i..<(i + width)])
            }
            i += width
        }
        return String(out)
    }

    private static func startsUnknown(_ c: [Character], at i: Int) -> Bool {
        i + unknown.count <= c.count && Array(c[i..<(i + unknown.count)]) == unknown
    }

    /// Nothing more of the word follows position `j`.
    private static func endsWord(_ c: [Character], after j: Int) -> Bool {
        guard j < c.count else { return true }
        let next = c[j]
        if next.isLetter || next.isNumber { return false }
        if "'’ʼ`´".contains(next) { return false }
        if startsUnknown(c, at: j) { return false }
        return true
    }

    /// Greek and Coptic (U+0370–03FF) or Greek Extended (U+1F00–1FFF), letters only (no `;` U+037E or `·`).
    static func isGreekLetter(_ ch: Character) -> Bool {
        guard ch.isLetter, let s = ch.unicodeScalars.first else { return false }
        return (0x0370...0x03FF).contains(s.value) || (0x1F00...0x1FFF).contains(s.value)
    }
}
