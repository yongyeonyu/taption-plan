import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

public struct SensorReadingsLoadResult: Equatable, Sendable {
    public let readings: [SensorReading]
    public let isComplete: Bool
    public let watchSummaries: [TaptionWatchSensorSummary]
    public let watchAccelerationChunks: [TaptionWatchAccelerationChunk]

    public init(
        readings: [SensorReading],
        isComplete: Bool,
        watchSummaries: [TaptionWatchSensorSummary] = [],
        watchAccelerationChunks: [TaptionWatchAccelerationChunk] = []
    ) {
        self.readings = readings
        self.isComplete = isComplete
        self.watchSummaries = watchSummaries
        self.watchAccelerationChunks = watchAccelerationChunks
    }

    public var watchAccelerationSamples: [TaptionWatchAccelerationSample] {
        Dictionary(
            watchAccelerationChunks
                .flatMap(\.samples)
                .map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        ).values.sorted {
            if $0.capturedAt == $1.capturedAt {
                return $0.sequence < $1.sequence
            }
            return $0.capturedAt < $1.capturedAt
        }
    }
}


public struct PlanDayDataSnapshot: Equatable, Sendable {
    private struct SourceFingerprintPayload: Encodable {
        public let actuals: [ActualRecord]
        public let places: [PlaceStay]
        public let travel: [TravelSegment]
    }

    public let day: Date
    public let sourceRevision: UInt64
    public let projectionVersion: UInt64
    public let sourceUpdatedAt: Date
    public let sourceFingerprint: String?
    public let actuals: [ActualRecord]
    public let places: [PlaceStay]
    public let travel: [TravelSegment]
    public let readings: [SensorReading]
    public let isComplete: Bool

    public var dataTrustProjection: TaptionDataTrustProjection {
        TaptionActivityEngineAdapter.dataTrustProjection(
            readings: readings,
            actuals: actuals,
            places: places,
            travel: travel
        )
    }

    public init(
        day: Date,
        sourceRevision: UInt64,
        sourceUpdatedAt: Date,
        sourceFingerprint: String? = nil,
        projectionVersion: UInt64 = TaptionPlanV3Store.projectionVersion,
        actuals: [ActualRecord],
        places: [PlaceStay],
        travel: [TravelSegment],
        readings: [SensorReading],
        isComplete: Bool
    ) {
        self.day = day
        self.sourceRevision = sourceRevision
        self.projectionVersion = projectionVersion
        self.sourceUpdatedAt = sourceUpdatedAt
        self.sourceFingerprint = sourceFingerprint ?? Self.sourceFingerprint(
            actuals: actuals,
            places: places,
            travel: travel
        )
        self.actuals = actuals
        self.places = places
        self.travel = travel
        self.readings = Self.uniqueReadings(readings)
        self.isComplete = isComplete
    }

    private init(
        preparedDay day: Date,
        sourceRevision: UInt64,
        sourceUpdatedAt: Date,
        sourceFingerprint: String?,
        projectionVersion: UInt64,
        actuals: [ActualRecord],
        places: [PlaceStay],
        travel: [TravelSegment],
        readings: [SensorReading],
        isComplete: Bool
    ) {
        self.day = day
        self.sourceRevision = sourceRevision
        self.projectionVersion = projectionVersion
        self.sourceUpdatedAt = sourceUpdatedAt
        self.sourceFingerprint = sourceFingerprint
        self.actuals = actuals
        self.places = places
        self.travel = travel
        self.readings = readings
        self.isComplete = isComplete
    }

    public func matchesCurrentSource(
        revision: UInt64,
        fingerprint: @autoclosure () -> String?
    ) -> Bool {
        if sourceRevision == revision { return true }
        guard let sourceFingerprint, let fingerprint = fingerprint() else { return false }
        return sourceFingerprint == fingerprint
    }

