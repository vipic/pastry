import SwiftUI
import AppKit
import OSLog

// MARK: - File-local layout (not shared design tokens)
private enum Local {
    enum Settings {
        static let segmentInset: CGFloat = 2
    }
}

private struct SegmentTextStyle: ButtonStyle {
    let selected: Bool
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected ? PastryPalette.selectedSegmentText : (hovered ? PastryPalette.ink : PastryPalette.muted))
            .onHover { hovered = $0 }
    }
}

// MARK: - General Tab

extension SettingsSceneView {
    // MARK: - 通用 Tab

    var generalTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: UIConstants.Settings.cardPadding) {
                    settingsSection(title: L10n["settings.general.section_application"]) {
                        settingsRow(title: L10n["settings.appearance"]) {
                            segmentedTabs(selection: $appearance, options: AppAppearance.allCases) {
                                L10n["settings.appearance.\($0.rawValue)"]
                            }
                            .accessibilityLabel(L10n["settings.appearance"])
                            .onChange(of: appearance) { _, value in value.apply() }
                        }

                        settingsDivider

                        settingsRow(title: L10n["lang.label"]) {
                            SettingsDropdown(selection: languageBinding, options: Language.allCases, title: \.label)
                            .accessibilityLabel(L10n["lang.label"])
                            .accessibilityIdentifier(AccessibilityIdentifiers.Settings.languagePicker)
                        }

                        settingsDivider

                        settingsRow(
                            title: L10n["settings.launch_at_login"],
                            help: launchAtLoginErrorMessage
                        ) {
                            Toggle(L10n["settings.launch_at_login"], isOn: $launchAtLogin)
                                .labelsHidden()
                                .toggleStyle(SettingsSwitchStyle())
                                .onChange(of: launchAtLogin) { _, enabled in
                                    guard !isRevertingLaunchAtLogin else { return }
                                    do {
                                        try LaunchAtLoginManager.shared.setEnabled(enabled)
                                        launchAtLoginErrorMessage = nil
                                    } catch {
                                        Logger(subsystem: "com.nekutai.pastry", category: "settings")
                                            .error("开机启动切换失败: \(error.localizedDescription)")
                                        launchAtLoginErrorMessage = L10n["settings.general.launch_failed"]
                                        isRevertingLaunchAtLogin = true
                                        launchAtLogin = LaunchAtLoginManager.shared.isEnabled
                                        DispatchQueue.main.async {
                                            isRevertingLaunchAtLogin = false
                                        }
                                    }
                                }
                                .accessibilityRepresentation {
                                    Toggle(L10n["settings.launch_at_login"], isOn: $launchAtLogin)
                                }
                                .accessibilityIdentifier(AccessibilityIdentifiers.Settings.launchAtLoginToggle)
                        }

                        settingsDivider

                        settingsRow(title: L10n["settings.sound_enabled"]) {
                            Toggle(L10n["settings.sound_enabled"], isOn: $soundEnabled)
                                .labelsHidden()
                                .toggleStyle(SettingsSwitchStyle())
                                .accessibilityRepresentation {
                                    Toggle(L10n["settings.sound_enabled"], isOn: $soundEnabled)
                                }
                                .accessibilityIdentifier(AccessibilityIdentifiers.Settings.soundToggle)
                        }

                        settingsDivider

                        settingsRow(title: L10n["settings.general.check_updates"]) {
                            Button(L10n["settings.general.check_now"]) { AppDelegate.shared?.checkForUpdates() }
                                .buttonStyle(SettingsPillButtonStyle(kind: .secondary))
                        }

                    }
                    .frame(maxWidth: .infinity, alignment: .top)

                    settingsSection(title: L10n["settings.history.section"]) {
                        settingsRow(
                            title: L10n["settings.general.maximum_history"],
                            help: L10n["settings.general.max_items_help"]
                        ) {
                            SettingsDropdown(selection: maxItemsBinding, options: HistoryRetentionPolicy.maxItemsOptions,
                                             title: HistoryRetentionPolicy.maxItemsLabel)
                            .accessibilityLabel(L10n["settings.general.maximum_history"])
                            .accessibilityIdentifier(AccessibilityIdentifiers.Settings.maxItemsPicker)
                        }

                        settingsDivider

                        settingsRow(title: L10n["settings.general.keep_records_for"]) {
                            SettingsDropdown(selection: maxAgeBinding, options: HistoryRetentionPolicy.maxAgeDayOptions,
                                             title: HistoryRetentionPolicy.maxAgeLabel)
                            .accessibilityLabel(L10n["settings.general.keep_records_for"])
                            .accessibilityIdentifier(AccessibilityIdentifiers.Settings.maxAgePicker)
                        }

                        settingsDivider

                        settingsRow(
                            title: L10n["settings.clear_all"],
                            help: L10n["settings.general.clear_all_help"]
                        ) {
                            Button(L10n["settings.clear_btn"]) { showingClearConfirm = true }
                                .buttonStyle(SettingsPillButtonStyle(kind: .danger))
                                .accessibilityRepresentation {
                                    Button(L10n["settings.clear_all"]) { showingClearConfirm = true }
                                        .accessibilityIdentifier(AccessibilityIdentifiers.Settings.clearAllButton)
                                }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }

                settingsSection(title: L10n["settings.general.section_interaction"]) {
                    settingsRow(
                        title: L10n["settings.tray_placement"],
                        help: L10n["settings.tray_placement.help"]
                    ) {
                        segmentedTabs(selection: trayPlacementBinding, options: [.left, .right, .bottom]) {
                            L10n["settings.tray_placement.\($0.rawValue)"]
                        }
                        .accessibilityLabel(L10n["settings.tray_placement"])
                        .accessibilityIdentifier(AccessibilityIdentifiers.Settings.trayPlacementPicker)
                    }

                    settingsDivider

                    settingsRow(
                        title: L10n["settings.card_click_mode"],
                        help: L10n["settings.card_click_mode.help"]
                    ) {
                        segmentedTabs(selection: cardClickModeBinding, options: [.speed, .enhanced]) {
                            L10n[$0 == .speed ? "settings.card_click_mode.speed" : "settings.card_click_mode.select_first"]
                        }
                        .accessibilityLabel(L10n["settings.card_click_mode"])
                        .accessibilityIdentifier(AccessibilityIdentifiers.Settings.cardClickModeToggle)
                    }

                    settingsDivider

                    settingsRow(
                        title: L10n["settings.delete_requires_confirmation"],
                        help: L10n["settings.delete_requires_confirmation.help"]
                    ) {
                        Toggle(L10n["settings.delete_requires_confirmation"], isOn: $deleteRequiresConfirmation)
                            .labelsHidden()
                            .toggleStyle(SettingsSwitchStyle())
                            .accessibilityRepresentation {
                                Toggle(L10n["settings.delete_requires_confirmation"], isOn: $deleteRequiresConfirmation)
                            }
                            .accessibilityIdentifier(AccessibilityIdentifiers.Settings.deleteRequiresConfirmationToggle)
                    }
                }

            }
            .padding(.bottom, 24)
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }


    var languageBinding: Binding<Language> {
        Binding<Language>(
            get: { selectedLanguage },
            set: { lang in
                selectedLanguage = lang
                switch lang {
                case .system: UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.language)
                default:      UserDefaults.standard.set(lang.rawValue, forKey: UserDefaultsKeys.language)
                }
                NotificationCenter.default.post(name: .pastryLanguageDidChange, object: lang.rawValue)
            }
        )
    }

    var maxItemsBinding: Binding<Int> {
        Binding(
            get: { HistoryRetentionPolicy.sanitizedMaxItems(historyMaxItems) },
            set: { value in
                historyMaxItems = value
                StoreManager.shared.applyHistoryRetentionSettings()
            }
        )
    }

    var maxAgeBinding: Binding<Int> {
        Binding(
            get: { HistoryRetentionPolicy.sanitizedMaxAgeDays(historyMaxAgeDays) },
            set: { value in
                historyMaxAgeDays = value
                StoreManager.shared.applyHistoryRetentionSettings()
            }
        )
    }

    var cardClickModeBinding: Binding<CardClickMode> {
        Binding(
            get: { CardClickMode.resolved(stored: cardClickModeRaw) },
            set: { cardClickModeRaw = $0.rawValue }
        )
    }

    private func segmentedTabs<Value: Hashable>(selection: Binding<Value>, options: [Value],
                                                 title: @escaping (Value) -> String) -> some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = selection.wrappedValue == option
                Button { selection.wrappedValue = option } label: {
                    Text(title(option))
                        .font(.system(size: UIConstants.TypeSize.label, weight: .semibold))
                        .padding(.horizontal, UIConstants.Radius.button)
                        .frame(height: UIConstants.Settings.compactControlHeight - 2 * Local.Settings.segmentInset)
                        .background(selected ? PastryPalette.selectedSegmentFill : .clear,
                                    in: RoundedRectangle(cornerRadius: UIConstants.Radius.sm))
                        .contentShape(Rectangle())
                }
                .buttonStyle(SegmentTextStyle(selected: selected))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(Local.Settings.segmentInset)
        .background(PastryPalette.hairline, in: RoundedRectangle(cornerRadius: UIConstants.Radius.control))
        .fixedSize()
        .accessibilityElement(children: .contain)
    }

    var trayPlacementBinding: Binding<TrayPlacement> {
        Binding(
            get: { TrayPlacement.resolved(stored: trayRememberedPlacementRaw) },
            set: { trayRememberedPlacementRaw = $0.rawValue }
        )
    }

}
