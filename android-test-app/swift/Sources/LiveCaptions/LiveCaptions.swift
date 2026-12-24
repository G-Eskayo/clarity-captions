import CaptionCoreSlice
#if canImport(FoundationEssentials)
import FoundationEssentials   // Android: Foundation Essentials only, no ICU (#362's size variant)
#else
import Foundation
#endif

/// Words across JNI as one UTF-8 byte array (texts joined by U+001F) plus one double array (start, end per word).
/// A result is the final words, U+001E, then the open (volatile) words. Bytes, not Java strings: exact for every
/// script, including text outside the Basic Multilingual Plane (spike #362).
public enum WordCodec {
    public static let wordSeparator: UInt8 = 0x1F
    public static let groupSeparator: UInt8 = 0x1E

    public static func encode(_ words: [TimedWord]) -> (bytes: [UInt8], times: [Double]) {
        var bytes: [UInt8] = []
        var times: [Double] = []
        for (i, w) in words.enumerated() {
            if i > 0 { bytes.append(wordSeparator) }
            bytes += Array(w.text.utf8)
            times += [w.start, w.end]
        }
        return (bytes, times)
    }

    /// Words without a full (start, end) pair are dropped, never invented.
    public static func decode(_ bytes: [UInt8], times: [Double]) -> [TimedWord] {
        guard !bytes.isEmpty else { return [] }
        let texts = bytes.split(separator: wordSeparator, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        var out: [TimedWord] = []
        for (i, text) in texts.enumerated() where 2 * i + 1 < times.count {
            out.append(TimedWord(text: text, start: times[2 * i], end: times[2 * i + 1]))
        }
        return out
    }

    public static func encodeResult(final: [TimedWord], volatile: [TimedWord]) -> (bytes: [UInt8], times: [Double]) {
        let f = encode(final), v = encode(volatile)
        return (f.bytes + [groupSeparator] + v.bytes, f.times + v.times)
    }

    public static func decodeResult(_ bytes: [UInt8], times: [Double]) -> (final: [TimedWord], volatile: [TimedWord]) {
        guard let cut = bytes.firstIndex(of: groupSeparator) else { return (decode(bytes, times: times), []) }
        let final = decode(Array(bytes[..<cut]), times: times)
        let volatile = decode(Array(bytes[(cut + 1)...]), times: Array(times.dropFirst(2 * final.count)))
        return (final, volatile)
    }
}

/// A TailCommitter in a class, so JNI can hold it behind a handle between hops. Adds no logic of its own.
public final class LiveCommitterBox {
    private var committer = TailCommitter()
    public init() {}

    public var isSettled: Bool { committer.isSettled }
    public func windowStart(audioEnd: Double) -> Double { committer.windowStart(audioEnd: audioEnd) }

    public func ingest(decode: [TimedWord], windowStart: Double, audioEnd: Double) -> (final: [TimedWord], volatile: [TimedWord]) {
        committer.ingest(decode: decode, windowStart: windowStart, audioEnd: audioEnd)
    }

    public func finish(decode: [TimedWord], windowStart: Double) -> [TimedWord] {
        committer.finish(decode: decode, windowStart: windowStart)
    }

    /// The shared AdaptiveHop. `thermal` is ProcessInfo.ThermalState's raw value (0 nominal ... 3 critical); the
    /// app maps Android's thermal status onto it. Out-of-range values clamp.
    public static func hop(decodeTimes: [Double], thermal: Int) -> Double {
        let state = ProcessInfo.ThermalState(rawValue: min(3, max(0, thermal))) ?? .nominal
        return AdaptiveHop.next(decodeTimes: decodeTimes, thermal: state)
    }
}
