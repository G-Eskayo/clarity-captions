import CaptionCoreSlice
import Foundation

/// Runs TailCommitter scenarios and prints every step the same way on every platform, so the Mac's output and the
/// Android app's output can be compared byte for byte (spike #362). Input is UTF-8 JSON; output is UTF-8 text.
public enum Harness {
    struct Scenario: Decodable {
        let name: String
        /// Explicit decodes, or `synthetic` to generate a long deterministic stream from `seed`.
        let steps: [Step]?
        let synthetic: Synthetic?
    }
    struct Step: Decodable {
        let op: String            // "ingest" or "finish"
        let windowStart: Double
        let audioEnd: Double?
        let words: [[Word]]
        enum Word: Decodable {
            case text(String), number(Double)
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .text(s) } else { self = .number(try c.decode(Double.self)) }
            }
        }
        var timed: [TimedWord] {
            words.compactMap { w in
                guard w.count == 3, case .text(let t) = w[0], case .number(let s) = w[1], case .number(let e) = w[2] else { return nil }
                return TimedWord(text: t, start: s, end: e)
            }
        }
    }
    struct Synthetic: Decodable {
        let seed: UInt64
        let hops: Int
        let vocabulary: [String]
    }

    /// The whole file of scenarios in, one line per step out.
    public static func run(_ json: [UInt8]) -> [UInt8] {
        do {
            let scenarios = try JSONDecoder().decode([Scenario].self, from: Data(json))
            var out = ""
            for s in scenarios {
                if let steps = s.steps { out += run(name: s.name, steps: steps) }
                if let syn = s.synthetic { out += run(name: s.name, steps: synthesize(syn)) }
            }
            return Array(out.utf8)
        } catch {
            return Array("error: \(error)\n".utf8)
        }
    }

    static func run(name: String, steps: [Step]) -> String {
        var c = TailCommitter()
        var out = ""
        for (i, step) in steps.enumerated() {
            if step.op == "finish" {
                let f = c.finish(decode: step.timed, windowStart: step.windowStart)
                out += "\(name)#\(i) finish=\(fmt(f)) commit=\(c.commitPoint) settled=\(c.isSettled)\n"
            } else {
                let end = step.audioEnd ?? 0
                let r = c.ingest(decode: step.timed, windowStart: step.windowStart, audioEnd: end)
                out += "\(name)#\(i) final=\(fmt(r.final)) volatile=\(fmt(r.volatile)) commit=\(c.commitPoint) "
                    + "next=\(c.windowStart(audioEnd: end + 0.5)) settled=\(c.isSettled)\n"
            }
        }
        return out
    }

    static func fmt(_ words: [TimedWord]) -> String {
        "[" + words.map { "\($0.text)@\($0.start)-\($0.end)" }.joined(separator: " ") + "]"
    }

    /// A long stream of overlapping decodes: each hop re-decodes from the committer's window start, with jittered
    /// times and an occasional changed word or case, the way Parakeet's re-decodes drift.
    static func synthesize(_ syn: Synthetic) -> [Step] {
        var rng = syn.seed
        func next() -> UInt64 { rng = rng &* 6364136223846793005 &+ 1442695040888963407; return rng >> 33 }
        func unit() -> Double { Double(next() % 10_000) / 10_000 }
        // The "true" speech: words with gaps, some long pauses.
        var truth: [(String, Double, Double)] = []
        var t = 0.2
        for _ in 0..<(syn.hops * 2) {
            let w = syn.vocabulary[Int(next() % UInt64(syn.vocabulary.count))]
            let len = 0.15 + 0.35 * unit()
            truth.append((w, t, t + len))
            t += len + (next() % 11 == 0 ? 1.2 : 0.05 + 0.2 * unit())
        }
        var steps: [Step] = []
        var c = TailCommitter()
        var audioEnd = 1.0
        for _ in 0..<syn.hops {
            let ws = c.windowStart(audioEnd: audioEnd)
            var words: [[Step.Word]] = []
            for (w, s, e) in truth where s >= ws && e <= audioEnd {
                let jitter = (unit() - 0.5) * 0.08
                var text = w
                let roll = next() % 20
                if roll == 0 { text = text.uppercased() } else if roll == 1 { text += "," } else if roll == 2 { text = String(text.reversed()) }
                let start: Double = ((s - ws + jitter) * 1000).rounded() / 1000
                let end: Double = ((e - ws + jitter) * 1000).rounded() / 1000
                words.append([.text(text), .number(start), .number(end)])
            }
            let step = Step(op: "ingest", windowStart: ws, audioEnd: audioEnd, words: words)
            _ = c.ingest(decode: step.timed, windowStart: ws, audioEnd: audioEnd)
            steps.append(step)
            audioEnd += 0.5 + 0.5 * unit()
        }
        return steps
    }
}
