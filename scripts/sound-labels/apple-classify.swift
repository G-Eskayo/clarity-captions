// Apple's SoundAnalysis classifier over WAV files, for the comparison with YAMNet (#161). macOS.
//   swiftc -O scripts/sound-labels/apple-classify.swift -o /tmp/apple-classify
//   /tmp/apple-classify out.json <window seconds, 0 = the app's default> a.wav b.wav ...
// Writes {file: {"window": s, "rows": [[window end in seconds, {identifier: confidence}], ...]}}, every window kept
// (confidence >= 0.05, the identifiers below, or every identifier with KEEP=all). Any file that fails stops the run with exit 1.
import AVFoundation
import Foundation
import SoundAnalysis

let wanted: Set<String> = ["laughter", "baby_laughter", "giggling", "snicker", "belly_laugh", "chuckle_chortle", "applause",
                           "clapping", "door_bell", "telephone_bell_ringing", "telephone", "ringtone", "knock"]
let keepAll = ProcessInfo.processInfo.environment["KEEP"] == "all"     // every sound it knows (#388)

final class Observer: NSObject, SNResultsObserving {
    var rows: [[Any]] = []
    var failure: Error?
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let r = result as? SNClassificationResult else { return }
        var scores: [String: Double] = [:]
        for c in r.classifications where c.confidence >= 0.05 && (keepAll || wanted.contains(c.identifier)) {
            scores[c.identifier] = (c.confidence * 10_000).rounded() / 10_000
        }
        rows.append([(r.timeRange.end.seconds * 1000).rounded() / 1000, scores])
    }
    func request(_ request: SNRequest, didFailWithError error: Error) { failure = error }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count > 3, let window = Double(args[2]) else { fail("usage: apple-classify OUT.json WINDOW file.wav ...") }
var out: [String: Any] = [:]
do {
    let known = try SNClassifySoundRequest(classifierIdentifier: .version1).knownClassifications
    let missing = wanted.subtracting(known)
    if !missing.isEmpty { FileHandle.standardError.write(Data("not in this classifier: \(missing.sorted())\n".utf8)) }
    for path in args[3...] {
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        if window > 0 { request.windowDuration = CMTime(seconds: window, preferredTimescale: 16_000) }
        let observer = Observer()
        let analyzer = try SNAudioFileAnalyzer(url: URL(fileURLWithPath: path))
        try analyzer.add(request, withObserver: observer)
        analyzer.analyze()
        if let failure = observer.failure { fail("\(path): \(failure)") }
        if observer.rows.isEmpty { fail("\(path): no windows") }
        out[path] = ["window": request.windowDuration.seconds, "overlap": request.overlapFactor, "rows": observer.rows]
    }
    try JSONSerialization.data(withJSONObject: out).write(to: URL(fileURLWithPath: args[1]))
} catch { fail("\(error)") }
