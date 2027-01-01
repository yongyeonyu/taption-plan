import XCTest
import UIKit
import CoreLocation
import MapKit
import StoreKit
import StoreKitTest
import TaptionPlanCore
@testable import TaptionPlan

final class MapHomePlaybackContinuityTests: XCTestCase {
    private let dayStart = Date(timeIntervalSince1970: 1_700_000_000)

    func testIndexedExpectedRoutesMatchPlaybackInBothDirections() {
        let start = dayStart
        func route(_ from: Double, _ to: Double, _ points: [CLLocationCoordinate2D]) -> MapHomeExpectedRouteOverlay {
            MapHomeExpectedRouteOverlay(id: UUID(), segmentID: UUID(), mode: .walking,
                departureDate: start.addingTimeInterval(from), arrivalDate: start.addingTimeInterval(to),
                coordinates: points)
        }
        let a = CLLocationCoordinate2D(latitude: 0, longitude: 179)
        let b = CLLocationCoordinate2D(latitude: 0, longitude: -179)
        let c = CLLocationCoordinate2D(latitude: 2, longitude: -179)
        let routes = [route(-10, 100, [c, c]), route(3, 10, [a, b]), route(0, 6, [a, a, b, b, c, c]),
                      route(0, 8, [b, b]), route(11, 11, [a, c]), route(12, 14, [b])]
        let ids = Set(routes.dropFirst().map(\.id))
        let lookup = MapHomeExpectedRouteLookup(routes, visibleIDs: ids)
        for tick in (-20...150).reversed() {
            let date = start.addingTimeInterval(Double(tick) / 10)
            let expected = routes.filter {
                ids.contains($0.id) && $0.coordinates.count >= 2 && $0.departureDate <= date && date <= $0.arrivalDate
            }.min { $0.departureDate < $1.departureDate }?.coordinate(at: date)
            let actual = lookup.coordinate(at: date)
            XCTAssertEqual(actual?.latitude, expected?.latitude)
            XCTAssertEqual(actual?.longitude, expected?.longitude)
        }
    }

    func testExpectedPlaybackLongRouteLookup() {
        let points = (0...2000).map { CLLocationCoordinate2D(latitude: 0, longitude: Double($0) / 10000) }
        let route = MapHomeExpectedRouteOverlay(id: UUID(), segmentID: UUID(), mode: .walking,
            departureDate: dayStart, arrivalDate: dayStart.addingTimeInterval(600), coordinates: points)
        let dates = (0...600).map { dayStart.addingTimeInterval(Double($0)) }
        let begin = CACurrentMediaTime()
        let expected = dates.map { route.coordinate(at: $0)?.longitude }
        let split = CACurrentMediaTime()
        let lookup = MapHomeExpectedRouteLookup([route], visibleIDs: [route.id])
        let actual = dates.map { lookup.coordinate(at: $0)?.longitude }
        let end = CACurrentMediaTime()
        XCTAssertEqual(actual, expected)
        print("PRF1231A04 baseline_ms=\((split - begin) * 1000) indexed_ms=\((end - split) * 1000)")
    }

    private func gapReading(_ second: Int, _ value: Double, accuracy: Double = 5, gps: Bool = true) -> SensorReading {
        var reading = SensorReading(timestamp: dayStart.addingTimeInterval(Double(second)))
        reading.gpsAvailable = gps
        reading.point = GeoPoint(latitude: value, longitude: -value, altitude: value * 2,
                                 horizontalAccuracy: accuracy, verticalAccuracy: value + 1)
        return reading
    }

    func testTrustedGapLookupPreservesTiesAndAccuracyBoundary() {
        let readings = [
            gapReading(0, 1), gapReading(0, 2, accuracy: 150), gapReading(1, 3, gps: false),
            gapReading(2, 9, accuracy: 150.01), SensorReading(timestamp: dayStart.addingTimeInterval(3)),
            gapReading(4, 6), gapReading(4, 7), gapReading(5, 8)
        ]
        let lookup = MapHomePlaybackLookup(readings: readings, travel: [], places: [])
        XCTAssertEqual(lookup.sensorGapCoordinate(at: dayStart.addingTimeInterval(2))?.latitude, 4)
        XCTAssertEqual(lookup.sensorGapCoordinate(at: dayStart.addingTimeInterval(4))?.latitude, 7)
        for tick in (-2...12).reversed() {
            let date = dayStart.addingTimeInterval(Double(tick) / 2)
            XCTAssertEqual(lookup.sensorGapCoordinate(at: date),
                           MapHomePlaybackLocation.sensorGapCoordinate(at: date, readings: readings))
        }
        XCTAssertNil(MapHomePlaybackLookup(readings: [], travel: [], places: []).sensorGapCoordinate(at: dayStart))
    }

