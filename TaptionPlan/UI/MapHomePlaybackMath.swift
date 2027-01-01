import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

enum MapHomeRouteOverlayCutoffPolicy {
    static func cutoff(
        selectedDayEnd: Date,
        timelineDate: Date,
        isPlaybackRunning: Bool,
        interactiveProjectionCutoff: Date? = nil
    ) -> Date {
        let candidate = isPlaybackRunning
            ? timelineDate
            : interactiveProjectionCutoff ?? timelineDate
        return min(selectedDayEnd, candidate)
    }
}

enum MapHomePlaybackCameraPolicy {
    static func allowsAutomaticFit(
        isPlaybackRunning: Bool,
        hasUserAdjustedMap: Bool
    ) -> Bool {
        !isPlaybackRunning && !hasUserAdjustedMap
    }

    static func allowsInitialFocus(isPlaybackRunning: Bool) -> Bool {
        !isPlaybackRunning
    }
}

enum MapHomePlaybackCenterPolicy {
    static func shouldCenter(
        previousCoordinate: CLLocationCoordinate2D?,
        previousTargetPoint: CGPoint?,
        coordinate: CLLocationCoordinate2D,
        targetPoint: CGPoint,
        hasPendingViewportCommand: Bool = false
    ) -> Bool {
        guard !hasPendingViewportCommand else { return false }
        guard let previousCoordinate, let previousTargetPoint else {
            return true
        }
        return abs(previousCoordinate.latitude - coordinate.latitude) > 0.000_001
            || abs(previousCoordinate.longitude - coordinate.longitude) > 0.000_001
            || hypot(
                previousTargetPoint.x - targetPoint.x,
                previousTargetPoint.y - targetPoint.y
            ) > 0.5
    }
}

enum MapHomeExpectedRoutePlaybackMath {
    static func progress(
        at date: Date,
        departureDate: Date,
        arrivalDate: Date
    ) -> Double? {
        guard departureDate <= date,
              date <= arrivalDate,
              arrivalDate > departureDate else { return nil }
        return min(
            max(date.timeIntervalSince(departureDate) / arrivalDate.timeIntervalSince(departureDate), 0),
            1
        )
    }

    static func coordinate(
        at date: Date,
        departureDate: Date,
        arrivalDate: Date,
        coordinates: [CLLocationCoordinate2D],
        segmentLengths: [Double]? = nil
    ) -> CLLocationCoordinate2D? {
        guard coordinates.count >= 2,
              departureDate <= date,
              date <= arrivalDate,
              arrivalDate > departureDate else { return nil }

        guard let fraction = progress(
            at: date,
            departureDate: departureDate,
            arrivalDate: arrivalDate
        ) else { return nil }
        return coordinate(
            atProgress: fraction,
            coordinates: coordinates,
            segmentLengths: segmentLengths
        )
    }

    static func segmentLengths(
        for coordinates: [CLLocationCoordinate2D]
    ) -> [Double] {
        zip(coordinates, coordinates.dropFirst()).map {
            CLLocation(latitude: $0.0.latitude, longitude: $0.0.longitude)
                .distance(from: CLLocation(latitude: $0.1.latitude, longitude: $0.1.longitude))
        }
    }

    static func coordinate(
        atProgress progress: Double,
        coordinates: [CLLocationCoordinate2D],
        segmentLengths cachedLengths: [Double]? = nil
    ) -> CLLocationCoordinate2D? {
        guard coordinates.count >= 2 else { return coordinates.first }
        let lengths = cachedLengths?.count == coordinates.count - 1
            ? cachedLengths!
            : segmentLengths(for: coordinates)
        let total = lengths.reduce(0, +)
        guard total > 0 else { return coordinates.first }
        let target = total * min(max(progress, 0), 1)
        var traversed = 0.0
        for (index, length) in lengths.enumerated() {
            guard length > 0 else { continue }
            if traversed + length >= target {
                return interpolateSegment(coordinates[index], coordinates[index + 1],
                                          fraction: (target - traversed) / length)
            }
            traversed += length
        }
        return coordinates.last
    }

    static func interpolateSegment(
        _ start: CLLocationCoordinate2D, _ end: CLLocationCoordinate2D, fraction: Double
    ) -> CLLocationCoordinate2D {
        let ratio = min(max(fraction, 0), 1)
        return CLLocationCoordinate2D(
            latitude: start.latitude + (end.latitude - start.latitude) * ratio,
            longitude: RouteTimelineLongitude.interpolate(from: start.longitude, to: end.longitude, fraction: ratio)
        )
    }
}

