import Foundation
import XCTest
@testable import TaptionLedgerCore

/// FXW1124A01(대표 결정 2026-11-24 「그 여행 동안만」): 직접 넣은 환율은 그 여행이 끝나면 쓰지 않는다.
final class LedgerManualRateWindowTests: XCTestCase {
    private var calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return value
    }()
    private func day(_ d: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }
    private lazy var bangkok = LedgerTrip(id: "bkk", name: "방콕", start: day(1, 0), end: day(5, 0))
    private lazy var tokyo = LedgerTrip(id: "tyo", name: "도쿄", start: day(20, 0), end: day(23, 0))

    func testRateLastsUntilTheEndOfTheTripItWasEnteredIn() {
        let until = LedgerManualRateWindow.until(for: day(2), tripID: nil, trips: [bangkok, tokyo], calendar: calendar)
        XCTAssertEqual(until, calendar.startOfDay(for: day(6)), "여행 마지막 날까지")
        let rates = ["THB": 40.0]
        XCTAssertEqual(LedgerManualRateWindow.active(rates, until: ["THB": until], trips: [bangkok, tokyo], now: day(5, 23), calendar: calendar), rates)
        XCTAssertTrue(LedgerManualRateWindow.active(rates, until: ["THB": until], trips: [bangkok, tokyo], now: day(6, 1), calendar: calendar).isEmpty,
                      "여행이 끝나면 서버 환율")
    }

    func testChosenTripWinsAndNextTripIsUsedBeforeItStarts() {
        XCTAssertEqual(LedgerManualRateWindow.until(for: day(2), tripID: "tyo", trips: [bangkok, tokyo], calendar: calendar),
                       calendar.startOfDay(for: day(24)))
        XCTAssertEqual(LedgerManualRateWindow.until(for: day(10), tripID: nil, trips: [bangkok, tokyo], calendar: calendar),
                       calendar.startOfDay(for: day(24)), "여행 사이에 넣으면 다음 여행 동안")
    }

    func testWithoutTripOnlyThatDayAndOldValuesNeedAnOpenTrip() {
        XCTAssertEqual(LedgerManualRateWindow.until(for: day(10), tripID: nil, trips: [], calendar: calendar), calendar.startOfDay(for: day(11)))
        let legacy = ["USD": 1_400.0]
        XCTAssertEqual(LedgerManualRateWindow.active(legacy, until: [:], trips: [bangkok], now: day(3), calendar: calendar), legacy, "기한 없는 예전 값은 여행 중에는 그대로")
        XCTAssertTrue(LedgerManualRateWindow.active(legacy, until: [:], trips: [bangkok], now: day(8), calendar: calendar).isEmpty)
        XCTAssertTrue(LedgerManualRateWindow.active(["USD": 0], until: [:], trips: [bangkok], now: day(3), calendar: calendar).isEmpty)
    }
}
