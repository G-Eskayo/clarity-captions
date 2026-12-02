import Foundation

/// A snapshot of the device's available speech recognition locales across Apple's speech APIs.
/// Exported as JSON with dotted CodingKeys matching the macOS probe's format.
public struct SpeechLocaleReport: Codable, Equatable, Sendable {
    /// ISO 8601 timestamp when this report was captured.
    public let date: String
    /// Operating system identifier and version (e.g., "iOS 27.0", "macOS 26.5.1").
    public let os: String
    /// Locales from `SpeechTranscriber.supportedLocales` (the Parakeet engine's available languages).
    public let speechTranscriberSupported: [String]
    /// Locales from `SpeechTranscriber.installedLocales` (downloaded models).
    public let speechTranscriberInstalled: [String]
    /// Locales from `DictationTranscriber.supportedLocales`.
    public let dictationTranscriberSupported: [String]
    /// Locales from `DictationTranscriber.installedLocales`.
    public let dictationTranscriberInstalled: [String]
    /// Locales from `SFSpeechRecognizer.supportedLocales()`.
    public let sfSpeechRecognizerSupported: [String]
    /// Maximum number of speech models that can be reserved on this device (a platform limit).
    public let maximumReservedLocales: Int

    enum CodingKeys: String, CodingKey {
        case date
        case os
        case speechTranscriberSupported = "SpeechTranscriber.supportedLocales"
        case speechTranscriberInstalled = "SpeechTranscriber.installedLocales"
        case dictationTranscriberSupported = "DictationTranscriber.supportedLocales"
        case dictationTranscriberInstalled = "DictationTranscriber.installedLocales"
        case sfSpeechRecognizerSupported = "SFSpeechRecognizer.supportedLocales"
        case maximumReservedLocales = "AssetInventory.maximumReservedLocales"
    }

    public init(
        date: String,
        os: String,
        speechTranscriberSupported: [String],
        speechTranscriberInstalled: [String],
        dictationTranscriberSupported: [String],
        dictationTranscriberInstalled: [String],
        sfSpeechRecognizerSupported: [String],
        maximumReservedLocales: Int
    ) {
        self.date = date
        self.os = os
        self.speechTranscriberSupported = speechTranscriberSupported
        self.speechTranscriberInstalled = speechTranscriberInstalled
        self.dictationTranscriberSupported = dictationTranscriberSupported
        self.dictationTranscriberInstalled = dictationTranscriberInstalled
        self.sfSpeechRecognizerSupported = sfSpeechRecognizerSupported
        self.maximumReservedLocales = maximumReservedLocales
    }

    /// Build a report from raw locale lists and platform data.
    /// Deduplicates and sorts each locale list.
    public static func build(
        os: String,
        date: String,
        speechTranscriberSupported: [String],
        speechTranscriberInstalled: [String],
        dictationTranscriberSupported: [String],
        dictationTranscriberInstalled: [String],
        sfSpeechRecognizerSupported: [String],
        maximumReservedLocales: Int
    ) -> SpeechLocaleReport {
        SpeechLocaleReport(
            date: date,
            os: os,
            speechTranscriberSupported: Array(Set(speechTranscriberSupported)).sorted(),
            speechTranscriberInstalled: Array(Set(speechTranscriberInstalled)).sorted(),
            dictationTranscriberSupported: Array(Set(dictationTranscriberSupported)).sorted(),
            dictationTranscriberInstalled: Array(Set(dictationTranscriberInstalled)).sorted(),
            sfSpeechRecognizerSupported: Array(Set(sfSpeechRecognizerSupported)).sorted(),
            maximumReservedLocales: maximumReservedLocales
        )
    }

