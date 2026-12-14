import Foundation
import XCTest
@testable import TaptionLedgerCore

/// TRP1111A01 U5: 환불을 원 지출에 붙인다. 여행·이름·금액은 전부 시험용 가짜다.
final class LedgerRefundTests: XCTestCase {
    private let day0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ hours: Double) -> Date { day0.addingTimeInterval(hours * 3_600) }
    private let trip = LedgerTrip(id: "t", name: "가짜 여행", start: Date(timeIntervalSince1970: 1_800_000_000),
                                  end: Date(timeIntervalSince1970: 1_800_000_000 + 86_400 * 3), members: ["A", "B", "C"])

    private func entry(_ amount: Double, _ hours: Double, kind: LedgerEntry.Kind = .expense, currency: String = "KRW", rate: Double = 1,
                       payer: String? = nil, shareNames: [String]? = nil, refundOf: UUID? = nil, tripID: String? = "t") -> LedgerEntry {
        var value = LedgerEntry(occurredAt: at(hours), amount: amount, currency: currency, amountKRW: amount * rate, kind: kind, title: "가짜")
        value.payer = payer
        value.shareNames = shareNames
        value.shareChosen = true
        value.tripID = tripID
        value.refundOf = refundOf
        return value
    }

    func testPartialRefundOfASharedHotelIsSplitAmongTheSameFourPeople() {
        let hotel = entry(400_000, 1)                                       // 내가 내고 넷이 나눔
        let refund = entry(100_000, 30, kind: .income, refundOf: hotel.id)
        let sheet = LedgerTripMath.sheet(trip, entries: [hotel, refund])
        XCTAssertEqual(sheet.myPaid, 300_000, "순액만 낸 돈")
        XCTAssertEqual(sheet.myCost, 75_000, "300k ÷ 4")
        XCTAssertEqual(sheet.otherIncome, 0, "환불은 내 수입이 아니다")
        XCTAssertEqual(sheet.sharedTotal, 300_000)
        XCTAssertEqual(sheet.balances["A"] ?? 0, -75_000, accuracy: 0.5)
        XCTAssertEqual(sheet.receivable, 225_000)
    }

    func testFullRefundRemovesTheCostAndKeepsSubsetSharers() {
        let taxi = entry(30_000, 1, payer: "A", shareNames: ["A", LedgerTrip.me])
        let refund = entry(30_000, 2, kind: .income, payer: "A", refundOf: taxi.id)
        let sheet = LedgerTripMath.sheet(trip, entries: [taxi, refund])
        XCTAssertEqual(sheet.myCost, 0)
        XCTAssertEqual(sheet.receivedFromOthers, 0, "A에게 받은 돈이 아니다")
        XCTAssertTrue(sheet.mine.isEmpty)
    }

    func testForeignRefundUsesTheOriginalRate() {
        let dinner = entry(10_000, 1, currency: "JPY", rate: 9, shareNames: [LedgerTrip.me])
        var refund = entry(2_000, 5, kind: .income, currency: "JPY", rate: 10, refundOf: dinner.id)   // 그날 환율이 달라도
        refund.shareNames = nil
        let applied = LedgerRefunds.applied([dinner, refund])
        XCTAssertEqual(applied.refundedKRW[dinner.id] ?? 0, 18_000, accuracy: 0.001)
        XCTAssertEqual(LedgerTripMath.sheet(trip, entries: [dinner, refund]).myCost, 72_000)
    }

    func testBadLinksCountAsPlainIncome() {
        let hotel = entry(100_000, 10)
        let early = entry(10_000, 5, kind: .income, refundOf: hotel.id)                    // 원 지출보다 앞
        let otherCurrency = entry(10, 11, kind: .income, currency: "USD", rate: 1_400, refundOf: hotel.id)
        let orphan = entry(5_000, 12, kind: .income, refundOf: UUID())
        let first = entry(80_000, 13, kind: .income, refundOf: hotel.id)
        let over = entry(30_000, 14, kind: .income, refundOf: hotel.id)                    // 누적 110k > 100k
        let otherTrip = entry(1_000, 15, kind: .income, refundOf: hotel.id, tripID: "다른")
        let applied = LedgerRefunds.applied([hotel, early, otherCurrency, orphan, first, over, otherTrip])
        XCTAssertEqual(applied.refundIDs, [first.id])
        XCTAssertEqual(applied.refundedKRW[hotel.id], 80_000)
        let sheet = LedgerTripMath.sheet(trip, entries: [hotel, early, otherCurrency, orphan, first, over])
        XCTAssertEqual(sheet.otherIncome, 10_000 + 14_000 + 5_000 + 30_000, "맞지 않는 연결은 예전처럼 수입")
        XCTAssertEqual(sheet.myPaid, 20_000)
    }

    func testCanceledRefundIsIgnoredAndCandidatesAreEarlierSameCurrencyExpenses() {
        let hotel = entry(100_000, 10)
        let lunch = entry(20_000, 20)
        let later = entry(9_000, 40)
        let yen = entry(1_000, 15, currency: "JPY", rate: 9)
        var canceled = entry(50_000, 30, kind: .income, refundOf: hotel.id)
        canceled.canceledAt = at(31)
        XCTAssertTrue(LedgerRefunds.applied([hotel, canceled]).refundIDs.isEmpty)
        let refund = entry(1_000, 30, kind: .income)
        XCTAssertEqual(LedgerRefunds.candidates(for: refund, in: [hotel, lunch, later, yen, canceled]).map(\.id), [lunch.id, hotel.id])
    }

    func testRefundLinkSurvivesCodingAndOldRowsReadWithoutIt() throws {
        let hotel = entry(100_000, 1)
        let refund = entry(10_000, 2, kind: .income, refundOf: hotel.id)
        let decoded = try JSONDecoder().decode(LedgerEntry.self, from: JSONEncoder().encode(refund))
        XCTAssertEqual(decoded.refundOf, hotel.id)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(refund)) as? [String: Any])
        object["refundOf"] = "not-a-uuid"
        let broken = try JSONDecoder().decode(LedgerEntry.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(broken.refundOf, "이상한 연결은 버리고 기록은 읽는다")
        object.removeValue(forKey: "refundOf")
        XCTAssertNil(try JSONDecoder().decode(LedgerEntry.self, from: JSONSerialization.data(withJSONObject: object)).refundOf)
    }
}
