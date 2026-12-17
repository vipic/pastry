import SwiftUI

private enum Local {
    static let width: CGFloat = 420
    static let icon: CGFloat = 68
    static let statusIcon: CGFloat = 18
    static let statusDot: CGFloat = 8
    static let bullet: CGFloat = 6
    static let notesHeight: CGFloat = 140
    static let progressSpace: CGFloat = 32
    static let horizontalPadding: CGFloat = 40
    static let topPadding: CGFloat = 30
    static let bottomPadding: CGFloat = 28
}

enum UpdateState {
    case lastKnown(String?)
    case upToDate(version: String, build: String, lastCheckDate: Date?, lastReleaseNotes: String?)
    case updateAvailable(result: UpdateChecker.UpdateResult)
    case checking
    case downloading(progress: Double)
    case installing
    case error(String)
}

struct UpdateView: View {
    private typealias Theme = PastryPalette.SoftwareUpdate
    @AppStorage(UserDefaultsKeys.language) private var language = ""
    let state: UpdateState
    let result: UpdateChecker.UpdateResult?
    let onUpdate: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            AppIconImageView(size: Local.icon)
                .padding(.top, Local.topPadding)
                .padding(.bottom, 14)
            headingRow
                .padding(.bottom, 5)
            versionRow
                .font(.system(size: UIConstants.TypeSize.body))
                .foregroundStyle(Theme.secondaryText)
                .padding(.bottom, 8)
            if case .upToDate(_, _, let date?, _) = state {
                lastCheckedRow(date)
            }
            Color.clear.frame(height: 18)

            // 下载期间不替换滚动区，保留阅读位置。
            if let notes = releaseNotes {
                changelogSection(notes)
                if case .upToDate = state {
                    Color.clear.frame(height: 12)
                }
            }
            if showsUpdateControls { progressSlot }
            buttonRow
        }
        .padding(.horizontal, Local.horizontalPadding)
        .padding(.bottom, Local.bottomPadding)
        .frame(width: Local.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.window.ignoresSafeArea())
        .preferredColorScheme(.light)
        .id(language)
    }

    private var headingRow: some View {
        HStack(spacing: 8) {
            switch state {
            case .lastKnown(let latest):
                Text(latest.map { L10n["update.last_known", $0] } ?? L10n["update.unchecked"])
            case .upToDate:
                Text(L10n["update.up_to_date"])
                Circle()
                    .fill(Theme.success)
                    .frame(width: Local.statusIcon, height: Local.statusIcon)
                    .overlay {
                        Image(systemName: "checkmark")
                            .font(.system(size: UIConstants.TypeSize.caption, weight: .bold))
                            .foregroundStyle(.white)
                    }
            case .updateAvailable, .downloading, .installing:
                Text(L10n["update.update_available"])
                Circle()
                    .fill(Theme.accent)
                    .frame(width: Local.statusDot, height: Local.statusDot)
                    .shadow(color: Theme.accent.opacity(0.28), radius: 6)
            case .checking:
                Text(L10n["update.checking"])
                ProgressView()
                    .scaleEffect(0.7)
                    .frame(width: Local.statusIcon, height: Local.statusIcon)
            case .error:
                Text(L10n["update.check_failed"])
            }
        }
        .font(.system(size: UIConstants.TypeSize.title2, weight: .semibold))
        .foregroundStyle(Theme.primaryText)
    }

    private func lastCheckedRow(_ date: Date) -> some View {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: L10n.currentLanguageIdentifier)
        let relative = abs(Date().timeIntervalSince(date)) < 3
            ? L10n["update.just_now"]
            : formatter.localizedString(for: date, relativeTo: Date())
        return Text(String(format: L10n["update.last_checked"], relative))
            .font(.system(size: UIConstants.TypeSize.callout))
            .foregroundStyle(Theme.secondaryText)
    }

    @ViewBuilder
    private var versionRow: some View {
        switch state {
        case .upToDate(let version, let build, _, _):
            Text("\(L10n["update.current"]) v\(UpdateChecker.displayVersion(version)) · Build \(build)")
        case .updateAvailable, .downloading:
            if let result {
                HStack(spacing: 6) {
                    Text("\(L10n["update.current"]) v\(UpdateChecker.displayVersion(result.currentVersion))")
                    Image(systemName: "arrow.right")
                        .font(.system(size: UIConstants.TypeSize.caption, weight: .semibold))
                        .foregroundStyle(Theme.mutedText)
                    Text("\(L10n["update.latest"]) v\(UpdateChecker.displayVersion(result.latestVersion))")
                        .fontWeight(.medium)
                        .foregroundStyle(Theme.primaryText)
                }
            }
        case .lastKnown, .checking:
            EmptyView()
        case .installing:
            Text(L10n["update.installing_msg"])
        case .error(let message):
            Text(message)
        }
    }

    private var releaseNotes: String? {
        let notes: String?
        switch state {
        case .upToDate(_, _, _, let lastReleaseNotes): notes = lastReleaseNotes
        case .updateAvailable, .downloading, .installing: notes = result?.releaseNotes
        default: return nil
        }
        guard let text = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    private func changelogSection(_ notes: String) -> some View {
        let lines = notes.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(L10n["update.whats_new"])
                .font(.system(size: UIConstants.TypeSize.label, weight: .semibold))
                .foregroundStyle(Theme.mutedText)
                .textCase(.uppercase)
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        if line.hasPrefix("- ") || line.hasPrefix("* ") {
                            HStack(alignment: .top, spacing: 10) {
                                Circle()
                                    .fill(Theme.accent)
                                    .frame(width: Local.bullet, height: Local.bullet)
                                    .padding(.top, 5)
                                Text(verbatim: String(line.dropFirst(2)))
                            }
                        } else {
                            Text(verbatim: line)
                        }
                    }
                }
                .font(.system(size: UIConstants.TypeSize.body))
                .foregroundStyle(Theme.secondaryText)
                .lineSpacing(2)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: Local.notesHeight)
        }
        .padding(.top, 12)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.border).frame(height: UIConstants.Stroke.hairline)
        }
    }

    private var showsUpdateControls: Bool {
        switch state {
        case .updateAvailable, .downloading, .installing: return true
        default: return false
        }
    }

    @ViewBuilder
    private var buttonRow: some View {
        if showsUpdateControls {
            HStack(spacing: 10) {
                if let progress = downloadProgress {
                    Text("\(L10n["update.downloading"]) \(Int(progress * 100))%")
                        .font(.system(size: UIConstants.TypeSize.callout))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Button(L10n["update.cancel"], action: onCancel)
                Button(L10n["update.update_btn"], action: onUpdate)
                    .keyboardShortcut(.defaultAction)
                    .disabled(downloadProgress != nil)
            }
            .disabled(isInstalling)
            .opacity(isInstalling ? 0 : 1)
            .accessibilityHidden(isInstalling)
        } else if case .checking = state {
            EmptyView()
        } else {
            HStack {
                if case .error = state {
                    Link(L10n["update.manual_download"], destination: URL(string: "https://github.com/vipic/pastry/releases/latest")!)
                }
                Spacer()
                Button(L10n["update.ok"], action: onCancel)
            }
        }
    }

    private var downloadProgress: Double? {
        guard case .downloading(let progress) = state else { return nil }
        return min(max(progress, 0), 1)
    }

    private var isInstalling: Bool {
        if case .installing = state { return true }
        return false
    }

    private var progressSlot: some View {
        Color.clear
            .frame(height: Local.progressSpace)
            .overlay {
                if let progress = downloadProgress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(Theme.accent)
                        .accessibilityLabel(L10n["update.downloading"])
                }
            }
    }
}
