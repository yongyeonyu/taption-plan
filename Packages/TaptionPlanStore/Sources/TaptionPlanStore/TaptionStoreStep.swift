import SQLite3

extension TaptionStoreV2 {
    /// 다음 행을 읽었으면 true, 끝(`SQLITE_DONE`)이면 false. BUSY·LOCKED·디스크 오류 같은 나머지 코드는
    /// 「행 끝」으로 보지 않고 던진다(REV1124D5: 잘린 백업, 없는 줄 알고 덮어쓴 메타를 막는다).
    func nextRow(_ db: OpaquePointer, _ statement: OpaquePointer) throws -> Bool {
        try Self.hasRow(sqlite3_step(statement), db)
    }

    static func hasRow(_ code: Int32, _ db: OpaquePointer?) throws -> Bool {
        switch code {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default:
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "step failed"
            throw TaptionStoreV2Error.sqlFailed("\(message) (\(code))")
        }
    }

    /// 시험 전용: 켜 두면 `sqlite3_step`이 곧바로 `SQLITE_INTERRUPT`로 끝난다(BUSY·디스크 오류 대신).
    func setStepsInterruptedForTesting(_ interrupted: Bool) throws {
        sqlite3_progress_handler(try handle(), interrupted ? 1 : 0, interrupted ? { _ in 1 } : nil, nil)
    }
}
