import XCTest
@testable import Pastry

private struct StubNaturalLanguageSearchInterpreter: NaturalLanguageSearchInterpreting {
    let availability: LocalLanguageModelAvailability
    var intent: NaturalLanguageSearchIntent?

    func interpret(
        _ query: String,
        availableApps: [String],
        now: Date,
        calendar: Calendar
    ) async throws -> NaturalLanguageSearchIntent {
        guard let intent else { throw CancellationError() }
        return intent
    }
}

// MARK: - StoreManager 测试套件
// 测试筛选、搜索、状态管理逻辑（CRUD 由 DatabaseManagerTests 覆盖）

@MainActor
final class StoreManagerTests: XCTestCase {
    var store: StoreManager!

    override func setUp() async throws {
        // 每个测试自己创建 StoreManager
    }

    override func tearDown() async throws {
        store = nil
    }

    func testPasteUpdatesCurrentItemsWithoutReplacingMetadataOrFilters() {
        let a = ClipboardItem(content: "a", sourceFormat: .text, appName: "A", isPinned: true)
        let b = ClipboardItem(content: "b", sourceFormat: .html, appName: "B")
        let c = ClipboardItem(content: "c", sourceFormat: .text, favoriteNote: "备注")
        store = StoreManager(items: [a, b, c])
        let now = Date()
        store.typeFilter = .text
        XCTAssertEqual(store.filteredOrder.ids, [a.id, c.id])
        XCTAssertTrue(store.applyPaste([
            .init(id: b.id, timestamp: now, displayCount: 3),
            .init(id: c.id, timestamp: now.addingTimeInterval(1), displayCount: 2)
        ]))
        XCTAssertEqual(store.items.map(\.id), [c.id, b.id, a.id])
        XCTAssertEqual(store.filteredOrder.ids, [c.id, a.id])
        XCTAssertEqual(store.filteredOrder.positions[a.id], 1)
        XCTAssertEqual(store.items[0].favoriteNote, "备注")
        XCTAssertEqual(store.items[1].displayCount, 3)
        XCTAssertEqual(store.availableApps, ["A", "B"])
        XCTAssertTrue(store.applyPaste([.init(id: a.id, timestamp: now.addingTimeInterval(2), displayCount: 4)]))
        XCTAssertEqual(store.filteredItems.map(\.id), [a.id, c.id])
        XCTAssertEqual(store.items.first?.displayCount, 4)
        XCTAssertTrue(store.items[0].isPinned)
        XCTAssertFalse(store.applyPaste([.init(id: UUID(), timestamp: now, displayCount: 1)]))
        XCTAssertEqual(store.items.count, 3)
    }

    func testSearchKeepsRankAndAddsSubstringMatchesOnlyOnce() {
        let a = ClipboardItem(content: "Match", sourceFormat: .text)
        let b = ClipboardItem(content: "substringMATCH", sourceFormat: .text)
        let c = ClipboardItem(content: "c", sourceFormat: .html, appName: "Match")
        let d = ClipboardItem(content: "d", sourceFormat: .text, favoriteNote: "match")
        let filters = StoreManager.SearchFilterSnapshot(
            query: "MATCH", pinTab: .all, typeFilter: .text, urlFilter: false, appFilter: nil,
            handoffFilter: false, noteFilter: .any, dateRange: nil
        )
        let results = StoreManager.filteredResults(base: [a], recentItems: [b, c, a, d],
                                                   filters: filters, searchedInDatabase: true)
        XCTAssertEqual(results.map(\.id), [a.id, b.id, d.id])
    }

    // MARK: - 辅助方法

    private func makeStoreWithItems(_ specs: [(content: String, type: SourceFormat, app: String?, pinned: Bool, daysAgo: Int)]) -> StoreManager {
        let cal = Calendar.current
        let now = Date()
        let items: [ClipboardItem] = specs.map { spec in
            let date = cal.date(byAdding: .day, value: -spec.daysAgo, to: now)!
            return ClipboardItem(
                timestamp: date,
                content: spec.content,
                sourceFormat: spec.type,
                appName: spec.app,
                isPinned: spec.pinned
            )
        }
        return StoreManager(items: items)
    }

    private func waitUntil(
        timeout: TimeInterval = 2,
        condition: () -> Bool
    ) async throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    // MARK: - PinTab 筛选

