import CaptionCoreSlice

/// A TailCommitter in a class, so JNI can hold it behind a handle between calls.
public final class LiveCommitter {
    var committer = TailCommitter()
    public init() {}

    public func windowStart(audioEnd: Double) -> Double { committer.windowStart(audioEnd: audioEnd) }

    public func ingest(textsUTF8: [UInt8], times: [Double], windowStart: Double, audioEnd: Double) -> (final: Int, volatile: Int) {
        let texts = textsUTF8.isEmpty ? [] : textsUTF8.split(separator: 0x1F, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        var words: [TimedWord] = []
        for (i, text) in texts.enumerated() where 2 * i + 1 < times.count {
            words.append(TimedWord(text: text, start: times[2 * i], end: times[2 * i + 1]))
        }
        let r = committer.ingest(decode: words, windowStart: windowStart, audioEnd: audioEnd)
        return (r.final.count, r.volatile.count)
    }
}
