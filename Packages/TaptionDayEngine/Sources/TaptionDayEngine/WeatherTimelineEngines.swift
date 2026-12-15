import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 지난 날의 날씨를 그 시각의 GPS 위치 기준으로 고정한다(WTH1020C01). 미래는 현재 위치 예보, 과거는 GPS 위치의 실제 날씨.
/// 하루를 시(hour)로 나눠 각 시의 위치(가운데 시각에 가장 가까운 GPS, 없으면 집)를 정하고, 가까운 연속한 시를 한 묶음으로
/// 묶어(날씨 호출 수를 줄인다) 묶음마다 시간별 날씨를 받아 해당 시의 기존 날씨를 교체한다.
public enum WeatherDayFixEngine: Sendable {
    public struct HourLocation: Equatable, Sendable {
        public var hourStart: Date
        public var hourEnd: Date
        public var point: GeoPoint

        public init(
            hourStart: Date,
            hourEnd: Date,
            point: GeoPoint
        ) {
            self.hourStart = hourStart
            self.hourEnd = hourEnd
            self.point = point
        }
    }

    public struct Group: Equatable, Sendable {
        public var point: GeoPoint
        public var start: Date
        public var end: Date
        public var hours: [HourLocation]

        public init(
            point: GeoPoint,
            start: Date,
            end: Date,
            hours: [HourLocation]
        ) {
            self.point = point
            self.start = start
            self.end = end
            self.hours = hours
        }
    }

    /// 같은 묶음으로 보는 최대 거리(첫 시의 위치 기준).
    public static let groupRadiusMeters = 1_000.0
    /// 이보다 부정확한 위치 점은 날씨 위치로 쓰지 않는다.
    public static let maximumAccuracyMeters = 1_000.0

    public static func hourLocations(
        dayStart: Date,
        dayEnd: Date,
        readings: [SensorReading],
        home: GeoPoint?,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [HourLocation] {
        let located = readings
            .filter {
                guard let point = $0.point else { return false }
                return point.horizontalAccuracy >= 0
                    && point.horizontalAccuracy <= maximumAccuracyMeters
                    && $0.timestamp >= dayStart && $0.timestamp < dayEnd
            }
            .sorted { $0.timestamp < $1.timestamp }
        var result: [HourLocation] = []
        var cursor = dayStart
        var index = 0
        while cursor < dayEnd,
              let next = calendar.date(byAdding: .hour, value: 1, to: cursor), next > cursor {
            let middle = cursor.addingTimeInterval(next.timeIntervalSince(cursor) / 2)
            while index + 1 < located.count,
                  abs(located[index + 1].timestamp.timeIntervalSince(middle))
                    <= abs(located[index].timestamp.timeIntervalSince(middle)) {
                index += 1
            }
            if let reading = located.isEmpty ? nil : located[index], let point = reading.point {
                result.append(HourLocation(hourStart: cursor, hourEnd: next, point: point))
            } else if let home {
                result.append(HourLocation(hourStart: cursor, hourEnd: next, point: home))
            }
            cursor = next
        }
        return result
    }

    public static func groups(_ hours: [HourLocation]) -> [Group] {
        var result: [Group] = []
        for hour in hours {
            if var last = result.last,
               last.hours.last?.hourEnd == hour.hourStart,
               distanceMeters(last.point, hour.point) <= groupRadiusMeters {
                last.end = hour.hourEnd
                last.hours.append(hour)
                result[result.count - 1] = last
            } else {
                result.append(Group(point: hour.point, start: hour.hourStart, end: hour.hourEnd, hours: [hour]))
            }
        }
        return result
    }

    /// 고정한 시의 기존 날씨(예보·관측 모두)를 빼고 고정 값을 넣는다. 받지 못한 시의 기존 값은 그대로 둔다.
    public static func replacing(
        _ existing: [WeatherContext],
        withFixed fixed: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent
    ) -> [WeatherContext] {
        let fixedBuckets = Set(fixed.map { WeatherTimelineEngine.hourBucket(for: $0.observedAt, calendar: calendar) })
        let kept = existing.filter {
            !fixedBuckets.contains(WeatherTimelineEngine.hourBucket(for: $0.observedAt, calendar: calendar))
        }
        guard !fixed.isEmpty else { return (kept + fixed).sorted { $0.observedAt < $1.observedAt } }
        // 넣자마자 같은 날씨끼리 묶고, 빠진 줄의 id를 같은 시의 새 줄이 이어받는다(PRF1210A04). 시간마다 새 id로 넣으면
        // 저장한 뒤에 묶이면서 절반쯤이 삭제 표시로 남고, 같은 날을 다시 고정할 때마다 그날 줄이 전부 새로 쓰였다.
        return WeatherTimelineEngine.keepingIDs(WeatherTimelineEngine.coalesced(kept + fixed), of: existing, calendar: calendar)
    }
}

public enum WeatherTimelineEngine: Sendable {
    public static let defaultDuration: TimeInterval = 15 * 60