    func testIndexedGapKeepsExpectedRoutePriority() {
        let readings = [gapReading(0, 1), gapReading(60, 2)]
        let lookup = MapHomePlaybackLookup(readings: readings, travel: [], places: [])
        let forecast = point(3, 3)
        for offset in [-1.0, 30, 61] {
            let date = dayStart.addingTimeInterval(offset)
            let reference = MapHomePlaybackLocation.resolveOrGap(
                at: date, frame: nil, normalizedReadings: readings, travel: [], places: [], expectedCoordinate: forecast
            )
            let actual = MapHomePlaybackLocation.resolveOrGap(
                at: date, frame: nil, normalizedReadings: readings, lookup: lookup, expectedCoordinate: forecast
            )
            XCTAssertEqual(actual, reference)
            XCTAssertNotNil(actual)
            XCTAssertEqual(actual?.coordinate == forecast, offset != 30)
        }
    }

    func testLongGPSGapLookupMatchesScan() {
        let readings = (0...2000).map { gapReading($0, Double($0) / 1000, gps: $0 == 0 || $0 == 2000) }
        let dates = (0...600).map { dayStart.addingTimeInterval(Double($0 * 3)) }
        let start = CACurrentMediaTime()
        let expected = dates.map { MapHomePlaybackLocation.sensorGapCoordinate(at: $0, readings: readings) }
        let split = CACurrentMediaTime()
        let lookup = MapHomePlaybackLookup(readings: readings, travel: [], places: [])
        let actual = dates.map { lookup.sensorGapCoordinate(at: $0) }
        let end = CACurrentMediaTime()
        XCTAssertEqual(actual, expected)
        XCTAssertNotNil(actual.first ?? nil)
        print("PRF1231A05 baseline_ms=\((split - start) * 1000) indexed_ms=\((end - split) * 1000)")
    }

    private func speedSegment(_ start: Int, _ end: Int, _ distance: Double) -> TravelSegment {
        TravelSegment(mode: .walking, span: TimeSpan(start: dayStart.addingTimeInterval(Double(start)),
                                                     end: dayStart.addingTimeInterval(Double(end))),
                      distanceMeters: distance, confidence: .high, evidence: [], isConfirmed: true)
    }

    func testSpeedIndexMatchesOverlapsAndFallsBackToSensor() {
        let travel = [speedSegment(10, 20, 30), speedSegment(0, 100, 100),
                      speedSegment(10, 30, 100), speedSegment(15, 17, 0),
                      speedSegment(40, 40, 8), speedSegment(60, 64, .nan)]
        var reading = gapReading(0, 0)
        reading.speedMetersPerSecond = 2
        let lookup = MapHomePlaybackLookup(readings: [reading], travel: travel, places: [])
        XCTAssertEqual(lookup.speed(at: dayStart.addingTimeInterval(15)), 2)
        XCTAssertEqual(lookup.speed(at: dayStart.addingTimeInterval(20)), 3)
        XCTAssertEqual(lookup.speed(at: dayStart.addingTimeInterval(21)), 5)
        for tick in (-1...245).reversed() {
            let date = dayStart.addingTimeInterval(Double(tick) / 2)
            XCTAssertEqual(lookup.speed(at: date),
                           MapHomePlaybackSpeed.speed(at: date, travel: travel, readings: [reading]))
        }
    }

    func testSpeedIndexLongPlayback() {
        let travel = (0..<240).map { speedSegment($0 * 300, $0 * 300 + 245, Double($0 + 1)) }
        let dates = (0...1200).map { dayStart.addingTimeInterval(Double($0 * 60)) }
        let start = CACurrentMediaTime()
        let expected = dates.map { MapHomePlaybackSpeed.speed(at: $0, travel: travel, readings: []) }
        let split = CACurrentMediaTime()
        let lookup = MapHomePlaybackLookup(readings: [], travel: travel, places: [])
        let actual = dates.map { lookup.speed(at: $0) }
        let end = CACurrentMediaTime()
        XCTAssertEqual(actual, expected)
        print("PRF1231A06 baseline_ms=\((split - start) * 1000) indexed_ms=\((end - split) * 1000)")
    }

