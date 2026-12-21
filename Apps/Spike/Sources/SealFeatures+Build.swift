import CaptionCore

extension SealFeatures {
    /// This build's features (#346, ADR 0034), from the one flag `SEAL_TRANSLATION` in `Apps/Features.xcconfig`: NO for
    /// 1.1 (base captions only), YES for 1.2. A constant, so a build without translation compiles its paths away.
    static let build: SealFeatures = {
        #if SEAL_TRANSLATION
        .withTranslation
        #else
        .captionsOnly
        #endif
    }()
}
