import Foundation
import XCTest
@testable import TaptionLedgerCore

/// 서머타임이 끝나는 날(25시간)에도 여행 끝·환율 기한이 다음 0시인지 본다(DBG1212A01).
final class LedgerDSTDayEndTests: XCTestCase {
    private let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "America/New_York")!
        return value
    }()
    private func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    func testTripEndingOnFallBackDayLastsUntilNextMidnight() {
        // 2026-11-01은 뉴욕 서머타임이 끝나 25시간인 날이다.
        let trip = LedgerTrip(id: "t", name: "여행", start: date(1, 0), end: date(1, 0))
        let lateEvening = date(1, 23)
        XCTAssertFalse(trip.hasEnded(asOf: lateEvening, calendar: calendar), "11월 1일 23시는 아직 여행 마지막 날")
        XCTAssertTrue(trip.hasEnded(asOf: date(2, 0), calendar: calendar))
    }

    func testManualRateWindowEndsAtNextMidnightOnFallBackDay() {
        let trip = LedgerTrip(id: "t", name: "여행", start: date(1, 0), end: date(1, 0))
        XCTAssertEqual(LedgerManualRateWindow.until(for: date(1, 12), tripID: "t", trips: [trip], calendar: calendar), date(2, 0))
        XCTAssertEqual(LedgerManualRateWindow.until(for: date(1, 12), tripID: nil, trips: [], calendar: calendar), date(2, 0))
    }
}
