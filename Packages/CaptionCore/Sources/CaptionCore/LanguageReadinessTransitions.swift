import Foundation

/// Tracks downloads and state transitions for a single language across all dimensions.
/// Reuses the race rules from CaptionLanguageSwitch and SpeechDownload.
public struct LanguageReadinessTransition: Equatable, Sendable {
    /// A download in progress or one that failed.
    public enum Download: Equatable, Sendable {
        case inProgress(progress: Double)
        case failed(TranslationDownloadProblem)
    }

    /// Current state of a single dimension (speech, translation, in-ear, Seal engine).
    private var downloads: [String: Download] = [:]

    public init() {}

    /// Call when a download starts for a dimension (e.g., "translation", "sealEngine").
    /// Returns true if a new download was started, false if one is already running for this dimension.
    /// Clears failed states to allow retry.
    public mutating func startDownload(for dimension: String) -> Bool {
        if case .inProgress = downloads[dimension] { return false }
        downloads[dimension] = .inProgress(progress: 0)
        return true
    }

    /// Update progress for a dimension's ongoing download, [0, 1]. Progress never goes backwards on screen.
    public mutating func updateProgress(_ p: Double, for dimension: String) {
        guard case let .inProgress(current) = downloads[dimension] else { return }
        downloads[dimension] = .inProgress(progress: max(current, min(p, 1)))
    }

    /// Mark a dimension's download as complete.
    public mutating func finishDownload(for dimension: String) {
        downloads.removeValue(forKey: dimension)
    }

    /// Mark a dimension's download as failed.
    public mutating func failDownload(_ problem: TranslationDownloadProblem, for dimension: String) {
        downloads[dimension] = .failed(problem)
    }

    /// Get the current download state for a dimension, or nil if nothing is happening.
    public func downloadState(for dimension: String) -> Download? {
        downloads[dimension]
    }

    /// Whether a dimension has a failed download waiting for retry.
    public func isFailed(for dimension: String) -> Bool {
        if case .failed = downloads[dimension] { return true }
        return false
    }

    /// Clear all failed states (called when the user retries).
    public mutating func clearFailures() {
        downloads = downloads.filter { _, state in
            if case .failed = state { return false }
            return true
        }
    }

    /// Cancel all in-progress downloads for a dimension (called when removal starts).
    public mutating func cancelDownload(for dimension: String) {
        downloads.removeValue(forKey: dimension)
    }
}

/// Builds a LanguageReadinessDimension from a fact and transition state.
public enum LanguageReadinessDimensionBuilder {
    /// Build a dimension's current state from facts and any in-flight transitions.
    /// Checks installed state first to handle cases where the system installed a resource
    /// (e.g., user downloaded through Settings) but a stale transition entry exists.
    public static func build(
        isAvailable: Bool,
        isInstalled: Bool,
        transition: LanguageReadinessTransition?,
        dimension: String,
        downloadSize: Int64 = 0
    ) -> LanguageReadinessDimension {
        guard isAvailable else { return .notOffered }

        if isInstalled { return .installed }

        if let transition, let download = transition.downloadState(for: dimension) {
            switch download {
            case .inProgress(let progress):
                return .downloading(progress: progress)
            case .failed(let problem):
                return .failed(problem)
            }
        }

        return .downloadable(size: downloadSize)
    }
}

/// Multiple languages' transitions, keyed by language identifier (BCP 47).
public final class LanguageReadinessTransitions: @unchecked Sendable {
    private let lock = NSLock()
    private var transitions: [String: LanguageReadinessTransition] = [:]

    public init() {}

    /// Get or create a transition state for a language.
    private func getOrCreateTransition(for locale: Locale) -> LanguageReadinessTransition {
        let key = CaptionLanguage.bcp47(locale)
        if let existing = transitions[key] {
            return existing
        }
        let new = LanguageReadinessTransition()
        transitions[key] = new
        return new
    }

    /// Start a download for a dimension of a language. Returns true if started, false if already running.
    public func startDownload(dimension: String, for locale: Locale) -> Bool {
        lock.withLock {
            var t = getOrCreateTransition(for: locale)
            let started = t.startDownload(for: dimension)
            if started { transitions[CaptionLanguage.bcp47(locale)] = t }
            return started
        }
    }

    /// Update progress for an ongoing download.
    public func updateProgress(_ progress: Double, dimension: String, for locale: Locale) {
        lock.withLock {
            var t = getOrCreateTransition(for: locale)
            t.updateProgress(progress, for: dimension)
            transitions[CaptionLanguage.bcp47(locale)] = t
        }
    }

    /// Mark a download as successfully finished.
    public func finishDownload(dimension: String, for locale: Locale) {
        lock.withLock {
            var t = getOrCreateTransition(for: locale)
            t.finishDownload(for: dimension)
            transitions[CaptionLanguage.bcp47(locale)] = t
        }
    }

    /// Mark a download as failed.
    public func failDownload(dimension: String, with problem: TranslationDownloadProblem, for locale: Locale) {
        lock.withLock {
            var t = getOrCreateTransition(for: locale)
            t.failDownload(problem, for: dimension)
            transitions[CaptionLanguage.bcp47(locale)] = t
        }
    }

    /// Get the current transition state for a language.
    public func transition(for locale: Locale) -> LanguageReadinessTransition {
        lock.withLock { getOrCreateTransition(for: locale) }
    }

    /// Clear all failed downloads for a language (called when user retries).
    public func clearFailures(for locale: Locale) {
        lock.withLock {
            var t = getOrCreateTransition(for: locale)
            t.clearFailures()
            transitions[CaptionLanguage.bcp47(locale)] = t
        }
    }

    /// Cancel all downloads for a language (called on removal).
    public func cancelAllDownloads(for locale: Locale) {
        lock.withLock {
            transitions.removeValue(forKey: CaptionLanguage.bcp47(locale))
        }
    }
}
