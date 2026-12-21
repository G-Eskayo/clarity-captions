import Foundation

/// Why the one-time speech download didn't finish, in words a first-time user can act on (ADR 0013).
public enum DownloadProblem: Equatable, Sendable {
    case offline
    /// Nothing moved for a long stretch: a dead connection, or a download that never started.
    case stalled
    case failed
    /// The device is too full for the download (#337).
    case noSpace
    /// A big download on mobile data: it waits for Wi-Fi unless the user says otherwise (#387; owner, #200 `cellular`).
    case mobileData(bytes: Int64)

    /// What the button under it does.
    public var button: String {
        if case .mobileData = self { return String(localized: "Use mobile data") }
        return String(localized: "Try again")
    }

    /// Whole megabytes: "595 MB", not "595.1 MB".
    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(1, (bytes + 500_000) / 1_000_000) * 1_000_000, countStyle: .file)
    }

    public var message: String { message(language: String(localized: "English")) }

    /// #37: the offline words name the language being downloaded.
    public func message(language: String) -> String {
        switch self {
        case .offline: String(format: String(localized: "Seal needs the internet once, for Apple's %@ speech files. Turn on Wi-Fi and try again."), language)
        case .stalled: String(localized: "The download stopped moving. Check that Wi-Fi is on and try again.")
        case .failed: String(localized: "Seal couldn't finish the download. Check that Wi-Fi is on and try again.")
        case .noSpace: String(format: String(localized: "Not enough space for %@. Free up some space and try again."), language)
        case .mobileData(let bytes): String(format: String(localized: "Waiting for Wi-Fi · %@"), Self.size(bytes))
        }
    }

    static func from(_ error: Error) -> DownloadProblem {
        if let pack = error as? ModelPackError { return pack.problem }   // Seal's own packs (#337)
        let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
                                                 .cannotFindHost, .cannotConnectToHost, .timedOut, .internationalRoamingOff]
        if let url = error as? URLError, offlineCodes.contains(url.code) { return .offline }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain, ns.code == CocoaError.fileWriteOutOfSpace.rawValue { return .noSpace }
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(ENOSPC) { return .noSpace }
        if ns.domain == NSURLErrorDomain, offlineCodes.contains(URLError.Code(rawValue: ns.code)) { return .offline }
        return .failed
    }
}

public enum DownloadOutcome: Equatable, Sendable {
    case installed
    case failed(DownloadProblem)
    /// A download is already in progress; nothing new was started.
    case alreadyRunning
}

/// Counts watchdog ticks with no forward progress. Progress that goes backwards is not movement.
struct StallWatch {
    let limit: Int
    private var best = -Double.infinity
    private var flatTicks = 0
    init(limit: Int) { self.limit = limit }

    /// Returns true once progress hasn't moved forward for more than `limit` ticks in a row.
    mutating func tick(progress: Double) -> Bool {
        if progress > best { best = progress; flatTicks = 0; return false }
        flatTicks += 1
        return flatTicks >= limit
    }
}

/// Runs the speech download (#81) so it always ends: installed, or a plain-words problem the screen can show with
/// Try again. One download at a time; a stalled one is abandoned (and cancelled) rather than waited on.
public final class SpeechDownload: @unchecked Sendable {
    public typealias Install = @Sendable (_ progress: @escaping @Sendable (Double) -> Void) async throws -> Void

    private let install: Install
    private let tick: Duration
    private let stallTicks: Int
    private let sleep: @Sendable (Duration) async -> Void
    private let lock = NSLock()
    private var running = false

    /// Default: give up after 90 seconds without any forward progress.
    public init(install: @escaping Install,
                tick: Duration = .seconds(1),
                stallTicks: Int = 90,
                sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.install = install
        self.tick = tick
        self.stallTicks = stallTicks
        self.sleep = sleep
    }

    /// The real download of Apple's English speech files.
    public static func english() -> SpeechDownload { language(Locale(identifier: "en-US")) }

    /// The real download of Apple's speech files for one caption language (#37).
    public static func language(_ locale: Locale) -> SpeechDownload {
        SpeechDownload(install: { progress in try await SpeechModelInstaller.install(locale: locale, onProgress: progress) })
    }

    public func run(onProgress: @escaping @Sendable (Double) -> Void) async -> DownloadOutcome {
        let started: Bool = lock.withLock { if running { return false }; running = true; return true }
        guard started else { return .alreadyRunning }
        defer { lock.withLock { running = false } }

        let latest = Latest()
        let once = FirstWins()
        let install = self.install
        return await withCheckedContinuation { continuation in
            let work = Task {
                do {
                    try await install { p in latest.set(p); onProgress(p) }
                    if once.claim() { continuation.resume(returning: .installed) }
                } catch {
                    if once.claim() { continuation.resume(returning: .failed(DownloadProblem.from(error))) }
                }
            }
            Task { [tick, stallTicks, sleep] in
                var watch = StallWatch(limit: stallTicks)
                while !work.isCancelled {
                    await sleep(tick)
                    if once.isClaimed { return }
                    if watch.tick(progress: latest.value) {
                        if once.claim() { work.cancel(); continuation.resume(returning: .failed(.stalled)) }
                        return
                    }
                }
            }
        }
    }
}

private final class Latest: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = 0.0
    func set(_ v: Double) { lock.withLock { stored = v } }
    var value: Double { lock.withLock { stored } }
}

/// Lets exactly one of several racing tasks resume a continuation.
private final class FirstWins: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool { lock.withLock { if claimed { return false }; claimed = true; return true } }
    var isClaimed: Bool { lock.withLock { claimed } }
}
