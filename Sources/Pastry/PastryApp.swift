import SwiftUI
import OSLog
import ServiceManagement

// MARK: - File-local layout (not shared design tokens)
private enum Local {
    enum Onboarding {
        static let windowHeight: CGFloat = 480
    }
    enum Settings {
        static let windowHeight: CGFloat = 660
        static let windowWidth: CGFloat = 880
    }
}

@MainActor
enum OnboardingWindowChrome {
    static func hideTrafficLightButtons(in window: NSWindow) {
        let buttonTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for buttonType in buttonTypes {
            window.standardWindowButton(buttonType)?.isHidden = true
        }
    }
}

// MARK: - 应用委托
final class AppDelegate: NSObject, NSApplicationDelegate {

    /// 静态引用 — 避免依赖 NSApp.delegate 的时机不确定性
    nonisolated(unsafe) static private(set) weak var shared: AppDelegate?

    private var settingsWindow: NSWindow?
    @MainActor private lazy var foregroundActivity = ForegroundWindowActivity()
    private var helpWindow: NSWindow?
    private var updateWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var onboardingStep: OnboardingStep?
    private var onboardingKeyMonitor: Any?
    private let diagnosticsLog = PastryLogger(category: "app")

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    // MARK: - NSApplicationDelegate

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedAppearance = UserDefaults.standard.string(forKey: UserDefaultsKeys.appearance) ?? ""
        (AppAppearance(rawValue: savedAppearance) ?? .automatic).apply()
        // 启动主线程看门狗（卡死时自动 dump 堆栈）
        MainThreadWatchdog.shared.start()
        DeveloperDiagnostics.protectExistingLogs()
        do { try UpdateChecker.protectUpdateDiagnostics() }
        catch {
            diagnosticsLog.error("更新诊断文件无法收紧权限", event: "update.diagnostics.permissions_failed",
                                 metadata: ["error_code": String((error as NSError).code)])
        }
        configureApplicationIcon()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(menuOwnerMayHaveChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)

        // About / Settings 由 SwiftUI commands 替换默认系统项。
        // 这里仅保留系统菜单中仍需 AppKit 级别重定向的条目。
        if let helpMenu = NSApp.mainMenu?.items.last(where: { $0.title == L10n["menu.help"] })?.submenu {
            if let helpItem = helpMenu.items.first {
                helpItem.action = #selector(showHelpWindow)
                helpItem.target = self
            }
        }

        // 将 Edit > Find > "Find…" (⌘F) 重定向到搜索栏聚焦
        // NSEvent local monitor 已在 OverlayPanelManager 拦截 ⌘F 做搜索栏聚焦，
        // 此处让菜单条目显示快捷键并支持鼠标点击触发
        if let editMenu = NSApp.mainMenu?.item(at: 2)?.submenu {
            for item in editMenu.items {
                if let findSubmenu = item.submenu,
                   let findItem = findSubmenu.items.first(where: {
                    $0.keyEquivalent == "f" && $0.keyEquivalentModifierMask == .command
                }) {
                    findItem.action = #selector(focusSearchField)
                    findItem.target = self
                    break
                }
            }
        }

