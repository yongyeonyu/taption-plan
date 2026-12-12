import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 위치가 끊긴 시간을 "관측 안 된 체류"로 보고, 식사 시간대면 낮은 신뢰도 식사 후보를 만든다(ALG1102A01).
///
/// iOS가 위치 수집을 멈춘 동안에는 어디에 있었는지 모른다. 그래서 장소를 지어내지 않고,
/// 자리를 뜬 걷기와 돌아온 걷기가 끊긴 시간을 감쌀 때만 후보로 둔다.
/// 후보는 확인 전까지 업무를 잘라 내지 않는다(`RestaurantMealActualEngine.carvingMeals`).
public enum UnobservedStayEngine: Sendable {
    public struct Stay: Equatable, Sendable {
        public var span: TimeSpan
        public var displacementMeters: Double
        public var leftOnFoot: Bool
        public var returnedOnFoot: Bool

        public init(
            span: TimeSpan,
            displacementMeters: Double,
            leftOnFoot: Bool,
            returnedOnFoot: Bool
        ) {
            self.span = span
            self.displacementMeters = displacementMeters
            self.leftOnFoot = leftOnFoot
            self.returnedOnFoot = returnedOnFoot
        }
    }

    public static let modelVersion = AutomaticModelVersion.mealCandidate
    public static let minimumDuration: TimeInterval = 20 * 60
    /// 이보다 멀리 옮겨 갔으면 체류가 아니라 빠진 이동이다.
    public static let maximumDisplacementMeters = 1_500.0
    /// 끊김 앞뒤로 이 안에서 걸었어야 자리를 뜬 것으로 본다.
    public static let footEvidenceWindow: TimeInterval = 15 * 60
    private static let returnedRadiusMeters = 200.0
    private static let maximumAccuracyMeters = 150.0
    private static let minimumMealOverlap: TimeInterval = 15 * 60
    /// 아침은 뺀다. 집에서 위치가 끊긴 시간과 구분할 근거가 약하다.
    private static let mealHours: [ClosedRange<Double>] = [11...14.5, 17.5...20.5]

    /// 위치 표본 사이가 길게 빈 곳. 그사이 걸은 시간은 빼고 가장 긴 머문 조각을 고른다.
    public static func stays(readings: [SensorReading], footSpans: [TimeSpan], inside: TimeSpan) -> [Stay] {
        let located = readings
            .filter { reading in
                guard RouteTimelineTimestamp.isValid(reading.timestamp), inside.contains(reading.timestamp),
                      reading.gpsAvailable, let point = reading.point else { return false }
                return (0...maximumAccuracyMeters).contains(point.horizontalAccuracy)
            }
            .sorted { $0.timestamp < $1.timestamp }
        return zip(located, located.dropFirst()).compactMap { before, after in
            guard let from = before.point, let to = after.point else { return nil }
            let silence = TimeSpan(start: before.timestamp, end: after.timestamp)
            guard silence.duration >= minimumDuration else { return nil }
            let displacement = PlanarDistance.meters(from, to)
            guard displacement <= maximumDisplacementMeters else { return nil }
            guard let still = longestPiece(of: silence, removing: footSpans), still.duration >= minimumDuration else { return nil }
            let window = footEvidenceWindow
            return Stay(
                span: still,
                displacementMeters: displacement,
                leftOnFoot: footSpans.contains { $0.end > still.start.addingTimeInterval(-window) && $0.start <= still.start },
                returnedOnFoot: footSpans.contains { $0.start < still.end.addingTimeInterval(window) && $0.end >= still.end }
            )
        }
    }