    func testPlaybackFrameSelectionMatchesArrayFilters() {
        typealias Leg = MapHomeWBSPlaybackLeg
        func leg(_ id: String, _ start: Double, _ end: Double, _ activity: MapHomeWBSPlaybackActivity,
                 forecast: Bool = false, sleep: Bool = false) -> Leg {
            Leg(id: id, startDate: dayStart.addingTimeInterval(start), endDate: dayStart.addingTimeInterval(end),
                coordinates: [], routePhase: forecast ? .forecast : .actual,
                activity: activity, categoryID: sleep ? "sleep" : nil)
        }
        let legs = [
            leg("a", 0, 60, .movement, forecast: true), leg("b", 2, 58, .movement, forecast: true),
            leg("z", 4, 50, .stay, forecast: true), leg("c", 4, 45, .movement),
            leg("d", 4, 40, .stay), leg("e", 10, 20, .stay, sleep: true),
            leg("f", 10, 25, .stay, sleep: true), leg("g", 15, 17, .stay, sleep: true)
        ]
        let indices = Array(legs.indices)
        func reference(_ date: Date, _ visible: Set<String>) -> String? {
            let active = indices.compactMap { index -> Leg? in
                let leg = legs[index]
                return leg.startDate <= date && date < leg.endDate ? leg : nil
            }
            let forecasts = active.filter { $0.routePhase == .forecast && $0.activity == .movement && visible.contains($0.id) }
            let sleep = active.filter { $0.activity == .stay && $0.categoryID == "sleep" }
            if let stay = sleep.max(by: { $0.startDate < $1.startDate }) { return stay.id }
            let candidates = forecasts.isEmpty ? active.filter { $0.activity == .stay || $0.routePhase != .forecast } : forecasts
            func rank(_ item: Leg) -> Int { item.routePhase == .actual ? 3 : item.activity == .movement ? 2 : 1 }
            return (candidates.isEmpty ? active : candidates).max {
                if $0.startDate != $1.startDate { return $0.startDate < $1.startDate }
                let left = rank($0), right = rank($1)
                if left != right { return left < right }
                return $0.id < $1.id
            }?.id
        }
        let visibility: [Set<String>] = [[], ["a"], ["b"], ["a", "b"]]
        let dates = (-1...1200).map { dayStart.addingTimeInterval(Double($0) / 20) }
        let begin = CACurrentMediaTime()
        let expected = visibility.map { visible in dates.map { reference($0, visible) } }
        let split = CACurrentMediaTime()
        let actual = visibility.map { visible in
            dates.map { date in
                MapHomeWBSPlaybackProjection.selectedLeg(
                    at: date, legs: legs, indices: indices, preferredForecastLegIDs: visible
                )?.id
            }
        }
        let end = CACurrentMediaTime()
        for i in visibility.indices {
            for j in dates.indices where actual[i][j] != expected[i][j] {
                XCTFail("경로 선택 조건 \(i), 시점 \(j) 결과 불일치")
                return
            }
        }
        print("PRF0101A01 baseline_ms=\((split - begin) * 1000) single_pass_ms=\((end - split) * 1000)")
    }

    func testIndexedPlaceGapsPreserveLastValidTieAndEarlierOverlap() {
        let a = UUID(), b = UUID(), c = UUID()
        let places = [place(a, point(0, 0), from: 0, to: 1),
                      place(b, point(1, 1), from: 90, to: 91),
                      place(c, point(2, 2), from: 92, to: 93)]
        func leg(_ start: Int, _ end: Int, _ destination: UUID?) -> TravelSegment {
            var value = speedSegment(start, end, 10)
            value.fromPlaceID = a
            value.toPlaceID = destination
            return value
        }
        let travel = [leg(10, 30, b), leg(0, 90, b), leg(10, 30, c),
                      leg(10, 30, nil), leg(15, 50, UUID()), leg(20, 20, b)]
        let lookup = MapHomePlaybackLookup(readings: [], travel: travel, places: places)
        XCTAssertEqual(lookup.gapCoordinate(at: dayStart.addingTimeInterval(20))?.latitude, 1)
        for offset in (-1...91).reversed() {
            let date = dayStart.addingTimeInterval(Double(offset))
            let actual = MapHomePlaybackLocation.resolveOrGap(
                at: date, frame: nil, normalizedReadings: [], lookup: lookup
            )
            XCTAssertEqual(actual?.coordinate, MapHomePlaybackLocation.gapCoordinate(
                at: date, travel: travel, places: places
            ))
        }
    }

    func testIndexedPlaceGapPlaybackCost() {
        let a = UUID(), b = UUID()
        let places = [place(a, point(0, 0), from: 0, to: 1), place(b, point(1, 1), from: 2, to: 3)]
        let travel = (0..<240).map { index -> TravelSegment in
            var value = speedSegment(index * 300, index * 300 + 240, 100)
            value.fromPlaceID = a
            value.toPlaceID = b
            return value
        }
        let dates = (0...1200).map { dayStart.addingTimeInterval(Double($0 * 60)) }
        let points = MapHomePlaybackLookup.placePoints(places)
        let start = CACurrentMediaTime()
        let expected = dates.map { MapHomePlaybackLocation.gapCoordinate(at: $0, travel: travel, placePoints: points) }
        let split = CACurrentMediaTime()
        let lookup = MapHomePlaybackLookup(readings: [], travel: travel, places: places)
        let actual = dates.map { lookup.gapCoordinate(at: $0) }
        let end = CACurrentMediaTime()
        XCTAssertEqual(actual, expected)
        print("PRF0101A02 baseline_ms=\((split - start) * 1000) indexed_ms=\((end - split) * 1000)")
    }

    private func point(_ latitude: Double, _ longitude: Double) -> GeoPoint {
        GeoPoint(
            latitude: latitude,
            longitude: longitude,
            altitude: 0,
            horizontalAccuracy: 10,
            verticalAccuracy: 10
        )
    }

