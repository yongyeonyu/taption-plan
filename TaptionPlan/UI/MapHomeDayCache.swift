import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

struct MapHomeCachedTemporaryLocation: Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let stationName: String
    let latitude: Double
    let longitude: Double
    let reason: String
}

struct MapHomeDayCacheReadingsFingerprint: Codable, Equatable, Sendable {
    let count: Int
    let firstID: UUID?
    let lastID: UUID?
    let firstTimestamp: Date?
    let lastTimestamp: Date?

    init(readings: [SensorReading]) {
        count = readings.count
        firstID = readings.first?.id
        lastID = readings.last?.id
        firstTimestamp = readings.first?.timestamp
        lastTimestamp = readings.last?.timestamp
    }
}

/// 하루 지도 캐시(파생 경로·주석·임시 위치·중심/줌)의 메모리 보관소.
/// 원본에서 다시 계산할 수 있고 Apple 지도 타일은 담지 않으므로 디스크에 저장하지 않는다.
/// 최대 14일까지만 두고 오래 안 쓴 날부터 내보내며, 메모리 경고와 데이터 삭제 때 모두 비운다.
@MainActor
enum MapHomeDayCacheMemory {
    private struct Key: Hashable {
        let day: TaptionPlanDayKey
        let algorithmKey: String
        let styleKey: String
    }

    private struct Entry {
        let generation: UInt64
        let payload: MapHomeDayCachePayload
    }

    private static var cache = TaptionBoundedCache<Key, Entry>(capacity: 14)

    static func payload(
        day: TaptionPlanDayKey, algorithmKey: String, styleKey: String, generation: UInt64
    ) -> MapHomeDayCachePayload? {
        let key = Key(day: day, algorithmKey: algorithmKey, styleKey: styleKey)
        guard let entry = cache.value(for: key) else { return nil }
        guard entry.generation == generation else {
            cache.removeValue(for: key)
            return nil
        }
        return entry.payload
    }

    static func store(
        _ payload: MapHomeDayCachePayload,
        day: TaptionPlanDayKey, algorithmKey: String, styleKey: String, generation: UInt64
    ) {
        cache.insert(
            Entry(generation: generation, payload: payload),
            for: Key(day: day, algorithmKey: algorithmKey, styleKey: styleKey)
        )
    }

    static func removeAll() {
        cache.removeAll()
    }
}

/// 메모리 경고·데이터 삭제 때 앱 모델이 하루 지도 캐시를 비운다.
enum MapHomeDayCacheEviction {
    @MainActor static func removeAll() {
        MapHomeDayCacheMemory.removeAll()
    }
}

struct MapHomeDayCachePayload: Sendable {
    let sourceUpdatedAt: Date?
    let rawRevision: UInt64
    let sourceFingerprint: String?
    let readingsFingerprint: MapHomeDayCacheReadingsFingerprint?
    let centerLatitude: Double
    let centerLongitude: Double
    let latitudeDelta: Double
    let longitudeDelta: Double
    let timeline: [MapHomeTimelineRouteOverlay]
    let expected: [MapHomeExpectedRouteOverlay]
    let subway: [MapHomeSubwayRouteOverlay]
    let subwayMinute: Int?
    let temporaryLocations: [MapHomeCachedTemporaryLocation]?

    // 메모리 전용 캐시다. 유효한 원본 배열과 미리 계산한 경로 서명을 그대로 공유한다.
    static func validPath(_ points: [CLLocationCoordinate2D]) -> Bool {
        points.count >= 2 && points.allSatisfy { CLLocationCoordinate2DIsValid($0) }
    }

    static func validTimeline(_ route: MapHomeTimelineRouteOverlay) -> Bool {
        route.coordinates.count == route.coordinateTimestamps.count
            && validPath(route.coordinates)
            && route.coordinateTimestamps.allSatisfy(RouteTimelineTimestamp.isValid)
    }
}

struct MapHomeRouteDocumentRefresh: Equatable, Sendable {
    let preparesReadings: Bool
}

/// Keeps source mutations out of the interactive render loop. Any number of
/// sensor or timeline callbacks collapse into one document refresh on commit.
final class MapHomeRouteDocumentProjectionGate {
    private var needsRefresh = false
    private var needsReadingPreparation = false

    func deferRefresh(preparingReadings: Bool) {
        needsRefresh = true
        needsReadingPreparation = needsReadingPreparation || preparingReadings
    }

    func consumeDeferredRefresh() -> MapHomeRouteDocumentRefresh? {
        guard needsRefresh || needsReadingPreparation else { return nil }
        let refresh = MapHomeRouteDocumentRefresh(
            preparesReadings: needsReadingPreparation
        )
        needsRefresh = false
        needsReadingPreparation = false
        return refresh
    }

    func reset() {
        needsRefresh = false
        needsReadingPreparation = false
    }
}