        // 初次启动：写入常见密码管理器的默认排除名单
        seedDefaultExcludedApps()
        if DeveloperDiagnostics.shouldPresentLaunchWindows {
            showPendingUpdateErrorIfNeeded()
            showOnboardingIfNeeded()
            UpdateSession.checkSilentlyOnLaunch()
        }
        diagnosticsLog.info(
            "应用完成启动",
            event: "app.did_finish_launching",
            metadata: ["onboarding_required": String(OnboardingPreferences.needsPresentation())]
        )
    }

    private func configureApplicationIcon() {
        guard let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let icon = NSImage(contentsOf: iconURL) else { return }
        NSApp.applicationIconImage = icon
    }

    @MainActor func applicationDidResignActive(_ notification: Notification) { menuOwnerMayHaveChanged() }

    @MainActor @objc private func menuOwnerMayHaveChanged() {
        guard foregroundActivity.awaitingHandoff else { return }
        DispatchQueue.main.async { [weak self] in self?.foregroundActivity.finishHandoffIfReady() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        diagnosticsLog.info("应用即将退出", event: "app.will_terminate")
        MainThreadWatchdog.shared.stop()
        DeveloperDiagnostics.flush()
    }

    @MainActor
    @objc func openSettingsWindow() {
        openSettingsWindow(selectedTab: .general)
    }

    @MainActor
    func openSettingsWindow(selectedTab: SettingsSceneView.SettingsTab) {
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if let existing = settingsWindow {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            NotificationCenter.default.post(name: .settingsSelectTab, object: selectedTab.rawValue)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: Local.Settings.windowWidth,
                height: Local.Settings.windowHeight
            ),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        let appName = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
            ?? Bundle.main.infoDictionary?["CFBundleName"] as? String
            ?? "Pastry"
        window.title = appName
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsSceneView(initialTab: selectedTab))

        let delegate = SettingsWindowDelegate { [weak self] in
            self?.settingsWindow = nil
            self?.foregroundActivity.settingsClosed { [weak self] in
                guard let self else { return false }
                return [self.helpWindow, self.updateWindow, self.onboardingWindow].contains { $0?.isVisible == true }
                    || OverlayPanelManager.shared.isVisible || SmartActionPanelManager.shared.isVisible
            }
        }
        window.delegate = delegate
        delegate.selfRetain()
        settingsWindow = window
        foregroundActivity.settingsOpened()

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard let settingsWindow else { return false }
        if settingsWindow.isMiniaturized { settingsWindow.deminiaturize(nil) }
        settingsWindow.makeKeyAndOrderFront(nil)
        return false
    }

    @MainActor
    @objc func showAboutWindow() {
        openSettingsWindow(selectedTab: .about)
    }

    @MainActor
    func showOnboardingIfNeeded() {
        guard OnboardingPreferences.needsPresentation() else { return }
        showOnboardingWindow()
    }

    @MainActor
    @objc func showOnboardingWindow() {
        if let existing = onboardingWindow, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let frontmostApp = NSWorkspace.shared.frontmostApplication
        let pasteTarget = frontmostApp?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? nil : frontmostApp
        OverlayPanelManager.shared.hide()
        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: UIConstants.Onboarding.windowWidth,
                height: Local.Onboarding.windowHeight
            ),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n["onboarding.window_title"]
        window.styleMask.insert(.fullSizeContentView)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        OnboardingWindowChrome.hideTrafficLightButtons(in: window)
        window.isMovableByWindowBackground = true
        window.center()
        window.isReleasedWhenClosed = false
        onboardingStep = .welcome
        window.contentView = NSHostingView(
            rootView: OnboardingView(
                onStepChange: { [weak self] step in
                    self?.onboardingStep = step
                },
                onFinish: { [weak window] openOverlay in
                    window?.close()
                    guard openOverlay else { return }
                    // 等关窗完成，不依赖菜单栏应用是否发出失活通知。
                    DispatchQueue.main.async {
                        OverlayPanelManager.shared.show(pasteTarget: pasteTarget)
                    }
                }
            )
        )

        let delegate = SettingsWindowDelegate { [weak self] in
            OnboardingPreferences.markCompleted()
            self?.onboardingWindow = nil
            self?.onboardingStep = nil
            self?.stopOnboardingShortcutMonitor()
        }
        window.delegate = delegate
        delegate.selfRetain()
        onboardingWindow = window
        startOnboardingShortcutMonitor()

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    var isOnboardingShortcutStepVisible: Bool {
        onboardingWindow?.isVisible == true && onboardingStep == .shortcut
    }

    @MainActor
    func acknowledgeOnboardingActivation(source: OnboardingActivationSource) -> Bool {
        guard let window = onboardingWindow, isOnboardingShortcutStepVisible else { return false }
        NotificationCenter.default.post(name: .onboardingActivationDetected, object: source)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    @MainActor
    private func startOnboardingShortcutMonitor() {
        stopOnboardingShortcutMonitor()
        onboardingKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  self.onboardingWindow?.isVisible == true,
                  GlobalHotkeyManager.shared.matchesCurrentShortcut(event)
            else { return event }

            return self.acknowledgeOnboardingActivation(source: .shortcut) ? nil : event
        }
    }

    @MainActor
    private func stopOnboardingShortcutMonitor() {
        guard let onboardingKeyMonitor else { return }
        NSEvent.removeMonitor(onboardingKeyMonitor)
        self.onboardingKeyMonitor = nil
    }

    @MainActor
    @objc func showHelpWindow() {
        if let existing = helpWindow {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 380),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n["menu.help"]
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: HelpView())

        let delegate = SettingsWindowDelegate { [weak self] in self?.helpWindow = nil }
        window.delegate = delegate
        delegate.selfRetain()
        helpWindow = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    private func showPendingUpdateErrorIfNeeded() {
        // 上限防止异常内容整段灌进窗口；helper 正常只写一行失败原因。
        let maxBytes = 2 * 1024
        let url = UpdateChecker.updateErrorReportURL
        guard let data = try? AppDirectories.readPrivateData(from: url, maxBytes: maxBytes),
              let text = String(data: data, encoding: .utf8)
        else { return }

        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }

        try? FileManager.default.removeItem(at: url)
        presentUpdateWindow(error: message)
    }

    @MainActor
    func checkForUpdates() {
        presentUpdateWindow(error: nil)
    }

    @MainActor
    private func presentUpdateWindow(error: String?) {
        if let existing = updateWindow {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let session = UpdateSession(error: error)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 280),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n["update.title_bar"]
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.styleMask.insert(.fullSizeContentView)
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = NSColor(PastryPalette.SoftwareUpdate.window)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: UpdateSessionView(session: session) { [weak window] in window?.close() })
        window.center()

        let delegate = SettingsWindowDelegate { [weak self] in
            session.cancel()
            self?.updateWindow = nil
        }
        window.delegate = delegate
        delegate.selfRetain()
        updateWindow = window
        if error == nil { session.check() }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - 搜索栏聚焦（Edit > Find 菜单）

    /// 将 ⌘F / Edit > Find 菜单重定向到搜索栏（面板打开时有效）
    @objc func focusSearchField() {
        NotificationCenter.default.post(name: .overlayOpenSearch, object: nil)
    }

    // MARK: - 默认排除名单

    /// 初次启动时，检测已安装的常见密码管理器，写入排除名单。
    /// 未安装的应用不写入，避免在设置界面显示无效条目。
    private func seedDefaultExcludedApps() {
        let seededKey = "excluded_apps_seeded"
        guard !UserDefaults.standard.bool(forKey: seededKey) else { return }
        UserDefaults.standard.set(true, forKey: seededKey)

        let candidates: [String] = [
            "com.1password.1password",           // 1Password
            "com.bitwarden.desktop",             // Bitwarden
            "com.apple.keychainaccess",           // 钥匙串访问
            "org.keepassxc.keepassxc",            // KeePassXC
            "com.lastpass.lastpass",              // LastPass
            "com.dashlane.dashlane",              // Dashlane
            "com.agilebits.onepassword7",        // 1Password 7
        ]

        let installed = candidates.filter { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
                return false
            }
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }

        guard !installed.isEmpty else { return }

        var current = UserDefaults.standard.stringArray(forKey: UserDefaultsKeys.excludedBundleIDs) ?? []
        for id in installed where !current.contains(id) {
            current.append(id)
        }
        UserDefaults.standard.set(current, forKey: UserDefaultsKeys.excludedBundleIDs)

        let joined = installed.joined(separator: ", ")
        Logger(subsystem: "com.nekutai.pastry", category: "app")
            .info("默认排除名单已写入: \(joined)")
    }
}

