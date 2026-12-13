import Foundation
import XCTest
import TaptionPlanCore
@testable import TaptionTransit

/// 지하철 노선 위 도로를 차로 간 길이 지하철로 잡히던 문제(SUB1213A01).
/// 실제 기록은 쓰지 않고, 공개 역 좌표를 잇는 가상 경로로 세 경우를 만든다.
final class SurfaceRoadTrackTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// 역을 순서대로 잇는 길. 1초마다 정확한 GPS, 차량 모션, 걸음 없음, 고도는 30m 내려간다.
    private func track(stationDwell: TimeInterval, gpsBetweenStations: Bool = true) throws -> (readings: [SensorReading], route: SubwayRoutePath) {
        let route = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정", "검암", "마곡나루"]))
        let stations = route.stops.compactMap(\.coordinate)
        XCTAssertGreaterThanOrEqual(stations.count, 5)
        var readings: [SensorReading] = []
        var time = start
        func add(_ point: GeoPoint, speed: Double, gps: Bool) {
            readings.append(SensorReading(
                timestamp: time,
                point: gps ? GeoPoint(latitude: point.latitude, longitude: point.longitude, altitude: 0,
                                      horizontalAccuracy: 5, verticalAccuracy: 5) : nil,
                speedMetersPerSecond: gps ? speed : nil,
                motion: .automotive,
                motionConfidence: .high,
                stepCount: 0,
                gpsAvailable: gps
            ))
            time = time.addingTimeInterval(1)
        }
        for (from, to) in zip(stations, stations.dropFirst()) {
            for _ in 0..<Int(stationDwell) { add(from, speed: 0, gps: true) }
            let seconds = max(1, Int(PlanarDistance.meters(from, to) / 11))
            for step in 0..<seconds {
                let ratio = Double(step) / Double(seconds)
                let point = GeoPoint(latitude: from.latitude + (to.latitude - from.latitude) * ratio,
                                     longitude: from.longitude + (to.longitude - from.longitude) * ratio,
                                     altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
                // 역 앞뒤 15초만 GPS를 남기면 지하 구간처럼 역 사이가 비어 보인다.
                let nearStation = step < 15 || step > seconds - 15
                add(point, speed: 11, gps: gpsBetweenStations || nearStation)
            }
        }
        if let last = stations.last {
            for _ in 0..<max(1, Int(stationDwell)) { add(last, speed: 0, gps: true) }
        }
        let total = Double(readings.count)
        for index in readings.indices { readings[index].relativeAltitudeMeters = -30 * Double(index) / total }
        return (readings, route)
    }

    private func span(_ readings: [SensorReading]) -> TimeSpan {
        TimeSpan(start: readings.first?.timestamp ?? start, end: readings.last?.timestamp ?? start)
    }

    func testCarAlongLineWithoutStationStopsIsNotSubway() throws {
        let (readings, route) = try track(stationDwell: 0)
        XCTAssertNotNil(SubwayStationCatalog.coordinateTrajectory(from: readings), "가상 경로가 역 순서로 잡혀야 시험이 의미 있다")
        let assessment = SurfaceRoadTrack.assess(readings, span: span(readings), route: route)
        XCTAssertTrue(assessment.isSurfaceRoad, "\(assessment)")
        let inference = TravelModeClassifier().classify(readings: readings, inside: span(readings), altitudeContext: readings)
        XCTAssertNotEqual(inference.mode, .subway, inference.evidence.joined(separator: " | "))
        XCTAssertTrue(SubwayTravelSegmentEngine.segments(from: readings).isEmpty)
    }

    func testElevatedRailStoppingAtEveryStationStaysRail() throws {
        let (readings, route) = try track(stationDwell: 30)
        let assessment = SurfaceRoadTrack.assess(readings, span: span(readings), route: route)
        XCTAssertFalse(assessment.isSurfaceRoad, "\(assessment)")
        XCTAssertEqual(assessment.stoppedStations, assessment.passedStations)
    }

    func testUndergroundGapsBetweenStationsAreNotSurface() throws {
        let (readings, route) = try track(stationDwell: 0, gpsBetweenStations: false)
        let assessment = SurfaceRoadTrack.assess(readings, span: span(readings), route: route)
        XCTAssertFalse(assessment.isSurfaceRoad, "\(assessment)")
    }

    func testStoppedTrafficLightGapWithoutPositionChangeKeepsContinuity() throws {
        var (readings, route) = try track(stationDwell: 0)
        // 신호에 걸려 2분 동안 위치 갱신이 없었던 경우: 같은 자리 표본만 남기고 그 사이를 비운다.
        let pause = readings.count / 2
        let stopped = readings[pause]
        readings.removeSubrange(pause..<(pause + 3))
        var resumed = stopped
        resumed.timestamp = stopped.timestamp.addingTimeInterval(120)
        readings = readings.map { reading in
            var shifted = reading
            if reading.timestamp > stopped.timestamp { shifted.timestamp = reading.timestamp.addingTimeInterval(120) }
            return shifted
        }
        readings.append(stopped)
        readings.append(resumed)
        readings.sort { $0.timestamp < $1.timestamp }
        XCTAssertTrue(SurfaceRoadTrack.assess(readings, span: span(readings), route: route).isSurfaceRoad)
    }
}
