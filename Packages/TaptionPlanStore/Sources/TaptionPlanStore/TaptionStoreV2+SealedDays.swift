import Foundation
import SQLite3
import TaptionPlanCore

extension TaptionStoreV2 {
    // MARK: 확정한 하루 요약

    /// 확정한 하루를 저장한다. 같은 날짜가 있으면 덮어쓴다(다시 확정한 경우).
    public func upsertSealedDays(_ days: [TaptionSealedDay]) throws {
        guard !days.isEmpty else { return }
        let db = try handle()
        try exec(db, "BEGIN IMMEDIATE")
        do {
            let statement = try prepare(db, """
                INSERT INTO sealed_days (day, sealed_ts, fingerprint, payload) VALUES (?, ?, ?, ?)
                ON CONFLICT(day) DO UPDATE SET
                  sealed_ts = excluded.sealed_ts,
                  fingerprint = excluded.fingerprint,
                  payload = excluded.payload
                """)
            defer { sqlite3_finalize(statement) }
            for day in days {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bind(statement, 1, .int(Int64(Self.dayNumber(for: day.dayStart, calendar: calendar))))
                bind(statement, 2, .real(day.sealedAt.timeIntervalSince1970))
                bind(statement, 3, day.sourceFingerprint.map { .text($0) } ?? .null)
                bind(statement, 4, .blob(try Self.sealedPayload(day)))
                try step(db, statement)
            }
            try exec(db, "COMMIT")
        } catch {
            try? exec(db, "ROLLBACK")
            throw error
        }
    }

    /// `[from, through]`(둘 다 `yyyymmdd`) 범위의 확정 요약. 해석할 수 없는 행은 건너뛴다.
    public func sealedDays(from: Int? = nil, through: Int? = nil) throws -> [TaptionSealedDay] {
        let db = try handle()
        var sql = "SELECT payload FROM sealed_days"
        if from != nil || through != nil { sql += " WHERE 1 = 1" }
        if from != nil { sql += " AND day >= ?" }
        if through != nil { sql += " AND day <= ?" }
        sql += " ORDER BY day"
        let statement = try prepare(db, sql)
        defer { sqlite3_finalize(statement) }
        var index: Int32 = 1
        if let from { bind(statement, index, .int(Int64(from))); index += 1 }
        if let through { bind(statement, index, .int(Int64(through))) }
        var result: [TaptionSealedDay] = []
        var code = sqlite3_step(statement)
        while code == SQLITE_ROW {
            defer { code = sqlite3_step(statement) }
            guard let blob = Self.blob(statement, 0) else { continue }
            if let value = Self.decodeSealedDay(blob) { result.append(value) }
        }
        guard code == SQLITE_DONE else {
            throw TaptionStoreV2Error.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        return result
    }

    public func sealedDay(for day: Date) throws -> TaptionSealedDay? {
        let db = try handle()
        let statement = try prepare(db, "SELECT payload FROM sealed_days WHERE day = ?")
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, .int(Int64(Self.dayNumber(for: day, calendar: calendar))))
        guard try nextRow(db, statement), let blob = Self.blob(statement, 0) else { return nil }
        return Self.decodeSealedDay(blob)
    }

    public func deleteSealedDays(numbers: [Int]) throws {
        guard !numbers.isEmpty else { return }
        let db = try handle()
        try exec(db, "BEGIN IMMEDIATE")
        do {
            let statement = try prepare(db, "DELETE FROM sealed_days WHERE day = ?")
            defer { sqlite3_finalize(statement) }
            for number in numbers {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                bind(statement, 1, .int(Int64(number)))
                try step(db, statement)
            }
            try exec(db, "COMMIT")
        } catch {
            try? exec(db, "ROLLBACK")
            throw error
        }
    }

    private static func dayNumber(for date: Date, calendar: Calendar) -> Int {
        TaptionReadingRowCodec.dayNumber(for: date, calendar: calendar)
    }

    private static func sealedPayload(_ day: TaptionSealedDay) throws -> Data {
        let encoded = try TaptionPlanCanonicalStorage.encode(day, compress: true)
        return TaptionPlanCanonicalStorage.envelope(for: encoded)
    }

    private static func decodeSealedDay(_ envelope: Data) -> TaptionSealedDay? {
        guard let payload = try? TaptionPlanCanonicalStorage.encodedPayload(from: envelope),
              let value = try? TaptionPlanCanonicalStorage.decode(TaptionSealedDay.self, from: payload),
              value.version <= TaptionSealedDay.currentVersion else { return nil }
        return value
    }

    private static func blob(_ statement: OpaquePointer?, _ column: Int32) -> Data? {
        guard sqlite3_column_type(statement, column) == SQLITE_BLOB,
              let bytes = sqlite3_column_blob(statement, column) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }
}
