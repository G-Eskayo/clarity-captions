import Foundation

/// Parakeet's sub-word tokens to words (`▁` starts one), shifted from window time to session time. Greek final sigma
/// is written back here (`GreekFinalSigma`, #331) for a model whose vocabulary doesn't have it.
enum ParakeetWords {
    /// A token is written about one frame after its sound, so every time moves back one.
    static let writingDelay = 1

    static func lacksFinalSigma(_ vocabulary: [String]) -> Bool { !vocabulary.contains { $0.contains("ς") } }

    static func words(from tokens: [ParakeetToken], vocabulary: [String], windowStart: Double, restoresSigma: Bool = true) -> [TimedWord] {
        words(from: spans(tokens, vocabulary: vocabulary), windowStart: windowStart, restoresSigma: restoresSigma)
    }

    struct Span: Equatable, Sendable { var text: String; var start: Double; var end: Double }

    static func spans(_ tokens: [ParakeetToken], vocabulary: [String]) -> [Span] {
        let step = ParakeetHost.secondsPerFrame
        func start(_ t: ParakeetToken) -> Double { Double(max(0, t.frame - writingDelay)) * step }
        return tokens.enumerated().map { i, t in
            let from = start(t)
            let to: Double
            if t.duration > 0 { to = from + max(Double(t.duration) * step, step) }
            else if i + 1 < tokens.count { to = max(start(tokens[i + 1]), from + step) }
            else { to = from + step }
            return Span(text: vocabulary.indices.contains(t.id) ? vocabulary[t.id] : "", start: from, end: to)
        }
    }

    static func words(from spans: [Span], windowStart: Double, restoresSigma: Bool = true) -> [TimedWord] {
        var out: [TimedWord] = []
        var word = "", from = 0.0, to = 0.0
        func flush() {
            let text = word.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty {
                out.append(TimedWord(text: restoresSigma ? GreekFinalSigma.restore(text) : text, start: windowStart + from, end: windowStart + to))
            }
        }
        for s in spans where !s.text.isEmpty && s.text != "<blank>" && s.text != "<pad>" {
            let marked = s.text.hasPrefix("▁") || s.text.hasPrefix(" ")
            if marked || word.isEmpty {
                flush()
                word = marked ? String(s.text.dropFirst()) : s.text
                from = s.start
            } else {
                word += s.text
            }
            word = word.replacingOccurrences(of: "▁", with: " ")
            to = s.end
        }
        flush()
        return out
    }
}
