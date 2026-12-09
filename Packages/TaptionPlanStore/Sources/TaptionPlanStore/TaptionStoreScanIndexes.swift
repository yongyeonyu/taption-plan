import Foundation
import SQLite3

/// 기록이 쌓여도 날짜·달 질의가 느려지지 않게 하는 색인과 싼 변경 확인(PRF1209A01).
extension TaptionStoreV2 {
    /// 날짜·달 단위 질의(월 백업 판정, 자료가 있는 날 찾기)가 표 전체를 훑지 않게 색인을 만든다(PRF1209A01).
    ///
    /// `records`의 색인은 `(kind, start_ts)`뿐이라 종류 없이 시각만으로 거르는 질의가 HealthKit 표본
    /// (실기기에서 전체의 98%)까지 다 읽었다. 이미 큰 파일에서는 처음 한 번 수 초가 걸릴 수 있어
    /// 여는 길이 아니라 이 질의들이 처음 불릴 때(백업·보정, 뒤에서 도는 일) 만든다. 저장 형식·행은 바꾸지 않는다.
    func ensureScanIndexes() {
        guard !didEnsureScanIndexes, let db = try? handle() else { return }
        didEnsureScanIndexes = true
        for sql in [
            "CREATE INDEX IF NOT EXISTS records_backup_start ON records(start_ts) WHERE \(Self.backupKindFilter)",
            "CREATE INDEX IF NOT EXISTS readings_day_ts ON readings(day, ts)",
            "CREATE INDEX IF NOT EXISTS raw_events_day_ts ON raw_events(day, ts)",
            "PRAGMA optimize",
        ] {
            // 색인은 빠르게 하려는 것일 뿐이라 실패해도(읽기 전용·공간 부족) 질의는 그대로 돈다.
            try? exec(db, sql)
        }
    }

    /// 날짜·달 질의가 쓰는 연결. 색인을 먼저 확인한다.
    func scanHandle() throws -> OpaquePointer {
        ensureScanIndexes()
        return try handle()
    }

    /// 확정 요약 표가 바뀌었는지 싸게 알아보는 값(행 수·가장 늦은 확정 시각·확정 시각 합).
    /// 본문(압축 덩어리)은 읽지 않는다. 값이 같으면 전체를 다시 읽고 풀 필요가 없다(PRF1209A01).
    public func sealedDaysSignature() throws -> String {
        let db = try handle()
        let statement = try prepare(db, "SELECT COUNT(*), MAX(sealed_ts), TOTAL(sealed_ts) FROM sealed_days")
        defer { sqlite3_finalize(statement) }
        guard try nextRow(db, statement) else { return "0" }
        return "\(sqlite3_column_int64(statement, 0))|\(sqlite3_column_double(statement, 1))|\(sqlite3_column_double(statement, 2))"
    }

    public func sealedDayCount() throws -> Int {
        try scalarInt("SELECT COUNT(*) FROM sealed_days")
    }

    /// 한 종류에서 시간 창과 겹치는 행의 본문만 순서대로 읽는다(지워지지 않은 것, PRF1209A02).
    /// 끝 시각이 없는 행은 시작 시각을 끝으로 본다. 위젯처럼 며칠 치만 필요한 곳이 수만 행을 다 읽지 않게 한다.
    public func recordBodiesOverlapping(kind: String, start: Date, end: Date) throws -> [String] {
        let db = try handle()
        let statement = try prepare(db, """
            SELECT body FROM records
            WHERE kind = ? AND deleted = 0 AND start_ts <= ? AND COALESCE(end_ts, start_ts) >= ?
            ORDER BY ord, id
            """)
        defer { sqlite3_finalize(statement) }
        bind(statement, 1, .text(kind))
        bind(statement, 2, .real(end.timeIntervalSince1970))
        bind(statement, 3, .real(start.timeIntervalSince1970))
        var bodies: [String] = []
        while try nextRow(db, statement) {
            bodies.append(String(cString: sqlite3_column_text(statement, 0)))
        }
        return bodies
    }
}
