import XCTest
@testable import Pastry
import Foundation

// MARK: - UpdateChecker 测试套件

final class UpdateCheckerTests: XCTestCase {

    private var networkTestsEnabled: Bool {
        ProcessInfo.processInfo.environment["PASTRY_NETWORK_TESTS"] == "1"
    }

    private func requireNetworkTestsEnabled() throws {
        guard networkTestsEnabled else {
            throw XCTSkip("Set PASTRY_NETWORK_TESTS=1 to run network-dependent updater tests")
        }
    }

    private final class ProgressRecorder: @unchecked Sendable {
        private var values: [Double] = []
        private let lock = NSLock()

        func append(_ value: Double) {
            lock.withLock { values.append(value) }
        }

        var snapshot: [Double] {
            lock.withLock { values }
        }
    }

    // MARK: - downloadBinary 进度回调

    /// onProgress 在下载过程中被调用，提供 0.0~1.0 范围内的进度值
    func testDownloadBinaryProgressCallback() async throws {
        try requireNetworkTestsEnabled()

        let checker = UpdateChecker.shared

        guard let result = await checker.checkForUpdate(force: true) else {
            throw XCTSkip("无可用更新或网络不可达，跳过下载测试")
        }

        let progress = ProgressRecorder()

        let url = try await checker.downloadBinary(
            from: result.downloadURL,
            expectedSize: result.downloadSize,
            onProgress: { value in
                progress.append(value)
            }
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let values = progress.snapshot

        XCTAssertFalse(values.isEmpty, "下载应至少发出开始和完成进度")
        if let last = values.last {
            XCTAssertEqual(last, 1.0, accuracy: 0.01, "最终进度应接近 1.0")
        }
        if let first = values.first {
            XCTAssertGreaterThanOrEqual(first, 0.0, "起始进度应 ≥ 0")
        }

        try? FileManager.default.removeItem(at: url)
    }

    /// onProgress 为 nil 时不应崩溃
    func testDownloadBinaryNilProgress() async throws {
        try requireNetworkTestsEnabled()

        let checker = UpdateChecker.shared

        guard let result = await checker.checkForUpdate(force: true) else {
            throw XCTSkip("无可用更新或网络不可达，跳过下载测试")
        }

        let url = try await checker.downloadBinary(from: result.downloadURL, expectedSize: result.downloadSize, onProgress: nil)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        try? FileManager.default.removeItem(at: url)
    }

    func testDownloadBinaryRejectsInsecureURL() async {
        do {
            _ = try await UpdateChecker.shared.downloadBinary(from: "http://example.com/Pastry.dmg", expectedSize: 0)
            XCTFail("HTTP 下载链接应被拒绝")
        } catch let error as UpdateChecker.UpdateError {
            XCTAssertEqual(error, .insecureURL)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testDownloadProgressUsesResponseContentLength() throws {
        let progress = UpdateChecker.downloadProgressForTesting(
            totalBytesWritten: 250,
            totalBytesExpectedToWrite: 1_000,
            expectedSize: 2_000
        )
        XCTAssertEqual(try XCTUnwrap(progress), 0.25, accuracy: 0.001)
    }

    func testDownloadProgressFallsBackToReleaseAssetSize() throws {
        let progress = UpdateChecker.downloadProgressForTesting(
            totalBytesWritten: 250,
            totalBytesExpectedToWrite: -1,
            expectedSize: 1_000
        )
        XCTAssertEqual(try XCTUnwrap(progress), 0.25, accuracy: 0.001)
    }

    func testDownloadProgressCapsBeforeCompletion() throws {
        let progress = UpdateChecker.downloadProgressForTesting(
            totalBytesWritten: 1_500,
            totalBytesExpectedToWrite: -1,
            expectedSize: 1_000
        )
        XCTAssertEqual(try XCTUnwrap(progress), 0.99, accuracy: 0.001)
    }

    func testDownloadByteLimitAllowsSlackAboveExpectedSize() {
        let limit = UpdateChecker.downloadByteLimitForTesting(expectedSize: 10_000_000)

        XCTAssertGreaterThan(limit, 10_000_000)
        XCTAssertLessThanOrEqual(limit, 13_000_000)
    }

    func testDownloadByteLimitCapsUnknownSize() {
        XCTAssertEqual(
            UpdateChecker.downloadByteLimitForTesting(expectedSize: 0),
            300 * 1024 * 1024
        )
    }

    // MARK: - isDevBuild

    func testIsDevBuildDetection() {
        XCTAssertTrue(UpdateChecker.isDevelopmentVersion("1.2.3-dev"))
        XCTAssertFalse(UpdateChecker.isDevelopmentVersion("1.2.3"))
        XCTAssertFalse(UpdateChecker.isDevelopmentVersion(""))
    }

    func testRateLimitDoesNotMaskPermissionOrServerErrors() throws {
        func response(_ status: Int, _ headers: [String: String] = [:]) throws -> HTTPURLResponse {
            try XCTUnwrap(HTTPURLResponse(url: URL(fileURLWithPath: "/"), statusCode: status, httpVersion: nil, headerFields: headers))
        }
        XCTAssertEqual(UpdateChecker.CheckFailure.http(try response(403)), .service)
        XCTAssertEqual(UpdateChecker.CheckFailure.http(try response(504)), .service)
        XCTAssertEqual(UpdateChecker.CheckFailure.http(try response(429)), .rateLimited(nil))
        XCTAssertEqual(UpdateChecker.CheckFailure.http(try response(403, ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1800000000"])), .rateLimited(Date(timeIntervalSince1970: 1800000000)))
    }

    func testCachedReleaseNotesAloneDoNotImplyLatestVersion() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("notes", forKey: UserDefaultsKeys.lastReleaseNotes)
        XCTAssertNil(UpdateChecker.lastKnownVersion(in: defaults))
        defaults.set("v1.24.0", forKey: UserDefaultsKeys.lastCheckedVersion)
        XCTAssertEqual(UpdateChecker.lastKnownVersion(in: defaults), "1.24.0")
    }

    func testLaunchCheckUsesSuccessfulCheckTimeAndIncludes24HourBoundary() {
        let now = Date(timeIntervalSince1970: 100_000)
        XCTAssertTrue(UpdateChecker.isCheckDue(lastCheck: nil, now: now))
        XCTAssertFalse(UpdateChecker.isCheckDue(lastCheck: now.addingTimeInterval(-86_399), now: now))
        XCTAssertTrue(UpdateChecker.isCheckDue(lastCheck: now.addingTimeInterval(-86_400), now: now))
    }

    func testUpdateIndicatorRequiresNewerCachedVersionAndProductionBuild() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func available(_ current: String, dev: Bool = false) -> Bool {
            UpdateChecker.hasAvailableUpdate(currentVersion: current, isDevBuild: dev, defaults: defaults)
        }
        XCTAssertFalse(available("1.9.0"))
        defaults.set("v1.10.0", forKey: UserDefaultsKeys.lastCheckedVersion)
        XCTAssertTrue(available("1.9.0"))
        XCTAssertFalse(available("1.9.0", dev: true))
        XCTAssertFalse(available("1.10.0"))
        XCTAssertFalse(available("1.11.0"))
    }

    func testDisplayVersionStripsLeadingV() {
        XCTAssertEqual(UpdateChecker.displayVersion("v1.2.3"), "1.2.3")
        XCTAssertEqual(UpdateChecker.displayVersion("vv1.2.3"), "1.2.3")
        XCTAssertEqual(UpdateChecker.displayVersion("1.2.3"), "1.2.3")
    }

    func testVersionComparisonHandlesLeadingVAndDifferentLengths() {
        XCTAssertTrue(UpdateChecker.isNewer(tag: "v1.10.0", than: "1.9.9"))
        XCTAssertTrue(UpdateChecker.isNewer(tag: "vv2.0", than: "v1.9.9"))
        XCTAssertFalse(UpdateChecker.isNewer(tag: "v1.0", than: "1.0.0"))
        XCTAssertFalse(UpdateChecker.isNewer(tag: "1.2.3", than: "v1.2.4"))
    }

    func testVersionComparisonIgnoresDevBuildSuffix() {
        XCTAssertFalse(UpdateChecker.isNewer(tag: "v1.4.2", than: "1.4.2-dev+abc123"))
        XCTAssertTrue(UpdateChecker.isNewer(tag: "v1.4.3", than: "1.4.2-dev+abc123"))
    }

    func testReleaseNotesNormalizeRecentReleases() {
        let releases = [
            UpdateChecker.ReleaseInfo(
                tag_name: "v1.4.2",
                html_url: "https://example.com/v1.4.2",
                body: "- 新增更新页历史记录",
                published_at: "2026-06-19T00:00:00Z",
                assets: []
            ),
            UpdateChecker.ReleaseInfo(
                tag_name: "v1.4.1",
                html_url: "https://example.com/v1.4.1",
                body: nil,
                published_at: "2026-06-18T00:00:00Z",
                assets: []
            )
        ]

        let notes = UpdateChecker.releaseNotes(from: releases)

        XCTAssertEqual(notes.map(\.version), ["1.4.2", "1.4.1"])
        XCTAssertEqual(notes.first?.body, "- 新增更新页历史记录")
        XCTAssertEqual(notes.last?.body, "")
        XCTAssertEqual(notes.first?.htmlURL, "https://example.com/v1.4.2")
    }

}
