// Recordings through the app's own SoundLabeler, fed in microphone-sized pieces: what a user would see (#394). macOS.
//   S=Packages/CaptionCore/Sources/CaptionCore
//   swiftc -O -parse-as-library $S/SoundLabel.swift $S/SoundLabeler.swift scripts/sound-labels/live-replay.swift -o /tmp/live-replay
//   /tmp/live-replay out.json a.wav b.wav ...        16 kHz mono files
// Writes {file name: [[seconds of audio, caption], ...]}. A file that can't be read, or a classifier error, stops the run.
import AVFoundation
import Foundation

final class Heard: @unchecked Sendable {
    private let lock = NSLock()
    private var rows: [[Any]] = []
    func add(_ time: Double, _ label: String) { lock.withLock { rows.append([time, label]) } }
    var all: [[Any]] { lock.withLock { rows } }
}

@main struct LiveReplay {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count > 2 else { fatalError("usage: live-replay OUT.json file.wav ...") }
        let piece = 1365        // the microphone's 4096 frames at 48 kHz, after conversion to 16 kHz
        var out: [String: [[Any]]] = [:]
        for path in args[2...] {
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: path), commonFormat: .pcmFormatFloat32, interleaved: false)
            precondition(file.processingFormat.sampleRate == 16_000 && file.processingFormat.channelCount == 1, path)
            let all = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: all)
            let samples = UnsafeBufferPointer(start: all.floatChannelData![0], count: Int(all.frameLength))
            let labeler = SoundLabeler(), heard = Heard()
            try labeler.prepare()
            let stream = labeler.stream()
            func clock() -> Double { Double(labeler.diagnostics.split(separator: " ")[3].dropLast())! }
            let reader = Task { for await s in stream { heard.add(clock(), "\(s)") } }
            var fed = 0
            while fed < samples.count {
                let end = min(fed + piece, samples.count)
                labeler.feed(Array(samples[fed..<end]))
                fed = end
                // The classifier's windows are 3 s, every 1.5 s. Wait for each, so its captions get its time.
                let windows = (Double(fed) / 16_000 - 3) / 1.5
                guard windows >= 0 else { continue }
                let due = 3 + windows.rounded(.down) * 1.5
                if clock() < due - 0.05 {
                    while clock() < due - 0.05 {
                        if labeler.diagnostics.contains("ERR") { fatalError("\(path): \(labeler.diagnostics)") }
                        try await Task.sleep(nanoseconds: 200_000)
                    }
                    try await Task.sleep(nanoseconds: 500_000)
                }
            }
            labeler.finish()
            await reader.value
            out[(path as NSString).lastPathComponent] = heard.all
        }
        try JSONSerialization.data(withJSONObject: out, options: .sortedKeys).write(to: URL(fileURLWithPath: args[1]))
    }
}
