import Foundation

/// One line on the Credits page, as approved in #120 (mock-up round3/04): a name and one short line, in the same
/// borderless style as the saved list. The full license texts (NOTICE.md) are one tap further and carry every notice.
public struct CreditsEntry: Identifiable, Equatable, Sendable {
    public let name: String
    public let line: String
    /// The ThirdPartyNotice this entry credits; nil for Apple's own frameworks, which need no notice.
    public let noticeID: String?
    public var id: String { name }

    public static var intro: String { String(localized: "Seal is built on free, open work by these people.") }

    public static var all: [CreditsEntry] {
        [
            CreditsEntry(name: "Apple Speech", line: String(localized: "Speech to text, on this phone."), noticeID: nil),
            CreditsEntry(name: "FluidAudio", line: String(localized: "Telling voices apart. Apache 2.0."), noticeID: "fluidaudio"),
            CreditsEntry(name: "Sortformer (NVIDIA)", line: String(localized: "The voice model. NVIDIA Open Model License."), noticeID: "sortformer"),
            CreditsEntry(name: "OpenDyslexic", line: String(localized: "Abbie Gonzalez. Bitstream Vera license."), noticeID: "opendyslexic"),
            CreditsEntry(name: "Atkinson Hyperlegible", line: String(localized: "Braille Institute. SIL Open Font License."),
                         noticeID: "atkinsonhyperlegible"),
        ]
    }

    /// Bundled works credited only in the full license texts (NOTICE.md), not on the page: the mock-up lists five.
    /// Parakeet Ultra (ADR 0025, build 7) is credited in full there; a line on the page waits for the owner (#150).
    /// The Hebrew (#220), Greek (#331), Hindi (#428) and Mandarin (#417) engines likewise, until the owner adds engine lines to the page.
    public static let coveredByFullLicenseTexts: Set<String> = ["parakeetultra", "hebrewzipformer", "greekparakeet",
                                                                 "hindiindicconformer", "mandarinxasr"]
}