    private func place(
        _ id: UUID,
        _ point: GeoPoint,
        from start: TimeInterval,
        to end: TimeInterval
    ) -> PlaceStay {
        PlaceStay(
            id: id,
            placeKey: id.uuidString,
            displayName: "place",
            span: TimeSpan(
                start: dayStart.addingTimeInterval(start),
                end: dayStart.addingTimeInterval(end)
            ),
            confidence: .high,
            point: point
        )
    }

    /// 예상 경로 요청도 센서도 없는 미확인 이동에서 화랑이가 사라지지 않는다(대표 지적, UXP1024D20 ①).
    func testGapCoordinateWalksBetweenPlaceEndpoints() {
        let from = UUID()
        let to = UUID()
        let places = [
            place(from, point(37.0, 127.0), from: 0, to: 3_600),
            place(to, point(37.1, 127.2), from: 7_200, to: 10_800),
        ]
        let travel = [
            TravelSegment(
                fromPlaceID: from,
                toPlaceID: to,
                mode: .walking,
                span: TimeSpan(
                    start: dayStart.addingTimeInterval(3_600),
                    end: dayStart.addingTimeInterval(7_200)
                ),
                distanceMeters: 2_000,
                confidence: .low,
                evidence: []
            )
        ]
        let middle = MapHomePlaybackLocation.gapCoordinate(
            at: dayStart.addingTimeInterval(5_400),
            travel: travel,
            places: places
        )
        XCTAssertEqual(middle?.latitude ?? 0, 37.05, accuracy: 0.000_1)
        XCTAssertEqual(middle?.longitude ?? 0, 127.1, accuracy: 0.000_1)

        let start = MapHomePlaybackLocation.gapCoordinate(
            at: dayStart.addingTimeInterval(3_600),
            travel: travel,
            places: places
        )
        XCTAssertEqual(start?.latitude ?? 0, 37.0, accuracy: 0.000_1)

        // 구간 밖에서는 아무것도 지어내지 않는다.
        XCTAssertNil(
            MapHomePlaybackLocation.gapCoordinate(
                at: dayStart.addingTimeInterval(9_000),
                travel: travel,
                places: places
            )
        )
    }

    /// 출발·도착 장소 좌표를 모르면 보간하지 않는다(지어낸 좌표를 만들지 않는다).
    func testGapCoordinateNeedsBothEndpoints() {
        let travel = [
            TravelSegment(
                mode: .walking,
                span: TimeSpan(
                    start: dayStart,
                    end: dayStart.addingTimeInterval(600)
                ),
                distanceMeters: 300,
                confidence: .low,
                evidence: []
            )
        ]
        XCTAssertNil(
            MapHomePlaybackLocation.gapCoordinate(
                at: dayStart.addingTimeInterval(300),
                travel: travel,
                places: []
            )
        )
    }

    /// 재생 프레임이 있으면 그 좌표를 그대로 쓴다(보간이 끼어들지 않는다).
    func testResolveOrGapPrefersSensorResolution() {
        let reading = SensorReading(
            timestamp: dayStart.addingTimeInterval(300),
            point: point(36.5, 126.5),
            motion: .walking,
            motionConfidence: .high
        )
        let resolved = MapHomePlaybackLocation.resolveOrGap(
            at: dayStart.addingTimeInterval(300),
            frame: nil,
            normalizedReadings: [reading],
            travel: [],
            places: []
        )
        XCTAssertEqual(resolved?.coordinate.latitude ?? 0, 36.5, accuracy: 0.000_1)
    }

