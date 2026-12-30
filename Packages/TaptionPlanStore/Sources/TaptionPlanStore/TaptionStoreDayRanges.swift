import Foundation
import SQLite3
import TaptionPlanCore

extension TaptionStoreV2 {
    /// 전체 기간 걸음 질문에서 원본 payload를 읽지 않고 첫 표본이 있는 날부터 시작한다.
    public func firstStepTimestamp(before end: Date) throws -> Date? {
        let db = try handle()
        let statement = try prepare(db, "SELECT MIN(ts) FROM readings WHERE ts < ? AND step_count > 0")
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, end.timeIntervalSince1970)
        guard try nextRow(db, statement), sqlite3_column_type(statement, 0) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
    }

    /// 기록이 있는 현재 현지 날짜마다 첫·마지막 시각 범위. 저장 당시 `day`가 달라도 `ts`로 묶는다.
    /// 저장된 `day`가 지금 달력과 어긋나면 함께 센다. 정확한 행 수는 `dayDrift()`가 센다.
    public func dayRanges() throws -> [ClosedRange<Date>] {
        let db = try scanHandle()
        let statement = try prepare(db, "SELECT day, MIN(ts), MAX(ts) FROM readings GROUP BY day ORDER BY day")
        defer { sqlite3_finalize(statement) }
        var candidateDays = Set<Date>()
        var driftedDays = 0
        while try nextRow(db, statement) {
            let stored = Int(sqlite3_column_int64(statement, 0))
            let lower = Date(timeIntervalSince1970: sqlite3_column_double(statement, 1))
            let upper = Date(timeIntervalSince1970: sqlite3_column_double(statement, 2))
            guard lower.timeIntervalSince1970.isFinite, upper.timeIntervalSince1970.isFinite else {
                throw TaptionStoreV2Error.sqlFailed("invalid reading time")
            }
            if TaptionReadingRowCodec.dayNumber(for: lower, calendar: calendar) != stored
                || TaptionReadingRowCodec.dayNumber(for: upper, calendar: calendar) != stored {
                driftedDays += 1
            }
            var cursor = calendar.startOfDay(for: lower)
            while cursor <= upper {
                try Task.checkCancellation()
                guard let day = calendar.dateInterval(of: .day, for: cursor), day.end > cursor else {
                    throw TaptionStoreV2Error.sqlFailed("invalid local day")
                }
                candidateDays.insert(day.start)
                cursor = day.end
            }
        }
        TaptionStoreQualityLedger.shared.recordDayDrift(days: driftedDays, rows: nil)
        guard !candidateDays.isEmpty else { return [] }

        let daily = try prepare(db, """
            SELECT
                (SELECT ts FROM readings WHERE ts >= ?1 AND ts < ?2 ORDER BY ts LIMIT 1),
                (SELECT ts FROM readings WHERE ts >= ?1 AND ts < ?2 ORDER BY ts DESC LIMIT 1)
            """)
        defer { sqlite3_finalize(daily) }
        var ranges: [ClosedRange<Date>] = []
        for cursor in candidateDays.sorted() {
            try Task.checkCancellation()
            guard let day = calendar.dateInterval(of: .day, for: cursor) else {
                throw TaptionStoreV2Error.sqlFailed("invalid local day")
            }
            sqlite3_reset(daily)
            sqlite3_clear_bindings(daily)
            bind(daily, 1, .real(day.start.timeIntervalSince1970))
            bind(daily, 2, .real(day.end.timeIntervalSince1970))
            guard try nextRow(db, daily) else { throw TaptionStoreV2Error.sqlFailed("missing day range") }
            if sqlite3_column_type(daily, 0) != SQLITE_NULL {
                guard sqlite3_column_type(daily, 1) != SQLITE_NULL else {
                    throw TaptionStoreV2Error.sqlFailed("missing last reading")
                }
                let lower = Date(timeIntervalSince1970: sqlite3_column_double(daily, 0))
                let upper = Date(timeIntervalSince1970: sqlite3_column_double(daily, 1))
                ranges.append(lower...max(lower, upper))
            }
        }
        return ranges
    }
}

/// ts 순서로 읽어 온 행만 검사한다. 날짜 경계에서만 달력을 계산한다.
struct ReadingDayDriftProbe {
    let calendar: Calendar
    private(set) var detected = false
    private var checkedDay: DateInterval?
    private var expectedDay = 0

    init(calendar: Calendar) { self.calendar = calendar }

    mutating func observe(_ timestamp: Date, storedDay: Int) {
        guard !detected, timestamp.timeIntervalSince1970.isFinite else { return }
        if checkedDay.map({ timestamp < $0.start || timestamp >= $0.end }) ?? true {
            guard let day = calendar.dateInterval(of: .day, for: timestamp) else { return }
            checkedDay = day
            expectedDay = TaptionReadingRowCodec.dayNumber(for: day.start, calendar: calendar)
        }
        detected = storedDay != expectedDay
    }
}