    /// Compute the difference between this report and an earlier one.
    /// Returns added and removed locales for each source.
    public func speechDifferences(from baseline: SpeechLocaleReport) -> SpeechLocaleDifference {
        SpeechLocaleDifference(
            speechTranscriberSupportedAdded: Set(speechTranscriberSupported).subtracting(baseline.speechTranscriberSupported),
            speechTranscriberSupportedRemoved: Set(baseline.speechTranscriberSupported).subtracting(speechTranscriberSupported),
            speechTranscriberInstalledAdded: Set(speechTranscriberInstalled).subtracting(baseline.speechTranscriberInstalled),
            speechTranscriberInstalledRemoved: Set(baseline.speechTranscriberInstalled).subtracting(speechTranscriberInstalled),
            dictationTranscriberSupportedAdded: Set(dictationTranscriberSupported).subtracting(baseline.dictationTranscriberSupported),
            dictationTranscriberSupportedRemoved: Set(baseline.dictationTranscriberSupported).subtracting(dictationTranscriberSupported),
            dictationTranscriberInstalledAdded: Set(dictationTranscriberInstalled).subtracting(baseline.dictationTranscriberInstalled),
            dictationTranscriberInstalledRemoved: Set(baseline.dictationTranscriberInstalled).subtracting(dictationTranscriberInstalled),
            sfSpeechRecognizerSupportedAdded: Set(sfSpeechRecognizerSupported).subtracting(baseline.sfSpeechRecognizerSupported),
            sfSpeechRecognizerSupportedRemoved: Set(baseline.sfSpeechRecognizerSupported).subtracting(sfSpeechRecognizerSupported),
            maximumReservedLocalesChanged: maximumReservedLocales != baseline.maximumReservedLocales
        )
    }
}

/// The difference between two SpeechLocaleReports, broken down by source.
public struct SpeechLocaleDifference: Sendable {
    public let speechTranscriberSupportedAdded: Set<String>
    public let speechTranscriberSupportedRemoved: Set<String>
    public let speechTranscriberInstalledAdded: Set<String>
    public let speechTranscriberInstalledRemoved: Set<String>
    public let dictationTranscriberSupportedAdded: Set<String>
    public let dictationTranscriberSupportedRemoved: Set<String>
    public let dictationTranscriberInstalledAdded: Set<String>
    public let dictationTranscriberInstalledRemoved: Set<String>
    public let sfSpeechRecognizerSupportedAdded: Set<String>
    public let sfSpeechRecognizerSupportedRemoved: Set<String>
    public let maximumReservedLocalesChanged: Bool

    public var hasAnyChange: Bool {
        !speechTranscriberSupportedAdded.isEmpty ||
        !speechTranscriberSupportedRemoved.isEmpty ||
        !speechTranscriberInstalledAdded.isEmpty ||
        !speechTranscriberInstalledRemoved.isEmpty ||
        !dictationTranscriberSupportedAdded.isEmpty ||
        !dictationTranscriberSupportedRemoved.isEmpty ||
        !dictationTranscriberInstalledAdded.isEmpty ||
        !dictationTranscriberInstalledRemoved.isEmpty ||
        !sfSpeechRecognizerSupportedAdded.isEmpty ||
        !sfSpeechRecognizerSupportedRemoved.isEmpty ||
        maximumReservedLocalesChanged
    }
}

/// Export format for a SpeechLocaleReport (JSON and file naming).
public enum SpeechLocaleReportExport {
    /// Encode the report as JSON.
    public static func json(_ report: SpeechLocaleReport) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        return String(decoding: data, as: UTF8.self)
    }

    /// Encode the report as UTF-8 data.
    public static func data(_ report: SpeechLocaleReport) throws -> Data {
        try Data(json(report).utf8)
    }

    /// Generate a file name for the report based on the OS and date (ISO 8601 → dashes, no colons).
    public static func fileName(for report: SpeechLocaleReport) -> String {
        let isoDate = report.date
        let dateOnly = isoDate.prefix(10)
        let os = report.os.replacingOccurrences(of: " ", with: "-")
        return "speech-locales-\(os)-\(dateOnly).json"
    }
}
