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
            // 지운 행(삭제 표시)을 뺀 색인(PRF1210A02). 날씨·자동 기록처럼 자주 새로 쓰는 종류는 삭제 표시가
            // 살아 있는 행의 수백 배로 쌓여, `deleted = 0`을 확인하려고 그 행들을 다 읽느라 시작 읽기가 느렸다.
            "CREATE INDEX IF NOT EXISTS records_live_kind_start ON records(kind, start_ts) WHERE deleted = 0",
            "CREATE INDEX IF NOT EXISTS readings_day_ts ON readings(day, ts)",
            "CREATE INDEX IF NOT EXISTS raw_events_day_ts ON raw_events(day, ts)",
        ] {
            // 색인은 빠르게 하려는 것일 뿐이라 실패해도(읽기 전용·공간 부족) 질의는 그대로 돈다.
            try? exec(db, sql)
        }
    }

    /// 색인을 미리 만들어 둔다. 앱이 켜진 뒤 한가할 때 부른다(처음 한 번은 수 초가 걸릴 수 있다).
    public func prepareScanIndexes(now: Date = Date()) {
        ensureScanIndexes()
        if let db = try? handle() {
            Self.purgeTombstones(db, kinds: Array(Self.kindsWithoutTombstones))
            Self.purgeExpiredAutoTombstones(db, now: now)
        }
    }

    /// 자동으로 만든 기록의 삭제 표시를 남겨 두는 기간(PRF1210A02 ④, 대표 결정 2026-12-14 「원인부터 고치고 정리」).
    ///
    /// 머무는 중인 기록이 갱신마다 새 id를 받던 때(PRF1210A04에서 고침) 아이폰 11에 머문 기록 삭제 표시가 약 9,300행 쌓였다.
    /// 지운 지 30일이 지나면 그 사이 월 백업이 삭제를 이미 담았으므로, 이 기기에서는 행을 지운다. 사용자가 만든 기록(`user`)과
    /// 가져온 기록(`imported`)의 삭제 표시는 오래된 백업을 복원할 때 되살아나지 않게 그대로 남긴다. 백업 형식은 바뀌지 않는다.
    public static let autoTombstoneRetention: TimeInterval = 30 * 86_400

    /// 위 기간보다 오래된 `auto` 기록의 삭제 표시 행을 지운다. 실패해도 동작은 같다.
    static func purgeExpiredAutoTombstones(_ db: OpaquePointer, now: Date) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(
            db, "DELETE FROM records WHERE deleted = 1 AND origin = 'auto' AND updated_ts < ?", -1, &statement, nil
        ) == SQLITE_OK else { return }
        sqlite3_bind_double(statement, 1, now.timeIntervalSince1970 - autoTombstoneRetention)
        sqlite3_step(statement)
        sqlite3_finalize(statement)
    }

    /// 삭제 표시를 남기지 않고 행을 바로 지우는 종류(PRF1210A05, 대표 지시 2026-12-10 「이전 기록과 호환성은 무시해도 된다」).
    ///
    /// 날씨는 받을 때마다 다시 만드는 값이라 「이 id가 지워졌다」를 백업에 실어 보낼 까닭이 없는데, 실기기에서 살아 있는
    /// 909행에 삭제 표시 약 22만 행이 쌓여 파일과 월 백업 읽기를 키웠다. 예전 백업에 남은 날씨 행이 복원 때 되살아날 수
    /// 있지만, 같은 시·같은 곳의 날씨는 읽을 때 한 줄로 합쳐진다. 사용자가 만든 종류는 삭제 표시를 그대로 남긴다.
    public static let kindsWithoutTombstones: Set<String> = ["weather"]

    /// 위 종류의 삭제 표시 행을 지운다. 종류 조건이 기본 키 앞머리라 그 종류의 행만 읽는다. 실패해도 동작은 같다.
    static func purgeTombstones(_ db: OpaquePointer, kinds: [String]) {
        for kind in kinds where kindsWithoutTombstones.contains(kind) {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM records WHERE kind = ? AND deleted = 1", -1, &statement, nil) == SQLITE_OK else { continue }
            sqlite3_bind_text(statement, 1, kind, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_step(statement)
            sqlite3_finalize(statement)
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

extension TaptionStoreV2 {
    /// 종류마다 따로 물어 살아 있는 행을 읽는다(PRF1210A02). `kind IN (여러 종류)`는 색인 통계가 있는 파일에서
    /// 표 전체(건강 표본 백만 행 포함)를 훑는 계획이 골라져 실기기 시작 읽기가 8초까지 늘었다.
    func rowsByKind(_ db: OpaquePointer, kinds: [String]) throws -> [(kind: String, id: String, ord: Int, body: String)] {
        var rows: [(kind: String, id: String, ord: Int, body: String)] = []
        let statement = try prepare(db, "SELECT kind, id, ord, body FROM records WHERE kind = ? AND deleted = 0")
        defer { sqlite3_finalize(statement) }
        for kind in kinds {
            sqlite3_reset(statement)
            bind(statement, 1, .text(kind))
            while try nextRow(db, statement) {
                rows.append((
                    String(cString: sqlite3_column_text(statement, 0)),
                    String(cString: sqlite3_column_text(statement, 1)),
                    Int(sqlite3_column_int64(statement, 2)),
                    String(cString: sqlite3_column_text(statement, 3))
                ))
            }
        }
        return rows
    }

    /// 색인 통계(`sqlite_stat1`)가 있으면 지운다(PRF1210A02).
    ///
    /// 예전 판이 색인을 만든 뒤 `PRAGMA optimize`를 불러 통계가 생긴 파일이 있다. 통계가 있으면 SQLite가
    /// 「종류 여럿」 질의를 표 전체 훑기로 바꿔, 건강 표본이 백만 행인 실기기에서 시작 읽기가 0.1초에서 8초로 늘었다.
    /// 통계가 없을 때의 계획(종류 색인)이 이 표에는 맞다. 통계 표가 없으면 아무것도 하지 않는다.
    static func dropPlannerStatistics(_ db: OpaquePointer) {
        var probe: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_stat1 LIMIT 1", -1, &probe, nil) == SQLITE_OK else { return }
        let hasRows = sqlite3_step(probe) == SQLITE_ROW
        sqlite3_finalize(probe)
        guard hasRows else { return }
        sqlite3_exec(db, "DELETE FROM sqlite_stat1", nil, nil, nil)
        // 이 연결이 이미 읽어 둔 통계도 버린다.
        sqlite3_exec(db, "ANALYZE sqlite_schema", nil, nil, nil)
    }
}

extension TaptionStoreV2 {
    /// 시각 색인으로 다음 기록일을 찾고, 경로 요약이 없는 날만 분 단위로 읽는다.
    public func nextReadingDate(from start: Date, through end: Date) throws -> Date? {
        let db = try handle()
        let stmt = try prepare(db, "SELECT ts FROM readings WHERE ts >= ? AND ts <= ? ORDER BY ts LIMIT 1")
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, .real(start.timeIntervalSince1970))
        bind(stmt, 2, .real(end.timeIntervalSince1970))
        guard try nextRow(db, stmt) else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0))
    }

    public func minuteLocations(from start: Date, before end: Date) throws -> [(latitude: Double, longitude: Double)] {
        let db = try handle()
        // SQLite의 단일 MIN은 같은 행의 좌표 쌍을 돌려준다.
        let stmt = try prepare(db, """
            SELECT MIN(ts), lat, lon FROM readings
            WHERE ts >= ? AND ts < ? AND lat IS NOT NULL AND lon IS NOT NULL
            GROUP BY CAST(ts / 60 AS INTEGER)
            """)
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, .real(start.timeIntervalSince1970))
        bind(stmt, 2, .real(end.timeIntervalSince1970))
        var points: [(Double, Double)] = []
        while try nextRow(db, stmt) {
            try Task.checkCancellation()
            points.append((sqlite3_column_double(stmt, 1), sqlite3_column_double(stmt, 2)))
        }
        return points
    }
}