    /// 슬라이드바를 수면까지 거슬러 가면 집으로 간다. 그날 다른 곳에 머문 기록이 있으면 그 자리다.
    func testRestingLocationGoesHomeDuringSleep() throws {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let home = GeoPoint(latitude: 37.5, longitude: 127, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
        let office = GeoPoint(latitude: 37.6, longitude: 127.1, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
        let reading = SensorReading(timestamp: base.addingTimeInterval(7_200), point: office, motion: .unknown)
        let sleep = TimeSpan(start: base, end: base.addingTimeInterval(3_600))
        let resolved = try XCTUnwrap(MapHomePlaybackLocation.restingLocation(
            at: base.addingTimeInterval(600), normalizedReadings: [reading], places: [], sleepSpans: [sleep], home: home
        ))
        XCTAssertEqual(resolved.coordinate.latitude, home.latitude)
        // 수면이 아니어도 첫 표본 전에는 첫 표본 자리에 둔다.
        let early = try XCTUnwrap(MapHomePlaybackLocation.restingLocation(
            at: base.addingTimeInterval(5_000), normalizedReadings: [reading], places: [], sleepSpans: [sleep], home: home
        ))
        XCTAssertEqual(early.coordinate.latitude, office.latitude)
        XCTAssertNil(MapHomePlaybackLocation.restingLocation(
            at: base.addingTimeInterval(9_000), normalizedReadings: [reading], places: [], sleepSpans: [sleep], home: home
        ))
    }

    /// 회의가 앞뒤 업무에 합쳐져 사라지면 안 된다.
    func testMeetingStaysSeparateFromSurroundingWork() {
        let calendar = Calendar.autoupdatingCurrent
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        func record(_ title: String, _ behavior: String, _ from: Int, _ to: Int) -> ActualRecord {
            ActualRecord(planID: nil, title: title, categoryID: "work", startedAt: day.addingTimeInterval(Double(from) * 3_600), endedAt: day.addingTimeInterval(Double(to) * 3_600), source: .location, behavior: behavior)
        }
        let segments = MapHomeTimeRailSegmentEngine.segments(
            from: [record("업무", "work", 9, 11), record("회의", "meeting", 11, 12), record("업무", "work", 12, 14)],
            on: day, asOf: day.addingTimeInterval(86_400), calendar: calendar
        )
        XCTAssertEqual(segments.filter { $0.categoryID == "work" }.map(\.title), ["업무", "회의", "업무"])
    }

    func testMemoOverlayQueuesEveryPassedMemoInOrder() {
        let events: [(minute: Double, moment: String)] = [(minute: 10, moment: "a"), (minute: 11, moment: "b"), (minute: 30, moment: "c")]
        XCTAssertEqual(MapHomePlaybackMomentsOverlay.passed(events, from: 5, to: 12), ["a", "b"])
        XCTAssertTrue(MapHomePlaybackMomentsOverlay.passed(events, from: 12, to: 5).isEmpty)
    }
}

/// KMP1114A04: 카카오 지도의 화면 점 ↔ 좌표 변환(아핀 풀이·방위·카메라 거리).
final class MapHomeKakaoProjectionTests: XCTestCase {
    private let size = CGSize(width: 390, height: 800)
    private let center = CLLocationCoordinate2D(latitude: 37.5, longitude: 127)

    func testWorldCoordinateRoundTrips() {
        for coordinate in [center, CLLocationCoordinate2D(latitude: -33.9, longitude: 151.2), CLLocationCoordinate2D(latitude: 0, longitude: -179.5)] {
            let world = MapHomeKakaoProjection.world(coordinate)
            let back = MapHomeKakaoProjection.coordinate(worldX: world.x, worldY: world.y)
            XCTAssertEqual(back.latitude, coordinate.latitude, accuracy: 1e-9)
            XCTAssertEqual(back.longitude, coordinate.longitude, accuracy: 1e-9)
        }
    }

    func testCameraProjectionPutsCenterMidScreenAndNorthUp() {
        let projection = MapHomeKakaoProjection(center: center, cameraDistance: 550, heading: 0, size: size)
        let middle = projection.point(for: center)
        XCTAssertEqual(middle.x, 195, accuracy: 1e-6)
        XCTAssertEqual(middle.y, 400, accuracy: 1e-6)
        let north = projection.point(for: CLLocationCoordinate2D(latitude: 37.501, longitude: 127))
        XCTAssertEqual(north.x, 195, accuracy: 1e-6)
        XCTAssertLessThan(north.y, 400)
        XCTAssertGreaterThan(projection.point(for: CLLocationCoordinate2D(latitude: 37.5, longitude: 127.001)).x, 195)
        XCTAssertEqual(projection.heading, 0, accuracy: 1e-9)
        XCTAssertEqual(projection.cameraDistance, 550, accuracy: 1e-6)
    }

    func testHeadingIsClockwiseLikeTheVectorMap() {
        // 방위 90°: 화면 위쪽이 동쪽이다.
        let projection = MapHomeKakaoProjection(center: center, cameraDistance: 550, heading: 90, size: size)
        let east = projection.point(for: CLLocationCoordinate2D(latitude: 37.5, longitude: 127.001))
        XCTAssertEqual(east.x, 195, accuracy: 1e-6)
        XCTAssertLessThan(east.y, 400)
        // 북쪽은 화면 왼쪽으로 간다.
        XCTAssertLessThan(projection.point(for: CLLocationCoordinate2D(latitude: 37.501, longitude: 127)).x, 195)
        XCTAssertEqual(projection.heading, 90, accuracy: 1e-9)
    }

    func testRotationSignFollowsWhatTheEngineActuallyShows() {
        // MAP1123A01: 엔진이 반시계로 돌면(30° 보냈는데 화면 방위 330°) 부호를 뒤집고, 시계면 그대로.
        let thirty = 30 * Double.pi / 180
        XCTAssertEqual(MapHomeKakaoProjection.rotationSign(engineRotation: thirty, screenHeading: 330, current: 1), -1)
        XCTAssertEqual(MapHomeKakaoProjection.rotationSign(engineRotation: thirty, screenHeading: 30, current: -1), 1)
        // 0°·180° 근처는 부호를 가릴 수 없고, 맞지 않는 값(돌리는 중)은 지금 값을 둔다.
        XCTAssertEqual(MapHomeKakaoProjection.rotationSign(engineRotation: 0.01, screenHeading: 359, current: -1), -1)
        XCTAssertEqual(MapHomeKakaoProjection.rotationSign(engineRotation: .pi, screenHeading: 180, current: -1), -1)
        XCTAssertEqual(MapHomeKakaoProjection.rotationSign(engineRotation: thirty, screenHeading: 120, current: 1), 1)
        XCTAssertEqual(MapHomeKakaoProjection.rotationSign(engineRotation: .nan, screenHeading: 30, current: 1), 1)
        // 재생 한 프레임이 보내는 값(부호×부호×엔진각)은 부호와 상관없이 엔진 값과 같다 → 프레임마다 뒤집히지 않는다.
        for sign in [1.0, -1.0] {
            let heading = sign * thirty * 180 / .pi
            XCTAssertEqual(sign * heading * .pi / 180, thirty, accuracy: 1e-12)
        }
    }

    func testThreeScreenSamplesRecoverTheSameProjection() throws {
        let truth = MapHomeKakaoProjection(center: center, cameraDistance: 1_800, heading: 217, size: size)
        let screen = MapHomeKakaoProjection.samplePoints(in: size)
        let solved = try XCTUnwrap(MapHomeKakaoProjection(screen: screen, coordinates: screen.map(truth.coordinate(at:)), size: size))
        XCTAssertEqual(solved.heading, 217, accuracy: 1e-6)
        XCTAssertEqual(solved.cameraDistance, 1_800, accuracy: 1e-3)
        XCTAssertFalse(solved.differs(from: truth))
        let marker = CLLocationCoordinate2D(latitude: 37.503, longitude: 126.996)
        XCTAssertEqual(solved.point(for: marker).x, truth.point(for: marker).x, accuracy: 1e-4)
        XCTAssertEqual(solved.point(for: marker).y, truth.point(for: marker).y, accuracy: 1e-4)
        // 화면 점 → 좌표 → 화면 점.
        let back = solved.point(for: solved.coordinate(at: CGPoint(x: 31, y: 702)))
        XCTAssertEqual(back.x, 31, accuracy: 1e-6)
        XCTAssertEqual(back.y, 702, accuracy: 1e-6)
    }

    func testUnusableSamplesGiveNoProjection() {
        let line = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 200, y: 0)]
        XCTAssertNil(MapHomeKakaoProjection(screen: line, coordinates: [center, center, center], size: size))
        // 엔진이 준비되기 전에는 세 점이 같은 좌표로 온다.
        XCTAssertNil(MapHomeKakaoProjection(screen: MapHomeKakaoProjection.samplePoints(in: size), coordinates: [center, center, center], size: size))
        XCTAssertNil(MapHomeKakaoProjection(screen: MapHomeKakaoProjection.samplePoints(in: .zero), coordinates: [center, center, center], size: .zero))
    }

