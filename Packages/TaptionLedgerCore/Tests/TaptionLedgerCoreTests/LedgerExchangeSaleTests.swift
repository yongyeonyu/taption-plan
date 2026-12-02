import Foundation
import XCTest
@testable import TaptionLedgerCore

final class LedgerExchangeSaleTests: XCTestCase {
    private let day0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ hours: Double) -> Date { day0.addingTimeInterval(hours * 3_600) }
    private func lot(_ amount: Double, rate: Double, _ hours: Double) -> LedgerExchange {
        LedgerExchange(occurredAt: at(hours), currency: "JPY", amount: amount, krwPerUnit: rate, createdAt: at(hours))
    }

    func testLeftoverUsesCostOfTheLotsStillHeld() {
        let spend = LedgerExchangeLots.Spend(id: UUID(), occurredAt: at(5), createdAt: at(5), currency: "JPY", amount: 12_000)
        let left = LedgerExchangeLots.leftovers([spend], lots: [lot(10_000, rate: 9, 0), lot(10_000, rate: 10, 1)])
        XCTAssertEqual(left, [.init(currency: "JPY", amount: 8_000, costKRW: 80_000)])
    }

    func testSaleTakesTheLeftoverAndReportsOnlyTheDifference() {
        let lots = [lot(12_000, rate: 9, 0)]
        let sale = LedgerExchangeSale(occurredAt: at(5), currency: "jpy", amount: 12_000, receivedKRW: 105_000, tripID: "t", createdAt: at(5))
        let cover = LedgerExchangeLots.allocate([sale.spend], lots: lots)[sale.id]
        XCTAssertEqual(sale.profitKRW(cover: cover), -3_000)
        XCTAssertEqual(LedgerExchangeLots.leftovers([sale.spend], lots: lots), [])
        XCTAssertEqual(sale.profitKRW(cover: nil), 0)
        XCTAssertEqual(sale.profitKRW(cover: .init(covered: 6_000, krw: 54_000)), -1_500)
    }

    func testSameCurrencyShowsOnlyOnTheLatestStartedTripFromItsLastDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func trip(_ id: String, _ from: Double, _ to: Double) -> LedgerTrip {
            LedgerTrip(id: id, name: id, start: at(from * 24), end: at(to * 24))
        }
        let a = trip("a", 0, 3), b = trip("b", 30, 33)
        let entries = [a, b].map { trip -> LedgerEntry in
            var entry = LedgerEntry(occurredAt: trip.start, amount: 10, title: "x")
            entry.currency = "JPY"
            entry.tripID = trip.id
            return entry
        }
        func shown(_ trip: LedgerTrip, _ day: Double) -> Set<String> {
            LedgerLeftoverPolicy.currencies(for: trip, trips: [a, b], entries: entries, lots: [], now: at(day * 24), calendar: calendar)
        }
        XCTAssertEqual(shown(a, 2), [])
        XCTAssertEqual(shown(a, 3), ["JPY"])
        XCTAssertEqual(shown(a, 40), [])
        XCTAssertEqual(shown(b, 40), ["JPY"])
    }
}
