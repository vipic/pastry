import XCTest
@testable import Pastry

final class AppDirectoriesTests: XCTestCase {
    func testApplicationSupportDirectoryEndsWithAppName() {
        let dir = AppDirectories.applicationSupportDirectory()

        XCTAssertEqual(dir.lastPathComponent, Constants.appName)
        XCTAssertFalse(dir.path.isEmpty)
    }

    func testPrivateDirectoryAndFilesTightenModesWithoutFollowingLinks() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("private")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        XCTAssertTrue(AppDirectories.ensureDirectory(dir, logCategory: "tests"))
        XCTAssertEqual(try fm.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int, 0o700)

        let log = dir.appendingPathComponent("log")
        let data = Data("synthetic".utf8)
        try AppDirectories.writePrivateData(data, to: log)
        XCTAssertEqual(try fm.attributesOfItem(atPath: log.path)[.posixPermissions] as? Int, 0o600)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: log.path)
        try AppDirectories.appendPrivateData(data, to: log)
        XCTAssertEqual(try fm.attributesOfItem(atPath: log.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try AppDirectories.readPrivateData(from: log, maxBytes: 3), data.prefix(3))

        let foreign = root.appendingPathComponent("outside")
        try data.write(to: foreign)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: foreign.path)
        let link = dir.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: foreign)
        XCTAssertThrowsError(try AppDirectories.appendPrivateData(data, to: link))
        XCTAssertThrowsError(try AppDirectories.protectFileIfPresent(link))
        XCTAssertEqual(try fm.attributesOfItem(atPath: foreign.path)[.posixPermissions] as? Int, 0o644)
        XCTAssertEqual(try Data(contentsOf: foreign), data)
    }

    func testUpdateStagingDirectoriesAreDistinctAndPrivate() throws {
        let first = try AppDirectories.makePrivateUpdateDirectory()
        defer { try? FileManager.default.removeItem(at: first) }
        let second = try AppDirectories.makePrivateUpdateDirectory()
        defer { try? FileManager.default.removeItem(at: second) }
        XCTAssertNotEqual(first, second)
        for dir in [first, second] {
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int, 0o700)
        }
    }

    func testEnsureDirectoryCreatesNestedDirectory() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("nested")
        defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

        AppDirectories.ensureDirectory(dir, logCategory: "tests")

        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }
}