    func testCameraDistanceMatchesTheVisibleSpan() {
        let projection = MapHomeKakaoProjection(center: center, cameraDistance: 550, heading: 0, size: size)
        // 화면 층은 위도 폭으로 1pt의 거리를 구한다. 카메라 거리와 같은 값을 가리켜야 한다.
        let metersPerPoint = projection.span.latitudeDelta * 111_320 / 800
        XCTAssertEqual(metersPerPoint, projection.metersPerPoint, accuracy: projection.metersPerPoint * 0.005)
        XCTAssertEqual(projection.metersPerPoint * 800 * MapHomeKakaoProjection.distancePerVisibleMeter, 550, accuracy: 1e-6)
        XCTAssertEqual(projection.center.latitude, center.latitude, accuracy: 1e-9)
        XCTAssertEqual(projection.center.longitude, center.longitude, accuracy: 1e-9)
    }

    func testRegionFitShowsTheWholeRegion() {
        let region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.010))
        let distance = MapHomeKakaoProjection.cameraDistance(fitting: region, size: size)
        let span = MapHomeKakaoProjection(center: center, cameraDistance: distance, heading: 0, size: size).span
        XCTAssertGreaterThanOrEqual(span.latitudeDelta, 0.008 * 0.995)
        XCTAssertGreaterThanOrEqual(span.longitudeDelta, 0.010 * 0.995)
        // 꼭 맞는 쪽은 남기지 않는다.
        XCTAssertLessThan(min(span.latitudeDelta / 0.008, span.longitudeDelta / 0.010), 1.01)
    }

    func testStillMapIsNotReportedAsMoved() {
        let projection = MapHomeKakaoProjection(center: center, cameraDistance: 550, heading: 30, size: size)
        let nudged = MapHomeKakaoProjection(center: CLLocationCoordinate2D(latitude: 37.5 + 1e-10, longitude: 127), cameraDistance: 550, heading: 30, size: size)
        XCTAssertFalse(projection.differs(from: nudged))
        let moved = MapHomeKakaoProjection(center: CLLocationCoordinate2D(latitude: 37.5001, longitude: 127), cameraDistance: 550, heading: 30, size: size)
        XCTAssertTrue(projection.differs(from: moved))
        XCTAssertTrue(projection.differs(from: MapHomeKakaoProjection(center: center, cameraDistance: 550, heading: 31, size: size)))
    }
}

