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
        let first = try await store.nextReadingDate(from: .distantPast, through: values[0].timestamp)
        #expect(first == values[0].timestamp)
        let points = try await store.minuteLocations(from: values[0].timestamp, before: values[2].timestamp)
        #expect(points.count == 2)
        #expect(points.first?.latitude == values[0].point?.latitude)
        #expect(points.first?.longitude == values[0].point?.longitude)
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
        let currentDays = try await store.queryPlanForTesting("""
            SELECT
                (SELECT ts FROM readings WHERE ts >= 1 AND ts < 2 ORDER BY ts LIMIT 1),
                (SELECT ts FROM readings WHERE ts >= 1 AND ts < 2 ORDER BY ts DESC LIMIT 1)
            """)
        #expect(currentDays.contains("readings_ts"))
        let raw = try await store.queryPlanForTesting("SELECT MIN(ts), MAX(ts) FROM raw_events GROUP BY day ORDER BY day")
        #expect(raw.contains("raw_events_day_ts"))
    }

    /// 날씨는 삭제 표시를 남기지 않고 바로 지우고, 예전에 쌓인 삭제 표시도 정리한다. 사용자 기록의 삭제 표시는 남는다(PRF1210A05).
    @Test func weatherRowsAreRemovedWithoutTombstonesButUserRecordsKeepThem() async throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let at = Date(timeIntervalSince1970: 1_792_300_000)
        func row(_ kind: String, _ id: String) -> TaptionStoreRecord {
            TaptionStoreRecord(id: id, kind: kind, start: at, end: nil, updatedAt: at, origin: .auto, body: "{\"a\":1}")
        }
        try await store.applyRecordChanges(upserts: [row("weather", "w1"), row("weather", "w2"), row("memo", "m1"), row("memo", "m2")], deletes: [])
        try await store.applyRecordChanges(upserts: [], deletes: [("weather", "w1"), ("memo", "m1")])
        #expect(try await store.recordsIncludingDeleted(kind: "weather").map(\.id) == ["w2"])
        #expect(try await store.recordsIncludingDeleted(kind: "memo").filter(\.isDeleted).map(\.id) == ["m1"])

        // 예전 판이 남긴 날씨 삭제 표시는 한가할 때 도는 정리에서 사라진다.
        var old = row("weather", "w3")
        old.isDeleted = true
        try await store.applyRecordChanges(upserts: [old], deletes: [])
        #expect(try await store.recordsIncludingDeleted(kind: "weather").count == 2)
        await store.prepareScanIndexes()
        #expect(try await store.recordsIncludingDeleted(kind: "weather").map(\.id) == ["w2"])
        #expect(try await store.recordsIncludingDeleted(kind: "memo").count == 2)
    }

    /// 자동 기록의 삭제 표시는 30일이 지나면 한가할 때 지운다. 30일 안의 것과 사용자 기록의 삭제 표시는 남는다(PRF1210A02 ④).
    @Test func expiredAutoTombstonesArePurgedButRecentAndUserOnesStay() async throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let old = now.addingTimeInterval(-TaptionStoreV2.autoTombstoneRetention - 60)
        let recent = now.addingTimeInterval(-TaptionStoreV2.autoTombstoneRetention + 60)
        func row(_ id: String, _ origin: TaptionStoreRecord.Origin) -> TaptionStoreRecord {
            TaptionStoreRecord(id: id, kind: "actual", start: old, end: nil, updatedAt: old.addingTimeInterval(-60), origin: origin, body: "{\"a\":1}")
        }
        try await store.applyRecordChanges(
            upserts: [row("auto-old", .auto), row("auto-recent", .auto), row("user-old", .user), row("auto-live", .auto)], deletes: []
        )
        try await store.applyRecordChanges(upserts: [], deletes: [("actual", "auto-old"), ("actual", "user-old")], deletedAt: old)
        try await store.applyRecordChanges(upserts: [], deletes: [("actual", "auto-recent")], deletedAt: recent)
        #expect(try await store.recordsIncludingDeleted(kind: "actual").count == 4)

        await store.prepareScanIndexes(now: now)
        let left = try await store.recordsIncludingDeleted(kind: "actual")
        #expect(Set(left.map(\.id)) == ["auto-recent", "user-old", "auto-live"])
        #expect(Set(left.filter(\.isDeleted).map(\.id)) == ["auto-recent", "user-old"])
    }
}
