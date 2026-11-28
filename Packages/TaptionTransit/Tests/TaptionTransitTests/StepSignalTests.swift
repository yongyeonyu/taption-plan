import XCTest
import TaptionPlanCore
import TaptionPlanStore
@testable import TaptionTransit

/// REL1128A01(D9): 걸음 거리도 걸음 수처럼 구간과 겹치는 비율만큼만 센다.
final class StepSignalTests: XCTestCase {
    func testHealthDistanceIsScaledByTheOverlapWithTheSpan() {
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let record = AppleMovementEvidence(
            span: TimeSpan(start: start, end: start.addingTimeInterval(3_600)),
            source: .iPhone, kind: .steps, stepCount: 6_000, distanceMeters: 3_600, sourceName: "fixture"
        )
        let signal = TravelModeClassifier().stepSignal(
            readings: [], evidence: [record],
            inside: TimeSpan(start: start, end: start.addingTimeInterval(60))
        )
        XCTAssertEqual(signal.healthPhoneCount, 100)
        XCTAssertEqual(signal.distanceMeters, 60, accuracy: 0.001)
    }

    /// 머문 기록 추리기는 하루치(수만 건)에서도 금방 끝나고, 겹친 기록은 한 번만 남긴다.
    func testAppendingNewReadingsSkipsDuplicatesAndStaysLinear() {
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let base = (0..<40_000).map { SensorReading(timestamp: start.addingTimeInterval(Double($0))) }
        let extra = Array(base.suffix(100)) + (0..<40_000).map { SensorReading(timestamp: start.addingTimeInterval(Double(50_000 + $0))) }
        let began = Date()
        let merged = TravelModeClassifier.appendingNew(extra, to: base)
        XCTAssertLessThan(Date().timeIntervalSince(began), 2)
        XCTAssertEqual(merged.count, 80_000)
        XCTAssertEqual(merged.prefix(40_000).map(\.id), base.map(\.id))
    }
}