/// KMP1123A01: 카카오 지도를 메뉴 맨 위·새 설치 기본으로. 키가 없으면 예전 그대로.
final class MapStyleDefaultPolicyTests: XCTestCase {
    func testKakaoIsFirstOnlyWhenAvailable() {
        XCTAssertEqual(MapStyleDefaultPolicy.menuStyles(kakaoAvailable: true).first, .kakao)
        XCTAssertEqual(MapStyleDefaultPolicy.menuStyles(kakaoAvailable: true).dropFirst().map { $0 },
                       MapDisplayStyle.openFreeMapStyles + MapDisplayStyle.appleStyles)
        XCTAssertFalse(MapStyleDefaultPolicy.menuStyles(kakaoAvailable: false).contains(.kakao))
    }

    func testNewInstallGetsKakaoOnceAndChosenStylesStay() {
        let base = AppFeatureSettings.defaults.mapDisplayStyle
        XCTAssertEqual(MapStyleDefaultPolicy.initialStyle(current: base, kakaoAvailable: true, isNewInstall: true, alreadyApplied: false), .kakao)
        XCTAssertNil(MapStyleDefaultPolicy.initialStyle(current: base, kakaoAvailable: false, isNewInstall: true, alreadyApplied: false), "키가 없으면 산책 지도 그대로")
        XCTAssertNil(MapStyleDefaultPolicy.initialStyle(current: base, kakaoAvailable: true, isNewInstall: false, alreadyApplied: false), "기존 사용자는 바꾸지 않는다")
        XCTAssertNil(MapStyleDefaultPolicy.initialStyle(current: base, kakaoAvailable: true, isNewInstall: true, alreadyApplied: true), "한 번만")
        XCTAssertNil(MapStyleDefaultPolicy.initialStyle(current: .hybrid, kakaoAvailable: true, isNewInstall: true, alreadyApplied: false), "이미 고른 지도는 두기")
    }

    /// GGL1123A01: 구글 지도는 키가 있을 때만 목록에 나오고, 일본은 구글·한국은 카카오가 기본, 직접 고른 지도는 그대로.
    func testGoogleListedOnlyWithKeyAndCountryDefaults() {
        XCTAssertFalse(MapStyleDefaultPolicy.menuStyles(kakaoAvailable: true).contains(.googleStandard))
        XCTAssertEqual(MapStyleDefaultPolicy.menuStyles(kakaoAvailable: true, googleAvailable: true).prefix(2).map { $0 }, [.kakao, .googleStandard])
        let base = AppFeatureSettings.defaults.mapDisplayStyle
        XCTAssertEqual(MapStyleDefaultPolicy.initialStyle(current: base, kakaoAvailable: true, isNewInstall: true, alreadyApplied: false,
                                                          googleAvailable: true, countryCode: "JP"), .googleStandard)
        XCTAssertEqual(MapStyleDefaultPolicy.initialStyle(current: base, kakaoAvailable: true, isNewInstall: true, alreadyApplied: false,
                                                          googleAvailable: true, countryCode: "KR"), .kakao)
        XCTAssertNil(MapStyleDefaultPolicy.initialStyle(current: base, kakaoAvailable: false, isNewInstall: true, alreadyApplied: false,
                                                        googleAvailable: false, countryCode: "JP"))
        XCTAssertNil(MapStyleDefaultPolicy.initialStyle(current: .mapLibreInk, kakaoAvailable: true, isNewInstall: true, alreadyApplied: false,
                                                        googleAvailable: true, countryCode: "JP"), "직접 고른 지도는 존중")
    }

    func testGoogleZoomRoundTripsCameraDistance() {
        let height = 800.0, latitude = 35.68
        for distance in [300.0, 2_000, 50_000] {
            let zoom = MapHomeGoogleZoom.zoom(cameraDistance: distance, latitude: latitude, height: height)
            let perPoint = MapHomeGoogleZoom.metersPerPoint(zoom: zoom, latitude: latitude)
            let back = perPoint * height * MapHomeKakaoProjection.distancePerVisibleMeter
            XCTAssertEqual(back / distance, 1, accuracy: 0.001)
        }
    }

    @MainActor
    func testGoogleUnavailableWithoutKey() {
        if GoogleMapAvailability.apiKey == nil {
            XCTAssertFalse(GoogleMapAvailability.isAvailable)
            XCTAssertFalse(GoogleMapAvailability.initializeIfNeeded(), "키가 없으면 SDK를 켜지 않는다")
        }
    }

    func testGoogleKeyRegistrationRejectsAndDoesNotRetry() {
        var registration = GoogleMapKeyRegistration()
        var attempts = 0
        func reject(_ key: String) -> Bool {
            attempts += 1
            return false
        }
        XCTAssertFalse(registration.register(key: nil, using: reject))
        XCTAssertEqual(attempts, 0)
        XCTAssertFalse(registration.register(key: "synthetic", using: reject))
        XCTAssertFalse(registration.register(key: "synthetic", using: reject))
        XCTAssertEqual(attempts, 1)
    }

