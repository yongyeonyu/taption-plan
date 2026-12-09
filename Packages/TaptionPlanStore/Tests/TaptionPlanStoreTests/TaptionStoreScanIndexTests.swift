import Foundation
import SQLite3
import TaptionPlanCore
import Testing
@testable import TaptionPlanStore

extension TaptionStoreV2 {
    /// 시험용: 질의 계획 글.
    func queryPlanForTesting(_ sql: String) throws -> String {
        let db = try handle()
        let statement = try prepare(db, "EXPLAIN QUERY PLAN " + sql)
        defer { sqlite3_finalize(statement) }
        var lines: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 3) { lines.append(String(cString: text)) }
        }
        return lines.joined(separator: "\n")
    }
}

/// 날짜·달 질의가 표 전체를 훑지 않게 하는 색인(PRF1209A01).
struct TaptionStoreScanIndexTests {
    private func makeStore() throws -> (TaptionStoreV2, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try TaptionStoreV2(url: folder.appendingPathComponent(TaptionStoreV2.fileName)), folder)
    }

    @Test func rangeAndDayQueriesUseIndexesAfterFirstCall() async throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let values = (1...3).map(TaptionStoreV2PackageTests.reading)
        _ = try await store.upsertReadings(values)
        let from = values[0].timestamp.timeIntervalSince1970
        let stats = try await store.rangeStats(from: from, to: from + 3_600)
        #expect(stats.readings == 3)
        #expect(try await store.dayRanges().count == 1)
        #expect(try await store.dataUTCDays().count == 1)

        let records = try await store.queryPlanForTesting(
            "SELECT COUNT(*) FROM records WHERE start_ts >= 1 AND start_ts < 2 AND \(TaptionStoreV2.backupKindFilter)"
        )
        #expect(records.contains("records_backup_start"))
        let undated = try await store.queryPlanForTesting(
            "SELECT COUNT(*) FROM records WHERE start_ts IS NULL AND \(TaptionStoreV2.backupKindFilter)"
        )
        #expect(undated.contains("records_backup_start"))
        let days = try await store.queryPlanForTesting("SELECT day, MIN(ts), MAX(ts) FROM readings GROUP BY day ORDER BY day")
        #expect(days.contains("readings_day_ts"))
        #expect(!days.contains("TEMP B-TREE"))
        let raw = try await store.queryPlanForTesting("SELECT MIN(ts), MAX(ts) FROM raw_events GROUP BY day ORDER BY day")
        #expect(raw.contains("raw_events_day_ts"))
    }
}
