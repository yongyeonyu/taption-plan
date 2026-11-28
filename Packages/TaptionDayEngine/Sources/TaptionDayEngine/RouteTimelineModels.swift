import Foundation
import CryptoKit
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules


/// The eight categories used by the map and the automatic timeline.  This
/// palette is a data contract; UI layers can turn the hex value into a Color.
public enum RouteTimelineCategory: String, CaseIterable, Hashable, Sendable {
    case activity
    case work
    case study
    case hobby
    case sleep
    case movement
    case exercise
    case unconfirmed

    public static let ordered: [Self] = [
        .activity, .work, .study, .hobby,
        .sleep, .movement, .exercise, .unconfirmed,
    ]

    public var colorHex: String {
        switch self {
        case .activity: "#29A383"
        case .work: "#2563EB"
        case .study: "#00A2C7"
        case .hobby: "#8B5CF6"
        case .sleep: "#5B5BD6"
        case .movement: "#F76B15"
        case .exercise: "#DC2626"
        case .unconfirmed: "#94A3B8"
        }
    }

    public static func resolve(_ rawValue: String) -> Self {
        Self(rawValue: rawValue) ?? .activity
    }
}

public struct RouteTimelineSample: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let point: GeoPoint
    public let category: RouteTimelineCategory

    public init(
        id: UUID,
        timestamp: Date,
        point: GeoPoint,
        category: RouteTimelineCategory
    ) {
        self.id = id
        self.timestamp = timestamp
        self.point = point
        self.category = category
    }
}

public struct RouteTimelineSegment: Identifiable, Hashable, Sendable {
    public let id: String
    public let start: Date
    public let end: Date
    public let category: RouteTimelineCategory
    public let colorHex: String
    public let opacity: Double
    public let coordinates: [GeoPoint]
    /// Display-only speed derived from the observed endpoints and timestamps.
    /// It is nil when an interval has no measurable movement.
    public let speedMetersPerSecond: Double?
    public let confirmedSubwayTravelID: UUID?
    public let coordinateTimestamps: [Date]

    public init(
        id: String, start: Date, end: Date, category: RouteTimelineCategory,
        colorHex: String, opacity: Double, coordinates: [GeoPoint],
        speedMetersPerSecond: Double?, confirmedSubwayTravelID: UUID?,
        coordinateTimestamps: [Date] = []
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.category = category
        self.colorHex = colorHex
        self.opacity = opacity
        self.coordinates = coordinates
        self.speedMetersPerSecond = speedMetersPerSecond
        self.confirmedSubwayTravelID = confirmedSubwayTravelID
        self.coordinateTimestamps = coordinateTimestamps
    }
}

public struct RouteTimelineProjection: Hashable, Sendable {
    public let selectedDate: Date
    public let cutoff: Date
    public let selectedCategory: RouteTimelineCategory?
    public let samples: [RouteTimelineSample]
    public let segments: [RouteTimelineSegment]
    public let coordinateAtCutoff: GeoPoint?

    public init(
        selectedDate: Date,
        cutoff: Date,
        selectedCategory: RouteTimelineCategory?,
        samples: [RouteTimelineSample],
        segments: [RouteTimelineSegment],
        coordinateAtCutoff: GeoPoint?
    ) {
        self.selectedDate = selectedDate
        self.cutoff = cutoff
        self.selectedCategory = selectedCategory
        self.samples = samples
        self.segments = segments
        self.coordinateAtCutoff = coordinateAtCutoff
    }
}

public enum MapHomeWBSRoutePhase: String, Hashable, Sendable {
    case actual
    case forecast
}

public struct MapHomeSleepLocationAnchor: Hashable, Sendable {
    public let span: TimeSpan
    public let point: GeoPoint

    public init(
        span: TimeSpan,
        point: GeoPoint
    ) {
        self.span = span
        self.point = point
    }
}

public enum MapHomeSleepLocationPolicy: Sendable {
    public static func spans(
        actuals: [ActualRecord],
        confirmedSleepSpans: [TimeSpan] = [],
        sleepSessions: [SleepSession] = [],
        in day: TimeSpan,
        through date: Date? = nil
    ) -> [TimeSpan] {
        let upperBound = min(day.end, date ?? day.end)
        guard upperBound > day.start else { return [] }

        let actualSpans = actuals.compactMap { actual -> TimeSpan? in
            let end = min(actual.endedAt ?? upperBound, upperBound)
            guard end > actual.startedAt,
                  let visible = TimeSpan(start: actual.startedAt, end: end)
                    .intersection(with: day),
                  AutomaticRecordTimelineEngine.isSleep(actual) else { return nil }
            return visible
        }
        let sessionSpans = sleepSessions.compactMap { session -> TimeSpan? in
            guard session.asleepDuration > 0 else { return nil }
            return session.span.intersection(with: day)
        }
        let confirmedSpans = confirmedSleepSpans.compactMap { span -> TimeSpan? in
            guard span.duration > 0 else { return nil }
            return span.intersection(with: day)
        }
        return ActualIntervalMergeEngine.union(
            actualSpans + confirmedSpans + sessionSpans,
            mergeGap: 0
        )
    }

    public static func anchors(
        for spans: [TimeSpan],
        readings: [SensorReading]
    ) -> [MapHomeSleepLocationAnchor] {
        let ordered = readings
            .compactMap { reading -> (Date, GeoPoint)? in
                guard RouteTimelineTimestamp.isValid(reading.timestamp),
                      let point = reading.point, isValid(point) else {
                    return nil
                }
                return (reading.timestamp, point)
            }
            .sorted { $0.0 < $1.0 }
        return spans.compactMap { span in
            let point = ordered.last { $0.0 <= span.start }?.1
                ?? ordered.first { $0.0 >= span.start && $0.0 < span.end }?.1
                ?? ordered.first?.1
            guard let point else { return nil }
            return MapHomeSleepLocationAnchor(span: span, point: point)
        }
    }

    public static func contains(
        _ date: Date,
        in anchors: [MapHomeSleepLocationAnchor]
    ) -> MapHomeSleepLocationAnchor? {
        anchors.first { $0.span.start <= date && date < $0.span.end }
    }

    private static func isValid(_ point: GeoPoint) -> Bool {
        point.latitude.isFinite
            && point.longitude.isFinite
            && (-90...90).contains(point.latitude)
            && (-180...180).contains(point.longitude)
    }
}