enum MapHomeRouteTimelinePlaybackMath {
    static func coordinate(
        at date: Date,
        in segments: [RouteTimelineSegment]
    ) -> GeoPoint? {
        guard let segment = segment(at: date, in: segments) else { return nil }
        let progress = progress(at: date, in: segment)
        return interpolate(segment.coordinates, progress: progress)
    }

    static func progress(
        at date: Date,
        in segments: [RouteTimelineSegment]
    ) -> Double? {
        guard let segment = segment(at: date, in: segments) else { return nil }
        return progress(at: date, in: segment)
    }

    private static func segment(
        at date: Date,
        in segments: [RouteTimelineSegment]
    ) -> RouteTimelineSegment? {
        let usable = segments.filter {
            $0.end > $0.start && $0.coordinates.count >= 2
        }
        guard let first = usable.first, let last = usable.last else { return nil }
        if date < first.start { return first }
        if date > last.end { return last }
        return usable.first { $0.start <= date && date <= $0.end }
    }

    private static func progress(
        at date: Date,
        in segment: RouteTimelineSegment
    ) -> Double {
        min(
            max(date.timeIntervalSince(segment.start) / segment.end.timeIntervalSince(segment.start), 0),
            1
        )
    }

    private static func interpolate(
        _ points: [GeoPoint],
        progress: Double
    ) -> GeoPoint? {
        guard let first = points.first else { return nil }
        guard points.count > 1 else { return first }
        let lengths = zip(points, points.dropFirst()).map { distance($0.0, $0.1) }
        let total = lengths.reduce(0, +)
        guard total > 0 else { return first }
        let target = total * min(max(progress, 0), 1)
        var traversed = 0.0
        for (index, length) in lengths.enumerated() where length > 0 {
            if traversed + length >= target {
                let next = points[index + 1]
                let ratio = min(max((target - traversed) / length, 0), 1)
                return GeoPoint(
                    latitude: blend(first: points[index].latitude, second: next.latitude, ratio: ratio),
                    longitude: RouteTimelineLongitude.interpolate(
                        from: points[index].longitude,
                        to: next.longitude,
                        fraction: ratio
                    ),
                    altitude: blend(first: points[index].altitude, second: next.altitude, ratio: ratio),
                    horizontalAccuracy: blend(first: points[index].horizontalAccuracy, second: next.horizontalAccuracy, ratio: ratio),
                    verticalAccuracy: blend(first: points[index].verticalAccuracy, second: next.verticalAccuracy, ratio: ratio)
                )
            }
            traversed += length
        }
        return points.last
    }

    private static func blend(first: Double, second: Double, ratio: Double) -> Double {
        guard first.isFinite, second.isFinite else {
            return first.isFinite ? first : second
        }
        return first + (second - first) * ratio
    }

    private static func distance(_ first: GeoPoint, _ second: GeoPoint) -> Double {
        CLLocation(latitude: first.latitude, longitude: first.longitude)
            .distance(from: CLLocation(latitude: second.latitude, longitude: second.longitude))
    }
}

/// 열차 안에서는 iPhone 움직임이 자동차로만 나온다. 구간 확정 전이나 확정 구간이 끝난 뒤의 새 점을
/// 자동차로 보이지 않게 지하철 Wi-Fi·철도 일치·직전 대중교통 구간을 먼저 본다(TRN1105A01). 파생 표시이며 원본은 그대로다.
enum MapHomeLiveTransitPolicy {
    static let maximumReadingAge: TimeInterval = 3 * 60
    static let continuationWindow: TimeInterval = 10 * 60

    static func mode(at date: Date, travel: [TravelSegment], readings: [SensorReading]) -> TravelMode? {
        let containing = travel.filter { $0.span.contains(date) }
        guard !containing.contains(where: \.isConfirmed) else { return nil }
        let earliest = date.addingTimeInterval(-maximumReadingAge)
        let recent = readings.filter { $0.motion.isMovement && $0.timestamp >= earliest && $0.timestamp <= date }
        guard let latest = recent.max(by: { $0.timestamp < $1.timestamp }), latest.motion == .automotive else { return nil }
        if latest.matchesRailRoute || SubwayWiFiSSID.hasContinuousEvidence(streak: latest.subwayWiFiObservationStreak) {
            return .subway
        }
        guard containing.isEmpty else { return nil }
        let earlier = travel
            .filter { $0.span.end <= date && date.timeIntervalSince($0.span.end) <= continuationWindow }
            .max { $0.span.end < $1.span.end }
        guard let earlier, [.subway, .train, .bus].contains(earlier.mode) else { return nil }
        let leftVehicle = readings.contains {
            $0.timestamp >= earlier.span.end && $0.timestamp <= date
                && [.walking, .running, .cycling].contains($0.motion)
        }
        return leftVehicle ? nil : earlier.mode
    }
}
