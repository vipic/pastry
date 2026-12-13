import Foundation
import Cocoa
import CoreGraphics
import OSLog

/// 剪贴板实时写入后的入场动画描述（仅相关卡位移）。
struct ClipboardInsertAnimation: Equatable {
    let newID: UUID
    /// nil 为全新插入，否则仅旧位置之前的卡片后移。
    let promoteFromIndex: Int?
}

struct NaturalLanguageSearchSummary: Equatable {
    let topic: String
    let keywords: String
    let conditions: [String]
}

// MARK: - 应用数据管理层
// 连接 ClipboardMonitor → DatabaseManager → SwiftUI
@MainActor
final class StoreManager: ObservableObject, @unchecked Sendable {

    static let shared = StoreManager()
    private let log = Logger(subsystem: "com.nekutai.pastry", category: "store")
    private let diagnosticsLog = PastryLogger(category: "store")

    // MARK: Published

    @Published private(set) var items: [ClipboardItem] = []
    @Published private(set) var filteredItems: [ClipboardItem] = [] {
        didSet { cachedOrder = nil }
    }

    // 仅面板需要编号时建索引，滚动期间复用。
    private var cachedOrder: OverlayItemOrder?
    var filteredOrder: OverlayItemOrder {
        if let cachedOrder { return cachedOrder }
        let order = OverlayItemOrder(ids: filteredItems.map(\.id))
        cachedOrder = order
        return order
    }
    /// 实时插入/置顶的入场描述；Overlay 按卡做 offset，避免整带误移。
    @Published private(set) var insertAnimation: ClipboardInsertAnimation?

    /// 当前 pin tab
    @Published var pinTab: PinTab = .all {
        didSet {
            guard pinTab != oldValue else { return }
            if !suppressFilterDiagnostics {
                DeveloperDiagnostics.record(pinTab == .pinned ? DiagnosticsEvent.tabFavorites : DiagnosticsEvent.tabAll)
            }
            performSearchImmediate()
        }
    }

