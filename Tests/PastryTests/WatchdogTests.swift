import XCTest
@testable import Pastry

final class WatchdogTests: XCTestCase {
    @MainActor
    func testFirstTickRunsOffMainActor() {
        let fired = expectation(description: "后台定时器首次触发")
        fired.assertForOverFulfill = false // 定时器会重复触发，只验证第一次回调。
        let queue = DispatchQueue(label: "pastry.tests.watchdog")
        let timer = MainThreadWatchdog.makeTimer(queue: queue, interval: 0.02) {
            XCTAssertFalse(Thread.isMainThread)
            fired.fulfill()
        }
        timer.resume()
        defer { timer.cancel() }
        wait(for: [fired], timeout: 2)
    }
}