    func testPinTabAllShowsEverything() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", true, 0),
            ("B", .text, "Chrome", false, 0),
        ])

        store.pinTab = .all
        XCTAssertEqual(store.filteredItems.count, 2)
    }

    func testPinTabPinnedOnlyShowsPinned() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", true, 0),
            ("B", .text, "Chrome", false, 0),
            ("C", .text, "Xcode", true, 0),
        ])

        store.pinTab = .pinned
        XCTAssertEqual(store.filteredItems.count, 2)
        XCTAssertTrue(store.filteredItems.allSatisfy { $0.isPinned })
    }

    /// 数据库搜索会按 App 名从内存列表补充结果，收藏 tab 的过滤必须在这之后仍然成立
    func testPinnedTabExcludesUnpinnedAppNameMatches() {
        let pinned = ClipboardItem(content: "已收藏内容", sourceFormat: .text, appName: "Safari", isPinned: true)
        let unpinned = ClipboardItem(content: "普通内容", sourceFormat: .text, appName: "Safari 书签", isPinned: false)
        let filters = StoreManager.SearchFilterSnapshot(
            query: "Safari",
            pinTab: .pinned,
            typeFilter: nil,
            urlFilter: false,
            appFilter: nil,
            handoffFilter: false,
            noteFilter: .any,
            dateRange: nil
        )

        let results = StoreManager.filteredResults(
            base: [pinned],
            recentItems: [pinned, unpinned],
            filters: filters,
            searchedInDatabase: true
        )

        XCTAssertEqual(results.map(\.id), [pinned.id])
    }

    /// 链接标题异步回填后，默认（无筛选）视图必须立即显示，而不是等下一次搜索重算
    func testLinkTitleUpdateIsVisibleInDefaultList() {
        let item = ClipboardItem(content: "https://example.com", sourceFormat: .text)
        var persistedID: UUID?
        var persistedTitle: String?
        store = StoreManager(
            items: [item],
            updateLinkTitlePersistence: { id, title in
                persistedID = id
                persistedTitle = title
            }
        )

        store.updateLinkTitle(item.id, linkTitle: "示例标题")

        XCTAssertEqual(store.filteredItems.first?.linkTitle, "示例标题")
        XCTAssertEqual(persistedID, item.id)
        XCTAssertEqual(persistedTitle, "示例标题")
    }

    // MARK: - 类型筛选

    func testTypeFilterText() {
        store = makeStoreWithItems([
            ("text a", .text, "Safari", false, 0),
            ("img 1", .image, "Preview", false, 0),
            ("text b", .text, "Chrome", false, 0),
        ])

        store.typeFilter = .text
        XCTAssertEqual(store.filteredItems.count, 2)
        XCTAssertTrue(store.filteredItems.allSatisfy { $0.sourceFormat == .text })
    }

    func testTypeFilterImage() {
        store = makeStoreWithItems([
            ("text a", .text, "Safari", false, 0),
            ("img 1", .image, "Preview", false, 0),
        ])

        store.typeFilter = .image
        XCTAssertEqual(store.filteredItems.count, 1)
        XCTAssertEqual(store.filteredItems[0].sourceFormat, .image)
    }

    func testTypeFilterNilShowsAll() {
        store = makeStoreWithItems([
            ("text a", .text, "Safari", false, 0),
            ("img 1", .image, "Preview", false, 0),
        ])

        store.typeFilter = nil
        XCTAssertEqual(store.filteredItems.count, 2)
    }

    // MARK: - App 筛选

    func testAppFilter() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", false, 0),
            ("B", .text, "Chrome", false, 0),
            ("C", .text, "Safari", false, 0),
        ])

        store.appFilter = "Safari"
        XCTAssertEqual(store.filteredItems.count, 2)
        XCTAssertTrue(store.filteredItems.allSatisfy { $0.appName == "Safari" })
    }

    func testAppFilterNilShowsAll() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", false, 0),
            ("B", .text, "Chrome", false, 0),
        ])

        store.appFilter = nil
        XCTAssertEqual(store.filteredItems.count, 2)
    }

    // MARK: - URL / Handoff 筛选

    func testURLFilterKeepsOnlyURLTaggedItems() {
        let items = [
            ClipboardItem(
                content: "https://example.com",
                sourceFormat: .text,
                tags: ContentTags(isURL: true),
                appName: "Safari"
            ),
            ClipboardItem(content: "plain note", sourceFormat: .text, appName: "Notes"),
            ClipboardItem(
                content: "https://other.test",
                sourceFormat: .html,
                tags: ContentTags(isURL: true),
                appName: "Chrome"
            ),
        ]
        store = StoreManager(items: items)
        store.urlFilter = true
        XCTAssertEqual(store.filteredItems.count, 2)
        XCTAssertTrue(store.filteredItems.allSatisfy { $0.tags.isURL })
    }

    func testURLFilterOffShowsAll() {
        let items = [
            ClipboardItem(
                content: "https://example.com",
                sourceFormat: .text,
                tags: ContentTags(isURL: true)
            ),
            ClipboardItem(content: "plain", sourceFormat: .text),
        ]
        store = StoreManager(items: items)
        store.urlFilter = false
        XCTAssertEqual(store.filteredItems.count, 2)
    }

    func testHandoffFilterKeepsOnlyHandoffItems() {
        let items = [
            ClipboardItem(content: "from phone", sourceFormat: .text, isHandoff: true),
            ClipboardItem(content: "local", sourceFormat: .text, isHandoff: false),
            ClipboardItem(content: "from ipad", sourceFormat: .text, isHandoff: true),
        ]
        store = StoreManager(items: items)
        store.handoffFilter = true
        XCTAssertEqual(store.filteredItems.count, 2)
        XCTAssertTrue(store.filteredItems.allSatisfy(\.isHandoff))
    }

    func testHandoffFilterOffShowsAll() {
        let items = [
            ClipboardItem(content: "from phone", sourceFormat: .text, isHandoff: true),
            ClipboardItem(content: "local", sourceFormat: .text, isHandoff: false),
        ]
        store = StoreManager(items: items)
        store.handoffFilter = false
        XCTAssertEqual(store.filteredItems.count, 2)
    }

    // MARK: - 备注筛选

    func testNoteFilterWithAndWithoutNote() {
        let items = [
            ClipboardItem(content: "meeting link", sourceFormat: .text, favoriteNote: "周会时复制"),
            ClipboardItem(content: "plain text", sourceFormat: .text),
            ClipboardItem(content: "blank note", sourceFormat: .text, favoriteNote: "   "),
        ]
        store = StoreManager(items: items)

        store.noteFilter = .withNote
        XCTAssertEqual(store.filteredItems.map(\.content), ["meeting link"])

        store.noteFilter = .withoutNote
        XCTAssertEqual(Set(store.filteredItems.map(\.content)), Set(["plain text", "blank note"]))
    }

    // MARK: - 时间筛选

    func testTimeFilterToday() {
        // "A" 是 2 天前，"B" 是今天
        store = makeStoreWithItems([
            ("A", .text, "Safari", false, 2),
            ("B", .text, "Chrome", false, 0),
        ])

        store.timeFilter = .today
        XCTAssertEqual(store.filteredItems.count, 1)
        XCTAssertEqual(store.filteredItems[0].content, "B")
    }

    func testTimeFilterAny() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", false, 10),
            ("B", .text, "Chrome", false, 5),
        ])

        store.timeFilter = .any
        XCTAssertEqual(store.filteredItems.count, 2)
    }

    func testTimeFilterLast30Days() {
        store = makeStoreWithItems([
            ("old", .text, "Safari", false, 35),
            ("recent", .text, "Chrome", false, 10),
            ("today", .text, "Xcode", false, 0),
        ])

        store.timeFilter = .last30Days
        XCTAssertEqual(store.filteredItems.count, 2)
        XCTAssertFalse(store.filteredItems.contains { $0.content == "old" })
    }

    // MARK: - 组合筛选

    func testCombinedFilters() {
        store = makeStoreWithItems([
            ("pinned text safari", .text, "Safari", true, 0),
            ("pinned img safari", .image, "Safari", true, 0),
            ("normal text safari", .text, "Safari", false, 0),
            ("pinned text chrome", .text, "Chrome", true, 0),
            ("pinned text safari old", .text, "Safari", true, 35),  // >30 天，应被筛掉
        ])

        store.pinTab = .pinned
        store.typeFilter = .text
        store.appFilter = "Safari"
        store.timeFilter = .last30Days

        XCTAssertEqual(store.filteredItems.count, 1)
        XCTAssertEqual(store.filteredItems[0].content, "pinned text safari")
    }

    // MARK: - 设备端自然语言搜索

    func testNaturalLanguageIntentReusesKeywordAndStructuredFilters() {
        store = makeStoreWithItems([
            ("SQLite migration plan", .text, "Safari", true, 0),
            ("SQLite migration plan", .text, "Xcode", true, 0),
            ("SQLite migration plan", .image, "Safari", true, 0),
            ("unrelated", .text, "Safari", true, 0),
            ("SQLite migration plan", .text, "Safari", false, 0),
        ])
        store.searchQuery = "今天从 Safari 复制并收藏的 SQLite migration 文本"

        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        store.applyNaturalLanguageSearchIntent(
            NaturalLanguageSearchIntent(
                keywords: ["SQLite", "migration"],
                semanticQuery: "SQLite migration plan",
                appName: "Safari",
                contentKind: .text,
                startDate: start,
                endDate: end,
                favoritesOnly: true,
                handoffOnly: false,
                noteRequirement: .any
            )
        )

        XCTAssertEqual(store.filteredItems.count, 1)
        XCTAssertEqual(store.filteredItems.first?.appName, "Safari")
        XCTAssertEqual(store.filteredItems.first?.sourceFormat, .text)
        XCTAssertTrue(store.filteredItems.first?.isPinned == true)
        XCTAssertEqual(store.naturalLanguageSearchSummary?.topic, "SQLite migration plan")
        XCTAssertTrue(store.naturalLanguageSearchSummary?.conditions.contains(where: { $0.contains("Safari") }) == true)
    }

    func testNaturalLanguageLinkIntentUsesURLTagInsteadOfSourceFormat() {
        let items = [
            ClipboardItem(
                content: "https://example.com",
                sourceFormat: .text,
                tags: ContentTags(isURL: true),
                appName: "Safari"
            ),
            ClipboardItem(content: "example", sourceFormat: .text, appName: "Safari"),
        ]
        store = StoreManager(items: items)
        store.searchQuery = "Safari 复制的链接"
        store.applyNaturalLanguageSearchIntent(
            NaturalLanguageSearchIntent(
                keywords: [],
                semanticQuery: "release link",
                appName: "Safari",
                contentKind: .link,
                startDate: nil,
                endDate: nil,
                favoritesOnly: false,
                handoffOnly: false,
                noteRequirement: .any
            )
        )

        XCTAssertEqual(store.filteredItems.map(\.content), ["https://example.com"])
        XCTAssertTrue(store.urlFilter)
        XCTAssertNil(store.typeFilter)
    }

    func testNaturalLanguageSearchReportsUnavailableModelWithoutChangingFilters() async {
        let interpreter = StubNaturalLanguageSearchInterpreter(
            availability: .appleIntelligenceNotEnabled,
            intent: nil
        )
        store = StoreManager(
            items: [ClipboardItem(content: "hello", sourceFormat: .text)],
            naturalLanguageSearchInterpreter: interpreter
        )
        store.searchQuery = "昨天复制的内容"

        await store.performNaturalLanguageSearch()

        XCTAssertEqual(
            store.naturalLanguageSearchState,
            .unavailable(.appleIntelligenceNotEnabled)
        )
        XCTAssertEqual(store.timeFilter, .any)
    }

    func testNaturalLanguageSearchAppliesInjectedModelResult() async {
        let intent = NaturalLanguageSearchIntent(
            keywords: ["release"],
            semanticQuery: "release URL",
            appName: "Safari",
            contentKind: .link,
            startDate: nil,
            endDate: nil,
            favoritesOnly: false,
            handoffOnly: false,
            noteRequirement: .any
        )
        let interpreter = StubNaturalLanguageSearchInterpreter(
            availability: .available,
            intent: intent
        )
        store = StoreManager(
            items: [
                ClipboardItem(
                    content: "https://example.com/release",
                    sourceFormat: .text,
                    tags: ContentTags(isURL: true),
                    appName: "Safari"
                ),
                ClipboardItem(content: "release notes", sourceFormat: .text, appName: "Safari"),
            ],
            naturalLanguageSearchInterpreter: interpreter
        )
        store.searchQuery = "Safari 里复制的 release 链接"

        await store.performNaturalLanguageSearch()

        XCTAssertEqual(store.naturalLanguageSearchState, .applied)
        XCTAssertEqual(store.filteredItems.map(\.content), ["https://example.com/release"])
    }

    // MARK: - hasActiveFilters

    func testHasActiveFiltersFalseByDefault() {
        store = makeStoreWithItems([("A", .text, nil, false, 0)])
        XCTAssertFalse(store.hasActiveFilters)
    }

    func testEachFilterIndependentlyActivatesFiltering() {
        let changes: [(String, (StoreManager) -> Void)] = [
            ("search", { $0.searchQuery = "A" }), ("type", { $0.typeFilter = .image }),
            ("pin", { $0.pinTab = .pinned }), ("app", { $0.appFilter = "Safari" }),
            ("time", { $0.timeFilter = .today }), ("url", { $0.urlFilter = true }),
            ("handoff", { $0.handoffFilter = true }), ("note", { $0.noteFilter = .withNote }),
        ]
        for (name, change) in changes {
            store = makeStoreWithItems([("A", .text, nil, false, 0)])
            XCTAssertFalse(store.hasActiveFilters, name)
            change(store)
            XCTAssertTrue(store.hasActiveFilters, name)
        }
    }

    /// 无结果搜索清空后，应立刻恢复列表，不能等防抖（否则会闪「无历史」空状态）。
    func testClearingSearchQueryRestoresItemsImmediately() async throws {
        store = makeStoreWithItems([
            ("hello", .text, nil, false, 0),
            ("world", .text, nil, false, 0),
        ])
        store.searchQuery = "nomatch-zzzz"
        let searchCompleted = try await waitUntil { store.filteredItems.isEmpty }
        XCTAssertTrue(searchCompleted, "无匹配搜索应在超时前完成")

        store.searchQuery = ""
        XCTAssertEqual(store.filteredItems.count, 2, "清空搜索应同步恢复，不应仍为空")
        XCTAssertFalse(
            OverlayInteractionModel.hasActiveFilters(
                searchQuery: store.searchQuery,
                typeFilter: store.typeFilter,
                appFilter: store.appFilter,
                timeFilter: store.timeFilter,
                urlFilter: store.urlFilter,
                handoffFilter: store.handoffFilter
            )
        )
    }

    // MARK: - clearFilters

    func testClearFiltersResetsAll() {
        store = makeStoreWithItems([("A", .text, "Safari", false, 0)])
        store.searchQuery = "A"
        store.typeFilter = .text
        store.appFilter = "Safari"
        store.timeFilter = .today
        store.pinTab = .pinned
        store.urlFilter = true
        store.handoffFilter = true
        store.noteFilter = .withoutNote

        store.clearFilters()

        XCTAssertEqual(store.searchQuery, "")
        XCTAssertNil(store.typeFilter)
        XCTAssertNil(store.appFilter)
        XCTAssertEqual(store.timeFilter, .any)
        XCTAssertEqual(store.pinTab, .all)
        XCTAssertFalse(store.urlFilter)
        XCTAssertFalse(store.handoffFilter)
        XCTAssertEqual(store.noteFilter, .any)
        XCTAssertFalse(store.hasActiveFilters)
    }

    func testClearFiltersNoOpWhenAlreadyClearDoesNotReselect() {
        store = makeStoreWithItems([("A", .text, "Safari", false, 0)])
        let before = store.filteredItems.map(\.id)
        store.clearFilters()
        XCTAssertEqual(store.filteredItems.map(\.id), before)
        store.clearFilters()
        XCTAssertEqual(store.filteredItems.map(\.id), before)
    }

    // MARK: - History Retention

    func testApplyHistoryRetentionSettingsInvokesCleanup() {
        store = makeStoreWithItems([("A", .text, "Safari", false, 0)])
        var didEnforce = false

        store.applyHistoryRetentionSettings(
            enforce: { didEnforce = true },
            reloadFromDatabase: false
        )

        XCTAssertTrue(didEnforce)
    }

    // MARK: - togglePin

    func testTogglePinInMemory() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", false, 0),
        ])
        let item = store.filteredItems[0]

        _ = store.togglePin(item)

        // 注意：togglePin 会调用 DatabaseManager.shared.togglePin
        // 在测试环境这里会失败（无真实 DB），但内存状态应更新
        XCTAssertTrue(store.filteredItems[0].isPinned)
    }

    func testTogglePinUnpinInMemory() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", true, 0),
        ])
        let item = store.filteredItems[0]

        _ = store.togglePin(item)

        XCTAssertFalse(store.filteredItems[0].isPinned)
    }

    func testTogglePinPersistenceFailureKeepsStateAndReturnsFailure() {
        let item = ClipboardItem(content: "A", sourceFormat: .text, isPinned: false)
        store = StoreManager(items: [item], togglePinPersistence: { _ in false })

        XCTAssertFalse(store.togglePin(item))
        XCTAssertFalse(store.filteredItems[0].isPinned)
    }

    func testBatchPinReportsPartialFailureAndKeepsCompletedChanges() {
        let first = ClipboardItem(content: "A", sourceFormat: .text, isPinned: false)
        let second = ClipboardItem(content: "B", sourceFormat: .text, isPinned: false)
        store = StoreManager(
            items: [first, second],
            setPinPersistence: { id, _ in id == first.id }
        )

        let result = store.setPinForSelected([first.id, second.id], pinned: true)

        XCTAssertEqual(result, .init(requested: 2, completed: 1, failed: 1))
        XCTAssertTrue(store.items.first(where: { $0.id == first.id })!.isPinned)
        XCTAssertFalse(store.items.first(where: { $0.id == second.id })!.isPinned)
    }

    func testClearFailureKeepsItemsAndDoesNotClearInjectedClipboard() {
        let item = ClipboardItem(content: "A", sourceFormat: .text)
        var clipboardClearCount = 0
        store = StoreManager(
            items: [item],
            clearAllPersistence: { false },
            clearClipboard: { clipboardClearCount += 1 }
        )

        XCTAssertFalse(store.clearAll())
        XCTAssertEqual(store.items.map(\.id), [item.id])
        XCTAssertEqual(clipboardClearCount, 0)
    }

    func testClearSuccessRemovesFavoritesAndUsesOnlyInjectedClipboard() {
        let item = ClipboardItem(content: "A", sourceFormat: .text)
        let favorite = ClipboardItem(content: "B", sourceFormat: .text, isPinned: true)
        var clipboardClearCount = 0
        store = StoreManager(
            items: [item, favorite],
            clearAllPersistence: { true },
            clearClipboard: { clipboardClearCount += 1 }
        )

        XCTAssertTrue(store.clearAll())
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.filteredItems.isEmpty)
        XCTAssertEqual(clipboardClearCount, 1)
    }

    // MARK: - deleteSelected

    func testDeleteSelectionPreservingFavoritesRechecksBeforeDeletion() {
        let favorite = ClipboardItem(content: "A", sourceFormat: .text, isPinned: true)
        let newlyPinned = ClipboardItem(content: "B", sourceFormat: .text)
        let ordinary = ClipboardItem(content: "C", sourceFormat: .text)
        var clipboardClearCount = 0
        store = StoreManager(
            items: [favorite, newlyPinned, ordinary],
            clearClipboard: { clipboardClearCount += 1 }
        )

        let targets: Set<UUID> = [favorite.id, newlyPinned.id, ordinary.id]
        XCTAssertEqual(store.favoriteIDs(in: targets), [favorite.id])
        XCTAssertTrue(store.togglePin(newlyPinned))

        XCTAssertEqual(store.deleteSelected(targets), [ordinary.id])
        XCTAssertEqual(Set(store.filteredItems.map(\.id)), [favorite.id, newlyPinned.id])
        XCTAssertEqual(clipboardClearCount, 0)
    }

    func testDeleteSelectedRemovesConfirmedFavoritesAndClearsEmptyClipboard() {
        var clipboardClearCount = 0
        let favorite = ClipboardItem(content: "favorite", sourceFormat: .text, isPinned: true)
        let normal = ClipboardItem(content: "normal", sourceFormat: .text)
        store = StoreManager(items: [favorite, normal], clearClipboard: { clipboardClearCount += 1 })

        let ids = Set(store.filteredItems.map(\.id))
        let deletedIds = store.deleteSelected(ids, approvedFavoriteIDs: store.favoriteIDs(in: ids))

        XCTAssertEqual(deletedIds, ids)
        XCTAssertTrue(store.filteredItems.isEmpty)
        XCTAssertEqual(clipboardClearCount, 1)
    }

    func testDeleteSelectedDoesNotDeleteNewlyPinnedItemsOnConfirmation() {
        let favorite = ClipboardItem(content: "favorite", sourceFormat: .text, isPinned: true)
        let newlyPinned = ClipboardItem(content: "newly pinned", sourceFormat: .text)
        store = StoreManager(items: [favorite, newlyPinned])
        let ids: Set<UUID> = [favorite.id, newlyPinned.id]
        let approved = store.favoriteIDs(in: ids)
        XCTAssertTrue(store.togglePin(newlyPinned))

        XCTAssertEqual(store.deleteSelected(ids, approvedFavoriteIDs: approved), [favorite.id])
        XCTAssertEqual(store.items.map(\.id), [newlyPinned.id])
    }

    func testDeleteSelectedRemovesMultiple() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", false, 0),
            ("B", .text, "Chrome", false, 0),
            ("C", .text, "Xcode", false, 0),
        ])

        let ids = Set(store.filteredItems.prefix(2).map { $0.id })
        let deletedIds = store.deleteSelected(ids)

        XCTAssertEqual(deletedIds, ids)
        XCTAssertEqual(store.filteredItems.count, 1)
    }

    // MARK: - dedupKey 含 textAnnotation

    func testDedupKeyIncludesTextAnnotation() {
        let a = ClipboardItem(content: "/tmp/img.png", sourceFormat: .image, textAnnotation: "hello")
        let b = ClipboardItem(content: "/tmp/img.png", sourceFormat: .image, textAnnotation: "world")
        // 不同附注 → 不同 dedupKey
        XCTAssertNotEqual(a.dedupKey, b.dedupKey)
    }

    func testDedupKeySameWhenAnnotationSame() {
        let a = ClipboardItem(content: "/tmp/img.png", sourceFormat: .image, textAnnotation: "same")
        let b = ClipboardItem(content: "/tmp/img.png", sourceFormat: .image, textAnnotation: "same")
        XCTAssertEqual(a.dedupKey, b.dedupKey)
    }

    func testDedupKeyNilAnnotation() {
        let a = ClipboardItem(content: "/tmp/img.png", sourceFormat: .image)
        let b = ClipboardItem(content: "/tmp/img.png", sourceFormat: .image, textAnnotation: "has text")
        XCTAssertNotEqual(a.dedupKey, b.dedupKey)
    }

    func testDedupKeySeparatesTextAndFileURL() {
        let text = ClipboardItem(content: "/tmp/demo.txt", sourceFormat: .text)
        let file = ClipboardItem(content: "/tmp/demo.txt", sourceFormat: .fileURL)

        XCTAssertNotEqual(text.dedupKey, file.dedupKey)
    }

    func testDedupKeySeparatesFileURLAndImage() {
        let file = ClipboardItem(content: "/tmp/demo.png", sourceFormat: .fileURL)
        let image = ClipboardItem(content: "/tmp/demo.png", sourceFormat: .image)

        XCTAssertNotEqual(file.dedupKey, image.dedupKey)
    }

    // MARK: - dedupKey 含 segments

    func testDedupKeyIncludesSegments() {
        let a = ClipboardItem(content: "text", sourceFormat: .html, segments: [
            .image(url: "https://a.com/1.png"), .text("文字")
        ])
        let b = ClipboardItem(content: "text", sourceFormat: .html, segments: [
            .image(url: "https://a.com/2.png"), .text("文字")
        ])
        // 不同图片 URL → 不同 dedupKey
        XCTAssertNotEqual(a.dedupKey, b.dedupKey)
    }

    func testDedupKeySameSegmentsSame() {
        let segs: [ContentSegment] = [.text("A"), .image(url: "https://a.com/pic.png")]
        let a = ClipboardItem(content: "A", sourceFormat: .html, segments: segs)
        let b = ClipboardItem(content: "A", sourceFormat: .html, segments: segs)
        XCTAssertEqual(a.dedupKey, b.dedupKey)
    }

    func testDedupKeySegmentsNilVsSome() {
        let a = ClipboardItem(content: "text", sourceFormat: .html, segments: nil)
        let b = ClipboardItem(content: "text", sourceFormat: .html, segments: [.text("text")])
        XCTAssertNotEqual(a.dedupKey, b.dedupKey)
    }

    func testQueuedWritesPublishInOrderAndApplyReplacementAndRetention() async {
        let old = ClipboardItem(content: "old", sourceFormat: .text, appName: "Safari")
        let pruned = ClipboardItem(content: "pruned", sourceFormat: .text, appName: "Notes")
        let first = ClipboardItem(content: "first", sourceFormat: .text, appName: "Xcode")
        let second = ClipboardItem(content: "second", sourceFormat: .text, appName: "Chrome")
        store = StoreManager(items: [old, pruned], insertPersistence: { item in
            if item.id == first.id {
                return (.replaced(oldID: old.id.uuidString, isPinned: true,
                                  favoriteNote: "备注", favoriteNoteUpdatedAt: nil), [pruned.id])
            }
            return (.inserted, [])
        })
        let published = expectation(description: "两次写入按队列顺序发布")
        let observation = store.$items.sink { items in
            if items.first?.id == second.id { published.fulfill() }
        }
        store.enqueueCapturedItem(first)
        store.enqueueCapturedItem(second)
        await fulfillment(of: [published], timeout: 3)
        withExtendedLifetime(observation) {}
        XCTAssertEqual(store.items.map(\.id), [second.id, first.id])
        XCTAssertEqual(store.items.last?.favoriteNote, "备注")
        XCTAssertEqual(store.items.last?.isPinned, true)
        XCTAssertEqual(store.availableApps, ["Chrome", "Xcode"])
    }

    func testClearDiscardsUnpublishedWritesWithoutBlockingNewItems() async {
        let old = ClipboardItem(content: "old", sourceFormat: .text, appName: "Safari")
        let next = ClipboardItem(content: "new", sourceFormat: .text, appName: "Notes")
        store = StoreManager(items: [])
        let published = expectation(description: "清空后的复制正常发布")
        let observation = store.$items.sink { items in
            if items.first?.id == next.id { published.fulfill() }
        }
        store.enqueueCapturedItem(old)
        XCTAssertTrue(store.clearAll())
        store.enqueueCapturedItem(next)
        await fulfillment(of: [published], timeout: 3)
        withExtendedLifetime(observation) {}
        XCTAssertEqual(store.items.map(\.id), [next.id])
        XCTAssertEqual(store.availableApps, ["Notes"])
    }

    // MARK: - availableApps

    func testAvailableAppsDedupedAndSorted() {
        store = makeStoreWithItems([
            ("A", .text, "Safari", false, 0),
            ("B", .text, "Chrome", false, 0),
            ("C", .text, "Safari", false, 0),
            ("D", .text, "Xcode", false, 0),
        ])

        XCTAssertEqual(store.availableApps, ["Chrome", "Safari", "Xcode"])
    }

    func testAvailableAppsExcludesFinder() {
        store = makeStoreWithItems([
            ("A", .text, "Finder", false, 0),
            ("B", .text, "Safari", false, 0),
        ])

        XCTAssertEqual(store.availableApps, ["Safari"])
    }

    func testAvailableAppsExcludesLoginwindow() {
        store = makeStoreWithItems([
            ("A", .text, "loginwindow", false, 0),
            ("B", .text, "Safari", false, 0),
        ])

        XCTAssertEqual(store.availableApps, ["Safari"])
    }

    func testAvailableAppsHandlesNilApp() {
        store = makeStoreWithItems([
            ("A", .text, nil, false, 0),
            ("B", .text, "Safari", false, 0),
        ])

        XCTAssertEqual(store.availableApps, ["Safari"])
    }

    // MARK: - 时间区间筛选（双向范围）

    func testYesterdayExcludesToday() {
        // yesterday: 1 天前；today: 0 天前 → yesterday 不应包含 today
        store = makeStoreWithItems([
            ("A", .text, nil, false, 1),
            ("B", .text, nil, false, 0),
        ])
        store.timeFilter = .yesterday
        XCTAssertEqual(store.filteredItems.count, 1)
        XCTAssertEqual(store.filteredItems[0].content, "A")
    }

    func testYesterdayExcludesTwoDaysAgo() {
        store = makeStoreWithItems([
            ("A", .text, nil, false, 2),
            ("B", .text, nil, false, 1),
        ])
        store.timeFilter = .yesterday
        XCTAssertEqual(store.filteredItems.count, 1)
        XCTAssertEqual(store.filteredItems[0].content, "B")
    }

    func testThisWeekRange() {
        let cal = Calendar.current
        let todayWeekday = cal.component(.weekday, from: Date())
        // 本周一 = daysAgo = todayWeekday - 2 (假设周一=2)
        let daysSinceMonday = (todayWeekday - cal.firstWeekday + 7) % 7
        let lastMondayOffset = daysSinceMonday + 7

        store = makeStoreWithItems([
            ("A", .text, nil, false, daysSinceMonday),          // 本周一
            ("B", .text, nil, false, lastMondayOffset + 3),     // 上周
        ])
        store.timeFilter = .thisWeek
        XCTAssertTrue(store.filteredItems.contains { $0.content == "A" })
        XCTAssertFalse(store.filteredItems.contains { $0.content == "B" })
    }

    func testLastWeekExcludesThisWeek() {
        let cal = Calendar.current
        let todayWeekday = cal.component(.weekday, from: Date())
        let daysSinceMonday = (todayWeekday - cal.firstWeekday + 7) % 7
        let lastMondayOffset = daysSinceMonday + 7

        store = makeStoreWithItems([
            ("A", .text, nil, false, lastMondayOffset),         // 上周一
            ("B", .text, nil, false, daysSinceMonday),          // 本周一
        ])
        store.timeFilter = .lastWeek
        XCTAssertTrue(store.filteredItems.contains { $0.content == "A" })
        XCTAssertFalse(store.filteredItems.contains { $0.content == "B" })
    }

    func testTodayExcludesYesterday() {
        store = makeStoreWithItems([
            ("A", .text, nil, false, 1),
            ("B", .text, nil, false, 0),
        ])
        store.timeFilter = .today
        XCTAssertEqual(store.filteredItems.count, 1)
        XCTAssertEqual(store.filteredItems[0].content, "B")
    }

    func testLast30DaysIncludesNow() {
        store = makeStoreWithItems([
            ("A", .text, nil, false, 0),    // now
            ("B", .text, nil, false, 10),   // 10 天前
            ("C", .text, nil, false, 35),   // 35 天前
        ])
        store.timeFilter = .last30Days
        XCTAssertEqual(store.filteredItems.count, 2)
        XCTAssertTrue(store.filteredItems.contains { $0.content == "A" })
        XCTAssertTrue(store.filteredItems.contains { $0.content == "B" })
        XCTAssertFalse(store.filteredItems.contains { $0.content == "C" })
    }

    // MARK: - TimeFilter.label 本地化覆盖

    /// 所有时间筛选项都有非空标签
    func testTimeFilterAllLabelsNonEmpty() {
        for tf in StoreManager.TimeFilter.allCases {
            XCTAssertFalse(
                tf.label.isEmpty,
                "TimeFilter.\(tf) 的标签不应为空"
            )
        }
    }

    /// 所有时间筛选项标签互不相同
    func testTimeFilterLabelsAreUnique() {
        let labels = Set(StoreManager.TimeFilter.allCases.map { $0.label })
        XCTAssertEqual(
            labels.count,
            StoreManager.TimeFilter.allCases.count,
            "每个时间筛选项的标签应唯一"
        )
    }
}