    private struct Signature: Equatable {
        public let condition: String
        public let symbolName: String
        public let temperature: Int
        public let airGrade: AirQualityGrade?
        public let location: LocationSignature
    }

    private struct LocationSignature: Equatable {
        public let placeID: UUID?
        public let latitude: Int?
        public let longitude: Int?

        public init(_ context: WeatherContext) {
            placeID = context.placeID
            guard context.placeID == nil, let point = context.point else {
                latitude = nil
                longitude = nil
                return
            }
            latitude = Int((point.latitude * 1_000).rounded())
            longitude = Int((point.longitude * 1_000).rounded())
        }
    }

    /// Returns the local-clock hour used as the stable replacement key for a
    /// weather observation and its forecast.
    public static func hourBucket(
        for date: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Date {
        calendar.dateInterval(of: .hour, for: date)?.start ?? date
    }

    /// Replaces only the same location/time projection. Raw weather samples
    /// remain append-only in the device archive; this value is the persisted
    /// display projection.
    public static func replacing(
        _ existing: [WeatherContext],
        current: WeatherContext? = nil,
        forecast: [WeatherContext] = [],
        forecastRange: TimeSpan? = nil,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [WeatherContext] {
        let currentBucket = current.map {
            hourBucket(for: $0.observedAt, calendar: calendar)
        }
        var incomingForecast = deduplicated(
            forecast,
            calendar: calendar
        )
        if let current, let currentBucket {
            incomingForecast.removeAll {
                matches($0, current)
                    && hourBucket(for: $0.observedAt, calendar: calendar)
                        == currentBucket
            }
        }

        let kept = existing.filter { value in
            if let current, let currentBucket,
               matches(value, current),
               hourBucket(for: value.observedAt, calendar: calendar)
                    == currentBucket {
                return false
            }
            if let forecastRange, !incomingForecast.isEmpty,
               value.isForecast == true, value.placeID == nil,
               !(value.observedAt >= forecastRange.start
                    && value.observedAt < forecastRange.end) {
                return false
            }
            guard let forecastRange, !incomingForecast.isEmpty,
                  value.observedAt >= forecastRange.start,
                  value.observedAt < forecastRange.end else {
                return true
            }
            return !incomingForecast.contains {
                matches(value, $0)
                    && hourBucket(for: value.observedAt, calendar: calendar)
                        == hourBucket(
                            for: $0.observedAt,
                            calendar: calendar
                        )
            }
        }

        // 같은 시각·같은 곳의 예보를 새로 받으면 예전 행의 id를 이어받는다(PRF1210A02). 받을 때마다 새 id로 바꾸면
        // 저장소가 예전 행을 지우고 새로 써서 삭제 표시가 끝없이 쌓인다(실기기에서 날씨 909건에 삭제 표시 22만 건).
        let keptIDs = Set(kept.map(\.id))
        var replaced: [Date: [WeatherContext]] = [:]
        for value in existing where value.isForecast == true && !keptIDs.contains(value.id) {
            replaced[hourBucket(for: value.observedAt, calendar: calendar), default: []].append(value)
        }
        for index in incomingForecast.indices where incomingForecast[index].isForecast == true {
            let bucket = hourBucket(for: incomingForecast[index].observedAt, calendar: calendar)
            guard let position = replaced[bucket]?.firstIndex(where: { matches($0, incomingForecast[index]) }),
                  let previous = replaced[bucket]?.remove(at: position) else { continue }
            incomingForecast[index].id = previous.id
        }

        var result = kept
        if let current {
            result.append(current)
        }
        result.append(contentsOf: incomingForecast)
        let merged = coalesced(result)
        return keepingForecastIDs(merged, of: existing, calendar: calendar)
    }

    /// 기존에 저장된 장소 없는 예보 중 가장 최근에 받은 시각·위치.
    /// 앱을 다시 켤 때 메모리 캐시가 비어 있어도 30분·1km 이내 예보 재조회/재작성을 막는 기준값으로 쓴다(PRF1215A01).
    public static func latestForecastWatermark(
        in existing: [WeatherContext]
    ) -> (fetchedAt: Date, point: GeoPoint)? {
        var best: (fetchedAt: Date, point: GeoPoint)?
        for value in existing where value.isForecast == true && value.placeID == nil {
            guard let fetchedAt = value.fetchedAt, let point = value.point else { continue }
            if best == nil || fetchedAt > best!.fetchedAt {
                best = (fetchedAt, point)
            }
        }
        return best
    }

    /// `coalesced` 뒤에도 새로 생긴 장소 없는 예보(`isForecast == true && placeID == nil`) 줄이 있으면
    /// ① 같은 시의 빠진 예보 id, ② 그래도 남으면 같은 종류의 빠진 예보 id 풀에서 이어받아 제자리 갱신되게 한다(PRF1215A01).
    /// 관측값(`isForecast != true`)과 장소 지정 행의 id는 건드리지 않는다.
    public static func keepingForecastIDs(
        _ result: [WeatherContext],
        of existing: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent
    ) -> [WeatherContext] {
        let usedIDs = Set(result.map(\.id))
        let existingIDs = Set(existing.map(\.id))
        let droppedForecasts = existing
            .filter { $0.isForecast == true && $0.placeID == nil && !usedIDs.contains($0.id) }
            .sorted { $0.observedAt < $1.observedAt }
        guard !droppedForecasts.isEmpty else { return result }

        var sameHourPool: [Date: [UUID]] = [:]
        for value in droppedForecasts {
            sameHourPool[hourBucket(for: value.observedAt, calendar: calendar), default: []].append(value.id)
        }
        var consumed = Set<UUID>()
        let afterSameHour = result.map { value -> WeatherContext in
            guard value.isForecast == true, value.placeID == nil,
                  !existingIDs.contains(value.id) else { return value }
            let bucket = hourBucket(for: value.observedAt, calendar: calendar)
            guard sameHourPool[bucket]?.isEmpty == false,
                  let id = sameHourPool[bucket]?.removeFirst() else { return value }
            consumed.insert(id)
            var copy = value
            copy.id = id
            return copy
        }
        let leftoverIDs = droppedForecasts.map(\.id).filter { !consumed.contains($0) }
        guard !leftoverIDs.isEmpty else { return afterSameHour }
        var cursor = 0
        return afterSameHour.map { value in
            guard value.isForecast == true, value.placeID == nil,
                  !existingIDs.contains(value.id),
                  cursor < leftoverIDs.count else { return value }
            var copy = value
            copy.id = leftoverIDs[cursor]
            cursor += 1
            return copy
        }
    }

    /// 새 id로 들어온 줄이, 같은 시에 있다가 빠진 예전 줄의 id를 이어받게 한다.
    public static func keepingIDs(
        _ result: [WeatherContext],
        of existing: [WeatherContext],
        calendar: Calendar = .autoupdatingCurrent
    ) -> [WeatherContext] {
        let resultIDs = Set(result.map(\.id)), existingIDs = Set(existing.map(\.id))
        var free: [Date: [UUID]] = [:]
        for value in existing where !resultIDs.contains(value.id) {
            free[hourBucket(for: value.observedAt, calendar: calendar), default: []].append(value.id)
        }
        guard !free.isEmpty else { return result }
        return result.map { value in
            let bucket = hourBucket(for: value.observedAt, calendar: calendar)
            guard !existingIDs.contains(value.id), free[bucket]?.isEmpty == false, let id = free[bucket]?.removeFirst() else { return value }
            var kept = value
            kept.id = id
            return kept
        }
    }

    public static func span(
        for context: WeatherContext,
        defaultDuration: TimeInterval = 15 * 60
    ) -> TimeSpan {
        let fallbackEnd = context.observedAt.addingTimeInterval(defaultDuration)
        return TimeSpan(
            start: context.observedAt,
            end: max(
                context.observedAt.addingTimeInterval(1),
                context.validUntil ?? fallbackEnd
            )
        )
    }

    public static func coalesced(
        _ contexts: [WeatherContext],
        defaultDuration: TimeInterval = 15 * 60
    ) -> [WeatherContext] {
        var seen = Set<UUID>()
        // Open-Meteo's free tier forbids commercial use, so its rows are
        // retired on load and raw replay. The raw envelopes stay untouched.
        let ordered = contexts
            .filter { !$0.isFromRetiredProvider && seen.insert($0.id).inserted }
            .sorted { $0.observedAt < $1.observedAt }
        var result: [WeatherContext] = []
        result.reserveCapacity(ordered.count)
        // 표시 지역은 언어 설정을 읽어 정하므로 한 번만 읽고, 시각은 예보마다 한 번만 시 단위로 자른다(PRF1202A01).
        let region = AppRegion.current
        let calendar = Calendar.autoupdatingCurrent
        // 장소 없는 예보가 든 자리. 한 시에 하나뿐이다.
        var forecastIndexByHour: [Date: Int] = [:]

        for original in ordered {
            var current = original
            let forecastHour = current.isForecast == true && current.placeID == nil
                ? hourBucket(for: current.observedAt, calendar: calendar) : nil
            if current.airQuality?.isFromRetiredProvider == true { current.airQuality = nil }
            current.validUntil = span(
                for: current,
                defaultDuration: defaultDuration
            ).end
            if let forecastHour, let index = forecastIndexByHour[forecastHour] {
                if (current.fetchedAt ?? .distantPast)
                    >= (result[index].fetchedAt ?? .distantPast) {
                    result[index] = current
                }
                continue
            }
            guard let lastIndex = result.indices.last else {
                result.append(current)
                if let forecastHour { forecastIndexByHour[forecastHour] = 0 }
                continue
            }

            let last = result[lastIndex]
            let lastSpan = span(for: last, defaultDuration: defaultDuration)
            if signature(last, region: region) == signature(current, region: region) {
                result[lastIndex].validUntil = max(
                    lastSpan.end,
                    span(for: current, defaultDuration: defaultDuration).end
                )
                // Keep the most recent detail values while preserving one
                // continuous block for the same displayed weather.
                result[lastIndex].airQuality = current.airQuality
                result[lastIndex].point = current.point ?? result[lastIndex].point
                if last.isForecast == true, last.placeID == nil, current.placeID != nil {
                    forecastIndexByHour[hourBucket(for: last.observedAt, calendar: calendar)] = nil
                }
                result[lastIndex].placeID = current.placeID ?? result[lastIndex].placeID
                result[lastIndex].placeName = current.placeName ?? result[lastIndex].placeName
                if let fetchedAt = current.fetchedAt,
                   fetchedAt > (result[lastIndex].fetchedAt ?? .distantPast) {
                    result[lastIndex].fetchedAt = fetchedAt
                    result[lastIndex].isStale = current.isStale
                }
            } else {
                result[lastIndex].validUntil = current.observedAt
                if let forecastHour { forecastIndexByHour[forecastHour] = result.count }
                result.append(current)
            }
        }
        return result
    }

    /// Returns only the points where the displayed weather changes. The raw
    /// archive keeps those transition points; the full timeline is rebuilt by
    /// carrying each value forward until the next point.
    public static func changedRawContexts(
        _ incoming: [WeatherContext],
        relativeTo existing: [WeatherContext]
    ) -> [WeatherContext] {
        var timeline = existing
        var changes: [WeatherContext] = []
        for context in incoming.sorted(by: {
            if $0.observedAt != $1.observedAt {
                return $0.observedAt < $1.observedAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }) {
            // 받은 줄마다 전체 날씨를 걸러 새 배열을 만들지 않고 한 번 훑는다(PRF1211A01).
            var previous: WeatherContext?
            for candidate in timeline where candidate.observedAt <= context.observedAt && sameRawStream(candidate, context) {
                guard let current = previous else { previous = candidate; continue }
                if current.observedAt != candidate.observedAt
                    ? current.observedAt < candidate.observedAt
                    : current.id.uuidString < candidate.id.uuidString { previous = candidate }
            }
            guard let previous else {
                changes.append(context)
                timeline.append(context)
                continue
            }
            if rawDisplaySignature(previous) != rawDisplaySignature(context) {
                changes.append(context)
            }
            timeline.append(context)
        }
        return changes
    }

    private static func signature(_ context: WeatherContext, region: AppRegion) -> Signature {
        Signature(
            condition: context.condition,
            symbolName: context.symbolName,
            temperature: region.temperature(celsius: context.temperatureCelsius),
            // Merge by what the timeline shows.  Raw PM values, provider and
            // fallback state belong to the detail view and must not split a
            // visually identical weather run.
            airGrade: context.airQuality?.overallGrade,
            location: LocationSignature(context)
        )
    }

    private struct RawDisplaySignature: Equatable {
        public let symbolName: String
        public let temperature: Int
        public let airGrade: AirQualityGrade?
        public let location: LocationSignature?
    }

    private static func sameRawStream(
        _ lhs: WeatherContext,
        _ rhs: WeatherContext
    ) -> Bool {
        guard (lhs.isForecast == true) == (rhs.isForecast == true) else {
            return false
        }
        guard lhs.placeID == rhs.placeID else { return false }
        if lhs.isForecast == true, lhs.placeID == nil { return true }
        guard lhs.placeID == nil else { return true }
        return LocationSignature(lhs) == LocationSignature(rhs)
    }

    private static func rawDisplaySignature(
        _ context: WeatherContext
    ) -> RawDisplaySignature {
        RawDisplaySignature(
            symbolName: context.symbolName,
            temperature: AppRegion.current.temperature(celsius: context.temperatureCelsius),
            airGrade: context.airQuality?.overallGrade,
            location: context.isForecast == true && context.placeID == nil
                ? nil
                : LocationSignature(context)
        )
    }

    private static func deduplicated(
        _ contexts: [WeatherContext],
        calendar: Calendar
    ) -> [WeatherContext] {
        var result: [WeatherContext] = []
        for context in contexts.sorted(by: { $0.observedAt < $1.observedAt }) {
            let bucket = hourBucket(for: context.observedAt, calendar: calendar)
            if let index = result.lastIndex(where: {
                matches($0, context)
                    && hourBucket(for: $0.observedAt, calendar: calendar)
                        == bucket
            }) {
                let previous = result[index]
                let previousFetchedAt = previous.fetchedAt ?? .distantPast
                let fetchedAt = context.fetchedAt ?? .distantPast
                if fetchedAt >= previousFetchedAt {
                    result[index] = context
                }
            } else {
                result.append(context)
            }
        }
        return result
    }

    private static func matches(
        _ lhs: WeatherContext,
        _ rhs: WeatherContext
    ) -> Bool {
        if lhs.isForecast == true, rhs.isForecast == true,
           lhs.placeID == nil, rhs.placeID == nil {
            return true
        }
        guard lhs.placeID == rhs.placeID else { return false }
        switch (lhs.point, rhs.point) {
        case let (lhsPoint?, rhsPoint?):
            return distanceMeters(lhsPoint, rhsPoint) <= 100
        case (nil, nil):
            return true
        default:
            return false
        }
    }
}