    func testGoogleKeyRegistrationAcceptsOnce() {
        var registration = GoogleMapKeyRegistration()
        var attempts = 0
        func accept(_ key: String) -> Bool {
            attempts += 1
            return true
        }
        XCTAssertTrue(registration.register(key: "synthetic", using: accept))
        XCTAssertTrue(registration.register(key: "synthetic", using: accept))
        XCTAssertEqual(attempts, 1)
    }
}

/// KRF1124A01: 카카오 지도에서 떨어진 같은 색 조각이 직선으로 이어지던 것.
final class MapHomeKakaoRouteRunsTests: XCTestCase {
    private func c(_ lat: Double, _ lon: Double) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }

    func testSameColorPiecesJoinOnlyWhenTheyTouch() {
        let a = [c(37.50, 126.80), c(37.50, 126.81)]
        let b = [c(37.50, 126.81), c(37.50, 126.82)]          // a의 끝에서 이어짐
        let far = [c(37.55, 126.60), c(37.55, 126.61)]        // 같은 색, 멀리 떨어짐
        let other = [c(37.50, 126.82), c(37.50, 126.83)]      // 다른 색
        let runs = MapHomeKakaoRouteRuns.runs([("g", a), ("g", b), ("g", far), ("r", other), ("g", [c(37.6, 126.7)])])
        XCTAssertEqual(runs.map(\.styleID), ["g", "g", "r"], "떨어진 조각은 따로, 점 하나뿐인 조각은 버림")
        XCTAssertEqual(runs[0].coordinates.count, 3, "맞닿은 점은 한 번만")
        XCTAssertEqual(runs[1].coordinates.first?.longitude, 126.60)
    }
}

extension MapHomePlaybackContinuityTests {
    @MainActor
    func testReadingWindowMatchesOriginalAfterEdits() {
        let cache = MapHomeMapRenderCache()
        var values = [180, -600, 181, -601, 0, 0].enumerated().map { index, seconds in
            var row = SensorReading(timestamp: dayStart.addingTimeInterval(Double(seconds)), motion: .walking)
            row.point = point(Double(index), 1)
            return row
        }
        let live = [values[4]]
        for n in 0..<4 {
            if n == 1 { values[4].point = nil }
            if n == 2 { values[1].timestamp = dayStart.addingTimeInterval(500) }
            if n == 3 { values.removeAll() }
            let actual = cache.movement(at: dayStart, stored: values, live: live, latest: live.first)
            XCTAssertEqual(actual, (values + live + live).filter {
                (-600...180).contains($0.timestamp.timeIntervalSince(dayStart))
            })
            XCTAssertEqual(cache.lastCoordinate(values, through: dayStart)?.latitude,
                           MapHomePlaybackLocation.lastRecordedCoordinate(in: values, notAfter: dayStart)?.latitude)
        }
    }

    @MainActor
    func testMapReadingLookupCost() {
        let values: [SensorReading] = (0..<2658).map { index in
            var row = SensorReading(timestamp: dayStart.addingTimeInterval(Double(index * 25)), motion: .walking)
            if index.isMultiple(of: 3) {
                row.motion = .automotive
                row.matchesRailRoute = true
            }
            row.point = point(Double(index % 60), 1)
            return row
        }
        let times = (0..<300).map { dayStart.addingTimeInterval(Double(30_000 + $0 * 60)) }
        let cache = MapHomeMapRenderCache()
        let start = ProcessInfo.processInfo.systemUptime
        let before = times.map { MapHomePlaybackLocation.lastRecordedCoordinate(in: values, notAfter: $0)?.latitude }
        let middle = ProcessInfo.processInfo.systemUptime
        let after = times.map { cache.lastCoordinate(values, through: $0)?.latitude }
        let end = ProcessInfo.processInfo.systemUptime
        XCTAssertEqual(before, after)
        print("PRF1231A01 coordinate ms", (middle-start)*1000, (end-middle)*1000)
        let stored = Array(values.prefix(1314)), live = Array(values.dropFirst(1314))
        func mode(_ time: Date, _ samples: [SensorReading]) -> TravelMode? {
            MapHomeLiveTransitPolicy.mode(at: time, travel: [], readings: samples)
        }
        let t0 = ProcessInfo.processInfo.systemUptime
        let old = times.map { mode($0, stored + live) }
        let t1 = ProcessInfo.processInfo.systemUptime
        let new = times.map { mode($0, cache.movement(at: $0, stored: stored, live: live, latest: nil)) }
        let t2 = ProcessInfo.processInfo.systemUptime
        XCTAssertEqual(old, new)
        XCTAssertTrue(old.contains(.subway))
        XCTAssertTrue(old.contains(nil))
        print("PRF1231A01 transit ms", (t1-t0)*1000, (t2-t1)*1000)
    }
}
