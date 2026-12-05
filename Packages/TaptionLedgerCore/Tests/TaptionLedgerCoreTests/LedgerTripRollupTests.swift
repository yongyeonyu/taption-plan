import Foundation
import XCTest
@testable import TaptionLedgerCore

/// LTR1204A01: 일상 가계부의 달별 여행 묶음 줄. 여행·이름·금액은 전부 시험용 가짜다.
final class LedgerTripRollupTests: XCTestCase {
    private let day0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ days: Double) -> Date { day0.addingTimeInterval(days * 86_400) }
    private func trip(_ id: String, _ name: String, members: [String] = []) -> LedgerTrip {
        LedgerTrip(id: id, name: name, start: at(240), end: at(250), budgetKRW: 5_000_000, members: members)
    }
    private func spend(_ amount: Double, _ days: Double, trip: String?, kind: LedgerEntry.Kind = .expense, payer: String? = nil,
                       shareNames: [String]? = [LedgerTrip.me], transfer: LedgerTransfer? = nil) -> LedgerEntry {
        var entry = LedgerEntry(occurredAt: at(days), amount: amount, title: "가짜")
        entry.amountKRW = amount
        entry.kind = kind
        entry.payer = payer
        entry.tripID = trip
        entry.shareNames = shareNames
        entry.transfer = transfer
        return entry
    }

    func testPrepaidTicketCountsInTheMonthItWasPaidAndTheRestInTheTripMonth() {
        let europe = trip("eu", "유럽")
        let entries = [spend(2_000_000, 3, trip: "eu"), spend(3_000_000, 245, trip: "eu"), spend(50_000, 4, trip: nil)]
        let december = LedgerTripRollups.rollups(trips: [europe], entries: entries, from: at(0), to: at(30))
        XCTAssertEqual(december.map(\.amountKRW), [2_000_000])
        XCTAssertEqual(december.first?.entries.count, 1)
        let august = LedgerTripRollups.rollups(trips: [europe], entries: entries, from: at(240), to: at(270))
        XCTAssertEqual(august.map(\.amountKRW), [3_000_000])
        XCTAssertEqual(LedgerTripRollups.rollups(trips: [europe], entries: entries, from: at(60), to: at(90)), [])
        XCTAssertEqual(LedgerTripRollups.spentKRW(trips: [europe], entries: entries, before: at(240)), 2_000_000)
    }

    func testOnlyMyShareCountsAndTransfersAndAdvancesFromFriendsDoNot() {
        let japan = trip("jp", "일본", members: ["민수"])
        let entries = [
            spend(100_000, 1, trip: "jp", shareNames: nil),                     // 다 같이: 내 몫 5만
            spend(60_000, 1, trip: "jp", payer: "민수", shareNames: nil),        // 친구가 냄: 내 몫 3만
            spend(40_000, 2, trip: "jp", shareNames: ["민수"]),                 // 친구 것만: 0
            spend(10_000, 2, trip: "jp", kind: .income),                        // 환불: −1만
            spend(200_000, 2, trip: "jp", kind: .income, payer: "민수"),        // 친구에게 미리 받은 돈: 0
            spend(1_000_000, 0, trip: "jp", kind: .income, transfer: .init(kind: .funding, tripID: "jp")),
        ]
        let rollup = LedgerTripRollups.rollups(trips: [japan], entries: entries, from: at(0), to: at(30))
        XCTAssertEqual(rollup.map(\.amountKRW), [70_000])
        XCTAssertEqual(rollup.first?.entries.count, 5, "이체 짝 기록은 묶지 않는다")
        let sheet = LedgerTripMath.sheet(japan, entries: entries)
        XCTAssertEqual(rollup.first?.amountKRW, sheet.myCost - sheet.otherIncome, "여행 장부의 내 몫과 같은 셈")
    }

    func testCanceledEntriesCountZeroAndTripsSortByAmount() {
        var canceled = spend(500_000, 1, trip: "a")
        canceled.canceledAt = at(1)
        let entries = [canceled, spend(10_000, 1, trip: "a"), spend(90_000, 1, trip: "b"), spend(5_000, 1, trip: "gone")]
        let rollups = LedgerTripRollups.rollups(trips: [trip("a", "가"), trip("b", "나")], entries: entries, from: at(0), to: at(30))
        XCTAssertEqual(rollups.map(\.tripID), ["b", "a"])
        XCTAssertEqual(rollups.map(\.amountKRW), [90_000, 10_000])
    }
}
