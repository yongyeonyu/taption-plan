import Foundation
import XCTest
import TaptionLedgerCore
@testable import TaptionLedgerRules

/// 앱에서 옮긴 가계부 규칙(PKG1128A07)이 패키지 단독으로 동작하는지 본다. 자세한 표는 앱 시험(`LedgerTests` 등)에 있다.
final class LedgerRulesTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    func testCardMessageParses() throws {
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 20))!
        let draft = try XCTUnwrap(LedgerMessageParser.parse(
            "[Web발신]\n신한카드(1234)승인 홍*동 12,000원(일시불)11/10 12:30 스타벅스 누적1,234,000원",
            now: now, calendar: calendar))
        XCTAssertEqual(draft.amount, 12_000)
        XCTAssertEqual(draft.currency, "KRW")
        XCTAssertEqual(draft.merchant, "스타벅스")
        XCTAssertNil(LedgerMessageParser.parse("[광고] 신한카드 승인 이벤트 10,000원", now: now, calendar: calendar))
    }

    func testMemoAmountReadsCurrencyWords() {
        XCTAssertEqual(LedgerMemoAmount.find("라멘 1200엔")?.currency, "JPY")
        XCTAssertEqual(LedgerMemoAmount.find("커피 4500")?.currency, "KRW")
        XCTAssertNotEqual(LedgerMemoAmount.find("2000엔진 오일 교환")?.currency, "JPY")
    }

    func testBundledTollUnitsHaveUniqueCodes() {
        let codes = TollUnitBundled.units.map(\.code)
        XCTAssertFalse(codes.isEmpty)
        XCTAssertEqual(Set(codes).count, codes.count)
    }
}
