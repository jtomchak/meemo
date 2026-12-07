import Foundation
import XCTest

/// Guards the Sparkle settings in scripts/Info.plist: a broken feed URL or
/// public key silently strands every installed copy on its current version.
final class UpdateConfigTests: XCTestCase {
    private func infoPlist() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/Info.plist")
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func testFeedIsHTTPSOnGitHubPages() throws {
        let feed = try XCTUnwrap(infoPlist()["SUFeedURL"] as? String)
        XCTAssertEqual(feed, "https://jtomchak.github.io/meemo/appcast.xml")
    }

    func testPublicEdKeyIsA32ByteEd25519Key() throws {
        let key = try XCTUnwrap(infoPlist()["SUPublicEDKey"] as? String)
        XCTAssertEqual(Data(base64Encoded: key)?.count, 32)
    }

    func testBuildNumberIsNumericForSparkleComparison() throws {
        let build = try XCTUnwrap(infoPlist()["CFBundleVersion"] as? String)
        XCTAssertNotNil(Int(build), "Sparkle compares sparkle:version against CFBundleVersion")
    }
}
