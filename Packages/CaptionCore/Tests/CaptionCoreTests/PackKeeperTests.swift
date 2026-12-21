import XCTest
@testable import CaptionCore

/// #387: Parakeet and the speaker labels arrive in the background; captions never wait, and nothing is fetched twice, for
/// the wrong language, or over mobile data unasked.
@MainActor
final class PackKeeperTests: XCTestCase {
    /// A download that ends when the test says so.
    final class Shop: @unchecked Sendable {
        private let lock = NSLock()
        private var here = Set<String>()
        private var open: [String: [CheckedContinuation<Void, Error>]] = [:]
        private var reports: [String: @Sendable (Double) -> Void] = [:]
        private(set) var asked: [String] = []
        private(set) var removed: [String] = []
        /// Ignores cancellation, as a download that had already finished would.
        var deaf = false

        func isReady(_ p: ModelPackID) -> Bool { lock.withLock { here.contains(p.id) } }
        func put(_ p: ModelPackID) { lock.withLock { _ = here.insert(p.id) } }
        func install(_ p: ModelPackID, _ progress: @escaping @Sendable (Double) -> Void) async throws {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    lock.withLock { asked.append(p.id); reports[p.id] = progress; open[p.id, default: []].append(c) }
                }
            } onCancel: { if !deaf { end(p, .failure(CancellationError())) } }
        }
        func report(_ p: ModelPackID, _ v: Double) { lock.withLock { reports[p.id] }?(v) }
        func end(_ p: ModelPackID, _ result: Result<Void, Error>) {
            let waiting: [CheckedContinuation<Void, Error>] = lock.withLock {
                if case .success = result { here.insert(p.id) }
                return open.removeValue(forKey: p.id) ?? []
            }
            for c in waiting { c.resume(with: result) }
        }
        func remove(_ p: ModelPackID) { lock.withLock { here.remove(p.id); removed.append(p.id) } }
    }

    private var arrived: [String] = []
    private func keeper(_ shop: Shop) -> PackKeeper {
        PackKeeper(isReady: { shop.isReady($0) }, install: { try await shop.install($0, $1) },
                   remove: { shop.remove($0) }, arrived: { [weak self] in self?.arrived.append($0.id) })
    }
    private func until(_ what: String, _ ok: @MainActor () -> Bool) async {
        for _ in 0..<400 { if ok() { return }; try? await Task.sleep(for: .milliseconds(5)) }
        XCTFail("never happened: \(what)")
    }
    private let english = ModelPackID.wanted(captions: Locale(identifier: "en-US"))
    private let japanese = ModelPackID.wanted(captions: Locale(identifier: "ja-JP"))

    func testWhatEachLanguageWants() {
        XCTAssertEqual(english, [.speakerLabels, .parakeet])
        XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: "ru-RU")), [.speakerLabels, .parakeet])
        XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: "he-IL")), [.speakerLabels, .hebrew])
        XCTAssertEqual(ModelPackID.wanted(captions: Locale(identifier: "el-GR")), [.speakerLabels, .greek], "Greek's own Parakeet, not Ultra too")
        XCTAssertEqual(japanese, [.speakerLabels], "a Japanese phone never gets Parakeet")
    }

    func testEachMissingPackIsAskedForOnceHoweverOftenItLooks() async {
        let shop = Shop(); let k = keeper(shop)
        for _ in 0..<5 { k.keep(english) }
        await until("both asked") { shop.asked.count == 2 }
        k.keep(english)
        shop.end(.parakeet, .success(())); shop.end(.speakerLabels, .success(()))
        await until("both arrived") { self.arrived.count == 2 }
        k.keep(english)
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(shop.asked.count, 2)
        XCTAssertNil(k.line)
        XCTAssertTrue(k.states.isEmpty)
    }

    func testAPackAlreadyHereIsNotAskedFor() async {
        let shop = Shop(); shop.put(.parakeet); let k = keeper(shop)
        k.keep(english)
        await until("speaker asked") { shop.asked == [ModelPackID.speakerLabels.id] }
        XCTAssertNil(k.states[ModelPackID.parakeet.id])
    }

    func testBetweenTwoParakeetLanguagesTheDownloadGoesOn() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(english)
        await until("asked") { shop.asked.count == 2 }
        k.keep(ModelPackID.wanted(captions: Locale(identifier: "de-DE")))
        shop.end(.parakeet, .success(()))
        await until("arrived") { self.arrived == [ModelPackID.parakeet.id] }
        XCTAssertEqual(shop.asked.count, 2)
        XCTAssertEqual(shop.removed, [])
    }

    /// #331: both are Parakeets of about 490 MB; switching language must never leave the phone fetching or keeping both.
    func testMovingToGreekMidDownloadStopsUltraAndFetchesOnlyGreek() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(english)
        await until("asked") { shop.asked.count == 2 }
        k.keep(ModelPackID.wanted(captions: Locale(identifier: "el-GR")))
        await until("Greek asked") { shop.asked.last == ModelPackID.greek.id }
        XCTAssertNil(k.states[ModelPackID.parakeet.id])
        shop.end(.greek, .success(()))
        await until("Greek arrived") { self.arrived == [ModelPackID.greek.id] }
        XCTAssertFalse(shop.isReady(.parakeet))
    }

    func testLeavingTheLanguageMidDownloadStopsIt() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(english)
        await until("asked") { shop.asked.count == 2 }
        k.keep(japanese)
        XCTAssertNil(k.states[ModelPackID.parakeet.id])
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(arrived, [])
        XCTAssertNil(k.states[ModelPackID.parakeet.id], "a cancelled download is not a failure")
    }

    func testAPackThatLandsAfterTheLanguageMovedOnIsRemoved() async {
        let shop = Shop(); shop.deaf = true; let k = keeper(shop)
        k.keep(english)
        await until("asked") { shop.asked.count == 2 }
        k.keep(japanese)
        shop.end(.parakeet, .success(()))
        await until("removed") { shop.removed == [ModelPackID.parakeet.id] }
        XCTAssertEqual(arrived, [], "never handed to the engine")
    }

    func testComingBackBeforeTheOldDownloadEndsKeepsThePack() async {
        let shop = Shop(); shop.deaf = true; let k = keeper(shop)
        k.keep(english); await until("asked") { shop.asked.count == 2 }
        k.keep(japanese); k.keep(english)
        await until("asked again") { shop.asked.count == 3 }
        shop.end(.parakeet, .success(()))
        await until("arrived") { self.arrived == [ModelPackID.parakeet.id] }
        XCTAssertEqual(shop.removed, [])
    }

    func testMobileDataWaitsAndAddsUpTheSizes() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(english); await until("asked") { shop.asked.count == 2 }
        for p in english { shop.end(p, .failure(ModelPackError.mobileData(bytes: p.expectedBytes))) }
        await until("both wait") { k.line == .waitingForWiFi(bytes: 498_047_025 + 97_094_254) }
        k.keep(english)
        await until("tries again when told") { shop.asked.count == 4 }
        // Looking again must not flash a progress bar while it's still waiting.
        XCTAssertEqual(k.line, .waitingForWiFi(bytes: 498_047_025 + 97_094_254))
    }

    func testOfflineSaysNothingAndTriesAgain() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(japanese); await until("asked") { shop.asked.count == 1 }
        shop.end(.speakerLabels, .failure(ModelPackError.offline))
        await until("failed") { k.states[ModelPackID.speakerLabels.id] == .failed(.offline) }
        XCTAssertNil(k.line)
        k.keep(japanese); await until("asked again") { shop.asked.count == 2 }
    }

    func testADamagedPackIsNotFetchedOverAndOver() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(japanese); await until("asked") { shop.asked.count == 1 }
        shop.end(.speakerLabels, .failure(ModelPackError.corrupt(problems: ["x"])))
        await until("failed") { k.states[ModelPackID.speakerLabels.id] == .failed(.failed) }
        for _ in 0..<5 { k.keep(japanese) }
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(shop.asked.count, 1, "498 MB again at every look would be worse than no pack")
    }

    func testAFullPhoneSaysSo() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(english); await until("asked") { shop.asked.count == 2 }
        shop.end(.parakeet, .failure(ModelPackError.lowDisk(needed: 2, free: 1)))
        await until("says so") { k.line == .noSpace(.parakeet) }
    }

    func testProgressShowsTheEngineAndNeverGoesBack() async {
        let shop = Shop(); let k = keeper(shop)
        k.keep(english); await until("asked") { shop.asked.count == 2 }
        shop.report(.speakerLabels, 0.9); shop.report(.parakeet, 0.41)
        await until("41%") { k.line == .downloading(.parakeet, 0.41) }
        shop.report(.parakeet, 0.2)
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(k.line, .downloading(.parakeet, 0.41))
        shop.end(.parakeet, .success(()))
        await until("speaker next") { k.line == .downloading(.speakerLabels, 0.9) }
    }
}
