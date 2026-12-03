import AppKit
import XCTest
@testable import Pastry

final class ForegroundWindowActivityTests: XCTestCase {
    @MainActor func testLastSettingsCloseWaitsForActualHandoff() {
        var applied: [NSApplication.ActivationPolicy] = []
        var active = true, otherIsFront = false, hides = 0
        let activity = ForegroundWindowActivity(apply: { applied.append($0) }, isActive: { active },
            otherAppIsFrontmost: { otherIsFront }, hide: { hides += 1 }, deferClose: { $0() })
        activity.settingsOpened()
        activity.settingsClosed { false }
        XCTAssertEqual(hides, 1)
        active = false
        activity.finishHandoffIfReady()
        XCTAssertEqual(applied, [.regular])
        otherIsFront = true
        activity.finishHandoffIfReady()
        activity.finishHandoffIfReady()
        XCTAssertEqual(applied, [.regular, .accessory])
    }

    @MainActor func testReopeningAndAuxiliaryWindowsDoNotGetHidden() {
        var applied: [NSApplication.ActivationPolicy] = []
        var pending: (@MainActor () -> Void)?
        var otherIsFront = false
        let activity = ForegroundWindowActivity(apply: { applied.append($0) }, isActive: { false },
            otherAppIsFrontmost: { otherIsFront }, hide: { XCTFail("不应隐藏应用") }, deferClose: { pending = $0 })
        activity.settingsOpened()
        activity.settingsClosed { false }
        activity.settingsOpened()
        pending?()
        activity.settingsClosed { false }
        pending?()
        activity.settingsOpened()
        otherIsFront = true
        activity.finishHandoffIfReady()
        XCTAssertFalse(applied.contains(.accessory))
        otherIsFront = false
        activity.settingsClosed { true }
        pending?()
        XCTAssertEqual(applied.last, .accessory)
        XCTAssertFalse(activity.awaitingHandoff)
    }
}
