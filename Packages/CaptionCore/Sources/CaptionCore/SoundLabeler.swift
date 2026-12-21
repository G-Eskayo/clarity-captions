import AVFoundation
import Foundation
import SoundAnalysis

/// On-device ambient sound recognition (ADR 0016) using the system-provided SNClassifySoundRequest.
/// Runs on its own serial queue, never blocks the audio thread. Emits each caption as it is due (`SoundLabelDetector`).
final class SoundLabeler: NSObject, @unchecked Sendable, SNResultsObserving {
    private static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    private let queue = DispatchQueue(label: "caption.sound-labeler")
    // Only on `queue`. `framesFed` is each buffer's place in the audio: without it every window claims to end at zero, and
    // nothing can tell a sound that goes on from one that stopped (#394).
    private var analyzer: SNAudioStreamAnalyzer?
    private var framesFed: AVAudioFramePosition = 0

    private let lock = NSLock()   // everything below; never held while the analyzer runs, which calls back into it
    private var detector = SoundLabelDetector()
    private var continuation: AsyncStream<SoundLabelKind>.Continuation?
    private var failure: Error?
    private var heardTo = 0.0

    /// Prepare the sound classifier. Must be called before feed().
    func prepare() throws {
        queue.async { [self] in
            do {
                let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
                let analyzer = SNAudioStreamAnalyzer(format: Self.format)
                try analyzer.add(request, withObserver: self)
                self.analyzer = analyzer
            } catch {
                lock.withLock { failure = error }
            }
        }
    }

    // MARK: - SNResultsObserving

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        let scores = result.classifications.map { (identifier: $0.identifier, confidence: $0.confidence) }
        lock.withLock {
            heardTo = result.timeRange.end.seconds
            for label in detector.heard(scores, at: heardTo) { continuation?.yield(label) }
        }
    }

    func requestDidComplete(_ request: SNRequest) {}

    func request(_ request: SNRequest, didFailWithError error: Error) {
        lock.withLock { failure = error }
    }

    /// Consume audio and emit recognized sounds through an async stream.
    /// The stream is non-throwing and never closes due to internal errors (errors are logged but don't terminate).
    func stream() -> AsyncStream<SoundLabelKind> {
        AsyncStream { continuation in lock.withLock { self.continuation = continuation } }
    }

    /// 16 kHz mono samples. Never blocks the audio thread: the classifier runs on its own serial queue.
    func feed(_ samples: [Float]) {
        queue.async { [self] in
            guard let analyzer, !samples.isEmpty,
                  let buffer = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buffer.floatChannelData else { return }
            channel[0].update(from: samples, count: samples.count)
            buffer.frameLength = AVAudioFrameCount(samples.count)
            analyzer.analyze(buffer, atAudioFramePosition: framesFed)
            framesFed += AVAudioFramePosition(samples.count)
        }
    }

    /// One line for dev diagnostics.
    var diagnostics: String {
        lock.withLock {
            "sound: heard to \(String(format: "%.1f", heardTo))s" + (failure.map { " ERR \($0)" } ?? "")
        }
    }

    func finish() {
        queue.sync {
            analyzer?.completeAnalysis()
            analyzer = nil
        }
        lock.withLock { continuation?.finish() }
    }
}
