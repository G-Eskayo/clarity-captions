import Foundation

/// A third-party library notice with license details for in-app display.
public struct ThirdPartyNotice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let licenseName: String
    public let licenseURL: URL
    public let note: String
    public let sourceURL: URL?

    public static let all: [ThirdPartyNotice] = [
        ThirdPartyNotice(
            id: "parakeetultra",
            name: "Parakeet Ultra",
            licenseName: "CC BY 4.0",
            licenseURL: URL(string: "https://creativecommons.org/licenses/by/4.0/")!,
            note: String(localized: "Speech-recognition model by Moondream, trained from NVIDIA Parakeet TDT 0.6B v3 and converted to CoreML format by FluidInference. Changed for Seal Speak: the encoder's weights are compressed to 6 bits."),
            sourceURL: URL(string: "https://huggingface.co/moondream/parakeet-ultra")
        ),
        ThirdPartyNotice(
            id: "hebrewzipformer",
            name: "Hebrew speech model (ivrit.ai zipformer)",
            licenseName: "CC BY 4.0",
            licenseURL: URL(string: "https://creativecommons.org/licenses/by/4.0/")!,
            note: String(localized: "Hebrew speech-recognition model by Yakov Kolani, published by ivrit.ai. Changed for Seal Speak: converted to Core ML, and the encoder's weights are compressed to 4 bits."),
            sourceURL: URL(string: "https://huggingface.co/ivrit-ai/zipformer2-66m-streaming-he")
        ),
        ThirdPartyNotice(
            id: "greekparakeet",
            name: "Greek speech model (Parakeet, myned-ai)",
            licenseName: "CC BY 4.0",
            licenseURL: URL(string: "https://creativecommons.org/licenses/by/4.0/")!,
            note: String(localized: "Greek speech-recognition model by myned-ai, fine-tuned from NVIDIA Parakeet TDT 0.6B v3. Changed for Seal Speak: converted to Core ML, and the encoder's weights are compressed to 6 bits."),
            sourceURL: URL(string: "https://huggingface.co/myned-ai/parakeet-tdt-0.6b-v3-greek")
        ),
        ThirdPartyNotice(
            id: "hindiindicconformer",
            name: "Hindi speech model (IndicConformer, AI4Bharat)",
            licenseName: "MIT",
            licenseURL: URL(string: "https://opensource.org/license/mit")!,
            note: String(localized: "Hindi speech-recognition model by AI4Bharat, exported to ONNX by OpenVoiceOS. Changed for Seal Speak: converted to Core ML, and the encoder's weights are compressed to 4 bits."),
            sourceURL: URL(string: "https://huggingface.co/ai4bharat/indicconformer_stt_hi_hybrid_ctc_rnnt_large")
        ),
        ThirdPartyNotice(
            id: "mandarinxasr",
            name: "Mandarin speech model (X-ASR zipformer)",
            licenseName: "Apache 2.0",
            licenseURL: URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!,
            note: String(localized: "Mandarin and English speech-recognition model by the X-ASR project (Gilgamesh-J). Changed for Seal Speak: converted to Core ML, and the encoder's weights are compressed to 6 bits."),
            sourceURL: URL(string: "https://github.com/Gilgamesh-J/X-ASR")
        ),
        ThirdPartyNotice(
            id: "sortformer",
            name: "Sortformer",
            // NVIDIA's model card, not the CoreML conversion's README (which says CC BY 4.0): #271.
            licenseName: "NVIDIA Open Model License",
            licenseURL: URL(string: "https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/")!,
            note: String(localized: "NVIDIA speaker-diarization model converted to CoreML format by FluidInference. Changed for Seal Speak: its weights are compressed to 6 bits. Licensed by NVIDIA Corporation under the NVIDIA Open Model License"),
            sourceURL: URL(string: "https://huggingface.co/nvidia/diar_streaming_sortformer_4spk-v2.1")
        ),
        ThirdPartyNotice(
            id: "fluidaudio",
            name: "FluidAudio",
            licenseName: "Apache 2.0",
            licenseURL: URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!,
            note: String(localized: "Seal Speak's code for running its speech and speaker models is adapted from this library."),
            sourceURL: URL(string: "https://github.com/FluidInference/FluidAudio")
        ),
        ThirdPartyNotice(
            id: "opendyslexic",
            name: "OpenDyslexic",
            licenseName: "Bitstream Vera License",
            licenseURL: URL(string: "https://github.com/antijingoist/open-dyslexic/blob/e98e98ce61/README.md#license")!,
            note: String(localized: "Font by Abbie Gonzalez (classic version 2.020, based on Bitstream Vera Sans), bundled in the app as a lettering choice."),
            sourceURL: URL(string: "https://github.com/antijingoist/open-dyslexic")
        ),
        ThirdPartyNotice(
            id: "atkinsonhyperlegible",
            name: "Atkinson Hyperlegible",
            licenseName: "SIL OFL 1.1",
            licenseURL: URL(string: "https://openfontlicense.org")!,
            note: String(localized: "Font by the Braille Institute of America, bundled in the app as a lettering choice."),
            sourceURL: URL(string: "https://github.com/googlefonts/atkinson-hyperlegible")
        ),
    ]
}
