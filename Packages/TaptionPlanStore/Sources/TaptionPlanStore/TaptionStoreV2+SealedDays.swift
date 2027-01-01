import Foundation
import SQLite3
import TaptionPlanCore

extension TaptionStoreV2 {
    // MARK: 확정한 하루 요약

    /// 확정한 하루를 저장한다. 같은 날짜가 있으면 덮어쓴다(다시 확정한 경우).
    public func upsertSealedDays(_ days: [TaptionSealedDay]) throws {
        guard !days.isEmpty else { return }
        if days.count == 1 {
            _ = try storeSealedDay(days[0])
        } else {
            try writeSealedDays(days, prepared: nil)
        }
    }

    /// 단일 날짜의 후보 인코딩은 SQLite 쓰기 잠금 전에 끝낸다. 커밋 후에만 결과를 반환한다.
    public func storeSealedDay(_ day: TaptionSealedDay) throws -> (packed: Bool, bytes: Int, savedBytes: Int) {
        let result = try StoredDay.smallestPayload(day)
        let envelope = TaptionPlanCanonicalStorage.envelope(for: result.payload)
        try writeSealedDays([day], prepared: envelope)
        return (result.packed, envelope.count, result.savedBytes)
    }

    private func writeSealedDays(_ days: [TaptionSealedDay], prepared: Data?) throws {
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
                bind(statement, 4, .blob(try prepared ?? Self.sealedPayload(day)))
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
        let encoded = try StoredDay.smallestPayload(day).payload
        return TaptionPlanCanonicalStorage.envelope(for: encoded)
    }

    private static func decodeSealedDay(_ envelope: Data) -> TaptionSealedDay? {
        guard let payload = try? TaptionPlanCanonicalStorage.encodedPayload(from: envelope),
              let value = try? TaptionPlanCanonicalStorage.decode(StoredDay.self, from: payload).value,
              value.version <= TaptionSealedDay.currentVersion else { return nil }
        return value
    }

    private static func blob(_ statement: OpaquePointer?, _ column: Int32) -> Data? {
        guard sqlite3_column_type(statement, column) == SQLITE_BLOB,
              let bytes = sqlite3_column_blob(statement, column) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, column)))
    }
}

/// SQLite 확정 요약만 압축한다. 백업과 공유 모델의 Codable 표현은 유지한다.
private struct StoredDay: Codable {
    let value: TaptionSealedDay
    private enum Keys: String, CodingKey { case header, routeV1, count, breakBits }

    init(_ day: TaptionSealedDay) { value = day }

    // 드문 표본에서는 압축 전 배열이 더 작기도 하다. 외피 크기가 같은 두 후보의 실제 저장량을 비교한다.
    static func smallestPayload(_ day: TaptionSealedDay) throws -> (payload: TaptionPlanEncodedPayload, packed: Bool, savedBytes: Int) {
        guard let times = day.routeMilliseconds, times.count >= 32,
              times.count <= TaptionPlanCanonicalStorage.maximumUncompressedSize / 12,
              day.polyline.count == times.count * 2 else {
            return (try TaptionPlanCanonicalStorage.encode(day), false, 0)
        }
        let packed = try TaptionPlanCanonicalStorage.encode(StoredDay(day))
        guard let plain = try? TaptionPlanCanonicalStorage.encode(day) else { return (packed, true, 0) }
        let saved = plain.data.count - packed.data.count
        return saved > 0 ? (packed, true, saved) : (plain, false, 0)
    }

    func encode(to encoder: Encoder) throws {
        guard let times = value.routeMilliseconds else { return try value.encode(to: encoder) }
        var header = value
        header.polyline = []
        header.routeMilliseconds = nil
        var bytes = Data()
        bytes.reserveCapacity(times.count * 6)
        // 좌표는 이미 델타다. 시각은 간격으로 바꾸고 부호 있는 정수를 ZigZag로 쓴다.
        func append(_ n: Int32) {
            var bits = UInt32(bitPattern: (n << 1) ^ (n >> 31))
            while bits >= 128 {
                bytes.append(UInt8(bits & 127) | 128)
                bits >>= 7
            }
            bytes.append(UInt8(bits))
        }
        for n in value.polyline { append(n) }
        var previous: Int32 = 0
        for time in times {
            append(time &- previous)
            previous = time
        }
        var fields = encoder.container(keyedBy: Keys.self)
        // 단절 지점이 많을 때만 점마다 1비트를 쓴다. 순서·중복이 비정상이면 원래 배열을 보존한다.
        let byteCount = (times.count + 7) / 8
        if let breaks = header.routeBreaks, breaks.count >= byteCount,
           breaks.allSatisfy({ $0 > 0 && $0 < times.count }),
           zip(breaks, breaks.dropFirst()).allSatisfy({ $0 < $1 }) {
            var bits = Data(count: byteCount)
            for index in breaks { bits[index / 8] |= 1 << (index % 8) }
            try fields.encode(bits, forKey: .breakBits)
            header.routeBreaks = nil
        }
        try fields.encode(header, forKey: .header)
        try fields.encode(bytes, forKey: .routeV1)
        try fields.encode(times.count, forKey: .count)
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        guard fields.contains(.header) else {
            value = try TaptionSealedDay(from: decoder)
            return
        }
        var day = try fields.decode(TaptionSealedDay.self, forKey: .header)
        let data = try fields.decode(Data.self, forKey: .routeV1)
        let count = try fields.decode(Int.self, forKey: .count)
        let invalid = TaptionPlanCanonicalStorageError.invalidPayload
        guard count >= 32, count <= data.count / 3, count <= TaptionPlanCanonicalStorage.maximumUncompressedSize / 12,
              day.polyline.isEmpty, day.routeMilliseconds == nil else { throw invalid }
        if let bits = try fields.decodeIfPresent(Data.self, forKey: .breakBits) {
            guard day.routeBreaks == nil, bits.count == (count + 7) / 8,
                  bits[0] & 1 == 0, count % 8 == 0 || bits[bits.count - 1] >> (count % 8) == 0
            else { throw invalid }
            day.routeBreaks = (1..<count).filter { bits[$0 / 8] & (1 << ($0 % 8)) != 0 }
        }
        var times = [Int32]()
        times.reserveCapacity(count)
        day.polyline.reserveCapacity(count * 2)
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var index = 0
            func read() throws -> Int32 {
                var bits: UInt32 = 0
                var shift = 0
                while index < bytes.count {
                    let byte = bytes[index]
                    index += 1
                    guard shift < 28 || byte <= 15 else { throw invalid }
                    bits |= UInt32(byte & 127) << shift
                    if byte < 128 {
                        guard shift == 0 || byte != 0 else { throw invalid }
                        return Int32(bits >> 1) ^ -Int32(bits & 1)
                    }
                    shift += 7
                }
                throw invalid
            }
            for _ in 0..<(count * 2) { day.polyline.append(try read()) }
            var time: Int32 = 0
            for _ in 0..<count {
                time = try time &+ read()
                times.append(time)
            }
            guard index == bytes.count else { throw invalid }
        }
        day.routeMilliseconds = times
        value = day
    }
}
