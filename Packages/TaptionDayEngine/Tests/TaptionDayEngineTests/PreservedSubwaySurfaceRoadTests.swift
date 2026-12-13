import Foundation
import XCTest
import TaptionPlanCore
import TaptionTransit
@testable import TaptionDayEngine

/// 예전에 지하철로 저장된 구간을 다시 계산할 때, 그 시간 원본이 지상 연속 GPS·역 정차 없음이면
/// 되살리지 않는다(SUB1213A01). 실제 기록 대신 공개 역 좌표를 잇는 가상 경로를 쓴다.
final class PreservedSubwaySurfaceRoadTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func ride(gps: Bool) throws -> (readings: [SensorReading], previous: TravelSegment) {
        let route = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정", "검암", "마곡나루"]))
        let stations = route.stops.compactMap(\.coordinate)
        var readings: [SensorReading] = []
        var time = start
        for (from, to) in zip(stations, stations.dropFirst()) {
            let seconds = max(1, Int(PlanarDistance.meters(from, to) / 11))
            for step in 0..<seconds {
                let ratio = Double(step) / Double(seconds)
                let nearStation = step < 15 || step > seconds - 15
                let hasFix = gps || nearStation
                readings.append(SensorReading(
                    timestamp: time,
                    point: hasFix ? GeoPoint(latitude: from.latitude + (to.latitude - from.latitude) * ratio,
                                             longitude: from.longitude + (to.longitude - from.longitude) * ratio,
                                             altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5) : nil,
                    speedMetersPerSecond: hasFix ? 11 : nil,
                    motion: .automotive,
                    motionConfidence: .high,
                    stepCount: 0,
                    gpsAvailable: hasFix
                ))
                time = time.addingTimeInterval(1)
            }
        }
        let span = TimeSpan(start: start, end: time)
        let previous = TravelSegment(mode: .subway, span: span, distanceMeters: 10_000, confidence: .high,
                                     evidence: ["원본 GPS 철도 궤적 복원"], subwayRoute: route)
        return (readings, previous)
    }

    private func merged(_ readings: [SensorReading], _ previous: TravelSegment) -> [TravelSegment] {
        AppleDeviceGroundTruthEngine.mergingTravel(gpsSegments: [], motionActivities: [], pedometer: nil,
                                                   readings: readings, preservedSubwaySegments: [previous])
    }

    func testSurfaceRoadDropsPreviousAutomaticSubway() throws {
        let (readings, previous) = try ride(gps: true)
        XCTAssertFalse(merged(readings, previous).contains { $0.mode == .subway })
    }

    func testConfirmedSubwayStaysEvenOnSurfaceRoad() throws {
        let (readings, automatic) = try ride(gps: true)
        var previous = automatic
        previous.isConfirmed = true
        XCTAssertTrue(merged(readings, previous).contains { $0.mode == .subway })
    }

    func testUndergroundRideKeepsPreviousSubway() throws {
        let (readings, previous) = try ride(gps: false)
        XCTAssertTrue(merged(readings, previous).contains { $0.mode == .subway })
    }
}