// 仅设置窗口拥有 Dock / ⌘Tab 身份；失焦和最小化都不是关闭。
@MainActor
final class ForegroundWindowActivity {
    private var settingsOpen = false
    private(set) var awaitingHandoff = false
    private let isActive: @MainActor () -> Bool
    private let otherAppIsFrontmost: @MainActor () -> Bool
    private let hide: @MainActor () -> Void
    private let apply: @MainActor (NSApplication.ActivationPolicy) -> Void
    private let deferClose: (@escaping @MainActor () -> Void) -> Void

    init(apply: @escaping @MainActor (NSApplication.ActivationPolicy) -> Void = { policy in
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
    }, isActive: @escaping @MainActor () -> Bool = { NSApp.isActive },
       otherAppIsFrontmost: @escaping @MainActor () -> Bool = {
           guard let app = NSWorkspace.shared.frontmostApplication else { return false }
           return app.processIdentifier != ProcessInfo.processInfo.processIdentifier
       }, hide: @escaping @MainActor () -> Void = { NSApp.hide(nil) },
       deferClose: @escaping (@escaping @MainActor () -> Void) -> Void = { action in
           DispatchQueue.main.async { action() }
       }) {
        self.isActive = isActive
        self.otherAppIsFrontmost = otherAppIsFrontmost
        self.hide = hide
        self.apply = apply
        self.deferClose = deferClose
    }

