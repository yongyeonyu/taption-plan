import Foundation
import TaptionPlanCore
import SQLite3

extension TaptionStoreV2 {
    /// 원본 표(`raw_events`)를 만든다. 열 때마다 불리므로 이미 있으면 아무것도 하지 않는다.
    static func createRawEventsTable(_ db: OpaquePointer) throws {
        let script = """
            CREATE TABLE IF NOT EXISTS raw_events (
                kind TEXT NOT NULL,
                id TEXT NOT NULL,
                ts REAL NOT NULL,
                day INTEGER NOT NULL,
                seq INTEGER NOT NULL DEFAULT 0,
                origin TEXT NOT NULL CHECK (origin IN ('auto', 'imported')),
                provenance TEXT NOT NULL,
                payload TEXT NOT NULL,
                PRIMARY KEY (kind, id)
            ) WITHOUT ROWID;
            CREATE INDEX IF NOT EXISTS raw_events_kind_ts ON raw_events(kind, ts);
            """
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, script, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "raw_events failed"
            sqlite3_free(error)
            throw TaptionStoreV2Error.sqlFailed(message)
        }
    }

    /// 새 `id`는 넣고, 같은 내용이 이미 있으면 그대로 두며, 내용이 다르면 전체를 되돌리고 거부한다.
    /// 새로 들어간 `id`를 돌려준다.
    @discardableResult
    public func appendRawEvents(_ events: [TaptionRawEvent]) throws -> [String] {
        guard !events.isEmpty else { return [] }
        let db = try handle()
        try exec(db, "BEGIN IMMEDIATE")
        var inserted: [String] = []
        do {
            let statement = try prepare(db, """
                INSERT OR IGNORE INTO raw_events (kind, id, ts, day, seq, origin, provenance, payload)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """)
            defer { sqlite3_finalize(statement) }
            for event in events {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bind(statement, 1, .text(event.kind))
                bind(statement, 2, .text(event.id))
                bind(statement, 3, .real(event.timestamp.timeIntervalSince1970))
                bind(statement, 4, .int(Int64(dayNumber(of: event.timestamp))))
                bind(statement, 5, .int(event.sequence))
                bind(statement, 6, .text(event.origin.rawValue))
                bind(statement, 7, .text(Self.encodeProvenance(event.provenance)))
                bind(statement, 8, .text(event.payload))
                try step(db, statement)
                if sqlite3_changes(db) > 0 {
                    inserted.append(event.id)
                } else if let stored = try rawEvent(db, kind: event.kind, id: event.id), !stored.storedFormEquals(event) {
                    throw TaptionStoreV2Error.rawEventConflict(kind: event.kind, id: event.id)
                }
            }
            try exec(db, "COMMIT")
        } catch {
            try? exec(db, "ROLLBACK")
            throw error
        }
        return inserted
    }

    /// 쓰지 않고, 같은 `id`에 다른 내용이 이미 있는지만 확인한다.
    public func validateRawEvents(_ events: [TaptionRawEvent]) throws {
        let db = try handle()
        for event in events {
            if let stored = try rawEvent(db, kind: event.kind, id: event.id), !stored.storedFormEquals(event) {
                throw TaptionStoreV2Error.rawEventConflict(kind: event.kind, id: event.id)
            }
        }
    }

    /// 시각이 `start...end`(양끝 포함)인 이벤트를 시각·순서·id 순으로. 범위를 주지 않으면 모두.
    public func rawEvents(
        kind: String, from start: Date? = nil, through end: Date? = nil, idPrefix: String? = nil, limit: Int? = nil,
        newestFirst: Bool = false
    ) throws -> [TaptionRawEvent] {
        let db = try handle()
        var sql = "\(Self.rawEventColumns) FROM raw_events WHERE kind = ?"
        if start != nil { sql += " AND ts >= ?" }
        if end != nil { sql += " AND ts <= ?" }
        if idPrefix != nil { sql += " AND substr(id, 1, ?) = ?" }
        sql += newestFirst ? " ORDER BY seq DESC, ts DESC, id DESC" : " ORDER BY ts, seq, id"
        if let limit { sql += " LIMIT \(max(0, limit))" }
        let statement = try prepare(db, sql)
        defer { sqlite3_finalize(statement) }
        var index: Int32 = 1
        bind(statement, index, .text(kind)); index += 1
        if let start { bind(statement, index, .real(start.timeIntervalSince1970)); index += 1 }
        if let end { bind(statement, index, .real(end.timeIntervalSince1970)); index += 1 }
        if let idPrefix {
            bind(statement, index, .int(Int64(idPrefix.count))); index += 1
            bind(statement, index, .text(idPrefix))
        }
        var result: [TaptionRawEvent] = []
        while try nextRow(db, statement) {
            result.append(try Self.event(from: statement))
        }
        return result
    }

    public func rawEventCount(kind: String) throws -> Int {
        let db = try handle()
        let statement = try prepare(db, "SELECT COUNT(*) FROM raw_events WHERE kind = ?")
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, .text(kind))
        return try nextRow(db, statement) ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    /// `[from, to)`에 든 `kinds` 이벤트 수. 원본 이벤트만 있는 달도 백업 대상으로 센다(REV1110A04).
    public func rawEventCount(kinds: [String], from: Double, to: Double) throws -> Int {
        guard !kinds.isEmpty else { return 0 }
        let db = try handle()
        let marks = Array(repeating: "?", count: kinds.count).joined(separator: ", ")
        let statement = try prepare(
            db, "SELECT COUNT(*) FROM raw_events WHERE kind IN (\(marks)) AND ts >= ? AND ts < ?"
        )
        defer { sqlite3_finalize(statement) }
        var index: Int32 = 1
        for kind in kinds { bind(statement, index, .text(kind)); index += 1 }
        bind(statement, index, .real(from))
        bind(statement, index + 1, .real(to))
        return try nextRow(db, statement) ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    /// 이벤트가 있는 현지 날짜마다 첫·마지막 시각 범위. `kind`를 주지 않으면 모든 종류.
    public func rawEventDayRanges(kind: String? = nil) throws -> [ClosedRange<Date>] {
        let db = try scanHandle()
        let statement = try prepare(
            db,
            "SELECT MIN(ts), MAX(ts) FROM raw_events\(kind == nil ? "" : " WHERE kind = ?") GROUP BY day ORDER BY day"
        )
        defer { sqlite3_finalize(statement) }
        if let kind { bind(statement, 1, .text(kind)) }
        var ranges: [ClosedRange<Date>] = []
        while try nextRow(db, statement) {
            let lower = Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
            let upper = Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
            ranges.append(lower...max(lower, upper))
        }
        return ranges
    }

    public func deleteRawEvents(kind: String, ids: [String]) throws {
        guard !ids.isEmpty else { return }
        let db = try handle()
        try exec(db, "BEGIN IMMEDIATE")
        do {
            let statement = try prepare(db, "DELETE FROM raw_events WHERE kind = ? AND id = ?")
            defer { sqlite3_finalize(statement) }
            for id in ids {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bind(statement, 1, .text(kind))
                bind(statement, 2, .text(id))
                try step(db, statement)
            }
            try exec(db, "COMMIT")
        } catch {
            try? exec(db, "ROLLBACK")
            throw error
        }
    }

    public func deleteRawEvents(kind: String) throws {
        let db = try handle()
        let statement = try prepare(db, "DELETE FROM raw_events WHERE kind = ?")
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, .text(kind))
        try step(db, statement)
    }

    /// 지정한 종류의 기록(`records`)을 모두 **삭제 표시(톰스톤)** 로 바꾼다. 행을 지우지 않는다.
    /// 하드 삭제하면 월 백업 파일에 남은 같은 행이 다음 백업의 합집합에서 되살아나기 때문이다. 본문은 `{}`로 비우고
    /// 수정 시각은 이전보다 항상 뒤로 둬서(`applyRecordChanges`와 같은 규칙) 오래된 백업 행을 이긴다.
    /// 읽기 API(`records(kind:)` 등)는 삭제 표시를 숨긴다. 전체 삭제(`deleteAllRecords`)와 달리 백업 무효화 표시는 남기지 않는다.
    public func deleteRecords(kinds: [String], deletedAt: Date = Date()) throws {
        guard !kinds.isEmpty else { return }
        let db = try handle()
        try exec(db, "BEGIN IMMEDIATE")
        do {
            let statement = try prepare(db, """
                UPDATE records SET deleted = 1, body = '{}', end_ts = NULL,
                  updated_ts = MAX(?, updated_ts + 0.001)
                WHERE kind = ? AND deleted = 0
                """)
            defer { sqlite3_finalize(statement) }
            for kind in kinds {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bind(statement, 1, .real(deletedAt.timeIntervalSince1970))
                bind(statement, 2, .text(kind))
                try step(db, statement)
            }
            try exec(db, "COMMIT")
        } catch {
            try? exec(db, "ROLLBACK")
            throw error
        }
    }

    /// 쓰기 로그(WAL)를 본 파일에 합친다. 앱이 백그라운드로 가기 전에 부른다.
    public func checkpoint() throws {
        let db = try handle()
        let statement = try prepare(db, "PRAGMA wal_checkpoint(PASSIVE)")
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw TaptionStoreV2Error.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        let busy = sqlite3_column_int(statement, 0)
        let frames = sqlite3_column_int(statement, 1)
        let copied = sqlite3_column_int(statement, 2)
        guard busy == 0, copied == frames else {
            throw TaptionStoreV2Error.sqlFailed("WAL checkpoint incomplete (\(copied)/\(frames))")
        }
    }

    public func deleteMeta(_ key: String) throws {
        let db = try handle()
        let statement = try prepare(db, "DELETE FROM meta WHERE key = ?")
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, .text(key))
        try step(db, statement)
    }

    /// 종류가 같은 `records` 행의 `id`가 있는 것만 골라 돌려준다.
    public func existingRecordIDs(kind: String, ids: [String]) throws -> Set<String> {
        let db = try handle()
        let statement = try prepare(db, "SELECT 1 FROM records WHERE kind = ? AND id = ? AND deleted = 0")
        defer { sqlite3_finalize(statement) }
        var found = Set<String>()
        for id in ids {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            bind(statement, 1, .text(kind))
            bind(statement, 2, .text(id))
            if try nextRow(db, statement) { found.insert(id) }
        }
        return found
    }

    // MARK: 보조

    private static let rawEventColumns = "SELECT kind, id, ts, seq, origin, provenance, payload"

    private func dayNumber(of date: Date) -> Int {
        TaptionReadingRowCodec.dayNumber(for: date, calendar: calendar)
    }

    private func rawEvent(_ db: OpaquePointer, kind: String, id: String) throws -> TaptionRawEvent? {
        let statement = try prepare(db, "\(Self.rawEventColumns) FROM raw_events WHERE kind = ? AND id = ?")
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, .text(kind))
        bind(statement, 2, .text(id))
        guard try nextRow(db, statement) else { return nil }
        return try Self.event(from: statement)
    }

    private static func event(from statement: OpaquePointer) throws -> TaptionRawEvent {
        guard let origin = TaptionStoreRecord.Origin(
            rawValue: String(cString: sqlite3_column_text(statement, 4))
        ) else { throw TaptionStoreV2Error.corruptRow("unknown origin") }
        return TaptionRawEvent(
            kind: String(cString: sqlite3_column_text(statement, 0)),
            id: String(cString: sqlite3_column_text(statement, 1)),
            timestamp: Date(timeIntervalSince1970: sqlite3_column_double(statement, 2)),
            sequence: sqlite3_column_int64(statement, 3),
            origin: origin,
            provenance: decodeProvenance(String(cString: sqlite3_column_text(statement, 5))),
            payload: String(cString: sqlite3_column_text(statement, 6))
        )
    }

    private static func encodeProvenance(_ values: [String]) -> String {
        guard let data = try? JSONEncoder().encode(values) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func decodeProvenance(_ text: String) -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(text.utf8))) ?? []
    }
}
