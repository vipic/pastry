import SwiftUI

/// 一次窗口会话。检查只展示结果；只有显式确认才允许下载和安装。
@MainActor
final class UpdateSession: ObservableObject {
    @Published private(set) var state: UpdateState
    private(set) var result: UpdateChecker.UpdateResult?
    private var task: Task<Void, Never>?
    private static var launchCheck: Task<UpdateChecker.CheckOutcome, Never>?

    /// 启动检查不创建窗口。手动检查若恰好同时发生，复用同一次请求。
    static func checkSilentlyOnLaunch() {
        let checker = UpdateChecker.shared
        guard !checker.isDevBuild, launchCheck == nil,
              UpdateChecker.isCheckDue(lastCheck: checker.lastCheckDate, now: Date()) else { return }
        launchCheck = Task {
            defer { launchCheck = nil }
            let outcome = await checker.checkOutcome()
            MenuBarManager.shared.refreshUpdateIndicator()
            return outcome
        }
    }

    init(error: String?) {
        state = error.map(UpdateState.error) ?? .checking
    }

    func check() {
        guard task == nil else { return }
        result = nil
        guard !UpdateChecker.shared.isDevBuild else {
            state = .error("开发版已停用正式更新，请通过开发部署命令更新。")
            return
        }
        state = .checking
        task = Task {
            let outcome: UpdateChecker.CheckOutcome
            if let launchCheck = Self.launchCheck {
                outcome = await launchCheck.value
            } else {
                outcome = await UpdateChecker.shared.checkOutcome(force: true)
                MenuBarManager.shared.refreshUpdateIndicator()
            }
            guard !Task.isCancelled else { return }
            switch outcome {
            case .updateAvailable(let available):
                result = available
                state = .updateAvailable(result: available)
            case .upToDate:
                state = .upToDate(version: AppVersion.displayCurrent, build: AppVersion.displayBuild,
                                  lastCheckDate: UpdateChecker.shared.lastCheckDate,
                                  lastReleaseNotes: UpdateChecker.shared.cachedReleaseNotes())
            case .skipped: state = .lastKnown(UpdateChecker.lastKnownVersion())
            case .failed(let failure): state = .error(failure.hint)
            }
            task = nil
        }
    }

    func install() {
        guard task == nil, case .updateAvailable(let result) = state else { return }
        state = .downloading(progress: 0)
        task = Task { [self] in
            defer { task = nil }
            do {
                let file = try await UpdateChecker.shared.downloadBinary(from: result.downloadURL, expectedSize: result.downloadSize) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, case .downloading(let previous) = self.state, progress > previous else { return }
                        self.state = .downloading(progress: progress)
                    }
                }
                defer { try? FileManager.default.removeItem(at: file) }
                try Task.checkCancellation()
                state = .installing
                try UpdateChecker.shared.applyUpdate(dmgAt: file, expectedVersion: result.latestVersion)
            } catch {
                if !Task.isCancelled { state = .error(error.localizedDescription) }
            }
        }
    }

    func cancel() { task?.cancel() }
}

struct UpdateSessionView: View {
    @ObservedObject var session: UpdateSession
    let close: () -> Void

    var body: some View {
        UpdateView(state: session.state, result: session.result,
                   onUpdate: session.install, onCancel: close)
    }
}
