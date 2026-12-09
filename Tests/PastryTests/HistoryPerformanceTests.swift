import XCTest
@testable import Pastry

/// 手动运行的隔离数据库基准；不接触真实剪贴板、历史或设置。
final class HistoryPerformanceTests: XCTestCase {
    func testSyntheticHistoryDatabasePerformance() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["PASTRY_HISTORY_BENCHMARK"] == "1", "仅在显式启用时运行性能基准")
        let includeStats = env["PASTRY_BENCH_INCLUDE_STATS"] == "1"
        let now = Date()
        let sample = String(repeating: "<p>synthetic historical paragraph for full text indexing</p>", count: 4_200)
        for size in [500, 5_000] {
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

    private static func milliseconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
    }

    private static func p95(_ samples: [Double]) -> Double {
        samples.sorted()[Int(ceil(Double(samples.count) * 0.95)) - 1]
    }
}
