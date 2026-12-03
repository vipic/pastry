import AppKit
import XCTest
@testable import Pastry

final class ForegroundWindowActivityTests: XCTestCase {
    @MainActor func testDeferredCloseDoesNotDemoteReopenedSettings() {
        var applied: [NSApplication.ActivationPolicy] = []
        var pending: (@MainActor () -> Void)?
        let activity = ForegroundWindowActivity(apply: { applied.append($0) }, deferClose: { pending = $0 })
        activity.settingsOpened()
        activity.settingsClosed()
        XCTAssertEqual(applied, [.regular])
        activity.settingsOpened()
        pending?()
        XCTAssertFalse(applied.contains(.accessory))
        activity.settingsClosed()
        pending?()
        XCTAssertEqual(applied.last, .accessory)
    }
}
