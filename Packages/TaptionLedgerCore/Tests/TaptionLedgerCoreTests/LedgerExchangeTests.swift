import Foundation
import XCTest
@testable import TaptionLedgerCore

/// L8(대표 결정 2026-11-24): 환전한 돈은 다 쓸 때까지 그 환율, 다 쓰면 하루 환율.
final class LedgerExchangeTests: XCTestCase {
    private let day0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ hours: Double) -> Date { day0.addingTimeInterval(hours * 3_600) }
    private func spend(_ amount: Double, _ hours: Double, currency: String = "USD") -> LedgerExchangeLots.Spend {
        LedgerExchangeLots.Spend(id: UUID(), occurredAt: at(hours), createdAt: at(hours), currency: currency, amount: amount)
    }
    private func lot(_ amount: Double, rate: Double, _ hours: Double, currency: String = "USD") -> LedgerExchange {
        LedgerExchange(occurredAt: at(hours), currency: currency, amount: amount, krwPerUnit: rate, createdAt: at(hours))
    }

    func testFirstLotLastsUntilUsedThenNextLotThenDailyRate() throws {
        let lots = [lot(100, rate: 1_300, 0), lot(50, rate: 1_400, 10)]
        let a = spend(60, 1), b = spend(60, 2), c = spend(30, 11), d = spend(40, 12)
        let covers = LedgerExchangeLots.allocate([a, b, c, d], lots: lots)
        XCTAssertEqual(covers[a.id], .init(covered: 60, krw: 78_000))
        // b: 첫 환전의 남은 40만 덮는다(둘째 환전은 그 뒤에 했다).
        XCTAssertEqual(covers[b.id], .init(covered: 40, krw: 52_000))
        XCTAssertEqual(covers[c.id], .init(covered: 30, krw: 42_000))
        XCTAssertEqual(covers[d.id], .init(covered: 20, krw: 28_000))
        XCTAssertEqual(LedgerExchangeLots.krw(amount: 60, cover: covers[b.id], fallback: 1_350), 52_000 + 20 * 1_350)
        XCTAssertEqual(LedgerExchangeLots.krw(amount: 40, cover: covers[d.id], fallback: 1_350), 28_000 + 20 * 1_350)
        XCTAssertNil(LedgerExchangeLots.krw(amount: 40, cover: covers[d.id], fallback: nil), "덮지 못한 몫의 환율을 모르면 비운다")
        let left = LedgerExchangeLots.remaining([a, b, c, d], lots: lots)
        XCTAssertEqual(left[lots[0].id], 0)
        XCTAssertEqual(left[lots[1].id], 0)
    }

    func testSpendBeforeExchangeAndOtherCurrenciesAreNotCovered() {
        let lots = [lot(100, rate: 1_300, 5)]
        let early = spend(10, 1), yen = spend(500, 6, currency: "JPY"), later = spend(10, 6)
        let covers = LedgerExchangeLots.allocate([early, yen, later], lots: lots)
        XCTAssertNil(covers[early.id])
        XCTAssertNil(covers[yen.id])
        XCTAssertEqual(covers[later.id], .init(covered: 10, krw: 13_000))
        XCTAssertEqual(LedgerExchangeLots.remaining([early, yen, later], lots: lots)[lots[0].id], 90)
        XCTAssertEqual(LedgerExchangeLots.krw(amount: 10, cover: nil, fallback: 1_350), 13_500)
    }

    func testOnlyMyCashSpendsUseExchangedMoney() {
        func entry(_ change: (inout LedgerEntry) -> Void) -> LedgerEntry {
            var value = LedgerEntry(occurredAt: at(1), amount: 10, title: "x")
            value.currency = "USD"
            change(&value)
            return value
        }
        XCTAssertTrue(LedgerExchangeLots.isSpend(entry { _ in }))
        XCTAssertTrue(LedgerExchangeLots.isSpend(entry { $0.payer = LedgerTrip.me }))
        XCTAssertFalse(LedgerExchangeLots.isSpend(entry { $0.payer = "민수" }))
        XCTAssertFalse(LedgerExchangeLots.isSpend(entry { $0.source = .message }), "카드 알림은 현금이 아니다")
        XCTAssertFalse(LedgerExchangeLots.isSpend(entry { $0.kind = .income }))
        XCTAssertFalse(LedgerExchangeLots.isSpend(entry { $0.canceledAt = at(2) }))
        XCTAssertFalse(LedgerExchangeLots.isSpend(entry { $0.currency = "KRW" }))
    }

    func testManualRateYieldsToServerOnceAnExchangeExists() {
        let table = LedgerFX.Table(base: "EUR", rates: ["EUR": 1, "KRW": 1_500, "USD": 1.1], day: "2026-11-24")
        let manual = ["USD": 1_000.0]
        XCTAssertEqual(LedgerFX.krwPerUnit("USD", table: table, manual: manual, exchanges: []), 1_000, "환전이 없으면 예전처럼")
        let server = 1_500 / 1.1
        XCTAssertEqual(try XCTUnwrap(LedgerFX.krwPerUnit("USD", table: table, manual: manual, exchanges: [lot(10, rate: 1_300, 0)])), server, accuracy: 0.001)
        XCTAssertEqual(LedgerFX.krwPerUnit("USD", table: table, manual: manual, exchanges: [lot(10, rate: 1_300, 0, currency: "JPY")]), 1_000)
        XCTAssertEqual(LedgerFX.krwPerUnit("USD", table: table, manual: manual, exchanges: [lot(0, rate: 1_300, 0)]), 1_000, "금액 없는 환전은 없는 것")
    }

    func testExchangeDecodesAndSkipsBadLots() throws {
        let value = lot(100, rate: 1_300, 0)
        let decoded = try JSONDecoder().decode(LedgerExchange.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(decoded, value)
        let old = Data(#"{"id":"\#(UUID().uuidString)","occurredAt":0,"currency":"usd","amount":5,"krwPerUnit":1300,"later":true}"#.utf8)
        let read = try JSONDecoder().decode(LedgerExchange.self, from: old)
        XCTAssertEqual(read.currency, "USD")
        XCTAssertEqual(read.createdAt, read.occurredAt)
        XCTAssertTrue(LedgerExchangeLots.allocate([spend(5, 1)], lots: [lot(5, rate: .nan, 0), lot(-1, rate: 1_300, 0)]).isEmpty)
    }
}
