import XCTest
@testable import Pastry
import AppKit
import Carbon

// MARK: - 快捷键工具测试套件
// 测试 NSEvent→Carbon 修饰键转换、快捷键匹配与配置更新

final class HotkeyUtilsTests: XCTestCase {

    // MARK: - nseventModifiersToCarbon

    func testModifierConversionPreservesEachBit() {
        let cases: [(NSEvent.ModifierFlags, Int)] = [
            ([], 0), (.command, cmdKey), (.shift, shiftKey), (.option, optionKey), (.control, controlKey),
            ([.command, .shift], cmdKey | shiftKey),
            ([.command, .option, .control], cmdKey | optionKey | controlKey),
            ([.command, .shift, .option, .control], cmdKey | shiftKey | optionKey | controlKey),
        ]
        for (flags, expected) in cases {
            XCTAssertEqual(nseventModifiersToCarbon(flags), UInt32(expected), "\(flags)")
        }
    }

    func testConfiguredShortcutMatchRequiresKeyAndModifiers() {
        let configuredModifiers = UInt32(cmdKey) | UInt32(shiftKey)

        XCTAssertTrue(GlobalHotkeyManager.matchesConfiguredShortcut(
            keyCode: 9,
            modifiers: configuredModifiers,
            configuredKeyCode: 9,
            configuredModifiers: configuredModifiers
        ))
        XCTAssertFalse(GlobalHotkeyManager.matchesConfiguredShortcut(
            keyCode: 8,
            modifiers: configuredModifiers,
            configuredKeyCode: 9,
            configuredModifiers: configuredModifiers
        ))
        XCTAssertFalse(GlobalHotkeyManager.matchesConfiguredShortcut(
            keyCode: 9,
            modifiers: UInt32(cmdKey),
            configuredKeyCode: 9,
            configuredModifiers: configuredModifiers
        ))
    }

    func testDisabledConfiguredShortcutNeverMatches() {
        XCTAssertFalse(GlobalHotkeyManager.matchesConfiguredShortcut(
            keyCode: 9,
            modifiers: UInt32(cmdKey) | UInt32(shiftKey),
            configuredKeyCode: GlobalHotkeyManager.disabledSentinel,
            configuredModifiers: UInt32(cmdKey) | UInt32(shiftKey)
        ))
    }

    func testHotkeyConfigurationOnlyUpdatesWhenValuesChange() {
        let current = GlobalHotkeyManager.Configuration(
            keyCode: 9,
            modifiers: UInt32(cmdKey) | UInt32(shiftKey)
        )

        XCTAssertTrue(GlobalHotkeyManager.needsConfigurationUpdate(
            applied: nil,
            current: current
        ))
        XCTAssertFalse(GlobalHotkeyManager.needsConfigurationUpdate(
            applied: current,
            current: current
        ))
        XCTAssertTrue(GlobalHotkeyManager.needsConfigurationUpdate(
            applied: current,
            current: .init(keyCode: 8, modifiers: current.modifiers)
        ))
        XCTAssertTrue(GlobalHotkeyManager.needsConfigurationUpdate(
            applied: current,
            current: .init(keyCode: current.keyCode, modifiers: UInt32(cmdKey))
        ))
    }

}