    /// 식사 시간대에 걸어 나갔다 돌아온 끊김만 후보가 된다. 이미 식사·수면·사용자 기록이 있으면 만들지 않는다.
    public static func mealCandidates(
        readings: [SensorReading],
        footSpans: [TimeSpan],
        actuals: [ActualRecord],
        activityCorrections: [UUID: ActivityCorrection] = [:],
        busySpans: [TimeSpan] = [],
        inside: TimeSpan,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [ActualRecord] {
        // 끼니마다 가장 긴 끊김 하나만 후보다. 점심 뒤 자리에 앉아 끊긴 시간까지 식사로 세지 않는다.
        let eligible = stays(readings: readings, footSpans: footSpans, inside: inside).filter { stay in
            stay.leftOnFoot && stay.returnedOnFoot
                && mealOverlap(stay.span, calendar: calendar) >= minimumMealOverlap
                // 회의 중에 가만히 있던 시간을 식사로 고르지 않는다.
                && busySpans.map { stay.span.intersection(with: $0)?.duration ?? 0 }.reduce(0, +) < stay.span.duration / 2
        }
        let longestPerMeal = Dictionary(grouping: eligible) { mealIndex($0.span, calendar: calendar) }
            .values.compactMap { $0.max { $0.span.duration < $1.span.duration } }
            .sorted { $0.span.start < $1.span.start }
        return longestPerMeal.compactMap { stay in
            let isOccupied = actuals.contains { actual in
                guard actual.span(asOf: inside.end).intersection(with: stay.span) != nil else { return false }
                if ActualRecord.userOwned(actual, activityCorrections: activityCorrections) { return true }
                return actual.categoryID == "sleep"
                    || (actual.categoryID == "eating" && !AutomaticModelVersion.matches(actual.modelVersion, modelVersion))
            }
            guard !isOccupied else { return nil }
            var evidence = ["관측 안 된 체류 \(Int(stay.span.duration / 60))분", "식사 시간대", "자리를 뜨기 전 걷기", "돌아온 뒤 걷기"]
            if stay.displacementMeters <= returnedRadiusMeters { evidence.append("같은 자리로 돌아옴") }
            return ActualRecord(
                id: stableUUID("meal-candidate|\(Int(stay.span.start.timeIntervalSinceReferenceDate))"),
                planID: nil,
                title: "식사 후보",
                categoryID: "eating",
                startedAt: stay.span.start,
                endedAt: stay.span.end,
                source: .location,
                confidence: .low,
                createdAt: stay.span.start,
                behavior: "meal",
                evidence: evidence,
                modelVersion: modelVersion
            )
        }
    }

    private static func mealOverlap(_ span: TimeSpan, calendar: Calendar) -> TimeInterval {
        mealSpans(of: span, calendar: calendar).map { span.intersection(with: $0)?.duration ?? 0 }.reduce(0, +)
    }

    private static func mealIndex(_ span: TimeSpan, calendar: Calendar) -> Int {
        let overlaps = mealSpans(of: span, calendar: calendar).map { span.intersection(with: $0)?.duration ?? 0 }
        return overlaps.indices.max { overlaps[$0] < overlaps[$1] } ?? 0
    }

    static func mealSpans(of span: TimeSpan, calendar: Calendar) -> [TimeSpan] {
        let day = calendar.startOfDay(for: span.start)
        // 자정+시간 대신 그날 벽시계 시각. 서머타임 바뀌는 날 한 시간 밀리지 않게 한다. (DBG1212A02)
        func wallClock(_ hours: Double) -> Date {
            let minutes = Int((hours * 60).rounded())
            return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
                ?? day.addingTimeInterval(hours * 3_600)
        }
        return mealHours.map { hours in
            TimeSpan(start: wallClock(hours.lowerBound), end: wallClock(hours.upperBound))
        }
    }

    private static func longestPiece(of span: TimeSpan, removing spans: [TimeSpan]) -> TimeSpan? {
        var pieces = [span]
        for removed in spans {
            pieces = pieces.flatMap { piece -> [TimeSpan] in
                guard piece.intersection(with: removed) != nil else { return [piece] }
                var kept: [TimeSpan] = []
                if removed.start > piece.start { kept.append(TimeSpan(start: piece.start, end: removed.start)) }
                if removed.end < piece.end { kept.append(TimeSpan(start: removed.end, end: piece.end)) }
                return kept
            }
        }
        return pieces.max { $0.duration < $1.duration }
    }


    private static func stableUUID(_ key: String) -> UUID {
        StableRecordID.indexMixedFNV(key)
    }
}
