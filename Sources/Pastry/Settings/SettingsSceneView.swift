import SwiftUI
import AppKit
import Carbon
import OSLog

// MARK: - File-local layout (not shared design tokens)
private enum Local {
    enum Settings {
        static let navGlyphSize: CGFloat = 18
        static let navLabelSpacing: CGFloat = 7
        static let navLeadingInset: CGFloat = 5
        static let navRowHeight: CGFloat = 28
        static let rowVerticalPadding: CGFloat = 10
        static let sectionSpacing: CGFloat = 18
        static let sidebarBottomPadding: CGFloat = 14
        static let headerHeight: CGFloat = 44
        static let expandedToolbarInset: CGFloat = 76
        static let toolbarGroupSpacing: CGFloat = 32
        static let paneInset: CGFloat = 8
        static let sidebarHorizontalPadding: CGFloat = 12
        static let sidebarWidth: CGFloat = 206
        static let windowMinHeight: CGFloat = 520
        static let windowMinWidth: CGFloat = 760
    }
}

extension Notification.Name {
    static let settingsSelectTab = Notification.Name("settingsSelectTab")
}


// MARK: - 设置视图

struct SettingsSceneView: View {

    @ObservedObject var store = StoreManager.shared
    @ObservedObject var semanticSearchStatus = SemanticSearchStatus.shared

    @AppStorage(UserDefaultsKeys.appearance) var appearance: AppAppearance = .automatic

    @AppStorage(UserDefaultsKeys.launchAtLogin)
    var launchAtLogin = false

    @AppStorage(UserDefaultsKeys.soundEnabled)
    var soundEnabled = false

    @AppStorage(UserDefaultsKeys.cardClickMode)
    var cardClickModeRaw = CardClickMode.default.rawValue

    @AppStorage(UserDefaultsKeys.trayRememberedPlacement)
    var trayRememberedPlacementRaw = TrayPlacement.default.rawValue

    @AppStorage(UserDefaultsKeys.deleteRequiresConfirmation)
    var deleteRequiresConfirmation = true

    @AppStorage(UserDefaultsKeys.linkPreviewNetworkEnabled)
    var linkPreviewNetworkEnabled = false
    @AppStorage(UserDefaultsKeys.performanceLoggingEnabled)
    var performanceLoggingEnabled = false
    @AppStorage(UserDefaultsKeys.appleIntelligenceEnabled)
    var appleIntelligenceEnabled = false
    @AppStorage(UserDefaultsKeys.historyMaxItems)
    var historyMaxItems = HistoryRetentionPolicy.defaultMaxItems
    @AppStorage(UserDefaultsKeys.historyMaxAgeDays)
    var historyMaxAgeDays = HistoryRetentionPolicy.defaultMaxAgeDays

    @AppStorage(UserDefaultsKeys.hotkeyKeyCode)
    var hotkeyKeyCode = Int(GlobalHotkeyManager.defaultKeyCode)
    @AppStorage(UserDefaultsKeys.hotkeyModifiers)
    var hotkeyModifiers = Int(GlobalHotkeyManager.defaultModifiers)

    @State var showingClearConfirm = false
    @State var accessibilityTrusted = false
    @State var selectedTab: SettingsTab?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sidebarVisible = true
    @State private var hoveredTab: SettingsTab?
    @State private var categorySearch = ""
    @State private var editingSearch = false
    @FocusState private var searchFocused: Bool
    @State var selectedLanguage: Language
    @State var excludedBundleIDs: [String] = []
    @State var versionUpdateState: UpdateState = .lastKnown(nil)
    @ObservedObject var hotkeyManager = GlobalHotkeyManager.shared
    @State var rejectedShortcut = false
    @State var versionReleaseNotes: String?
    @State var versionReleaseHistory: [UpdateChecker.ReleaseNote] = []
    @State var versionCurrentVersion: String?
    @State var versionLatestVersion: String?
    @State var didAutoCheckVersionInCurrentWindow = false
    @State var isVersionCheckInFlight = false
    @State var isRecordingShortcut = false
    @State var shortcutPreviewKeyCode: Int?
    @State var shortcutPreviewModifiers = 0
    @State var isRevertingLaunchAtLogin = false
    @State var launchAtLoginErrorMessage: String?
    @State var clearHistoryErrorMessage: String?

