import XCTest
@testable import TaptionLedgerRules

/// 1천조 이상 금액은 금액으로 읽지 않는다(REL1130A04). 20자리 숫자가 지출 확인 문구·항공권·숙박 연결에서
/// `Int`로 바뀌며 앱을 멈추던 것. 아무 자릿수의 숫자를 넣어도 읽은 금액은 상한 아래의 유한한 양수다.
final class LedgerAmountLimitTests: XCTestCase {
    func testHugeAmountsAreNotAmounts() {
        XCTAssertNil(LedgerMemoAmount.find("커피 99999999999999999999원"))
        XCTAssertNil(LedgerMemoAmount.find("₩100000000000000000"))
        XCTAssertTrue(LedgerMessageParser.wonAmounts("승인 99999999999999999999원 일시불").isEmpty)
        XCTAssertNil(LedgerMessageParser.number("1e400"))
        XCTAssertNil(LedgerMessageParser.number("1000000000000000"), "1천조 정확히는 받지 않는다")
        XCTAssertEqual(LedgerMessageParser.number("999,999,999,999,999"), 999_999_999_999_999)
        XCTAssertEqual(LedgerMemoAmount.find("커피 4,500원")?.amount, 4_500)
    }

    func testAnyDigitCountGivesBoundedAmountOrNothing() {
        var state: UInt64 = 0x1130_A04
        func next() -> UInt64 { state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return state >> 33 }
        for _ in 0..<2_000 {
            let digits = String((0..<(1 + Int(next() % 30))).map { _ in Character(String(next() % 10)) })
            for line in ["점심 \(digits)원", "승인 \(digits)원 일시불", "₩\(digits)"] {
                if let found = LedgerMemoAmount.find(line) {
                    XCTAssertTrue(found.amount.isFinite && found.amount > 0 && found.amount < LedgerMessageParser.maximumAmount, line)
                }
                for amount in LedgerMessageParser.wonAmounts(line) {
                    XCTAssertTrue(amount.value < LedgerMessageParser.maximumAmount, line)
                }
            }
        }
    }
}
