import Foundation
import XCTest
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
@testable import TaptionDayEngine

/// 같은 자리 이어진 체류 합치기(RVW1030A01).
final class PlaceStayMergeEngineTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func stay(
        north meters: Double = 0,
        from minute: Double,
        to endMinute: Double,
        key: String = "37.5000,127.0000",
        name: String = "자동 감지 장소",
        floor: Int? = nil,
        confirmed: Bool = false
    ) -> PlaceStay {
        PlaceStay(
            placeKey: key,
            displayName: name,
            floor: floor,
            span: TimeSpan(start: start.addingTimeInterval(minute * 60), end: start.addingTimeInterval(endMinute * 60)),
            confidence: .medium,
            point: GeoPoint(latitude: 37.5 + meters / 111_320, longitude: 127, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 5),
            isConfirmed: confirmed
        )
    }

    func testJitterSplitStayWithinFiftyMetersMerges() {
        let merged = PlaceStayMergeEngine.merging([
            stay(from: 0, to: 30, key: "a"),
            stay(north: 40, from: 35, to: 70, key: "b"),
        ])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.span, TimeSpan(start: start, end: start.addingTimeInterval(70 * 60)))
    }

    func testRegisteredPlaceWinsOverUnnamed() {
        let merged = PlaceStayMergeEngine.merging([
            stay(from: 0, to: 20, key: "37.5001,127.0000"),
            stay(north: 20, from: 22, to: 60, key: "frequent-home", name: "집"),
        ])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.placeKey, "frequent-home")
        XCTAssertEqual(merged.first?.displayName, "집")
        XCTAssertEqual(merged.first?.span.start, start)
    }

    func testNamedPlaceWinsOverUnnamedEvenWhenShorter() {
        let merged = PlaceStayMergeEngine.merging([
            stay(from: 0, to: 60, key: "x"),
            stay(north: 10, from: 62, to: 75, key: "y", name: "카페"),
        ])
        XCTAssertEqual(merged.map(\.displayName), ["카페"])
    }

    func testFarOrLateStaysStaySeparate() {
        XCTAssertEqual(PlaceStayMergeEngine.merging([
            stay(from: 0, to: 30), stay(north: 80, from: 32, to: 60),
        ]).count, 2)
        XCTAssertEqual(PlaceStayMergeEngine.merging([
            stay(from: 0, to: 30), stay(north: 10, from: 41, to: 60),
        ]).count, 2)
    }

    func testConfirmedPlaceIsNeverMergedAway() {
        let confirmed = stay(from: 0, to: 30, key: "c", name: "회의실", confirmed: true)
        let merged = PlaceStayMergeEngine.merging([confirmed, stay(north: 5, from: 31, to: 60, key: "d")])
        XCTAssertEqual(merged.count, 2)
        XCTAssertTrue(merged.contains(confirmed))
    }

    func testDifferentNamesRegisteredPlacesOrFloorsStaySeparate() {
        XCTAssertEqual(PlaceStayMergeEngine.merging([
            stay(from: 0, to: 30, key: "a", name: "카페"), stay(north: 10, from: 31, to: 60, key: "b", name: "서점"),
        ]).count, 2)
        XCTAssertEqual(PlaceStayMergeEngine.merging([
            stay(from: 0, to: 30, key: "frequent-a", name: "집"), stay(north: 10, from: 31, to: 60, key: "frequent-b", name: "작업실"),
        ]).count, 2)
        XCTAssertEqual(PlaceStayMergeEngine.merging([
            stay(from: 0, to: 30, floor: 2), stay(north: 5, from: 31, to: 60, floor: 5),
        ]).count, 2)
    }

    // MARK: - 위치가 끊긴 등록 지점 체류(PLG1126A01)

    private func silentReading(_ minute: Double, north meters: Double = 0) -> SensorReading {
        SensorReading(
            timestamp: start.addingTimeInterval(minute * 60),
            point: GeoPoint(latitude: 37.5 + meters / 111_320, longitude: 127, altitude: 0, horizontalAccuracy: 14, verticalAccuracy: 5)
        )
    }

    private var office: FrequentPlace {
        FrequentPlace(kind: .company, name: "회사", point: GeoPoint(latitude: 37.5, longitude: 127, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 5))
    }

    private func bridged(_ readings: [SensorReading], motion: [MotionActivityRecord] = [], existing: [PlaceStay] = []) -> [PlaceStay] {
        RegisteredPlaceSilentStay.applying(to: existing, readings: readings, frequentPlaces: [office], motionActivities: motion)
    }

    func testSilentHoursAtRegisteredPlaceBecomeOneStay() throws {
        let readings = [silentReading(0, north: 20), silentReading(3, north: 10), silentReading(6, north: 25), silentReading(171, north: 35)]
        let piece = stay(north: 15, from: 0, to: 4, key: "x", name: "확인된 위치", confirmed: true)
        let result = bridged(readings, existing: [piece])
        XCTAssertEqual(result.count, 1)
        let first = try XCTUnwrap(result.first)
        XCTAssertEqual(first.displayName, "회사")
        XCTAssertTrue(first.placeKey.hasPrefix("frequent-"))
        XCTAssertEqual(first.span, TimeSpan(start: start, end: start.addingTimeInterval(171 * 60)))
        XCTAssertTrue(first.isRegisteredFrequentPlace)
    }

    func testOverlappingSamePlacePiecesJoinTheBridgedStay() throws {
        let readings = [silentReading(0), silentReading(3), silentReading(6), silentReading(171)]
        let later = stay(north: 15, from: 170, to: 200, key: "x", name: "확인된 위치", confirmed: true)
        let result = bridged(readings, existing: [later])
        XCTAssertEqual(result.map(\.span), [TimeSpan(start: start, end: start.addingTimeInterval(200 * 60))])
    }

    func testShortPassOrLongWalkIsNotBridged() {
        XCTAssertTrue(bridged([silentReading(0), silentReading(165)]).isEmpty, "한 번 찍힌 것은 머문 것이 아니다")
        let present = [silentReading(0), silentReading(6), silentReading(171)]
        XCTAssertEqual(bridged(present).count, 1)
        let walk = MotionActivityRecord(
            span: TimeSpan(start: start.addingTimeInterval(3_600), end: start.addingTimeInterval(4_800)), motion: .walking, confidence: .high
        )
        XCTAssertTrue(bridged(present, motion: [walk]).isEmpty)
        let still = MotionActivityRecord(
            span: TimeSpan(start: start, end: start.addingTimeInterval(165 * 60)), motion: .stationary, confidence: .high
        )
        XCTAssertEqual(bridged([silentReading(0), silentReading(165)], motion: [still]).count, 1)
    }

    func testSilentStayUsesContinuousWalkingAndDistinctStationaryTime() {
        func activity(_ motion: MotionKind, _ from: Double, _ to: Double) -> MotionActivityRecord {
            MotionActivityRecord(span: TimeSpan(start: start.addingTimeInterval(from * 60),
                                                end: start.addingTimeInterval(to * 60)),
                                 motion: motion, confidence: .high)
        }
        let samples = [silentReading(0), silentReading(6), silentReading(171)]
        XCTAssertTrue(bridged(samples, motion: [activity(.running, 18, 26), activity(.walking, 10, 18)]).isEmpty)
        XCTAssertEqual(bridged(samples, motion: [activity(.running, 19, 27), activity(.walking, 10, 18)]).count, 1)
        let still = activity(.stationary, 0, 50)
        XCTAssertTrue(bridged([silentReading(0), silentReading(165)], motion: [still, still]).isEmpty)
    }

    func testSilenceIsNotBridgedWhenAwayTooLongOrDriven() {
        let there = [silentReading(0), silentReading(6), silentReading(171)]
        let drive = MotionActivityRecord(
            span: TimeSpan(start: start.addingTimeInterval(3_600), end: start.addingTimeInterval(4_200)), motion: .automotive, confidence: .high
        )
        XCTAssertTrue(bridged(there, motion: [drive]).isEmpty)
        XCTAssertTrue(bridged([silentReading(0), silentReading(7 * 60)]).isEmpty)
        XCTAssertTrue(bridged([silentReading(0), silentReading(165, north: 900)]).isEmpty)
        XCTAssertTrue(bridged([silentReading(0), silentReading(60)]).isEmpty)
    }
}
