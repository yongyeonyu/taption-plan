import CoreLocation
import MapKit
import Observation
import OSLog
import SwiftUI
import UIKit
import TaptionPlanCore

// 배열을 보유한 상태에서만 저장소를 비교한다. 중간 원소 수정도 Swift COW로 구분된다.
private struct MapReadingIndex {
    private var source: [SensorReading] = []
    private var offsets: [Int] = []
    private var ordered = true

    mutating func update(_ values: [SensorReading], locations: Bool) {
        if source.count == values.count && source.withUnsafeBufferPointer({ old in
            values.withUnsafeBufferPointer { old.baseAddress == $0.baseAddress }
        }) { return }
        source = values
        offsets = values.indices.filter {
            values[$0].timestamp.timeIntervalSinceReferenceDate.isFinite &&
                (locations ? values[$0].point != nil : values[$0].motion.isMovement)
        }
        ordered = zip(offsets, offsets.dropFirst()).allSatisfy {
            values[$0.0].timestamp <= values[$0.1].timestamp
        }
        if !ordered { offsets.sort { values[$0].timestamp < values[$1].timestamp } }
    }

    private func boundary(_ date: Date, inclusive: Bool) -> Int {
        var low = 0, high = offsets.count
        while low < high {
            let mid = (low + high) / 2
            let time = source[offsets[mid]].timestamp
            if time < date || (inclusive && time == date) { low = mid + 1 }
            else { high = mid }
        }
        return low
    }

    func append(in window: ClosedRange<Date>, to result: inout [SensorReading]) {
        let slice = offsets[boundary(window.lowerBound, inclusive: false)..<boundary(window.upperBound, inclusive: true)]
        // 같은 시각의 우선순위와 기존 입력 순서를 보존한다.
        if ordered {
            for i in slice { result.append(source[i]) }
        } else {
            for i in slice.sorted() { result.append(source[i]) }
        }
    }

    func lastPoint(through date: Date) -> GeoPoint? {
        let end = boundary(date, inclusive: true)
        guard end > 0 else { return nil }
        let time = source[offsets[end - 1]].timestamp
        return source[offsets[boundary(time, inclusive: false)]].point
    }
}

final class MapHomeMapRenderCache {
    private var history = MapReadingIndex()
    private var storedMovement = MapReadingIndex()
    private var liveMovement = MapReadingIndex()

    func lastCoordinate(_ readings: [SensorReading], through date: Date) -> CLLocationCoordinate2D? {
        history.update(readings, locations: true)
        return history.lastPoint(through: date).flatMap(MapHomePlaybackLocation.drawableCoordinate)
    }

    func movement(at date: Date, stored: [SensorReading], live: [SensorReading], latest: SensorReading?) -> [SensorReading] {
        let start = date.addingTimeInterval(-MapHomeLiveTransitPolicy.continuationWindow)
        let window = start...date.addingTimeInterval(MapHomeLiveTransitPolicy.maximumReadingAge)
        storedMovement.update(stored, locations: false)
        liveMovement.update(live, locations: false)
        var values: [SensorReading] = []
        storedMovement.append(in: window, to: &values)
        liveMovement.append(in: window, to: &values)
        if let latest, latest.motion.isMovement, window.contains(latest.timestamp) { values.append(latest) }
        return values
    }

    private let subway = MapHomeSubwayRouteCache()
    private(set) var visibleExpectedRouteOverlays: [MapHomeExpectedRouteOverlay]?
    private(set) var visibleExpectedRouteCutoff: Date?
    private(set) var routeBounds: MapHomeRouteCoordinateBounds?

    /// 지하철 구간이 새로 풀리면 "경로 전체 보기" 범위를 다시 계산하게 한다(ARC1030A01).
    func invalidateRouteBounds() { routeBounds = nil }
    private var transitBoardingCandidateCache:
        (key: MapHomeTransitBoardingCandidateCacheKey, candidates: [TransitBoardingCandidate])?
    private var gradientSliceCache: [String: (key: Int, times: [Date], slices: [MapHomeRouteGradientSlice]?)] = [:]
    private static let gradientSliceCacheLimit = 32
    private var vectorHistory: (input: [MapHomeTimelineRouteOverlay], color: String, routes: [MapHomeVectorRoute])?

