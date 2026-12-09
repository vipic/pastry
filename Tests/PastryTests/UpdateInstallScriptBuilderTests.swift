import Foundation
import XCTest
@testable import Pastry

final class UpdateInstallScriptBuilderTests: XCTestCase {
    func testShellQuoteWrapsSimpleString() {
        XCTAssertEqual(UpdateInstallScriptBuilder.shellQuote("hello"), "'hello'")
    }

    func testShellQuoteEscapesEmbeddedSingleQuotes() {
        let quoted = UpdateInstallScriptBuilder.shellQuote("foo'bar")
        XCTAssertEqual(quoted, "'foo'\\''bar'")
    }

    func testShellQuoteEmptyString() {
        XCTAssertEqual(UpdateInstallScriptBuilder.shellQuote(""), "''")
    }

    func testValidVersionStrings() {
        XCTAssertTrue(UpdateInstallScriptBuilder.isValidVersionString("1.0.0"))
        XCTAssertTrue(UpdateInstallScriptBuilder.isValidVersionString("1.8.4"))
        XCTAssertTrue(UpdateInstallScriptBuilder.isValidVersionString("10.20.30"))
    }

    func testInvalidVersionStringsRejected() {
        XCTAssertFalse(UpdateInstallScriptBuilder.isValidVersionString(""))
        XCTAssertFalse(UpdateInstallScriptBuilder.isValidVersionString("1.0.0;rm -rf /"))
        XCTAssertFalse(UpdateInstallScriptBuilder.isValidVersionString("1.0.0$(whoami)"))
        XCTAssertFalse(UpdateInstallScriptBuilder.isValidVersionString("1.0.0`id`"))
        XCTAssertFalse(UpdateInstallScriptBuilder.isValidVersionString("v1.0.0"))
        XCTAssertFalse(UpdateInstallScriptBuilder.isValidVersionString("1.0.0-beta"))
        XCTAssertFalse(UpdateInstallScriptBuilder.isValidVersionString("1.0.0\n2"))
    }

    /// 只运行生成的 helper：目标、卷和日志都在临时目录；签名、挂载、启动均为替身。
    func testInstallationOutcomes() throws {
        for mode in ["success", "detachFailure", "invalidVersion", "wrongVersion", "verification", "adhoc",
                     "missingRequirement", "otherSigner", "copyFailure", "wrongInstalledVersion", "mountFailure"] {
            try checkInstallation(mode)
        }
    }

    private func checkInstallation(_ mode: String) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Pastry's test \(UUID())")
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("Installed.app"), volume = root.appendingPathComponent("Volumes/Test")
        let candidate = volume.appendingPathComponent("Pastry.app"), update = root.appendingPathComponent("Update Data")
        let stage = root.appendingPathComponent("Private Update")
        let dmg = stage.appendingPathComponent("Test's image.dmg")
        let mocks = root.appendingPathComponent("commands.sh")
        for dir in [target, candidate, stage] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        try Data("old".utf8).write(to: target.appendingPathComponent("marker"))
        try Data("new".utf8).write(to: candidate.appendingPathComponent("marker"))
        try Data().write(to: dmg)
        let script = UpdateInstallScriptBuilder.script(stableDMGPath: dmg.path, targetPath: target.path,
            expectedVersion: mode == "invalidVersion" ? "invalid version" : "1.2.3", updateDirectory: update.path)
        try #"""
        sleep() { :; }
        hdiutil() {
            if [[ $1 == attach ]]; then
                [[ ${!#} == "$DMG_FIXTURE" && $MODE != mountFailure ]] || return 42
                printf 'fixture\t%s\n' "$TEST_VOLUME"
            else
                [[ $1 == detach && $2 == "$TEST_VOLUME" && $MODE != detachFailure ]]
            fi
        }
        open() { printf '%s' "$1" > "$ROOT/opened"; }
        function /usr/libexec/PlistBuddy {
            case "$2" in
                *CFBundleIdentifier) echo com.nekutai.pastry;;
                *CFBundleShortVersionString)
                    if [[ $MODE == wrongVersion || ($MODE == wrongInstalledVersion && $3 == "$OLD"/*) ]]; then echo 9; else echo 1.2.3; fi;;
                *) return 2;;
            esac
        }
        codesign() {
            case "$1" in
                --verify) [[ $MODE != verification ]];;
                -dv) [[ $MODE != adhoc ]] || echo Signature=adhoc;;
                -dr) if [[ $MODE == missingRequirement && $3 == "$OLD" ]]; then :
                     elif [[ $MODE == otherSigner && $3 != "$OLD" ]]; then echo 'designated => other'
                     else echo 'designated => original'; fi;;
                *) touch "$ROOT/unexpected-signing"; return 2;;
            esac
        }
        function /usr/bin/codesign { codesign "$@"; }
        cp() { touch "$ROOT/attempted-copy"; [[ $MODE != copyFailure ]] && /bin/cp "$@"; }
        """#.write(to: mocks, atomically: false, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["--noprofile", "--norc", "-c", script]
        process.environment = ["BASH_ENV": mocks.path, "PATH": "/usr/bin:/bin", "HOME": root.path,
            "ROOT": root.path, "TEST_VOLUME": volume.path, "OLD": target.path, "MODE": mode, "DMG_FIXTURE": dmg.path]
        process.currentDirectoryURL = root
        try process.run(); process.waitUntilExit()
        let success = ["success", "detachFailure"].contains(mode)
        XCTAssertEqual(process.terminationStatus, success ? 0 : (mode == "mountFailure" ? 42 : 1), mode)
        XCTAssertFalse(fm.fileExists(atPath: stage.path), mode)
        XCTAssertEqual(try fm.attributesOfItem(atPath: update.appendingPathComponent("update.log").path)[.posixPermissions] as? Int, 0o600, mode)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("marker"), encoding: .utf8), success ? "new" : "old", mode)
        if mode == "mountFailure" { return }
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("opened"), encoding: .utf8), target.path, mode)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("unexpected-signing").path), mode)
        XCTAssertEqual(fm.fileExists(atPath: root.appendingPathComponent("attempted-copy").path), success || ["copyFailure", "wrongInstalledVersion"].contains(mode), mode)
        let error = update.appendingPathComponent("update_error.txt")
        XCTAssertTrue(fm.fileExists(atPath: update.appendingPathComponent("update.log").path), mode)
        if success { XCTAssertFalse(fm.fileExists(atPath: error.path), mode) }
        else {
            XCTAssertEqual(try fm.attributesOfItem(atPath: error.path)[.posixPermissions] as? Int, 0o600, mode)
            let reason = try String(contentsOf: error, encoding: .utf8)
            XCTAssertFalse(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, mode)
            if mode == "invalidVersion" { XCTAssertTrue(reason.contains("0.0.0")) }
        }
    }
}
