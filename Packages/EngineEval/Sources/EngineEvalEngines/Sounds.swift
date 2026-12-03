import AVFoundation
import CaptionCore
import EngineEvalKit
import Foundation
import SoundAnalysis

/// `engine-eval sounds` (#259): Apple's SoundAnalysis framework classifier over manifest clips,
/// emitting one JSONL classification event per result.
public enum SoundEval {
    public enum Failure: Error, CustomStringConvertible {
        case notSixteenKMono(Double, UInt32)
        case emptyManifest
        public var description: String {
            switch self {
            case .notSixteenKMono(let sr, let ch): "audio must be 16 kHz mono (got \(sr) Hz, \(ch) channels)"
            case .emptyManifest: "manifest is empty"
            }
        }
    }

    /// One classification event from the engine.
    struct ClassificationEvent: Codable {
        var clip_id: String
        let engine: String  // "apple"
        let model: String  // "apple-soundanalysis-v1"
        let sound_id: String  // classifier output: "laughter", "applause", etc.
        let confidence: Double  // 0.0–1.0
        let threshold: Double  // 0.65
        let window_seconds: Double  // internal; not exposed by the API
        let hop_seconds: Double  // internal; not exposed by the API
        let window_start_s: Double  // start time of the classification window
        let window_end_s: Double  // end time of the classification window
    }

    /// Wrapper to hold results from SNClassifySoundRequest.
    final class ClassificationCollector: NSObject, SNResultsObserving {
        var results: [SNClassificationResult] = []
        var lastError: Error?

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            results.append(result)
        }

        func requestDidComplete(_ request: SNRequest) {}

