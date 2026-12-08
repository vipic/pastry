import Foundation
import XCTest

final class SigningConfigurationTests: XCTestCase {
    func testPackagedPlistsRequireExplicitOneTimeCodeFields() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        for script in ["deploy.sh", "release.sh"] {
            let contents = try String(contentsOf: root.appendingPathComponent(script), encoding: .utf8)
            let start = try XCTUnwrap(contents.range(of: "<?xml"), script)
            let end = try XCTUnwrap(contents.range(of: "</plist>", range: start.lowerBound..<contents.endIndex), script)
            let data = Data(contents[start.lowerBound..<end.upperBound].utf8)
            let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            XCTAssertEqual(plist["NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac"] as? Bool, true, script)
        }
    }
}
