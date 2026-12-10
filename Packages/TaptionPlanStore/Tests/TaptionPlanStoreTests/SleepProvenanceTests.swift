import Foundation
import XCTest
import TaptionPlanCore
import TaptionPlanStore

/// 수면 기록의 출처 구분(SLP1210A01). 휴대폰 추정만 화면에 「추정」을 붙인다.
final class SleepProvenanceTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 815_900_000)

    private func sleep(
        title: String = "수면",
        source: ActualSource,
        behavior: String? = nil,
        modelVersion: String? = nil
    ) -> ActualRecord {
        ActualRecord(
            planID: nil,
            title: title,
            categoryID: "sleep",
            startedAt: start,
            endedAt: start.addingTimeInterval(7 * 3_600),
            source: source,
            behavior: behavior,
            modelVersion: modelVersion
        )
    }

    func testWatchAndHealthKitSleepAreDirectMeasurements() {
        XCTAssertEqual(SleepProvenance.of(sleep(source: .appleWatch)), .appleWatch)
        XCTAssertEqual(SleepProvenance.of(sleep(source: .healthKit)), .healthKit)
        XCTAssertFalse(SleepProvenance.of(sleep(source: .appleWatch)).isEstimate)
        XCTAssertEqual(SleepProvenance.displayTitle(for: sleep(source: .appleWatch), language: .korean), "수면")
        XCTAssertNil(SleepProvenance.evidenceNote(for: sleep(source: .healthKit), language: .korean))
    }

    func testPhoneEstimatesCarryTheEstimatedSuffix() {
        let scored = sleep(source: .motion, behavior: "sleep-score", modelVersion: "classifier-v1/sleep-score")
        XCTAssertEqual(SleepProvenance.of(scored), .phoneEstimate)
        XCTAssertTrue(SleepProvenance.of(scored).isEstimate)
        XCTAssertEqual(SleepProvenance.displayTitle(for: scored, language: .korean), "수면 · 추정")
        XCTAssertEqual(SleepProvenance.displayTitle(for: scored, language: .english), "수면 · estimated")
        XCTAssertNotNil(SleepProvenance.evidenceNote(for: scored, language: .korean))
    }

    func testOldPhoneSleepBehaviorsAreStillEstimates() {
        for behavior in ["iphone-sleep", "charging-inactivity-sleep", "sleep-rule"] {
            XCTAssertEqual(SleepProvenance.of(sleep(source: .motion, behavior: behavior)), .phoneEstimate, behavior)
        }
        // behavior가 없는 옛 기록도 수면이면 추정으로 본다.
        XCTAssertEqual(SleepProvenance.of(sleep(source: .motion)), .phoneEstimate)
    }

    func testUserTypedSleepKeepsItsOwnTitle() {
        let manual = sleep(title: "낮잠", source: .manual)
        XCTAssertEqual(SleepProvenance.of(manual), .userRecord)
        XCTAssertEqual(SleepProvenance.displayTitle(for: manual, language: .korean), "낮잠")
    }

    func testTitleIsNotDoubledWhenItAlreadySaysEstimated() {
        let already = sleep(title: "수면 · 추정", source: .motion, behavior: "sleep-score")
        XCTAssertEqual(SleepProvenance.displayTitle(for: already, language: .korean), "수면 · 추정")
    }
}
