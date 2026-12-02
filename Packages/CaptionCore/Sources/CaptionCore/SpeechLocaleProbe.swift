import Foundation
import Speech

/// Captures the device's current speech locale support across Apple's speech APIs.
public enum SpeechLocaleProbe {
    /// Collect the current state of supported and installed speech locales on this device.
    /// Queries `SpeechTranscriber`, `DictationTranscriber`, `SFSpeechRecognizer`, and `AssetInventory`.
    public static func current() async -> SpeechLocaleReport {
        let now = ISO8601DateFormatter().string(from: Date())
        let osVersion: String = {
            #if os(iOS)
            let version = ProcessInfo.processInfo.operatingSystemVersion
            return "iOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
            #else
            let version = ProcessInfo.processInfo.operatingSystemVersion
            return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
            #endif
        }()

        let speechTranscriberSupported = await SpeechTranscriber.supportedLocales
            .map { $0.identifier(.bcp47) }
        let speechTranscriberInstalled = await SpeechTranscriber.installedLocales
            .map { $0.identifier(.bcp47) }
        let dictationTranscriberSupported = await DictationTranscriber.supportedLocales
            .map { $0.identifier(.bcp47) }
        let dictationTranscriberInstalled = await DictationTranscriber.installedLocales
            .map { $0.identifier(.bcp47) }
        let sfSpeechRecognizerSupported = SFSpeechRecognizer.supportedLocales()
            .map { $0.identifier(.bcp47) }
        // AssetInventory.maximumReservedLocales is available in iOS 27+; default to 0 if unavailable
        let maximumReservedLocales: Int
        if #available(iOS 27, macOS 27, *) {
            maximumReservedLocales = await AssetInventory.maximumReservedLocales
        } else {
            maximumReservedLocales = 0
        }

        return SpeechLocaleReport.build(
            os: osVersion,
            date: now,
            speechTranscriberSupported: speechTranscriberSupported,
            speechTranscriberInstalled: speechTranscriberInstalled,
            dictationTranscriberSupported: dictationTranscriberSupported,
            dictationTranscriberInstalled: dictationTranscriberInstalled,
            sfSpeechRecognizerSupported: sfSpeechRecognizerSupported,
            maximumReservedLocales: maximumReservedLocales
        )
    }
}
