import Foundation

/// In-ear voice readiness check: only offers languages where the voice is installed.
public enum InEarVoiceReadiness {
    /// Check whether a language can be used for in-ear voice from its readiness.
    public static func canUse(_ readiness: LanguageReadiness) -> Bool {
        if case .installed = readiness.inEarVoice { return true }
        return false
    }

    /// Filter a list of languages to only those ready for in-ear voice.
    public static func readyLanguages(_ readiness: (Locale) -> LanguageReadiness, from candidates: [Locale]) -> [Locale] {
        candidates.filter { canUse(readiness($0)) }
    }
}

/// Caption language readiness check: only offers languages where speech is installed.
public enum CaptionLanguageReadiness {
    /// Check whether a language can be used for captions from its readiness.
    public static func canCaption(_ readiness: LanguageReadiness) -> Bool {
        if case .installed = readiness.speech { return true }
        return false
    }

    /// Filter a list of languages to only those ready for captioning.
    public static func readyLanguages(_ readiness: (Locale) -> LanguageReadiness, from candidates: [Locale]) -> [Locale] {
        candidates.filter { canCaption(readiness($0)) }
    }
}

/// Translation readiness check: only offers pairs where both directions are ready.
public enum TranslationReadiness {
    /// Check whether a language can be used as a translation target from its readiness.
    public static func canTranslateTo(_ readiness: LanguageReadiness) -> Bool {
        if case .installed = readiness.translation { return true }
        return false
    }

    /// Filter a list of languages to only those ready for translation targets.
    public static func readyTargets(_ readiness: (Locale) -> LanguageReadiness, from candidates: [Locale]) -> [Locale] {
        candidates.filter { canTranslateTo(readiness($0)) }
    }
}