    enum Language: String, CaseIterable, Identifiable {
        case system
        case zhHans = "zh-Hans"
        case en
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: return L10n["lang.system"]
            case .zhHans: return L10n["lang.zh_hans"]
            case .en:     return L10n["lang.en"]
            }
        }
    }

    init(initialTab: SettingsTab = .general) {
        UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        let pref = UserDefaults.standard.string(forKey: UserDefaultsKeys.language) ?? ""
        _selectedTab = State(initialValue: initialTab)
        _selectedLanguage = State(initialValue: Language(rawValue: pref) ?? .system)
    }

    enum SettingsTab: String, CaseIterable, Identifiable {
        case general, shortcut, security, appleIntelligence, version, about
        var id: String { rawValue }
        var label: String {
            switch self {
            case .general:      return L10n["settings.tab.general"]
            case .shortcut:     return L10n["settings.tab.shortcut"]
            case .security:     return L10n["settings.tab.security"]
            case .appleIntelligence: return L10n["settings.tab.apple_intelligence"]
            case .version:      return L10n["settings.tab.version"]
            case .about:        return L10n["settings.tab.about"]
            }
        }
        var icon: String {
            switch self {
            case .general:      return "gearshape"
            case .shortcut:     return "command"
            case .security:     return "shield"
            case .appleIntelligence: return "apple.intelligence"
            case .version:      return "arrow.triangle.2.circlepath"
            case .about:        return "info.circle"
            }
        }
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                settingsSidebar
                    .frame(width: sidebarVisible ? Local.Settings.sidebarWidth : 0, alignment: .trailing)
                    .clipped()
                    .allowsHitTesting(sidebarVisible)
                    .accessibilityHidden(!sidebarVisible)
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: Local.Settings.headerHeight)
                    detail(for: selectedTab ?? .general)
                        .clipped()
                        .padding(.top, Local.Settings.paneInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(PastryPalette.settingsPane, in: RoundedRectangle(cornerRadius: sidebarVisible ? UIConstants.Radius.panel : 0))
                .padding([.vertical, .trailing], sidebarVisible ? Local.Settings.paneInset : 0)
            }
            .onChange(of: sidebarVisible) { _, visible in
                if !visible { editingSearch = false }
            }
            .settingsDropdownLayer()
            .scrollIndicators(.never)
            .background(PastryPalette.settingsGroup)
            .ignoresSafeArea(.container, edges: .top)
            .background(
                SettingsWindowChromeConfigurator(
                    minSize: NSSize(
                        width: Local.Settings.windowMinWidth,
                        height: Local.Settings.windowMinHeight
                    ),
                    travel: Local.Settings.expandedToolbarInset,
                    expanded: sidebarVisible,
                    reduceMotion: reduceMotion
                ) { windowHeader }
            )
            .accessibilityIdentifier(AccessibilityIdentifiers.Settings.root)
            .onAppear { refreshAccessibilityStatus() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                refreshAccessibilityStatus()
            }
            .onReceive(NotificationCenter.default.publisher(for: .settingsSelectTab)) { note in
                guard let rawValue = note.object as? String,
                      let tab = SettingsTab(rawValue: rawValue) else { return }
                withAnimation(.easeInOut(duration: UIConstants.Motion.fast)) {
                    selectedTab = tab
                }
            }
        }
        .frame(
            minWidth: Local.Settings.windowMinWidth,
            minHeight: Local.Settings.windowMinHeight
        )
        .alert(L10n["settings.clear_confirm_title"], isPresented: $showingClearConfirm) {
            Button(L10n["settings.clear_cancel"], role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button(L10n["settings.clear_all"], role: .destructive) {
                if !store.clearAll() {
                    clearHistoryErrorMessage = "历史记录和系统剪贴板均未清空，请重试。"
                }
            }
        } message: {
            Text(L10n["settings.clear_warning"])
        }
        .alert("无法清空历史", isPresented: Binding(
            get: { clearHistoryErrorMessage != nil },
            set: { if !$0 { clearHistoryErrorMessage = nil } }
        )) {
            Button("重试") {
                if store.clearAll() { clearHistoryErrorMessage = nil }
            }
            Button("取消", role: .cancel) { clearHistoryErrorMessage = nil }
        } message: {
            Text(clearHistoryErrorMessage ?? "")
        }
    }

    private var sidebarAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: UIConstants.Motion.medium)
    }

    private var windowHeader: some View {
        HStack(spacing: Local.Settings.toolbarGroupSpacing) {
            sidebarToggle
            // 工具栏按最宽的本地化标题占位，切换分类时不触发原生工具栏重新定宽。
            ZStack(alignment: .leading) {
                ForEach(SettingsTab.allCases) { tab in
                    toolbarTabLabel(tab)
                        .hidden()
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .leading) {
                toolbarTabLabel(selectedTab ?? .general)
            }
            .labelStyle(.titleAndIcon)
            .fontWeight(.semibold)
            .foregroundStyle(PastryPalette.ink)
            .lineLimit(1)
            .offset(x: sidebarVisible ? 0 : Local.Settings.paneInset - Local.Settings.toolbarGroupSpacing)
            .animation(sidebarAnimation, value: sidebarVisible)
        }
        .foregroundStyle(PastryPalette.muted)
        .fixedSize()
    }

    private func toolbarTabLabel(_ tab: SettingsTab) -> some View {
        Label { Text(tab.label) } icon: { navigationGlyph(tab.icon) }
    }

    private func navigationGlyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .foregroundStyle(PastryPalette.muted)
            .frame(width: UIConstants.TypeSize.body, height: UIConstants.TypeSize.body)
            .frame(width: Local.Settings.navGlyphSize, height: Local.Settings.navGlyphSize)
            .accessibilityHidden(true)
    }

    private var sidebarToggle: some View {
        Button { withAnimation(sidebarAnimation) { sidebarVisible.toggle() } } label: {
            navigationGlyph("sidebar.left")
                .frame(width: Local.Settings.navRowHeight, height: Local.Settings.navRowHeight)
                .contentShape(Rectangle())
                .settingsHoverFeedback()
        }
        .buttonStyle(.plain)
        .foregroundStyle(PastryPalette.muted)
        .accessibilityLabel(L10n[sidebarVisible ? "settings.sidebar.hide" : "settings.sidebar.show"])
        .help(L10n[sidebarVisible ? "settings.sidebar.hide" : "settings.sidebar.show"])
    }

    var settingsSidebar: some View {
        VStack(alignment: .leading, spacing: Local.Settings.paneInset) {
            Color.clear.frame(height: Local.Settings.headerHeight)

            HStack(spacing: Local.Settings.navLabelSpacing) {
                navigationGlyph("magnifyingglass")
                if editingSearch {
                    TextField(L10n["settings.sidebar.search"], text: $categorySearch)
                        .textFieldStyle(.plain)
                        .foregroundStyle(PastryPalette.ink)
                        .focused($searchFocused)
                        .onAppear { searchFocused = true }
                        .onChange(of: searchFocused) { _, focused in
                            if !focused { editingSearch = false }
                        }
                        .onSubmit { editingSearch = false }
                        .onExitCommand { editingSearch = false }
                } else {
                    Button { editingSearch = true } label: {
                        Text(categorySearch.isEmpty ? L10n["settings.sidebar.search"] : categorySearch)
                            .foregroundStyle(categorySearch.isEmpty ? PastryPalette.muted : PastryPalette.ink)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n["settings.sidebar.search"])
                    .accessibilityValue(categorySearch)
                }
            }
            .padding(.leading, Local.Settings.navLeadingInset)
            .padding(.trailing, Local.Settings.sidebarHorizontalPadding)
            .frame(height: Local.Settings.navRowHeight)
            .background(PastryPalette.ink.opacity(UIConstants.Settings.washOpacity), in: RoundedRectangle(cornerRadius: UIConstants.Radius.button))
            .contentShape(Rectangle())
            .settingsHoverFeedback()
            .simultaneousGesture(TapGesture().onEnded { editingSearch = true })

            VStack(spacing: 4) {
                ForEach(SettingsTab.allCases.filter { categorySearch.isEmpty || $0.label.localizedStandardContains(categorySearch) }) { tab in
                    sidebarTabButton(tab)
                }
            }

            Spacer()
        }
        .padding(.horizontal, Local.Settings.sidebarHorizontalPadding)
        .padding(.bottom, Local.Settings.sidebarBottomPadding)
        .frame(width: Local.Settings.sidebarWidth)

    }

    func sidebarTabButton(_ tab: SettingsTab) -> some View {
        let isSelected = selectedTab == tab
        let selectTab = {
            editingSearch = false
            withAnimation(.easeInOut(duration: UIConstants.Motion.fast)) {
                selectedTab = tab
            }
        }
        return Button(action: selectTab) {
            HStack(spacing: Local.Settings.navLabelSpacing) {
                navigationGlyph(tab.icon)
                Text(tab.label)
                    .font(.system(size: UIConstants.TypeSize.body, weight: .medium))
                    .foregroundStyle(PastryPalette.ink)
                Spacer()
            }
            .padding(.leading, Local.Settings.navLeadingInset)
            .frame(height: Local.Settings.navRowHeight)
            .background(
                RoundedRectangle(cornerRadius: UIConstants.Radius.button, style: .continuous)
                    .fill(isSelected ? PastryPalette.hairline : (hoveredTab == tab ? PastryPalette.ink.opacity(UIConstants.Settings.washOpacity) : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .onHover { inside in
            if inside { hoveredTab = tab }
            else if hoveredTab == tab { hoveredTab = nil }
        }
        .accessibilityRepresentation {
            Button(tab.label, action: selectTab)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(AccessibilityIdentifiers.Settings.sidebarTab(tab.rawValue))
        }
    }


    // MARK: - 详情内容

    @ViewBuilder
    func detail(for tab: SettingsTab) -> some View {
        switch tab {
        case .general:      generalTab
        case .shortcut:     shortcutTab
        case .security:     securityTab
        case .appleIntelligence: appleIntelligenceTab
        case .version:      versionTab
        case .about:        aboutTab
        }
    }

    func settingsSection<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Local.Settings.paneInset) {
            Text(title)
                .font(.system(size: UIConstants.TypeSize.body, weight: .semibold))
                .foregroundStyle(PastryPalette.ink)
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PastryPalette.settingsGroup)
                .clipShape(RoundedRectangle(cornerRadius: UIConstants.Radius.card))
        }
    }

    func settingsRow<Control: View>(
        title: String,
        help: String? = nil,
        danger: Bool = false,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: UIConstants.TypeSize.body, weight: .semibold))
                    .foregroundStyle(danger ? PastryPalette.dangerText : PastryPalette.bodyText)
                if let help {
                    Text(help)
                        .font(.system(size: UIConstants.TypeSize.label))
                        .foregroundStyle(PastryPalette.supportingText)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            control()
        }
        .padding(.horizontal, UIConstants.Settings.rowHorizontalPadding)
        .padding(.vertical, Local.Settings.rowVerticalPadding)
        .frame(minHeight: UIConstants.Settings.rowMinHeight)
        .background(danger ? PastryPalette.danger.opacity(UIConstants.Settings.washOpacity) : Color.clear)
    }

    var settingsDivider: some View {
        Rectangle()
            .fill(SettingsPalette.ink.opacity(UIConstants.Settings.hairlineOpacity))
            .frame(height: UIConstants.Stroke.hairline)
            .padding(.horizontal, UIConstants.Settings.rowHorizontalPadding)
    }
}
