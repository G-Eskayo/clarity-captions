import XCTest

/// The Mac app is sold separately from the iPhone/iPad app (ADR 0028, #176). App Store Connect joins platforms into one
/// Universal Purchase by bundle ID, so the two apps' IDs are what keeps the purchases apart.
final class AppStoreRecordTests: XCTestCase {
    private let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    /// Every PRODUCT_BUNDLE_IDENTIFIER an XcodeGen spec sets, in any target or configuration.
    private func bundleIDs(_ app: String, file: StaticString = #filePath, line: UInt = #line) throws -> [String] {
        let spec = repoRoot.appendingPathComponent("Apps/\(app)/project.yml")
        let text = try String(contentsOf: spec, encoding: .utf8)
        let ids = text.split(separator: "\n").compactMap { raw -> String? in
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
            guard let range = line.range(of: "PRODUCT_BUNDLE_IDENTIFIER:") else { return nil }
            return line[range.upperBound...].trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\"'")))
        }
        XCTAssertFalse(ids.isEmpty, "Apps/\(app)/project.yml sets no PRODUCT_BUNDLE_IDENTIFIER", file: file, line: line)
        return ids
    }

    func testIPhoneAndIPadKeepTheLiveRecordsBundleID() throws {
        // 1.0 is live on the App Store under this ID. Changing it would orphan every buyer's purchase.
        // The pack downloader (#337) is an extension inside the app, so it has its own ID under the app's.
        XCTAssertEqual(try bundleIDsByTarget("Spike"), ["CaptionSpike": ["com.gileskayo.captions"],
                                                       "SealPacksDownloader": ["com.gileskayo.captions.packs"]])
    }

    /// The same IDs, by the target (or scheme: any two-space key) that sets them, so two targets can't swap IDs unseen.
    private func bundleIDsByTarget(_ app: String) throws -> [String: Set<String>] {
        let text = try String(contentsOf: repoRoot.appendingPathComponent("Apps/\(app)/project.yml"), encoding: .utf8)
        var found: [String: Set<String>] = [:]
        var target = ""
        for raw in text.split(separator: "\n") {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
            if line.hasPrefix("  "), !line.hasPrefix("   "), let colon = line.firstIndex(of: ":") {
                target = line[..<colon].trimmingCharacters(in: .whitespaces)
            }
            guard let range = line.range(of: "PRODUCT_BUNDLE_IDENTIFIER:") else { continue }
            let id = line[range.upperBound...].trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\"'")))
            found[target, default: []].insert(id)
        }
        return found
    }

    func testMacHasItsOwnBundleIDInEveryConfiguration() throws {
        // A Debug or Release override back to the iPhone ID would put the Mac build on the iPhone record again.
        XCTAssertEqual(Set(try bundleIDs("Mac")), ["com.gileskayo.captions.mac"])
    }

    func testNoBundleIDIsSharedBetweenMacAndIPhone() throws {
        XCTAssertTrue(Set(try bundleIDs("Mac")).isDisjoint(with: try bundleIDs("Spike")),
                      "a shared bundle ID makes the Mac a free Universal Purchase for iPhone buyers")
    }
    func testEveryIPhoneBundleHasADisplayName() throws {
        // App Store Connect refuses an upload when any bundle inside the app, the pack downloader too, has no
        // CFBundleDisplayName (build 11 was turned away for it). Each target that sets an ID must also set the name.
        let text = try String(contentsOf: repoRoot.appendingPathComponent("Apps/Spike/project.yml"), encoding: .utf8)
        var named: [String: Bool] = [:]
        var target = ""
        for raw in text.split(separator: "\n") {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
            if line.hasPrefix("  "), !line.hasPrefix("   "), let colon = line.firstIndex(of: ":") {
                target = line[..<colon].trimmingCharacters(in: .whitespaces)
            }
            if line.contains("PRODUCT_BUNDLE_IDENTIFIER:") { named[target] = named[target] ?? false }
            if line.contains("INFOPLIST_KEY_CFBundleDisplayName:") { named[target] = true }
        }
        XCTAssertEqual(named, ["CaptionSpike": true, "SealPacksDownloader": true])
    }
}
