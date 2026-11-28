import CryptoKit
import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 백업 줄(JSON Lines) ↔ 저장소 행 변환과, 복원 때 준비 저장소에 행을 묶어 쓰는 순수 도우미.
extension TaptionBackupEngine {
    // MARK: 줄 만들기(행 → JSON Lines)

    public static let rawKinds = [
        TaptionRawEvent.Kind.deviceEnvelope, TaptionRawEvent.Kind.watchSummary, TaptionRawEvent.Kind.watchAcceleration,
    ]

    public static let rawColumns = ["#raw", "kind", "id", "ts", "seq", "origin", "provenance", "payload"]

    public static func provenanceText(_ provenance: [String]) throws -> String {
        let data = try JSONEncoder().encode(provenance)
        return String(decoding: data, as: UTF8.self)
    }

    public static func rawEvent(from fields: [TaptionBackupJSONLine.Field]) throws -> TaptionRawEvent {
        guard fields.count == 8, let kind = fields[1].string, let id = fields[2].string,
              let ts = fields[3].double, let seq = fields[4].int64, let originName = fields[5].string,
              let origin = TaptionStoreRecord.Origin(rawValue: originName),
              let provenanceText = fields[6].string, let payload = fields[7].string else {
            throw TaptionBackupError.malformed("raw event row")
        }
        let provenance = try JSONDecoder().decode([String].self, from: Data(provenanceText.utf8))
        return TaptionRawEvent(
            kind: kind, id: id, timestamp: Date(timeIntervalSince1970: ts), sequence: seq,
            origin: origin, provenance: provenance, payload: payload
        )
    }

    public static let recordColumns = [
        "#records", "id", "kind", "start", "end", "updated", "origin", "deleted", "ord", "body",
    ]

    public static func line(for row: TaptionReadingRowCodec.Row) throws -> Data {
        var builder = TaptionBackupJSONLine.Builder()
        builder.string("r")
        builder.string(row.id)
        try builder.double(row.timestamp)
        for value in row.values {
            switch value {
            case .null: builder.null()
            case .int(let number): builder.int(number)
            case .real(let number): try builder.double(number)
            case .text(let text): builder.string(text)
            case .blob: throw TaptionBackupError.malformed("blob in reading row")
            }
        }
        if let extra = row.extra { builder.string(extra) } else { builder.null() }
        return builder.finish()
    }

    public static func line(for record: TaptionStoreRecord) throws -> Data {
        var builder = TaptionBackupJSONLine.Builder()
        builder.string("c")
        builder.string(record.id)
        builder.string(record.kind)
        try builder.optionalDouble(record.start?.timeIntervalSince1970)
        try builder.optionalDouble(record.end?.timeIntervalSince1970)
        try builder.double(record.updatedAt.timeIntervalSince1970)
        builder.string(record.origin.rawValue)
        builder.int(record.isDeleted ? 1 : 0)
        builder.int(Int64(record.ord))
        builder.string(record.body)
        return builder.finish()
    }

    // MARK: 가져오기(JSON Lines → 행)

    /// 스키마 줄의 열 이름을 현재 코덱 열 번호에 연결한다. 알 수 없는 열이 있으면 거부한다.
    public static func mapColumns(_ fields: [TaptionBackupJSONLine.Field]) throws -> [Int?] {
        let names = fields.dropFirst().compactMap(\.string)
        guard names.count == fields.count - 1, names.prefix(2) == ["id", "ts"], names.last == "extra" else {
            throw TaptionBackupError.malformed("readings schema")
        }
        let codecNames = TaptionReadingRowCodec.columns.map(\.name)
        return try names.dropFirst(2).dropLast().map { name in
            guard let index = codecNames.firstIndex(of: name) else {
                throw TaptionBackupError.malformed("unknown reading column \(name)")
            }
            return index
        }
    }

