import AppKit
import XCTest
@testable import Pastry

/// 手动运行的隔离数据库基准；不接触真实剪贴板、历史或设置。
final class HistoryPerformanceTests: XCTestCase {
    @MainActor
    func testSyntheticHistoryDatabasePerformance() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["PASTRY_HISTORY_BENCHMARK"] == "1", "仅在显式启用时运行性能基准")
        let includeStats = env["PASTRY_BENCH_INCLUDE_STATS"] == "1"
        let now = Date()
        let sample = String(repeating: "<p>synthetic historical paragraph for full text indexing</p>", count: 4_200)
        for size in [500, 1_000, 5_000] {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let db = DatabaseManager(dbPath: dir.appendingPathComponent("history.db").path)
            db.setRetentionCleanupIntervalForTesting(.max)
            let seedHTML = String(sample.prefix(24_000))
            for i in 0..<size {
                let content = i.isMultiple(of: 40) ? "\(i) \(seedHTML)" : "Short test item \(i)"
                let item = ClipboardItem(timestamp: now, content: content, sourceFormat: i.isMultiple(of: 40) ? .html : .text)
                XCTAssertEqual(db.insert(item), .inserted)
            }
            let recentItems = db.recent(limit: size)
            let store = StoreManager(items: recentItems)
            let ids = recentItems.prefix(100).map(\.id)
            let filters = StoreManager.SearchFilterSnapshot(
                query: "Short", pinTab: .all, typeFilter: nil, urlFilter: false, appFilter: nil,
                handoffFilter: false, noteFilter: .any, dateRange: nil
            )
            var searchTimes: [Double] = []
            var pasteTimes: [Double] = []
            for _ in 0..<20 {
                let searchStart = DispatchTime.now()
                let results = StoreManager.filteredResults(
                    base: db.search(query: filters.query, limit: size), recentItems: recentItems,
                    filters: filters, searchedInDatabase: true
                )
                searchTimes.append(Self.milliseconds(since: searchStart))
                XCTAssertEqual(results.count, size - (size + 39) / 40)
                let pasteStart = DispatchTime.now()
                let texts = try XCTUnwrap(db.fullContents(ids: ids))
                let changes = try XCTUnwrap(db.recordPaste(ids: ids))
                let applied = store.applyPaste(changes)
                pasteTimes.append(Self.milliseconds(since: pasteStart))
                XCTAssertEqual(texts.count, ids.count)
                XCTAssertTrue(applied)
                XCTAssertEqual(store.items.first?.id, ids.last)
                XCTAssertEqual(store.items.first?.displayCount, pasteTimes.count)
            }
            print(String(format: "history_actions rows=%d search_p95_ms=%.2f paste100_p95_ms=%.2f",
                         size, Self.p95(searchTimes), Self.p95(pasteTimes)))
            var loadTimes: [Double] = []
            var writeTimes: [Double] = []
            for i in 0..<20 {
                let html = "\(i) \(sample)"
                let item = ClipboardItem(timestamp: now, content: html, sourceFormat: .html,
                                         rawFormatData: Data(html.utf8), rawFormatType: "public.html")
                let writeStart = DispatchTime.now()
                let result = db.insert(item)
                if includeStats { _ = db.stats() }
                writeTimes.append(Self.milliseconds(since: writeStart))
                XCTAssertEqual(result, .inserted)

                let loadStart = DispatchTime.now()
                let recent = db.recent(limit: size)
                loadTimes.append(Self.milliseconds(since: loadStart))
                XCTAssertEqual(recent.count, size)
            }
            print(String(format: "history_bench rows=%d stats=%@ write_p95_ms=%.2f recent_p95_ms=%.2f",
                         size, includeStats ? "on" : "off", Self.p95(writeTimes), Self.p95(loadTimes)))
        }
    }

    /// 仅测独立剪贴板的空闲查询成本和隔离缩略图路径，不触发真实监听或 UI。
    @MainActor
    func testIsolatedResourceCosts() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PASTRY_HISTORY_BENCHMARK"] == "1")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let initial = board.changeCount
        let start = DispatchTime.now()
        var changed = 0
        for _ in 0..<1_000 where board.changeCount != initial { changed += 1 }
        let pollUS = Self.milliseconds(since: start)
        XCTAssertEqual(changed, 0)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = ImageCacheManager(cacheDir: dir)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 3840, pixelsHigh: 2160, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        let pixels = try XCTUnwrap(bitmap.bitmapData)
        memset(pixels, 255, bitmap.bytesPerRow * bitmap.pixelsHigh)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        var usage = rusage()
        XCTAssertEqual(getrusage(RUSAGE_SELF, &usage), 0)
        let before = usage.ru_maxrss
        var times: [Double] = []
        for _ in 0..<20 {
            try autoreleasepool {
                let image = try XCTUnwrap(NSImage(data: data))
                let started = DispatchTime.now()
                _ = try XCTUnwrap(cache.save(image: image, data: data))
                times.append(Self.milliseconds(since: started))
            }
        }
        XCTAssertEqual(getrusage(RUSAGE_SELF, &usage), 0)
        print(String(format: "resource_bench idle_read_us=%.2f save4k_p95_ms=%.2f peak_before_mb=%.2f peak_after_mb=%.2f",
                     pollUS, Self.p95(times), Double(before) / 1_048_576, Double(usage.ru_maxrss) / 1_048_576))
    }

    private static func milliseconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }

    private static func p95(_ samples: [Double]) -> Double {
        samples.sorted()[Int(ceil(Double(samples.count) * 0.95)) - 1]
    }
}
