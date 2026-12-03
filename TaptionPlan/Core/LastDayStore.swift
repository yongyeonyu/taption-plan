import Foundation

/// 앱을 켤 때 먼저 보일 「오늘」 하루치 파일(PRF1202A01). 원본이 아니라 언제 지워도 되는 사본이다.
///
/// 폰이 잠기면 읽히지 않고(`completeUnlessOpen`: 잠긴 동안 새로 쓰기만 됨) 기기 백업에서도 빠진다.
actor LastDayStore {
    struct Entry: Codable, Equatable, Sendable {
        static let currentFormat = 1

        var format = Entry.currentFormat
        var projectionVersion: UInt64
        var timeZone: String
        var day: Date
        var deletionGeneration: UInt64
        /// 저장소 머리글의 갱신 시각. 다르면 원본이 그 뒤로 바뀐 것이다.
        var sourceUpdatedAt: Date
        var actuals: [ActualRecord]
        var places: [PlaceStay]
        var travel: [TravelSegment]
        var readings: [SensorReading]

        init(_ value: PlanDayDataSnapshot, sourceUpdatedAt: Date, deletionGeneration: UInt64,
             timeZone: TimeZone = .autoupdatingCurrent) {
            projectionVersion = value.projectionVersion
            self.timeZone = timeZone.identifier
            day = value.day
            self.deletionGeneration = deletionGeneration
            self.sourceUpdatedAt = sourceUpdatedAt
            actuals = value.actuals
            places = value.places
            travel = value.travel
            readings = value.readings
        }

        func matches(day other: Date, sourceUpdatedAt updatedAt: Date, deletionGeneration generation: UInt64,
                     calendar: Calendar = .autoupdatingCurrent) -> Bool {
            format == Self.currentFormat
                && projectionVersion == TaptionPlanV3Store.projectionVersion
                && timeZone == calendar.timeZone.identifier
                && day == calendar.startOfDay(for: other)
                && deletionGeneration == generation
                // 머리글은 초를 소수로 적어 두므로 마지막 자리가 달라질 수 있다.
                && abs(sourceUpdatedAt.timeIntervalSince(updatedAt)) < 0.001
        }

        func snapshot(sourceRevision: UInt64) -> PlanDayDataSnapshot {
            PlanDayDataSnapshot(day: day, sourceRevision: sourceRevision, sourceUpdatedAt: sourceUpdatedAt,
                projectionVersion: projectionVersion, actuals: actuals, places: places,
                travel: travel, readings: readings, isComplete: true)
        }
    }

    static let byteLimit = 4 * 1_048_576
    nonisolated let url: URL

    init(directory: URL) { url = directory.appendingPathComponent("day.plist") }

    static func applicationSupport() -> LastDayStore? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return LastDayStore(directory: base.appendingPathComponent("TaptionPlan/LastDay", isDirectory: true))
    }

    /// 없거나 깨졌거나 잠겨 있으면 nil. 깨진 파일은 다음에 쓸 때 덮인다.
    func read() -> Entry? {
        guard let data = try? Data(contentsOf: url), data.count <= Self.byteLimit else { return nil }
        return try? PropertyListDecoder().decode(Entry.self, from: data)
    }

    /// 전체 삭제가 먼저 시작됐으면 쓰지 않는다. 너무 크거나 실패하면 옛 파일을 남기지 않는다.
    @discardableResult
    func write(_ entry: Entry) -> Bool {
        guard TaptionDataDeletionFence.allows(generation: entry.deletionGeneration) else { return false }
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try encoder.encode(entry)
            guard data.count <= Self.byteLimit else {
                try remove()
                return false
            }
            var folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            return true
        } catch {
            try? remove()
            return false
        }
    }

    func remove() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