    public static func reading(
        from fields: [TaptionBackupJSONLine.Field], columns: [Int?], calendar: Calendar
    ) throws -> SensorReading {
        guard fields.count == columns.count + 4, let id = fields[1].string, let timestamp = fields[2].double else {
            throw TaptionBackupError.malformed("reading row")
        }
        var values = [TaptionReadingRowCodec.Value](repeating: .null, count: TaptionReadingRowCodec.columns.count)
        for (offset, codecIndex) in columns.enumerated() {
            guard let codecIndex else { continue }
            let field = fields[3 + offset]
            guard !field.isNull else { continue }
            switch TaptionReadingRowCodec.columns[codecIndex].kind {
            case .text:
                guard let text = field.string else { throw TaptionBackupError.malformed("text column") }
                values[codecIndex] = .text(text)
            case .real:
                guard let number = field.double else { throw TaptionBackupError.malformed("real column") }
                values[codecIndex] = .real(number)
            case .int, .bool:
                guard let number = field.int64 else { throw TaptionBackupError.malformed("int column") }
                values[codecIndex] = .int(number)
            }
        }
        let extra = fields[fields.count - 1]
        let row = TaptionReadingRowCodec.Row(
            id: id, timestamp: timestamp,
            day: TaptionReadingRowCodec.dayNumber(for: Date(timeIntervalSince1970: timestamp), calendar: calendar),
            values: values, extra: extra.string
        )
        return try TaptionReadingRowCodec.reading(from: row)
    }

    public static func record(from fields: [TaptionBackupJSONLine.Field]) throws -> TaptionStoreRecord {
        guard fields.count == 10, let id = fields[1].string, let kind = fields[2].string,
              let updated = fields[5].double, let originName = fields[6].string,
              let origin = TaptionStoreRecord.Origin(rawValue: originName),
              let deleted = fields[7].int, let ord = fields[8].int, let body = fields[9].string else {
            throw TaptionBackupError.malformed("record row")
        }
        return TaptionStoreRecord(
            id: id, kind: kind,
            start: fields[3].double.map { Date(timeIntervalSince1970: $0) },
            end: fields[4].double.map { Date(timeIntervalSince1970: $0) },
            updatedAt: Date(timeIntervalSince1970: updated), origin: origin,
            isDeleted: deleted != 0, ord: ord, body: body
        )
    }

    // MARK: 복원 묶음

    public struct RestoreBuffer: Sendable {
        public var rejectConflicts: Bool
        public var columns: [Int?] = []
        public var readings: [SensorReading] = []
        public var records: [TaptionStoreRecord] = []
        public var rawEvents: [TaptionRawEvent] = []
        /// 파일 안에서 같은 id가 다른 내용으로 두 번 나온 수(합치기에서만 센다).
        public var readingConflicts = 0

        public init(
            rejectConflicts: Bool,
            columns: [Int?] = [],
            readings: [SensorReading] = [],
            records: [TaptionStoreRecord] = [],
            rawEvents: [TaptionRawEvent] = [],
            readingConflicts: Int = 0
        ) {
            self.rejectConflicts = rejectConflicts
            self.columns = columns
            self.readings = readings
            self.records = records
            self.rawEvents = rawEvents
            self.readingConflicts = readingConflicts
        }
    }

    /// 준비 저장소에만 쓴다. 파일 안의 중복은 본 저장소와 같은 규칙(센서 원본은 먼저 온 것, 기록은 최신 수정)으로 정리된다.
    public static func flush(_ buffer: inout RestoreBuffer, into staging: TaptionStoreV2) async throws {
        if !buffer.readings.isEmpty {
            let batch = buffer.readings
            buffer.readings = []
            if buffer.rejectConflicts {
                try await staging.appendImmutableReadings(batch)
            } else {
                buffer.readingConflicts += try await staging.mergeReadingsKeepingLocal(batch)
            }
        }
        if !buffer.rawEvents.isEmpty {
            let batch = buffer.rawEvents
            buffer.rawEvents = []
            _ = try await staging.appendRawEvents(batch)
        }
        if !buffer.records.isEmpty {
            let batch = buffer.records
            buffer.records = []
            try await staging.upsertRecordsKeepingNewer(batch)
        }
    }
}
