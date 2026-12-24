/// The same hop loop as the Kotlin app's step 4, but driven from Swift: no JNI. The difference is the boundary cost.
public enum Bench {
    public static func hops(_ n: Int) -> (nsPerHop: Double, finals: Int) {
        let words = ["שלום", "לכולם", "מה", "שלומכם", "היום", "Việt", "Nam"]
        let texts: [[UInt8]] = words.indices.map { i in
            Array((0..<12).map { words[(i + $0) % words.count] }.joined(separator: "\u{1F}").utf8)
        }
        let times: [Double] = (0..<24).map { (k: Int) -> Double in 0.1 + Double(k / 2) * 0.45 + Double(k % 2) * 0.3 }
        let live = LiveCommitter()
        for i in 0..<2_000 { _ = live.ingest(textsUTF8: texts[i % texts.count], times: times, windowStart: 0, audioEnd: 6) }
        var audioEnd = 6.0
        var finals = 0
        let clock = ContinuousClock()
        let start = clock.now
        for i in 0..<n {
            let ws = live.windowStart(audioEnd: audioEnd)
            finals += live.ingest(textsUTF8: texts[i % 2], times: times, windowStart: ws, audioEnd: audioEnd).final
            audioEnd += 0.5
        }
        let d = clock.now - start
        let ns = Double(d.components.seconds) * 1e9 + Double(d.components.attoseconds) / 1e9
        return (ns / Double(n), finals)
    }
}
