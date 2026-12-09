import Foundation
import SQLite3

/// 시작 읽기를 둘로 나눌 때 쓰는 따로 연 읽기 전용 연결(PRF1210A02).
///
/// 저장소 액터의 연결 하나로 수만 행을 읽으면 그동안 오늘 경로·확정한 날 읽기가 줄을 선다.
/// WAL 파일은 읽는 연결을 여럿 둘 수 있으므로, 큰 읽기는 액터 밖에서 자기 연결로 한다.
/// 읽기 전용이라 쓰기·표 구조·보호 등급은 건드리지 않는다.
public struct TaptionStoreStagedRows: Sendable {
    public struct Row: Sendable {
        public var kind: String
        public var id: String
        public var ord: Int
        public var body: String
    }

    public var rows: [Row]
    /// 종류 → 이 시각(초)부터 시작한 행만 읽었다. 그보다 앞서 시작한 행은 아직 읽지 않았다.
    public var cutoffs: [String: Double]
}

extension TaptionStoreV2 {
    /// `fullKinds`는 모두, `recentKinds`는 `since` 이후에 시작한 행(시작 시각이 없는 행 포함)만 읽는다.
    /// 최근 행이 `minimumRows`보다 적으면 그만큼은 채우도록 기준 시각을 앞당긴다
    /// (오래 머무는 중인 장소처럼 기준 시각보다 먼저 시작한 최신 행을 놓치지 않게).
    public nonisolated func readRecentRows(
        fullKinds: [String], recentKinds: [String], since: Date, minimumRows: Int
    ) throws -> TaptionStoreStagedRows {
        try Self.withReader(url) { db in
            var result = TaptionStoreStagedRows(rows: [], cutoffs: [:])
            // 종류마다 따로 묻는다. `kind IN (여러 종류)`로 한 번에 물으면, 색인 통계가 있는 파일에서 SQLite가
            // 표 전체(건강 표본 백만 행 포함)를 훑는 쪽을 골라 실기기에서 읽기에 8초가 걸렸다.
            for kind in fullKinds {
                try Self.readRows(
                    db, "SELECT kind, id, ord, body FROM records WHERE kind = ? AND deleted = 0",
                    texts: [kind], reals: [], into: &result.rows
                )
            }
            for kind in recentKinds {
                var cutoff = since.timeIntervalSince1970
                // 색인(kind, start_ts)만 훑는다. 지운 행도 세지만 기준 시각이 조금 더 앞당겨질 뿐이다.
                if let nth = try Self.readReal(
                    db, """
                    SELECT start_ts FROM records WHERE kind = ? AND start_ts IS NOT NULL
                    ORDER BY start_ts DESC LIMIT 1 OFFSET ?
                    """, text: kind, offset: max(0, minimumRows - 1)
                ) {
                    cutoff = min(cutoff, nth)
                } else {
                    // 행이 `minimumRows`보다 적다. 전부 읽는다.
                    cutoff = -Double.greatestFiniteMagnitude
                }
                result.cutoffs[kind] = cutoff
                try Self.readRows(
                    db, """
                    SELECT kind, id, ord, body FROM records
                    WHERE kind = ? AND deleted = 0 AND start_ts >= ?
                    """, texts: [kind], reals: [cutoff], into: &result.rows
                )
                try Self.readRows(
                    db, "SELECT kind, id, ord, body FROM records WHERE kind = ? AND deleted = 0 AND start_ts IS NULL",
                    texts: [kind], reals: [], into: &result.rows
                )
            }
            return result
        }
    }

    /// `readRecentRows`가 남긴 나머지: 종류마다 기준 시각보다 먼저 시작한 행.
    public nonisolated func readRowsBefore(cutoffs: [String: Double]) throws -> [TaptionStoreStagedRows.Row] {
        try Self.withReader(url) { db in
            var rows: [TaptionStoreStagedRows.Row] = []
            for (kind, cutoff) in cutoffs.sorted(by: { $0.key < $1.key }) {
                try Self.readRows(
                    db, """
                    SELECT kind, id, ord, body FROM records
                    WHERE kind = ? AND deleted = 0 AND start_ts < ?
                    """, texts: [kind], reals: [cutoff], into: &rows
                )
            }
            return rows
        }
    }

    private nonisolated static func withReader<T>(_ url: URL, _ body: (OpaquePointer) throws -> T) throws -> T {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            if let handle { sqlite3_close_v2(handle) }
            throw TaptionStoreV2Error.openFailed(message)
        }
        defer { sqlite3_close_v2(handle) }
        sqlite3_busy_timeout(handle, 5_000)
        // 여러 질의가 같은 시점의 저장소를 보게 한 읽기 트랜잭션으로 묶는다.
        guard sqlite3_exec(handle, "BEGIN", nil, nil, nil) == SQLITE_OK else {
            throw TaptionStoreV2Error.sqlFailed(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_exec(handle, "COMMIT", nil, nil, nil) }
        return try body(handle)
    }

    private nonisolated static func readRows(
        _ db: OpaquePointer, _ sql: String, texts: [String], reals: [Double],
        into rows: inout [TaptionStoreStagedRows.Row]
    ) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw TaptionStoreV2Error.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        var index: Int32 = 1
        for text in texts {
            sqlite3_bind_text(statement, index, text, -1, transient)
            index += 1
        }
        for real in reals {
            sqlite3_bind_double(statement, index, real)
            index += 1
        }
        var code = sqlite3_step(statement)
        while code == SQLITE_ROW {
            rows.append(TaptionStoreStagedRows.Row(
                kind: String(cString: sqlite3_column_text(statement, 0)),
                id: String(cString: sqlite3_column_text(statement, 1)),
                ord: Int(sqlite3_column_int64(statement, 2)),
                body: String(cString: sqlite3_column_text(statement, 3))
            ))
            code = sqlite3_step(statement)
        }
        guard code == SQLITE_DONE else {
            throw TaptionStoreV2Error.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    private nonisolated static func readReal(
        _ db: OpaquePointer, _ sql: String, text: String, offset: Int
    ) throws -> Double? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw TaptionStoreV2Error.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, text, -1, transient)
        sqlite3_bind_int64(statement, 2, Int64(offset))
        let code = sqlite3_step(statement)
        if code == SQLITE_ROW { return sqlite3_column_double(statement, 0) }
        guard code == SQLITE_DONE else {
            throw TaptionStoreV2Error.sqlFailed(String(cString: sqlite3_errmsg(db)))
        }
        return nil
    }
}
