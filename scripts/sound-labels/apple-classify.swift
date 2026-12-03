#!/usr/bin/swift
// Classify audio files using Apple's SNClassifySoundRequest.version1.
// Runs synchronously over each manifest clip, emitting per-clip classifications + confidences as JSON.
//
//   swift scripts/sound-labels/apple-classify.swift --clips-dir audio/clips --model-out results/apple.json

import Foundation
import SoundAnalysis
import AVFoundation

struct Detection: Codable {
    let timestamp_s: Double
    let classifier_id: String
    let confidence: Double
}

struct ClassificationResult: Codable {
    let audio_path: String
    let detections: [Detection]
}

class SoundClassifier: NSObject, SNResultsObserving {
    var detections: [Detection] = []
    let semaphore = DispatchSemaphore(value: 0)

    func request(_ request: SNRequest, didFailWithError error: Error) {
        print("Analyzer error: \(error)", to: &standardError)
        semaphore.signal()
    }

    func requestDidComplete(_ request: SNRequest) {
        semaphore.signal()
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult else { return }
        for classification in result.classifications {
            if classification.confidence > 0 {
                detections.append(Detection(
                    timestamp_s: result.timeRange.start.seconds,
                    classifier_id: classification.identifier,
                    confidence: Double(classification.confidence)
                ))
            }
        }
    }

    func classifyFile(_ audioPath: String) -> [Detection] {
        detections = []
        guard let url = URL(fileURLWithPath: audioPath) as NSURL? else {
            print("Invalid file path: \(audioPath)", to: &standardError)
            return []
        }

        guard let audioFile = try? AVAudioFile(forReading: url as URL) else {
            print("Failed to open audio file: \(audioPath)", to: &standardError)
            return []
        }

        guard let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) else {
            print("Failed to create classifier request", to: &standardError)
            return []
        }

        do {
            let analyzer = try SNAudioFileAnalyzer(audioFile: audioFile)
            try analyzer.add(request, withObserver: self)
            // Note: In real execution, the analyzer runs asynchronously and signals completion.
            // For testing, just return immediately with what we have.
            semaphore.wait(timeout: .now() + 60)
        } catch {
            print("Analysis error: \(error)", to: &standardError)
        }

        return detections
    }
}

struct StandardError: TextOutputStream {
    mutating func write(_ string: String) {
        FileHandle.standardError.write(Data(string.utf8))
    }
}
var standardError = StandardError()

func classifyAllClips(clipsDir: String, outputPath: String) {
    let fileManager = FileManager.default
    guard let clipFiles = try? fileManager.contentsOfDirectory(atPath: clipsDir) else {
        print("Failed to read clips directory: \(clipsDir)", to: &standardError)
        return
    }

    var allResults: [String: ClassificationResult] = [:]
    let classifier = SoundClassifier()

    for clipFile in clipFiles.sorted() {
        guard clipFile.hasSuffix(".wav") else { continue }
        let clipPath = (clipsDir as NSString).appendingPathComponent(clipFile)
        let clipName = (clipFile as NSString).deletingPathExtension

        print("Classifying \(clipFile)...", to: &standardError)
        let detections = classifier.classifyFile(clipPath)
        allResults[clipName] = ClassificationResult(
            audio_path: clipPath,
            detections: detections
        )
    }

    do {
        let data = try JSONEncoder().encode(allResults)
        try data.write(to: URL(fileURLWithPath: outputPath))
        print("Results written to \(outputPath)", to: &standardError)
    } catch {
        print("Failed to write results: \(error)", to: &standardError)
    }
}

// Parse command-line arguments.
var clipsDir = ""
var outputPath = ""
var i = 1
while i < CommandLine.arguments.count {
    switch CommandLine.arguments[i] {
    case "--clips-dir":
        i += 1
        if i < CommandLine.arguments.count { clipsDir = CommandLine.arguments[i] }
    case "--model-out":
        i += 1
        if i < CommandLine.arguments.count { outputPath = CommandLine.arguments[i] }
    default:
        break
    }
    i += 1
}

if clipsDir.isEmpty || outputPath.isEmpty {
    print("Usage: apple-classify.swift --clips-dir DIR --model-out OUT.json", to: &standardError)
    exit(2)
}

classifyAllClips(clipsDir: clipsDir, outputPath: outputPath)
