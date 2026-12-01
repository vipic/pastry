import AppKit
import XCTest
@testable import Pastry

final class ForegroundWindowActivityTests: XCTestCase {
    @MainActor func testClosingOlderWindowDoesNotRestoreAccessoryUntilLastWindowCloses() {
        let activity = ForegroundWindowActivity()
        let settings = NSObject()
        let help = NSObject()
        activity.register(settings, currentPolicy: .accessory)
        activity.register(help, currentPolicy: .regular)

        XCTAssertEqual(activity.unregister(settings), .regular)
        XCTAssertNil(activity.unregister(settings))
        XCTAssertEqual(activity.unregister(help), .accessory)

        activity.register(settings, currentPolicy: .regular)
        XCTAssertEqual(activity.unregister(settings), .regular)
    }
}
