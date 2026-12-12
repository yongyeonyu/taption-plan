import XCTest
import TaptionPlanCore
import TaptionPlanStore
@testable import TaptionDayEngine

/// 아이폰·워치 누적 걸음을 섞어 재지 않는지, 중복 id 머묾에도 멈추지 않는지 본다(DBG1212A01).
final class DeviceStepMixingTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    /// 워치(작은 누적값)가 먼저, 아이폰(큰 누적값)이 나중에 오면 섞어 잴 때 수천 걸음이 생긴다.
    private func mixedReadings(minutes: Int) -> [SensorReading] {
        (0...minutes).flatMap { minute -> [SensorReading] in
            let time = base.addingTimeInterval(Double(minute) * 60)
            return [
                SensorReading(timestamp: time, stepCount: 200 + minute, sourceDevice: .appleWatch),
                SensorReading(timestamp: time.addingTimeInterval(1), stepCount: 5_000 + minute, sourceDevice: .iPhone)
            ]
        }
    }

    func testRailStepsPerMinuteCountsEachDeviceSeparately() {
        let readings = mixedReadings(minutes: 10)
        let rate = RailJourneyRecognizer.stepsPerMinute(readings)
        XCTAssertLessThan(rate, 2)
        XCTAssertGreaterThan(rate, 0)
    }

    func testRailStepsPerMinuteUsesSpanOfStepReadingsOnly() {
        // 걸음이 없는 표본이 시간 폭을 늘리지 않는다.
        var readings = [
            SensorReading(timestamp: base, stepCount: 0, sourceDevice: .iPhone),
            SensorReading(timestamp: base.addingTimeInterval(120), stepCount: 200, sourceDevice: .iPhone)
        ]
        readings.append(SensorReading(timestamp: base.addingTimeInterval(1_200)))
        XCTAssertEqual(RailJourneyRecognizer.stepsPerMinute(readings), 100, accuracy: 0.001)
    }

    func testMotionFamilyIgnoresFakeIncreaseFromMixedDevices() {
        let span = TimeSpan(start: base, end: base.addingTimeInterval(600))
        let segment = TravelSegment(
            mode: .walking,
            span: span,
            distanceMeters: 3_000,
            confidence: .medium,
            evidence: []
        )
        let activity = MotionActivityRecord(span: span, motion: .automotive, confidence: .high)
        let result = AppleDeviceGroundTruthEngine.enforcingMotionFamily(
            [segment],
            activities: [activity],
            readings: mixedReadings(minutes: 10)
        )
        XCTAssertEqual(result.first?.mode, .car)
    }

    func testCorrectionRecordingToleratesDuplicatePlaceIDs() {
        let id = UUID()
        let places = [
            PlaceStay(
                id: id,
                placeKey: "first",
                displayName: "A",
                span: TimeSpan(start: base, end: base.addingTimeInterval(60)),
                confidence: .high
            ),
            PlaceStay(
                id: id,
                placeKey: "second",
                displayName: "B",
                span: TimeSpan(start: base, end: base.addingTimeInterval(60)),
                confidence: .high
            )
        ]
        let segment = TravelSegment(
            fromPlaceID: id,
            mode: .walking,
            span: TimeSpan(start: base.addingTimeInterval(60), end: base.addingTimeInterval(600)),
            distanceMeters: 500,
            confidence: .medium,
            evidence: []
        )
        let corrections = MovementCorrectionEngine.recording(
            mode: .bus,
            for: segment,
            places: places,
            existing: []
        )
        XCTAssertEqual(corrections.first?.fromPlaceKey, "first")
    }
}
