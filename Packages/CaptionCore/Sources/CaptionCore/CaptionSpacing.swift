import Foundation

/// How caption words are joined (#417). Chinese and Japanese write no spaces between characters, so two of their
/// characters join with nothing between, and so does their full-width punctuation on either side. Every other join
/// keeps its one space: an English word inside Chinese ("我用 iPhone 打电话"), and every other language exactly as before
/// (Latin, Vietnamese, Hebrew, Greek, Cyrillic, and Korean, which does space its words). Pure.
public enum CaptionSpacing {
    /// The parts in order, a space between two only where the script wants one. Empty parts are skipped. Linear in the
    /// text: a caption line's `text` is read on every update.
    public static func join<S: Sequence>(_ parts: S) -> String where S.Element: StringProtocol {
        var out = ""
        var last: Unicode.Scalar?
        for part in parts {
            guard let first = part.unicodeScalars.first else { continue }
            if let last, spaced(last, first) { out.append(" ") }
            out.append(contentsOf: part)
            last = part.unicodeScalars.last
        }
        return out
    }

    public static func join(_ a: String, _ b: String) -> String {
        guard let last = a.unicodeScalars.last, let first = b.unicodeScalars.first else { return a + b }
        return spaced(last, first) ? a + " " + b : a + b
    }

    /// Whether a space goes between these two characters.
    static func spaced(_ left: Unicode.Scalar, _ right: Unicode.Scalar) -> Bool {
        if isFullWidthPunctuation(left) || isFullWidthPunctuation(right) { return false }
        return !(isUnspaced(left) && isUnspaced(right))
    }

    /// Han (simplified and traditional, every extension), kana and bopomofo: writing with no spaces between words.
    static func isUnspaced(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF,   // CJK ideographs, extension A, compatibility
             0x20000...0x3FFFF,                                  // extensions B onwards
             0x3040...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF,  // hiragana, katakana, katakana extensions
             0xFF66...0xFF9F,                                    // half-width katakana
             0x3100...0x312F, 0x31A0...0x31BF,                   // bopomofo
             0x3005, 0x3007:                                     // 々, 〇
            return true
        default:
            return false
        }
    }

    /// 。，、「」 and the rest of CJK symbols and punctuation, and the full-width forms of ASCII punctuation (，！？：；).
    static func isFullWidthPunctuation(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3000...0x3004, 0x3008...0x303F, 0xFE30...0xFE4F:
            return true
        case 0xFF01...0xFF0F, 0xFF1A...0xFF20, 0xFF3B...0xFF40, 0xFF5B...0xFF65:
            return true
        default:
            return false
        }
    }
}