    func settingsOpened() {
        settingsOpen = true
        awaitingHandoff = false
        apply(.regular)
    }

    func settingsClosed(hasVisibleAuxiliary: @escaping @MainActor () -> Bool) {
        settingsOpen = false
        deferClose { [weak self] in
            guard let self, !self.settingsOpen else { return }
            if hasVisibleAuxiliary() {
                self.awaitingHandoff = false
                self.apply(.accessory)
                return
            }
            self.awaitingHandoff = true
            if self.isActive() { self.hide() }
            self.finishHandoffIfReady()
        }
    }

    func finishHandoffIfReady() {
        guard awaitingHandoff, !isActive(), otherAppIsFrontmost() else { return }
        awaitingHandoff = false
        apply(.accessory)
    }
}

@MainActor
private final class SettingsWindowDelegate: NSObject, NSWindowDelegate {
    private let onClose: () -> Void
    private var selfReference: SettingsWindowDelegate?

    init(onClose: @escaping () -> Void) { self.onClose = onClose }

    func selfRetain() { selfReference = self }

    func windowWillClose(_ notification: Notification) {
        defer { selfReference = nil }
        onClose()
    }
}

// MARK: - 应用入口
@main
struct PastryApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self)
    private var appDelegate

    @StateObject private var store = StoreManager.shared

    private let log = PastryLogger(category: "app")

    /// 性能基准模式：`Pastry --bench` 跑完初始化输出耗时后退出
    private static let isBenchmark = CommandLine.arguments.contains("--bench")

    init() {
        let initializationStart = CFAbsoluteTimeGetCurrent()
        TrayPlacementPreferences.migrateLegacyPreference()

        store.shouldAnimateInsertion = { OverlayPanelManager.shared.isVisible }
        store.start(benchmark: Self.isBenchmark) { apps in
            Task.detached(priority: .utility) {
                for app in apps.prefix(32) { _ = AppIconProvider.shared.themeColor(for: app) }
            }
            OverlayPanelManager.shared.warmupPipelineIfNeeded()
        }

        if Self.isBenchmark {
            let elapsed = Int((CFAbsoluteTimeGetCurrent() - initializationStart) * 1000)
            log.info(
                "启动基准完成",
                event: "app.benchmark.completed",
                durationMilliseconds: elapsed
            )
            DeveloperDiagnostics.flush()
            exit(0)
        }

        // 其余来源图标在首批历史就绪后预热。
        Task.detached(priority: .utility) {
            _ = AppIconProvider.shared.themeColor(for: "Finder")
        }

        GlobalHotkeyManager.shared.register()
        MenuBarManager.shared.setup()

        log.info(
            "Pastry 初始化完成",
            event: "app.initialization.completed",
            durationMilliseconds: Int((CFAbsoluteTimeGetCurrent() - initializationStart) * 1000)
        )
    }

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("\(L10n["menu.about"]) Pastry") {
                    appDelegate.showAboutWindow()
                }

                Button(L10n["menu.check_updates"]) {
                    appDelegate.checkForUpdates()
                }
            }

            CommandGroup(replacing: .appSettings) {
                Button(L10n["menu.settings"]) {
                    appDelegate.openSettingsWindow()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .help) {
                Button(L10n["menu.help"]) {
                    appDelegate.showHelpWindow()
                }

                Button(L10n["menu.onboarding"]) {
                    appDelegate.showOnboardingWindow()
                }
            }
        }
    }
}
