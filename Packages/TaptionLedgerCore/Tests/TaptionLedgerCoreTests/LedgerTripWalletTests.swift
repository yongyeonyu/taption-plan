import Foundation
import TaptionLedgerCore
import XCTest

/// U10 지갑·선입선출 환율·카드 분리·환불 롤업 정합성 시험(TRP1215A01).
final class LedgerTripWalletTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_794_000_000)

    private var seoul: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return cal
    }

    private func at(day: Int, hour: Int = 12) -> Date {
        base.addingTimeInterval(Double(day) * 86_400 + Double(hour) * 3_600)
    }

    private func trip(budget: Double? = 1_000_000, members: [String] = []) -> LedgerTrip {
        LedgerTrip(id: "t1", name: "도쿄", start: at(day: 0), end: at(day: 4), budgetKRW: budget, members: members)
    }

    private func funding(_ amount: Double) -> LedgerEntry {
        LedgerEntry(
            occurredAt: at(day: 0, hour: 0), amount: amount, currency: "KRW", amountKRW: amount,
            kind: .income, category: .travel, title: "경비 받음", tripID: "t1",
            transfer: LedgerTransfer(kind: .funding, tripID: "t1")
        )
    }

    /// 대표 시나리오(U10): 예산 100만 원을 환전 40만 원으로 나누고, 현금 10만 원 + 카드 70만 원 쓰면 카드 잔액은 -10만 원.
    func testBudgetSplitIntoExchangedCashAndCardGoesNegativeWhenCardOverspends() {
        let t = trip(budget: 1_000_000)
        let exchange = LedgerExchange(occurredAt: at(day: -2), currency: "JPY", amount: 40_000, krwPerUnit: 10)
        let cashMeal = LedgerEntry(
            occurredAt: at(day: 1, hour: 12), amount: 10_000, currency: "JPY", amountKRW: 100_000,
            title: "라멘", tripID: t.id, paymentMethod: .cash
        )
        let cardHotel = LedgerEntry(
            occurredAt: at(day: 1, hour: 18), amount: 70_000, currency: "JPY", amountKRW: 700_000,
            title: "호텔", tripID: t.id, paymentMethod: .card
        )

        // 카드 결제는 환전 현금 묶음에서 쓰지 않는다.
        XCTAssertTrue(LedgerExchangeLots.isSpend(cashMeal))
        XCTAssertFalse(LedgerExchangeLots.isSpend(cardHotel))

        let wallet = LedgerTripWallet.make(
            trip: t, preferredCurrency: "JPY",
            entries: [funding(1_000_000), cashMeal, cardHotel],
            exchanges: [exchange],
            calendar: seoul
        )
        XCTAssertTrue(wallet.hasBudget)
        XCTAssertEqual(wallet.cashSpentKRW, 100_000)
        XCTAssertEqual(wallet.cardSpentKRW, 700_000)
        XCTAssertEqual(wallet.unspentForeignKRW, 300_000)
        XCTAssertEqual(wallet.cardRemainingKRW, -100_000)

        let jpy = wallet.primaryForeignPocket
        XCTAssertEqual(jpy?.currency, "JPY")
        XCTAssertEqual(jpy?.remainingCash, 30_000)
        XCTAssertEqual(jpy?.remainingCostKRW, 300_000)
        XCTAssertEqual(jpy?.spentCash, 10_000)
        XCTAssertEqual(jpy?.spentCard, 70_000)
        XCTAssertEqual(jpy?.averageRateKRW ?? 0, 10, accuracy: 0.0001)
    }

    /// 대표 결정(2026-12-15): 1,500원에 10달러, 뒤이어 1,700원에 10달러 환전하면 앞선 10달러는 1,500원, 이후부터 1,700원(선입선출),
    /// 지갑에는 남은 외화의 가중평균 참고 단가를 보인다.
    func testFIFORateAllocationAndWeightedAverageDisplay() {
        let lot1 = LedgerExchange(occurredAt: at(day: -3), currency: "USD", amount: 10, krwPerUnit: 1_500)
        let lot2 = LedgerExchange(occurredAt: at(day: 1, hour: 9), currency: "USD", amount: 10, krwPerUnit: 1_700)
        let spend15 = LedgerEntry(
            occurredAt: at(day: 1, hour: 15), amount: 15, currency: "USD", amountKRW: nil,
            title: "식사", tripID: "t1", paymentMethod: .cash
        )

        let covers = LedgerExchangeLots.allocate(LedgerExchangeLots.spends([spend15]), lots: [lot1, lot2])
        XCTAssertEqual(LedgerExchangeLots.krw(amount: 15, cover: covers[spend15.id], fallback: nil), 10 * 1_500 + 5 * 1_700)

        var priced = spend15
        priced.amountKRW = 10 * 1_500 + 5 * 1_700
        let wallet = LedgerTripWallet.make(
            trip: trip(budget: nil), preferredCurrency: "USD",
            entries: [priced], exchanges: [lot1, lot2], calendar: seoul
        )
        XCTAssertFalse(wallet.hasBudget)
        XCTAssertNil(wallet.cardRemainingKRW)
        XCTAssertEqual(wallet.primaryForeignPocket?.remainingCash, 5)
        XCTAssertEqual(wallet.primaryForeignPocket?.remainingCostKRW, 8_500)
        XCTAssertEqual(wallet.primaryForeignPocket?.averageRateKRW ?? 0, 1_700, accuracy: 0.0001)
    }

    /// 현금 외화 지출을 환불 연결하면 환전 잔액과 지갑 남은 현금이 되돌아온다.
    func testRefundedCashExpenseRestoresExchangedCashAndRollupMatchesMyShare() {
        let t = trip(budget: 500_000, members: ["민수"])
        let exchange = LedgerExchange(occurredAt: at(day: -1), currency: "JPY", amount: 20_000, krwPerUnit: 10)
        let dinner = LedgerEntry(
            occurredAt: at(day: 1, hour: 19), amount: 10_000, currency: "JPY", amountKRW: 100_000,
            title: "저녁", tripID: t.id, shareNames: nil, paymentMethod: .cash
        )
        var refund = LedgerEntry(
            occurredAt: at(day: 2, hour: 10), amount: 10_000, currency: "JPY", amountKRW: 110_000,
            kind: .income, title: "저녁 환불", tripID: t.id
        )
        refund.refundOf = dinner.id

        let entries = [funding(500_000), dinner, refund]
        let wallet = LedgerTripWallet.make(trip: t, preferredCurrency: "JPY", entries: entries, exchanges: [exchange], calendar: seoul)
        XCTAssertEqual(wallet.primaryForeignPocket?.remainingCash, 20_000)
        XCTAssertEqual(wallet.cashSpentKRW, 0)

        // 일상 가계부 여행 묶음 줄(LedgerTripRollups)도 2인 공동 지출 전액 환불 시 내 몫 0원(기존 -5만 원 오류 수정).
        let rollups = LedgerTripRollups.rollups(trips: [t], entries: entries, from: at(day: 0), to: at(day: 5))
        XCTAssertEqual(rollups.first?.amountKRW, 0)
        XCTAssertEqual(LedgerTripRollups.spentKRW(trips: [t], entries: entries, before: at(day: 5)), 0)
    }

    /// 결제 수단 안전 디코드: 없는 옛 JSON은 nil(`effectivePaymentMethod`가 출처 기준), 잘못된 값은 nil로 복구.
    func testPaymentMethodSafeDecode() throws {
        var entry = LedgerEntry(occurredAt: at(day: 0), amount: 5_000, title: "커피", paymentMethod: .card)
        let data = try JSONEncoder().encode(entry)
        XCTAssertEqual(try JSONDecoder().decode(LedgerEntry.self, from: data).paymentMethod, .card)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["paymentMethod"] = "crypto"
        let broken = try JSONDecoder().decode(LedgerEntry.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(broken.paymentMethod)
        XCTAssertEqual(broken.effectivePaymentMethod, .cash)

        entry.paymentMethod = nil
        entry.source = .message
        XCTAssertEqual(entry.effectivePaymentMethod, .card)
    }
}