    func historicalRoutes(_ input: [MapHomeTimelineRouteOverlay], color: String,
                          build: (MapHomeTimelineRouteOverlay) -> [MapHomeVectorRoute]) -> [MapHomeVectorRoute] {
        guard input.count > 1 else {
            vectorHistory = nil
            return []
        }
        if let cached = vectorHistory, cached.color == color, cached.input.count == input.count,
           cached.input.withUnsafeBufferPointer({ old in
               input.withUnsafeBufferPointer { old.baseAddress == $0.baseAddress }
           }) { return cached.routes }
        let routes = input.dropLast().flatMap(build)
        vectorHistory = (input, color, routes)
        return routes
    }

    /// 경로의 속도 그라데이션 구간. 지오메트리 서명과 시각이 같으면 다시 계산하지 않는다.
    func gradientSlices(
        id: String,
        coordinates: [CLLocationCoordinate2D],
        geometrySignature: Int,
        timestamps: [Date]
    ) -> [MapHomeRouteGradientSlice]? {
        if let cached = gradientSliceCache[id], cached.key == geometrySignature, cached.times == timestamps {
            return cached.slices
        }
        let slices = MapHomeRouteGradientSlicer.slices(
            overlayID: id,
            coordinates: coordinates,
            timestamps: timestamps
        )
        if gradientSliceCache.count >= Self.gradientSliceCacheLimit {
            gradientSliceCache.removeAll(keepingCapacity: true)
        }
        gradientSliceCache[id] = (geometrySignature, timestamps, slices)
        return slices
    }

    func invalidateRouteData() {
        vectorHistory = nil
        history = MapReadingIndex()
        storedMovement = MapReadingIndex()
        liveMovement = MapReadingIndex()
        gradientSliceCache.removeAll(keepingCapacity: true)
        subway.invalidate()
        visibleExpectedRouteOverlays = nil
        visibleExpectedRouteCutoff = nil
        routeBounds = nil
        transitBoardingCandidateCache = nil
    }

    func transitBoardingCandidates(
        key: MapHomeTransitBoardingCandidateCacheKey,
        make: () -> [TransitBoardingCandidate]
    ) -> [TransitBoardingCandidate] {
        if let cached = transitBoardingCandidateCache,
           cached.key == key {
            return cached.candidates
        }
        let candidates = make()
        transitBoardingCandidateCache = (key, candidates)
        return candidates
    }

    func invalidateExpectedRoutes() {
        visibleExpectedRouteOverlays = nil
        visibleExpectedRouteCutoff = nil
        routeBounds = nil
    }

    func restoreSubwayRoutes(
        day: Date,
        minute: Int,
        overlays: [MapHomeSubwayRouteOverlay]
    ) {
        subway.restore(day: day, overlays: overlays)
        routeBounds = nil
    }

    func subwayRoutes(
        day: Date,
        minute: Int,
        sourceRevision: UInt64?,
        make: () -> [MapHomeSubwayRouteOverlay]
    ) -> [MapHomeSubwayRouteOverlay] {
        subway.routes(day: day, minute: minute, sourceRevision: sourceRevision) {
            routeBounds = nil
            return make()
        }
    }

    func visibleExpectedRoutes(
        cutoff: Date,
        make: () -> [MapHomeExpectedRouteOverlay]
    ) -> [MapHomeExpectedRouteOverlay] {
        if visibleExpectedRouteCutoff == cutoff,
           let visibleExpectedRouteOverlays {
            return visibleExpectedRouteOverlays
        }
        let overlays = make()
        visibleExpectedRouteCutoff = cutoff
        visibleExpectedRouteOverlays = overlays
        routeBounds = nil
        return overlays
    }

    func bounds(
        timeline: [MapHomeTimelineRouteOverlay],
        expected: [MapHomeExpectedRouteOverlay],
        generated: [MapHomeWBSGeneratedRouteOverlay],
        subway: [MapHomeSubwayRouteOverlay],
        current: CLLocationCoordinate2D?
    ) -> MapHomeRouteCoordinateBounds? {
        if let routeBounds { return routeBounds }
        var bounds = MapHomeRouteCoordinateBounds()
        timeline.forEach { bounds.include($0.coordinates) }
        expected.forEach { bounds.include($0.coordinates) }
        generated.forEach { bounds.include($0.coordinates) }
        subway.forEach { bounds.include($0.coordinates) }
        if bounds.isEmpty, let current {
            bounds.include([current])
        }
        routeBounds = bounds.isEmpty ? nil : bounds
        return routeBounds
    }
}