    /// 关键词搜索
    @Published var searchQuery = "" {
        didSet {
            guard searchQuery != oldValue else { return }
            interpretedSearchQuery = nil
            naturalLanguageDateRange = nil
            naturalLanguageSearchSummary = nil
            naturalLanguageSearchGeneration += 1
            naturalLanguageSearchState = .idle
            if !suppressFilterDiagnostics,
               !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DeveloperDiagnostics.record(DiagnosticsEvent.searchQuery)
            }
            // 清空搜索必须立刻恢复列表，否则会短暂出现「无历史」空状态（query 已空但 filteredItems 仍空）。
            if searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                performSearchImmediate()
            } else {
                performSearch()
            }
        }
    }

    /// 类型筛选（nil = 全部，按来源格式过滤）
    @Published var typeFilter: SourceFormat? = nil {
        didSet {
            guard typeFilter != oldValue else { return }
            if !suppressFilterDiagnostics, let typeFilter {
                DeveloperDiagnostics.record(DiagnosticsEvent.filterType(typeFilter))
            }
            performSearchImmediate()
        }
    }

    /// URL 筛选（独立于类型，匹配 isURL 标签）
    @Published var urlFilter: Bool = false {
        didSet {
            guard urlFilter != oldValue else { return }
            if !suppressFilterDiagnostics, urlFilter {
                DeveloperDiagnostics.record(DiagnosticsEvent.filterURL)
            }
            performSearchImmediate()
        }
    }

    /// 来源 App 筛选（nil = 全部）
    @Published var appFilter: String? = nil {
        didSet {
            guard appFilter != oldValue else { return }
            if !suppressFilterDiagnostics, appFilter != nil {
                DeveloperDiagnostics.record(DiagnosticsEvent.filterApp)
            }
            performSearchImmediate()
        }
    }

    /// 来自其他设备的 Handoff 筛选
    @Published var handoffFilter: Bool = false {
        didSet {
            guard handoffFilter != oldValue else { return }
            if !suppressFilterDiagnostics, handoffFilter {
                DeveloperDiagnostics.record(DiagnosticsEvent.filterHandoff)
            }
            performSearchImmediate()
        }
    }

    /// 备注筛选
    @Published var noteFilter: NoteFilter = .any {
        didSet {
            guard noteFilter != oldValue else { return }
            if !suppressFilterDiagnostics, noteFilter != .any {
                DeveloperDiagnostics.record(DiagnosticsEvent.filterNote(noteFilter))
            }
            performSearchImmediate()
        }
    }

    /// 时间筛选
    @Published var timeFilter: TimeFilter = .any {
        didSet {
            guard timeFilter != oldValue else { return }
            if !suppressFilterDiagnostics, timeFilter != .any {
                DeveloperDiagnostics.record(DiagnosticsEvent.filterTime(timeFilter))
            }
            performSearchImmediate()
        }
    }

    /// 从当前数据中提取的去重 App 名称列表（供筛选 popover 使用）
    @Published private(set) var availableApps: [String] = []

    private var appCounts: [String: Int] = [:]

    @Published private(set) var naturalLanguageSearchState: NaturalLanguageSearchState = .idle
    @Published private(set) var naturalLanguageSearchSummary: NaturalLanguageSearchSummary?

    /// clearFilters 批量重置时抑制逐项筛选埋点
    private var suppressFilterDiagnostics = false

    // MARK: 枚举

    enum PinTab: String, CaseIterable {
        case all    = "全部"
        case pinned = "已收藏"
    }

    enum TimeFilter: String, CaseIterable {
        case any        = "任何时间"
        case today      = "今天"
        case yesterday  = "昨天"
        case thisWeek   = "本周"
        case lastWeek   = "上周"
        case last30Days = "过去 30 天"

        var label: String {
            switch self {
            case .any:        return L10n["filter.time.any"]
            case .today:      return L10n["filter.time.today"]
            case .yesterday:  return L10n["filter.time.yesterday"]
            case .thisWeek:   return L10n["filter.time.thisWeek"]
            case .lastWeek:   return L10n["filter.time.lastWeek"]
            case .last30Days: return L10n["filter.time.last30Days"]
            }
        }

        /// 时间区间（闭开：start ≤ t < end），any 返回 nil
        var dateRange: Range<Date>? {
            let cal = Calendar.current
            let now = Date()
            switch self {
            case .any:        return nil
            case .today:
                let start = cal.startOfDay(for: now)
                let end   = cal.date(byAdding: .day, value: 1, to: start)!
                return start ..< end
            case .yesterday:
                let start = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
                let end   = cal.startOfDay(for: now)
                return start ..< end
            case .thisWeek:
                let start = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
                let end   = cal.date(byAdding: .weekOfYear, value: 1, to: start)!
                return start ..< end
            case .lastWeek:
                let thisWeekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now))!
                let start = cal.date(byAdding: .weekOfYear, value: -1, to: thisWeekStart)!
                return start ..< thisWeekStart
            case .last30Days:
                let start = cal.date(byAdding: .day, value: -30, to: now)!
                return start ..< cal.date(byAdding: .second, value: 1, to: now)!
            }
        }
    }

    enum NoteFilter: String, CaseIterable {
        case any
        case withNote
        case withoutNote

        var label: String {
            switch self {
            case .any:         return L10n["filter.note.any"]
            case .withNote:    return L10n["filter.note.with"]
            case .withoutNote: return L10n["filter.note.without"]
            }
        }
    }

    enum NaturalLanguageSearchState: Equatable {
        case idle
        case searching
        case applied
        case unavailable(LocalLanguageModelAvailability)
        case failed
    }

    /// 一次筛选的完整快照。`filteredResults` 依赖它做纯函数过滤，因此对测试可见。
    struct SearchFilterSnapshot {
        let query: String
        let pinTab: PinTab
        let typeFilter: SourceFormat?
        let urlFilter: Bool
        let appFilter: String?
        let handoffFilter: Bool
        let noteFilter: NoteFilter
        let dateRange: Range<Date>?
    }

    // MARK: 防抖

    private let historyWriteQueue = DispatchQueue(label: "com.nekutai.pastry.history-write", qos: .userInitiated)
    private var historyGeneration = 0
    private var enqueuedInsert = 0
    private var reloadedThroughInsert = 0
    private var searchTask: Task<Void, Never>?
    private var missingFileCleanupTask: Task<Void, Never>?
    private var searchGeneration = 0
    private var naturalLanguageSearchGeneration = 0
    private var interpretedSearchQuery: String?
    private var naturalLanguageDateRange: Range<Date>?
    private let usesDatabaseSearch: Bool
    private let naturalLanguageSearchInterpreter: NaturalLanguageSearchInterpreting
    private let togglePinPersistence: (UUID) -> Bool
    private let setPinPersistence: (UUID, Bool) -> Bool
    private let insertPersistence: @Sendable (ClipboardItem) -> (result: DatabaseManager.InsertResult, removedIDs: Set<UUID>)
    private let clearAllPersistence: () -> Bool
    private let clearClipboard: () -> Void
    private let updateLinkTitlePersistence: (UUID, String?) -> Void

    struct PinUpdateResult: Equatable {
        let requested: Int
        let completed: Int
        let failed: Int
    }

    private init() {
        usesDatabaseSearch = true
        naturalLanguageSearchInterpreter = LocalNaturalLanguageSearchInterpreter.shared
        togglePinPersistence = { DatabaseManager.shared.togglePin(id: $0.uuidString) }
        setPinPersistence = { DatabaseManager.shared.setPin(id: $0.uuidString, pinned: $1) }
        insertPersistence = { DatabaseManager.shared.insertWithRetentionChanges($0) }
        clearAllPersistence = { DatabaseManager.shared.clearAll() }
        clearClipboard = { PasteboardWriter.clearSystemClipboard() }
        updateLinkTitlePersistence = { id, linkTitle in
            DatabaseManager.shared.updateLinkTitle(id: id.uuidString, linkTitle: linkTitle)
        }
        ClipboardMonitor.shared.onNewItem = { [weak self] item in
            self?.enqueueCapturedItem(item)
        }
    }

    /// 测试专用：直接注入剪贴板数据，不经过数据库
    init(
        items: [ClipboardItem],
        togglePinPersistence: @escaping (UUID) -> Bool = { _ in true },
        setPinPersistence: @escaping (UUID, Bool) -> Bool = { _, _ in true },
        insertPersistence: @escaping @Sendable (ClipboardItem) -> (DatabaseManager.InsertResult, Set<UUID>) = { _ in (.inserted, []) },
        clearAllPersistence: @escaping () -> Bool = { true },
        clearClipboard: @escaping () -> Void = {},
        updateLinkTitlePersistence: @escaping (UUID, String?) -> Void = { _, _ in },
        naturalLanguageSearchInterpreter: NaturalLanguageSearchInterpreting = LocalNaturalLanguageSearchInterpreter.shared
    ) {
        usesDatabaseSearch = false
        self.naturalLanguageSearchInterpreter = naturalLanguageSearchInterpreter
        self.togglePinPersistence = togglePinPersistence
        self.setPinPersistence = setPinPersistence
        self.insertPersistence = insertPersistence
        self.clearAllPersistence = clearAllPersistence
        self.clearClipboard = clearClipboard
        self.updateLinkTitlePersistence = updateLinkTitlePersistence
        self.items = items
        performSearchImmediate()
        refreshAvailableApps()
    }

    // MARK: - 公开方法

    private(set) var loadingInitialHistory = false

    var shouldAnimateInsertion: () -> Bool = { false }

    func start(benchmark: Bool = false, historyReady: @escaping @MainActor ([String]) -> Void) {
        if benchmark {
            loadRecent()
        } else {
            loadingInitialHistory = true
            let limit = HistoryRetentionPolicy.current.maxItems
            let start = DispatchTime.now()
            // 与后续图片清理和采集共用 FIFO，首批快照一定先于新记录回到主线程。
            ClipboardMonitor.shared.prepareBeforeCaptures { [weak self] in
                let snapshot = DatabaseManager.shared.recent(limit: limit)
                DispatchQueue.main.async {
                    guard let self, self.loadingInitialHistory else { return }
                    self.items = snapshot
                    self.loadingInitialHistory = false
                    self.performSearchImmediate()
                    self.refreshAvailableApps()
                    self.diagnosticsLog.info(
                        "首批历史加载完成", event: "store.history.loaded",
                        metadata: ["item_count": String(snapshot.count)],
                        durationMilliseconds: Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
                    )
                    historyReady(self.availableApps)
                }
            }
        }
        ClipboardMonitor.shared.start(benchmark: benchmark)
        Task.detached(priority: .utility) {
            while !Task.isCancelled, DatabaseManager.shared.migrateLegacyDedupKeyBatch() {
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
        Task {
            await LocalSemanticSearchEngine.shared.setEnabled(
                AppleIntelligencePreference.isEnabled,
                limit: HistoryRetentionPolicy.current.maxItems
            )
        }
        runMissingFileCleanupIfNeeded()
        // 低频定时器兜底：保留策略每 10 分钟执行；失效文件清理在其中按 24 小时节流。
        let retentionTimer = Timer(timeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.enqueueHistoryRetention()
                self?.runMissingFileCleanupIfNeeded()
            }
        }
        RunLoop.main.add(retentionTimer, forMode: .common)
        log.info("Store 启动")
        diagnosticsLog.info(
            "存储桥接层已启动",
            event: "store.started",
            metadata: ["item_count": String(items.count)]
        )
    }

    private func runMissingFileCleanupIfNeeded(now: Date = Date()) {
        guard missingFileCleanupTask == nil else { return }
        let lastRun = UserDefaults.standard.double(forKey: UserDefaultsKeys.missingFileCleanupLastRun)
        let elapsed = now.timeIntervalSince1970 - lastRun
        guard lastRun == 0 || elapsed < 0 || elapsed >= 86_400 else { return }

        missingFileCleanupTask = Task { [weak self] in
            let removed = await Task.detached(priority: .utility) {
                DatabaseManager.shared.pruneMissingFileItems()
            }.value
            guard let self else { return }
            missingFileCleanupTask = nil
            guard let removed else {
                diagnosticsLog.error(
                    "每日失效文件记录清理失败",
                    event: "store.missing_file_cleanup.failed"
                )
                return
            }
            UserDefaults.standard.set(
                Date().timeIntervalSince1970,
                forKey: UserDefaultsKeys.missingFileCleanupLastRun
            )
            guard removed > 0 else { return }
            loadRecent()
            diagnosticsLog.info(
                "每日失效文件记录清理完成",
                event: "store.missing_file_cleanup.completed",
                metadata: ["item_count": String(removed)]
            )
        }
    }

    func pasteItem(_ item: ClipboardItem) async {
        // 与托盘粘贴共用权限闸门（主动弹系统授权，而非静默失败）
        guard AccessibilityPermissionChecker.shared.requestTrustedForPaste() else {
            Logger(subsystem: "com.nekutai.pastry", category: "store")
                .warning("粘贴中止：缺少辅助功能权限")
            diagnosticsLog.warning(
                "粘贴中止：缺少辅助功能权限",
                event: "store.paste.accessibility_denied"
            )
            await MainActor.run {
                NotificationCenter.default.post(name: .overlayAccessibilityDenied, object: nil)
            }
            return
        }

        let result = await PasteboardWriter.write(item, options: .storeSingle)
        guard result == .written else {
            diagnosticsLog.warning(
                "粘贴中止：没有可写入内容",
                event: "store.paste.no_writable_content",
                metadata: ["source_format": item.sourceFormat.rawValue]
            )
            return
        }

        DatabaseManager.shared.incrementDisplayCount(id: item.id.uuidString)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            Self.simulatePaste()
        }
    }

    private static func simulatePaste() {
        // pasteItem 已在写入剪贴板前完成权限闸门；这里不重复执行可能阻塞的 AX 查询。
        let vKey = CGKeyCode(9)
        guard let source = CGEventSource(stateID: .privateState) else {
            Logger(subsystem: "com.nekutai.pastry", category: "store").warning("CGEventSource 创建失败 — 可能缺少辅助功能权限")
            return
        }

        guard let cmdDown = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true),
              let cmdUp = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false) else {
            return
        }

        cmdDown.flags = .maskCommand
        cmdUp.flags = .maskCommand

        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        cmdDown.postToPid(pid)
        cmdUp.postToPid(pid)
    }

    /// 切换 pin 状态
    func togglePin(_ item: ClipboardItem) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return false }
        guard togglePinPersistence(item.id) else {
            diagnosticsLog.error("收藏状态保存失败", event: "store.pin.persistence_failed", metadata: ["item_id": item.id.uuidString])
            return false
        }
        items[idx].isPinned.toggle()
        DeveloperDiagnostics.record(items[idx].isPinned ? DiagnosticsEvent.favoritePin : DiagnosticsEvent.favoriteUnpin)
        performSearchImmediate()
        return true
    }

    /// 更新链接预览标题（DB 持久化 + 内存同步）
    func updateLinkTitle(_ itemId: UUID, linkTitle: String?) {
        updateLinkTitlePersistence(itemId, linkTitle)
        // items 与 filteredItems 是两份独立副本（无筛选时只在切换瞬间赋值），
        // 异步回填的标题必须同时写入两份，否则默认视图里的卡片永远看不到标题。
        if let idx = items.firstIndex(where: { $0.id == itemId }) {
            items[idx].linkTitle = linkTitle
        }
        if let idx = filteredItems.firstIndex(where: { $0.id == itemId }) {
            filteredItems[idx].linkTitle = linkTitle
        }
    }

    /// 更新场景备注（所有条目均可添加；空白文本会清空备注）
    func updateFavoriteNote(_ itemId: UUID, note: String?) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalized = trimmed.isEmpty ? nil : trimmed
        let updatedAt = normalized == nil ? nil : Date()

        guard DatabaseManager.shared.updateFavoriteNote(
            id: itemId.uuidString,
            note: normalized,
            updatedAt: updatedAt
        ) else { return }

        guard let idx = items.firstIndex(where: { $0.id == itemId }) else {
            performSearchImmediate()
            return
        }
        items[idx].favoriteNote = normalized
        items[idx].favoriteNoteUpdatedAt = updatedAt
        performSearchImmediate()
    }

    /// 批量设置选中项的 pin 状态
    func setPinForSelected(_ ids: Set<UUID>, pinned: Bool) -> PinUpdateResult {
        var changed = false
        var requested = 0
        var completed = 0
        var failed = 0
        for id in ids {
            guard let idx = items.firstIndex(where: { $0.id == id }),
                  items[idx].isPinned != pinned else { continue }
            requested += 1
            guard setPinPersistence(id, pinned) else {
                diagnosticsLog.error("批量收藏状态保存失败", event: "store.pin.persistence_failed", metadata: ["item_id": id.uuidString])
                failed += 1
                continue
            }
            items[idx].isPinned = pinned
            changed = true
            completed += 1
        }
        if changed {
            DeveloperDiagnostics.record(pinned ? DiagnosticsEvent.favoritePin : DiagnosticsEvent.favoriteUnpin)
        }
        performSearchImmediate()
        return PinUpdateResult(requested: requested, completed: completed, failed: failed)
    }

    func favoriteIDs(in ids: Set<UUID>) -> Set<UUID> {
        Set(deletionCandidates(in: ids).values.lazy.filter(\.isPinned).map(\.id))
    }

    private func deletionCandidates(in ids: Set<UUID>) -> [UUID: ClipboardItem] {
        // 全库搜索可能命中最近历史之外的记录；重叠时以最近列表中的状态为准。
        var candidates: [UUID: ClipboardItem] = [:]
        for item in filteredItems where ids.contains(item.id) { candidates[item.id] = item }
        for item in items where ids.contains(item.id) { candidates[item.id] = item }
        return candidates
    }

    /// 批量删除选中项，只有明确获准的收藏 ID 可以在仍是收藏时被删。
    @discardableResult
    func deleteSelected(
        _ ids: Set<UUID>,
        clearSystemClipboardWhenEmpty: Bool = true,
        approvedFavoriteIDs: Set<UUID> = []
    ) -> Set<UUID> {
        var deletedIds = Set<UUID>()
        var deletedFavorite = false

        let monitor = usesDatabaseSearch ? ClipboardMonitor.shared : nil
        monitor?.suspend()
        for (id, item) in deletionCandidates(in: ids) {
            let isApproved = approvedFavoriteIDs.contains(id)
            guard !item.isPinned || isApproved else { continue }
            let deletedFromDatabase = !usesDatabaseSearch
                || DatabaseManager.shared.delete(id: id.uuidString, includingFavorite: isApproved)
            guard deletedFromDatabase else {
                diagnosticsLog.error(
                    "删除剪贴板记录失败，保留界面中的卡片",
                    event: "store.delete.persistence_failed",
                    metadata: ["item_id": id.uuidString]
                )
                continue
            }
            deletedIds.insert(id)
            if item.isPinned { deletedFavorite = true }
        }

        removeHistoryItems(deletedIds)
        if !deletedIds.isEmpty { filteredItems.removeAll { deletedIds.contains($0.id) } }
        if clearSystemClipboardWhenEmpty, !deletedIds.isEmpty, items.isEmpty,
           !usesDatabaseSearch || DatabaseManager.shared.isHistoryEmpty() {
            clearClipboard()
        }

        monitor?.resume()
        performSearchImmediate()
        publishAvailableApps()

        if !deletedIds.isEmpty {
            DeveloperDiagnostics.record(DiagnosticsEvent.delete)
            if deletedFavorite {
                DeveloperDiagnostics.record(DiagnosticsEvent.deleteIncludingFavorite)
            }
        }

        return deletedIds
    }

    /// 清空全部（含 pinned）
    @discardableResult
    func clearAll() -> Bool {
        let monitor = usesDatabaseSearch ? ClipboardMonitor.shared : nil
        monitor?.suspend()
        defer { monitor?.resume() }
        // 清空排在已提交到写队列的复制之后；禁止旧回调或未完成的快照复活历史。
        let cleared = usesDatabaseSearch
            ? historyWriteQueue.sync { DatabaseManager.shared.clearAll() }
            : clearAllPersistence()
        guard cleared else {
            diagnosticsLog.error("清空历史失败", event: "store.clear_all.persistence_failed")
            return false
        }
        loadingInitialHistory = false
        historyGeneration += 1
        monitor?.discardPendingCaptures()
        searchTask?.cancel()
        searchGeneration += 1
        naturalLanguageSearchGeneration += 1
        if naturalLanguageSearchState == .searching { naturalLanguageSearchState = .idle }
        insertAnimation = nil
        items.removeAll()
        filteredItems.removeAll()
        appCounts.removeAll()
        publishAvailableApps()
        clearClipboard()
        DeveloperDiagnostics.record(DiagnosticsEvent.clearAll)
        return true
    }

    /// 是否有活跃的筛选条件
    var hasActiveFilters: Bool {
        !(searchQuery.isEmpty
            && typeFilter == nil
            && appFilter == nil
            && timeFilter == .any
            && pinTab == .all
            && !urlFilter
            && !handoffFilter
            && noteFilter == .any)
    }

    /// 清除所有筛选条件
    func clearFilters(recordDiagnostics: Bool = true) {
        let hadFilters = hasActiveFilters || !searchQuery.isEmpty
        // 已是默认态时不再写 @Published，避免打开面板时连打多次 executeSearch 卡入场动画
        guard hadFilters else { return }
        suppressFilterDiagnostics = true
        defer {
            suppressFilterDiagnostics = false
            performSearchImmediate()
        }
        searchQuery = ""
        typeFilter = nil
        appFilter = nil
        timeFilter = .any
        pinTab = .all
        urlFilter = false
        handoffFilter = false
        noteFilter = .any
        interpretedSearchQuery = nil
        naturalLanguageDateRange = nil
        naturalLanguageSearchGeneration += 1
        naturalLanguageSearchState = .idle
        if recordDiagnostics {
            DeveloperDiagnostics.record(DiagnosticsEvent.filterClear)
        }
    }

    func enqueuePaste(_ ids: [UUID]) {
        let generation = historyGeneration
        let start = DispatchTime.now()
        historyWriteQueue.async { [weak self] in
            let changes = DatabaseManager.shared.recordPaste(ids: ids)
            DispatchQueue.main.async {
                guard let self, self.historyGeneration == generation else { return }
                guard let changes else {
                    self.diagnosticsLog.error("粘贴历史更新失败", event: "store.paste.failed",
                                              metadata: ["item_count": String(ids.count)])
                    return
                }
                guard self.applyPaste(changes) else {
                    // 搜索可能命中当前内存窗口以外的收藏，重新对齐窗口。
                    self.loadRecent()
                    return
                }
                if DeveloperDiagnostics.isEnabled {
                    let ms = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
                    DeveloperDiagnostics.writePerfLine("\(Date()) | type: pasteHistory | total: \(ms)ms")
                }
            }
        }
    }

    @discardableResult
    func applyPaste(_ changes: [DatabaseManager.PasteUpdate]) -> Bool {
        guard !changes.isEmpty else { return true }
        if changes.count == 1, let change = changes.first {
            guard let index = items.firstIndex(where: { $0.id == change.id }) else { return false }
            var reordered = items
            var item = reordered.remove(at: index)
            item.timestamp = change.timestamp
            item.displayCount = change.displayCount
            reordered.insert(item, at: 0)
            items = reordered
            performSearchImmediate()
            return true
        }
        let byID = Dictionary(changes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        var promoted: [ClipboardItem] = []
        let remaining = items.filter { item in
            guard let change = byID[item.id] else { return true }
            var updated = item
            updated.timestamp = change.timestamp
            updated.displayCount = change.displayCount
            promoted.append(updated)
            return false
        }
        guard promoted.count == byID.count else { return false }
        promoted.sort { $0.timestamp > $1.timestamp }
        items = promoted + remaining
        performSearchImmediate()
        return true
    }

    func performNaturalLanguageSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        guard !usesDatabaseSearch || AppleIntelligencePreference.isEnabled else { return }

        naturalLanguageSearchGeneration += 1
        let generation = naturalLanguageSearchGeneration

        let availability = naturalLanguageSearchInterpreter.availability
        guard availability == .available else {
            naturalLanguageSearchState = .unavailable(availability)
            return
        }

        naturalLanguageSearchState = .searching
        do {
            let intent = try await naturalLanguageSearchInterpreter.interpret(
                query,
                availableApps: availableApps,
                now: Date(),
                calendar: .current
            )
            let semanticResults: [ClipboardItem]?
            if usesDatabaseSearch {
                semanticResults = await LocalSemanticSearchEngine.shared.search(
                    query: query,
                    intent: intent
                )
            } else {
                semanticResults = nil
            }
            guard generation == naturalLanguageSearchGeneration,
                  query == searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            else { return }

            applyNaturalLanguageSearchIntent(intent, semanticResults: semanticResults)
            naturalLanguageSearchState = .applied
        } catch is CancellationError {
            guard generation == naturalLanguageSearchGeneration else { return }
            naturalLanguageSearchState = .idle
        } catch {
            guard generation == naturalLanguageSearchGeneration else { return }
            naturalLanguageSearchState = .failed
            diagnosticsLog.error(
                "设备端自然语言搜索解析失败",
                event: "store.natural_language_search.failed"
            )
        }
    }

    func applyNaturalLanguageSearchIntent(
        _ intent: NaturalLanguageSearchIntent,
        semanticResults: [ClipboardItem]? = nil
    ) {
        interpretedSearchQuery = intent.keywords.joined(separator: " ")
        naturalLanguageDateRange = intent.dateRange
        naturalLanguageSearchSummary = Self.makeNaturalLanguageSearchSummary(intent)

        suppressFilterDiagnostics = true
        pinTab = intent.favoritesOnly ? .pinned : .all
        appFilter = intent.appName
        handoffFilter = intent.handoffOnly
        noteFilter = switch intent.noteRequirement {
        case .any: .any
        case .withNote: .withNote
        case .withoutNote: .withoutNote
        }
        timeFilter = .any

        switch intent.contentKind {
        case .any:
            typeFilter = nil
            urlFilter = false
        case .text:
            typeFilter = .text
            urlFilter = false
        case .link:
            typeFilter = nil
            urlFilter = true
        case .image:
            typeFilter = .image
            urlFilter = false
        case .file:
            typeFilter = .fileURL
            urlFilter = false
        case .rtf:
            typeFilter = .rtf
            urlFilter = false
        case .html:
            typeFilter = .html
            urlFilter = false
        }
        suppressFilterDiagnostics = false
        if let semanticResults {
            searchTask?.cancel()
            searchGeneration += 1
            let filters = SearchFilterSnapshot(
                query: interpretedSearchQuery ?? "",
                pinTab: pinTab,
                typeFilter: typeFilter,
                urlFilter: urlFilter,
                appFilter: appFilter,
                handoffFilter: handoffFilter,
                noteFilter: noteFilter,
                dateRange: naturalLanguageDateRange
            )
            filteredItems = Self.filteredResults(
                base: semanticResults,
                recentItems: items,
                filters: filters,
                searchedInDatabase: true
            )
        } else {
            executeSearch()
        }
    }

    func applyHistoryRetentionSettings(
        enforce: () -> Void = { DatabaseManager.shared.enforceHistoryRetention() },
        reloadFromDatabase: Bool = true
    ) {
        enforce()
        guard reloadFromDatabase else { return }
        loadRecent()
    }

    // MARK: - 内部

    func enqueueCapturedItem(_ item: ClipboardItem) {
        let generation = historyGeneration
        enqueuedInsert += 1
        let sequence = enqueuedInsert
        let persist = insertPersistence
        historyWriteQueue.async { [weak self] in
            autoreleasepool {
                let change = persist(item)
                let listItem = Self.listItem(for: item, result: change.result)
                DispatchQueue.main.async { [weak self] in
                    guard let self, historyGeneration == generation else { return }
                    if sequence > reloadedThroughInsert {
                        applyHistoryWrite(listItem, removedIDs: change.removedIDs)
                    }
                    if usesDatabaseSearch, listItem != nil, !change.removedIDs.contains(item.id) {
                        Task { await LocalSemanticSearchEngine.shared.index(item) }
                    }
                }
            }
        }
    }

    private func enqueueHistoryRetention() {
        let generation = historyGeneration
        historyWriteQueue.async { [weak self] in
            let removed = DatabaseManager.shared.enforceHistoryRetention()
            guard !removed.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, historyGeneration == generation else { return }
                applyHistoryWrite(nil, removedIDs: removed)
            }
        }
    }

    private nonisolated static func listItem(
        for item: ClipboardItem, result: DatabaseManager.InsertResult
    ) -> (item: ClipboardItem, oldID: UUID?)? {
        var isPinned = item.isPinned
        var favoriteNote = item.favoriteNote
        var favoriteNoteUpdatedAt = item.favoriteNoteUpdatedAt
        var replacedOldID: UUID?
        switch result {
        case .skippedDuplicate, .skipped:
            return nil
        case .replaced(let oldID, let preservedPinned, let preservedNote, let preservedNoteAt):
            replacedOldID = UUID(uuidString: oldID)
            isPinned = preservedPinned
            favoriteNote = preservedNote
            favoriteNoteUpdatedAt = preservedNoteAt
        case .inserted:
            break
        }

        // 与数据库列表投影一致：长正文截断，原始富文本数据只从数据库按需获取。
        let keepsFullContent = item.sourceFormat == .fileURL || item.sourceFormat == .image
        let contentLimit = DatabaseManager.listContentCharacterLimit
        let truncatedContent = keepsFullContent ? item.content : String(item.content.prefix(contentLimit))
        let listItem = ClipboardItem(
            id: item.id, timestamp: item.timestamp,
            content: truncatedContent, sourceFormat: item.sourceFormat, tags: item.tags,
            appName: item.appName, isHandoff: item.isHandoff,
            textAnnotation: item.textAnnotation,
            linkTitle: item.linkTitle,
            segmentsJSON: item.segmentsJSON,
            fileBookmarks: item.fileBookmarks,
            displayCount: item.displayCount, isPinned: isPinned,
            favoriteNote: favoriteNote,
            favoriteNoteUpdatedAt: favoriteNoteUpdatedAt
        )

        return (listItem, replacedOldID)
    }

    private func applyHistoryWrite(_ write: (item: ClipboardItem, oldID: UUID?)?, removedIDs: Set<UUID>) {
        guard let write, !removedIDs.contains(write.item.id) else {
            var removals = removedIDs
            if let oldID = write?.oldID { removals.insert(oldID) }
            guard !removals.isEmpty else { return }
            removeHistoryItems(removals)
            performSearchImmediate()
            publishAvailableApps()
            return
        }
        let (listItem, replacedOldID) = write
        let animate = shouldAnimateInsertion()
        let oldIndex = animate ? replacedOldID.flatMap { filteredOrder.positions[$0] } : nil

        var removals = removedIDs
        if let replacedOldID { removals.insert(replacedOldID) }
        removeHistoryItems(removals)
        items.insert(listItem, at: 0)
        adjustAppCount(listItem.appName, by: 1)

        if !hasActiveFilters {
            filteredItems = items
        } else {
            performSearchImmediate()
        }

        // 新卡若因筛选不可见则不做入场
        if animate, filteredItems.first?.id == listItem.id {
            insertAnimation = ClipboardInsertAnimation(newID: listItem.id, promoteFromIndex: oldIndex)
            let token = listItem.id
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(UIConstants.Motion.fast * 1_200_000_000))
                if insertAnimation?.newID == token {
                    insertAnimation = nil
                }
            }
        }

        publishAvailableApps()
    }

    private func removeHistoryItems(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        var removedApps: [String] = []
        items.removeAll { item in
            guard ids.contains(item.id) else { return false }
            if let name = item.appName { removedApps.append(name) }
            return true
        }
        for name in removedApps { adjustAppCount(name, by: -1) }
    }

    private func loadRecent() {
        loadingInitialHistory = false
        let limit = HistoryRetentionPolicy.current.maxItems
        items = historyWriteQueue.sync { DatabaseManager.shared.recent(limit: limit) }
        reloadedThroughInsert = enqueuedInsert
        performSearchImmediate()
        refreshAvailableApps()
    }

    private func performSearch() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 150_000_000) // 150ms 防抖
            guard !Task.isCancelled else { return }
            await MainActor.run {
                executeSearch()
            }
        }
    }

    private func performSearchImmediate() {
        guard !suppressFilterDiagnostics else { return }
        searchTask?.cancel()
        executeSearch()
    }

    private func executeSearch() {
        guard !loadingInitialHistory else { return }
        let query = (interpretedSearchQuery ?? searchQuery).trimmingCharacters(in: .whitespaces)
        let filters = SearchFilterSnapshot(
            query: query,
            pinTab: pinTab,
            typeFilter: typeFilter,
            urlFilter: urlFilter,
            appFilter: appFilter,
            handoffFilter: handoffFilter,
            noteFilter: noteFilter,
            dateRange: naturalLanguageDateRange ?? timeFilter.dateRange
        )
        let recentItems = items
        searchGeneration += 1

        // 确定基础数据源：生产环境关键词搜索走 SQLite FTS，覆盖完整历史和长文本。
        let searchedInDatabase = usesDatabaseSearch && !query.isEmpty
        guard searchedInDatabase else {
            filteredItems = Self.filteredResults(
                base: recentItems,
                recentItems: recentItems,
                filters: filters,
                searchedInDatabase: false
            )
            return
        }

        let generation = searchGeneration
        searchTask?.cancel()
        let manager = self
        searchTask = Task.detached(priority: .userInitiated) { [manager] in
            guard !Task.isCancelled else { return }
            let databaseResults = DatabaseManager.shared.search(
                query: query,
                limit: HistoryRetentionPolicy.current.maxItems
            )
            guard !Task.isCancelled else { return }
            let filteredResults = Self.filteredResults(
                base: databaseResults,
                recentItems: recentItems,
                filters: filters,
                searchedInDatabase: true
            )

            await MainActor.run {
                guard !Task.isCancelled,
                      manager.searchGeneration == generation
                else { return }
                manager.filteredItems = filteredResults
            }
        }
    }

    /// 纯函数过滤：不依赖 MainActor，供 detached 搜索任务在后台计算后回主线程赋值。
    /// 不 private 是为了让测试直接覆盖「数据库命中 + 内存补充」的合并顺序（收藏 tab 的语义依赖它）。
    nonisolated static func filteredResults(
        base initialBase: [ClipboardItem],
        recentItems: [ClipboardItem],
        filters: SearchFilterSnapshot,
        searchedInDatabase: Bool
    ) -> [ClipboardItem] {
        let query = filters.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let constrained = filters.typeFilter != nil || filters.urlFilter || filters.appFilter != nil
            || filters.handoffFilter || filters.noteFilter != .any || filters.dateRange != nil || filters.pinTab == .pinned
        func accepts(_ item: ClipboardItem) -> Bool {
            if let type = filters.typeFilter, item.sourceFormat != type { return false }
            if filters.urlFilter && !item.tags.isURL { return false }
            if let app = filters.appFilter, item.appName != app { return false }
            if filters.handoffFilter && !item.isHandoff { return false }
            if filters.pinTab == .pinned && !item.isPinned { return false }
            if let range = filters.dateRange, !range.contains(item.timestamp) { return false }
            if filters.noteFilter != .any {
                let empty = item.favoriteNote?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
                if empty == (filters.noteFilter == .withNote) { return false }
            }
            return true
        }
        guard searchedInDatabase else {
            if filters.query.isEmpty { return constrained ? initialBase.filter(accepts) : initialBase }
            guard !query.isEmpty else { return [] }
            return initialBase.filter { accepts($0) && $0.matches(query) }
        }
        // 保留数据库排名，并补足来源、子串和备注命中。先排除已命中项再做字符串转换。
        var result = constrained ? initialBase.filter(accepts) : initialBase
        guard !query.isEmpty else { return result }
        let existing = Set(initialBase.lazy.map(\.id))
        for item in recentItems {
            if Task.isCancelled { break }
            if !existing.contains(item.id), accepts(item), item.matches(query) { result.append(item) }
        }
        return result
    }

    private func refreshAvailableApps() {
        appCounts.removeAll(keepingCapacity: true)
        for item in items { adjustAppCount(item.appName, by: 1) }
        publishAvailableApps()
    }

    private func adjustAppCount(_ name: String?, by delta: Int) {
        guard let name, name != "Finder", name != "loginwindow" else { return }
        let count = appCounts[name, default: 0] + delta
        if count > 0 { appCounts[name] = count } else { appCounts.removeValue(forKey: name) }
    }

    private func publishAvailableApps() {
        guard appCounts.count != availableApps.count || availableApps.contains(where: { appCounts[$0] == nil }) else { return }
        availableApps = appCounts.keys.sorted()
    }

    private static func makeNaturalLanguageSearchSummary(
        _ intent: NaturalLanguageSearchIntent
    ) -> NaturalLanguageSearchSummary {
        var conditions: [String] = []
        if let range = intent.dateRange {
            let formatter = DateIntervalFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            conditions.append("\(L10n["search.smart_summary_date"]): \(formatter.string(from: range.lowerBound, to: range.upperBound.addingTimeInterval(-1)))")
        }
        if let appName = intent.appName {
            conditions.append("\(L10n["search.smart_summary_app"]): \(appName)")
        }
        if intent.contentKind != .any {
            let kindKey: String = switch intent.contentKind {
            case .any: ""
            case .text: "filter.type.text"
            case .link: "filter.type.link"
            case .image: "filter.type.image"
            case .file: "filter.type.fileURL"
            case .rtf: "filter.type.rtf"
            case .html: "filter.type.html"
            }
            conditions.append("\(L10n["search.smart_summary_type"]): \(L10n[kindKey])")
        }
        if intent.favoritesOnly { conditions.append(L10n["search.smart_summary_favorites"]) }
        if intent.handoffOnly { conditions.append(L10n["search.smart_summary_handoff"]) }
        switch intent.noteRequirement {
        case .any: break
        case .withNote: conditions.append(L10n["search.smart_summary_with_note"])
        case .withoutNote: conditions.append(L10n["search.smart_summary_without_note"])
        }
        return NaturalLanguageSearchSummary(
            topic: intent.semanticQuery,
            keywords: intent.keywords.joined(separator: "、"),
            conditions: conditions
        )
    }

}