    /// 읽는 동안 원본 개정이 올라갔더라도, 완전한 하루를 읽었으면 그대로 쓴다.
    ///
    /// 개정은 다른 날의 기록이 바뀌어도 오르는 전역 값이라, 내가 읽는 날의 원본은
    /// 그대로인데도 어긋난다. 그때 빈 스냅샷으로 갈아치우면 지도는 그날 기록을
    /// 통째로 잃고(2026-10-27 실기기: 810개 점이 60분 동안 사라짐), 다음 계기가
    /// 생길 때까지 아무도 다시 읽지 않는다. 화면은 개정이 다르면 `rebase`로
    /// 원본만 다시 맞추므로, 여기서는 읽은 값을 버리지 않는다.
    public static func keepsLoadedSnapshot(
        _ snapshot: Self,
        currentRevision: UInt64
    ) -> Bool {
        snapshot.isComplete || snapshot.sourceRevision == currentRevision
    }

    public static func make(
        date: Date,
        sourceRevision: UInt64,
        source: TaptionDataSnapshot,
        sensorResult: SensorReadingsLoadResult,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Self {
        make(
            date: date,
            sourceRevision: sourceRevision,
            source: source,
            sensorResult: sensorResult,
            calendar: calendar,
            cancellationCheck: {}
        )
    }

    public static func make(
        date: Date,
        sourceRevision: UInt64,
        source: TaptionDataSnapshot,
        sensorResult: SensorReadingsLoadResult,
        calendar: Calendar = .autoupdatingCurrent,
        cancellationCheck: () throws -> Void
    ) rethrows -> Self {
        try cancellationCheck()
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
            ?? dayStart.addingTimeInterval(24 * 60 * 60)
        let day = TimeSpan(start: dayStart, end: dayEnd)
        let records = try sourceRecords(
            in: day,
            source: source,
            dayEnd: dayEnd,
            cancellationCheck: cancellationCheck
        )
        try cancellationCheck()
        let fingerprint = try sourceFingerprint(
            actuals: records.actuals,
            places: records.places,
            travel: records.travel,
            cancellationCheck: cancellationCheck
        )
        let uniqueReadings = try uniqueReadings(
            sensorResult.readings, within: dayStart..<dayEnd,
            cancellationCheck: cancellationCheck
        )
        try cancellationCheck()
        return Self(
            preparedDay: dayStart,
            sourceRevision: sourceRevision,
            sourceUpdatedAt: source.updatedAt,
            sourceFingerprint: fingerprint,
            projectionVersion: TaptionPlanV3Store.projectionVersion,
            actuals: records.actuals,
            places: records.places,
            travel: records.travel,
            readings: uniqueReadings,
            isComplete: sensorResult.isComplete
        )
    }

    public static func incomplete(
        date: Date,
        sourceRevision: UInt64,
        source: TaptionDataSnapshot,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Self {
        Self(
            preparedDay: calendar.startOfDay(for: date),
            sourceRevision: sourceRevision,
            sourceUpdatedAt: source.updatedAt,
            sourceFingerprint: nil,
            projectionVersion: TaptionPlanV3Store.projectionVersion,
            actuals: [],
            places: [],
            travel: [],
            readings: [],
            isComplete: false
        )
    }

    public static func rebase(
        from previous: Self,
        date: Date,
        sourceRevision: UInt64,
        source: TaptionDataSnapshot,
        calendar: Calendar = .autoupdatingCurrent,
        cancellationCheck: () throws -> Void
    ) rethrows -> Self {
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
            ?? dayStart.addingTimeInterval(24 * 60 * 60)
        let records = try sourceRecords(
            in: TimeSpan(start: dayStart, end: dayEnd),
            source: source,
            dayEnd: dayEnd,
            cancellationCheck: cancellationCheck
        )
        try cancellationCheck()
        var readings: [SensorReading] = []
        readings.reserveCapacity(previous.readings.count)
        for (index, reading) in previous.readings.enumerated() {
            if index.isMultiple(of: 256) { try cancellationCheck() }
            guard reading.timestamp >= dayStart,
                  reading.timestamp < dayEnd else { continue }
            readings.append(reading)
        }
        let fingerprint = try sourceFingerprint(
            actuals: records.actuals,
            places: records.places,
            travel: records.travel,
            cancellationCheck: cancellationCheck
        )
        try cancellationCheck()
        return Self(
            preparedDay: dayStart,
            sourceRevision: sourceRevision,
            sourceUpdatedAt: source.updatedAt,
            sourceFingerprint: fingerprint,
            projectionVersion: TaptionPlanV3Store.projectionVersion,
            actuals: records.actuals,
            places: records.places,
            travel: records.travel,
            readings: readings,
            isComplete: previous.isComplete
        )
    }

    public static func sourceFingerprint(
        date: Date,
        source: TaptionDataSnapshot,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String? {
        sourceFingerprint(
            date: date,
            source: source,
            calendar: calendar,
            cancellationCheck: {}
        )
    }

    /// 날짜별 투영 전에 정본의 다른 종류는 유지하고 하루에 겹치는 기록만 좁힌다.
    public static func sourceForDay(
        _ source: TaptionDataSnapshot,
        in day: TimeSpan
    ) -> TaptionDataSnapshot {
        let records = sourceRecords(in: day, source: source, dayEnd: day.end)
        var result = source
        result.actuals = records.actuals
        result.places = records.places
        result.travel = records.travel
        return result
    }

    /// sourceForDay로 이미 선택한 구간만 전달한다. 날짜 경계를 다시 계산하거나 배열을 복사하지 않는다.
    public static func fingerprintOfDaySource(
        _ day: TaptionDataSnapshot, cancellationCheck: () throws -> Void
    ) rethrows -> String? {
        try cancellationCheck()
        return try sourceFingerprint(actuals: day.actuals, places: day.places, travel: day.travel,
                                     cancellationCheck: cancellationCheck)
    }

    public static func sourceFingerprint(
        date: Date,
        source: TaptionDataSnapshot,
        calendar: Calendar = .autoupdatingCurrent,
        cancellationCheck: () throws -> Void
    ) rethrows -> String? {
        try cancellationCheck()
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)
            ?? dayStart.addingTimeInterval(24 * 60 * 60)
        let records = try sourceRecords(
            in: TimeSpan(start: dayStart, end: dayEnd),
            source: source,
            dayEnd: dayEnd,
            cancellationCheck: cancellationCheck
        )
        return try sourceFingerprint(
            actuals: records.actuals,
            places: records.places,
            travel: records.travel,
            cancellationCheck: cancellationCheck
        )
    }

    private static func sourceRecords(
        in day: TimeSpan,
        source: TaptionDataSnapshot,
        dayEnd: Date
    ) -> (
        actuals: [ActualRecord],
        places: [PlaceStay],
        travel: [TravelSegment]
    ) {
        (
            source.actuals.filter {
                TimeSpan(
                    start: $0.startedAt,
                    end: max($0.startedAt, $0.endedAt ?? dayEnd)
                ).intersection(with: day) != nil
            },
            source.places.filter { $0.span.intersection(with: day) != nil },
            source.travel.filter { $0.span.intersection(with: day) != nil }
        )
    }

    private static func sourceRecords(
        in day: TimeSpan,
        source: TaptionDataSnapshot,
        dayEnd: Date,
        cancellationCheck: () throws -> Void
    ) rethrows -> (
        actuals: [ActualRecord],
        places: [PlaceStay],
        travel: [TravelSegment]
    ) {
        try cancellationCheck()
        var actuals: [ActualRecord] = []
        actuals.reserveCapacity(min(source.actuals.count, 1_024))
        for (index, actual) in source.actuals.enumerated() {
            if index.isMultiple(of: 256) { try cancellationCheck() }
            guard TimeSpan(
                start: actual.startedAt,
                end: max(actual.startedAt, actual.endedAt ?? dayEnd)
            ).intersection(with: day) != nil else { continue }
            actuals.append(actual)
        }

        try cancellationCheck()
        var places: [PlaceStay] = []
        places.reserveCapacity(min(source.places.count, 256))
        for (index, place) in source.places.enumerated() {
            if index.isMultiple(of: 256) { try cancellationCheck() }
            guard place.span.intersection(with: day) != nil else { continue }
            places.append(place)
        }

        try cancellationCheck()
        var travel: [TravelSegment] = []
        travel.reserveCapacity(min(source.travel.count, 256))
        for (index, segment) in source.travel.enumerated() {
            if index.isMultiple(of: 256) { try cancellationCheck() }
            guard segment.span.intersection(with: day) != nil else { continue }
            travel.append(segment)
        }
        return (actuals, places, travel)
    }

    private static func sourceFingerprint(
        actuals: [ActualRecord],
        places: [PlaceStay],
        travel: [TravelSegment]
    ) -> String? {
        try? TaptionPlanCanonicalStorage.encode(
            SourceFingerprintPayload(
                actuals: actuals.sorted { TaptionCanonicalUUIDOrder.precedes($0.id, $1.id) },
                places: places.sorted { TaptionCanonicalUUIDOrder.precedes($0.id, $1.id) },
                travel: travel.sorted { TaptionCanonicalUUIDOrder.precedes($0.id, $1.id) }
            ),
            compress: false
        ).checksum
    }

    private static func sourceFingerprint(
        actuals: [ActualRecord],
        places: [PlaceStay],
        travel: [TravelSegment],
        cancellationCheck: () throws -> Void
    ) rethrows -> String? {
        let orderedActuals = try RouteTimelineCancellableSort.sorted(
            actuals,
            by: { TaptionCanonicalUUIDOrder.precedes($0.id, $1.id) },
            cancellationCheck: cancellationCheck
        )
        let orderedPlaces = try RouteTimelineCancellableSort.sorted(
            places,
            by: { TaptionCanonicalUUIDOrder.precedes($0.id, $1.id) },
            cancellationCheck: cancellationCheck
        )
        let orderedTravel = try RouteTimelineCancellableSort.sorted(
            travel,
            by: { TaptionCanonicalUUIDOrder.precedes($0.id, $1.id) },
            cancellationCheck: cancellationCheck
        )
        try cancellationCheck()
        let fingerprint = try? TaptionPlanCanonicalStorage.encode(
            SourceFingerprintPayload(
                actuals: orderedActuals,
                places: orderedPlaces,
                travel: orderedTravel
            ),
            compress: false
        ).checksum
        try cancellationCheck()
        return fingerprint
    }

    private static func uniqueReadings(
        _ readings: [SensorReading]
    ) -> [SensorReading] {
        uniqueReadings(readings, cancellationCheck: {})
    }

    private static func uniqueReadings(
        _ readings: [SensorReading],
        within interval: Range<Date>? = nil,
        cancellationCheck: () throws -> Void
    ) rethrows -> [SensorReading] {
        try cancellationCheck()
        // 정상적인 날짜순 입력은 원본 배열을 공유한다. 같은 ID는 그날의 마지막 값만 쓴다.
        var lastIndex: [UUID: Int] = [:]
        lastIndex.reserveCapacity(readings.count)
        var isOrdered = true
        for index in readings.indices {
            if index.isMultiple(of: 256) { try cancellationCheck() }
            if let interval, !interval.contains(readings[index].timestamp) { continue }
            if index > 0, isOrdered, readingPrecedes(readings[index], readings[index - 1]) {
                isOrdered = false
            }
            lastIndex[readings[index].id] = index
        }
        try cancellationCheck()
        if isOrdered, lastIndex.count == readings.count { return readings }
        var filtered: [SensorReading] = []
        filtered.reserveCapacity(lastIndex.count)
        for index in readings.indices {
            if index.isMultiple(of: 256) { try cancellationCheck() }
            if lastIndex[readings[index].id] == index { filtered.append(readings[index]) }
        }
        try cancellationCheck()
        // 날짜 밖의 중간 행을 건너뛰면 인접 순서만으로 정렬 여부를 보장할 수 없다.
        return try RouteTimelineCancellableSort.sorted(
            filtered,
            by: readingPrecedes,
            cancellationCheck: cancellationCheck
        )
    }
    private static func readingPrecedes(_ lhs: SensorReading, _ rhs: SensorReading) -> Bool {
        if lhs.timestamp != rhs.timestamp { return lhs.timestamp < rhs.timestamp }
        if lhs.sequence != rhs.sequence {
            return (lhs.sequence ?? .max) < (rhs.sequence ?? .max)
        }
        return TaptionCanonicalUUIDOrder.precedes(lhs.id, rhs.id)
    }

}