        func request(_ request: SNRequest, didFailWithError error: Error) {
            lastError = error
        }
    }

    /// Classify one clip. Reuses the same .version1 classifier as SoundLabeler in production.
    static func classifyClip(audio: AVAudioFile, threshold: Double = 0.65) throws -> [ClassificationEvent] {
        let audioFormat = audio.processingFormat
        guard audioFormat.sampleRate == 16_000, audioFormat.channelCount == 1 else {
            throw Failure.notSixteenKMono(audioFormat.sampleRate, audioFormat.channelCount)
        }

        // Set up the analyzer and classifier.
        let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        let analyzer = SNAudioStreamAnalyzer(format: audioFormat)
        let collector = ClassificationCollector()
        try analyzer.add(request, withObserver: collector)

        // Read window and hop values from the request to report actual parameters.
        let windowDurationCM = request.windowDuration
        let windowDuration = Double(windowDurationCM.value) / Double(windowDurationCM.timescale)
        let hopDuration = windowDuration * Double(1 - request.overlapFactor)

        // Feed audio into the analyzer in chunks to avoid massive allocations.
        // Use 1-second chunks at 16 kHz = 16,000 frames.
        let chunkFrames: AVAudioFrameCount = 16_000
        var currentFrame: AVAudioFramePosition = 0

        while currentFrame < audio.length {
            let framesToRead = min(chunkFrames, AVAudioFrameCount(audio.length - currentFrame))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: framesToRead) else {
                throw NSError(domain: "AVAudioPCMBuffer", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate audio buffer"])
            }

            try audio.read(into: buffer, frameCount: framesToRead)
            analyzer.analyze(buffer, atAudioFramePosition: currentFrame)
            currentFrame += Int64(framesToRead)
        }

        analyzer.completeAnalysis()

        // Convert results to classification events.
        var events: [ClassificationEvent] = []
        for result in collector.results {
            let windowStartS = Double(result.timeRange.start.value) / Double(result.timeRange.start.timescale)
            let windowEndS = Double(result.timeRange.end.value) / Double(result.timeRange.end.timescale)

            for classification in result.classifications {
                let identifier = classification.identifier
                let confidence = Double(classification.confidence)

                // Map to SoundLabelKind; skip if unknown.
                guard let kind = SoundLabelKind(classifierIdentifier: identifier) else { continue }

                if confidence >= threshold {
                    events.append(ClassificationEvent(
                        clip_id: "",  // will be filled by caller
                        engine: "apple",
                        model: "apple-soundanalysis-v1",
                        sound_id: kind.displayText.lowercased().replacingOccurrences(of: " ", with: "_"),
                        confidence: confidence,
                        threshold: threshold,
                        window_seconds: windowDuration,
                        hop_seconds: hopDuration,
                        window_start_s: windowStartS,
                        window_end_s: windowEndS
                    ))
                }
            }
        }

        // Check for analyzer errors.
        if let error = collector.lastError {
            throw error
        }

        return events
    }

    /// Run the classifier over all clips in a manifest, write JSONL results.
    public static func run(manifest: URL, out: URL) async throws {
        let manifestDir = manifest.deletingLastPathComponent()
        let encoder = JSONEncoder()

        // Load and parse manifest.
        let manifestData = try Data(contentsOf: manifest)
        let lines = String(data: manifestData, encoding: .utf8)?.split(separator: "\n").map(String.init) ?? []
        guard !lines.isEmpty else { throw Failure.emptyManifest }

        var outputLines: [String] = []
        var errorCount = 0
        var processedCount = 0

        for line in lines where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let clip = try? JSONDecoder().decode([String: AnyCodable].self, from: Data(line.utf8)) else {
                errorCount += 1
                continue
            }

            guard let clipId = clip["clip_id"]?.stringValue else {
                errorCount += 1
                continue
            }

            guard let filePath = clip["file"]?.stringValue else {
                errorCount += 1
                continue
            }

            let audioPath = manifestDir.appendingPathComponent(filePath)

            do {
                let audioFile = try AVAudioFile(forReading: audioPath)
                var events = try classifyClip(audio: audioFile, threshold: 0.65)

                // Fill in clip ID for each event.
                for i in events.indices {
                    events[i].clip_id = clipId
                }

                // Encode to JSONL.
                for event in events {
                    if let jsonData = try? encoder.encode(event),
                       let jsonString = String(data: jsonData, encoding: .utf8) {
                        outputLines.append(jsonString)
                    }
                }
                processedCount += 1
            } catch {
                print("WARNING: clip \(clipId): \(error)", to: &standardError)
                errorCount += 1
            }
        }

        // Write output.
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        let outputText = outputLines.joined(separator: "\n") + (outputLines.isEmpty ? "" : "\n")
        try outputText.write(to: out, atomically: true, encoding: .utf8)

        print("Apple SoundAnalysis: processed \(processedCount) clips, \(outputLines.count) events, \(errorCount) errors -> \(out.path)")
    }
}

/// Helper for JSON encoding/decoding mixed types.
private struct AnyCodable: Codable {
    let value: Any

    init(_ value: Any) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            value = intVal
        } else if let doubleVal = try? container.decode(Double.self) {
            value = doubleVal
        } else if let stringVal = try? container.decode(String.self) {
            value = stringVal
        } else if let boolVal = try? container.decode(Bool.self) {
            value = boolVal
        } else if let arrayVal = try? container.decode([AnyCodable].self) {
            value = arrayVal.map { $0.value }
        } else if let dictVal = try? container.decode([String: AnyCodable].self) {
            value = dictVal.mapValues { $0.value }
        } else {
            value = NSNull()
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        if let intVal = value as? Int {
            try container.encode(intVal)
        } else if let doubleVal = value as? Double {
            try container.encode(doubleVal)
        } else if let stringVal = value as? String {
            try container.encode(stringVal)
        } else if let boolVal = value as? Bool {
            try container.encode(boolVal)
        } else {
            try container.encodeNil()
        }
    }

    var stringValue: String? { value as? String }
}

extension FileHandle: TextOutputStream {
    public func write(_ string: String) {
        guard let data = string.data(using: .utf8) else { return }
        self.write(data)
    }
}

private var standardError = FileHandle.standardError
