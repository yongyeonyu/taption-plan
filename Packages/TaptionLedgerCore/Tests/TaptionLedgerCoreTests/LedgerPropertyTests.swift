import Foundation
import XCTest
@testable import TaptionLedgerCore

/// 돈 계산 속성 시험(PBT1130A01). 정해진 씨앗의 무작위 입력 수천 개로 「늘 참이어야 하는 것」을 확인한다.
/// 실패하면 씨앗과 회차가 메시지에 남아 같은 입력을 다시 만들 수 있다. 회차는 `LEDGER_PBT_RUNS`로 늘린다.
/// 예전에 고친 돈 버그를 일반 규칙으로 바꿔 담았다:
/// - STL1111A01 잔액 합은 늘 0, 몫의 합은 지출과 같음
/// - REV1117A04 낸 사람 끝 빈칸, RVW1124A02 겹친 이름에도 죽지 않음
/// - LCN1111A01 취소된 결제는 합계에서 빠짐, TSA1117A01 표지 없는 자동 기록은 나만
/// - L8 환전 선입선출(환전 전 지출은 덮지 않음, 남은 돈 + 쓴 돈 = 받은 돈)
final class LedgerPropertyTests: XCTestCase {
    private static let runs = ProcessInfo.processInfo.environment["LEDGER_PBT_RUNS"].flatMap(Int.init) ?? 2_000
    private static let seed: UInt64 = 0x5EED_1130

    // MARK: - 무작위 만들기

    /// SplitMix64: 기기·판이 달라도 같은 씨앗이면 같은 수열.
    struct Gen {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func int(_ range: ClosedRange<Int>) -> Int {
            let width = UInt64(range.upperBound - range.lowerBound) + 1
            return range.lowerBound + Int(next() % width)
        }
        mutating func bool(_ chance: Double = 0.5) -> Bool { Double(next() % 10_000) / 10_000 < chance }
        mutating func pick<T>(_ items: [T]) -> T { items[int(0...(items.count - 1))] }
        mutating func shuffled<T>(_ items: [T]) -> [T] {
            var copy = items
            guard copy.count > 1 else { return copy }
            for i in stride(from: copy.count - 1, to: 0, by: -1) { copy.swapAt(i, int(0...i)) }
            return copy
        }
        mutating func uuid() -> UUID {
            let a = next(), b = next()
            return withUnsafeBytes(of: (a, b)) { UUID(uuid: $0.load(as: uuid_t.self)) }
        }
        /// 원화: 대개 보통 금액, 가끔 0·1원·아주 큰 값·소수.
        mutating func won() -> Double {
            switch int(0...9) {
            case 0: return 0
            case 1: return Double(int(1...9))
            case 2: return Double(int(1...9_999_999_999))
            case 3: return Double(int(1...999_999)) + Double(int(0...99)) / 100
            default: return Double(int(1...300) * 100)
            }
        }
    }

    private func forAll(_ name: String, _ body: (inout Gen, Int) throws -> Void) rethrows {
        var gen = Gen(state: Self.seed ^ UInt64(abs(name.hashValueStable)))
        for run in 0..<Self.runs { try body(&gen, run) }
    }

    private let base = Date(timeIntervalSince1970: 1_800_000_000)
    // 끝 빈칸·겹침·「나」 표기까지 섞는다.
    private let names = ["민수", "지영", "민수 ", " 지영", "Ann", "@me", "철수", "영희"]

    private func entry(_ g: inout Gen, trip: String, people: [String]) -> LedgerEntry {
        let kind: LedgerEntry.Kind = g.bool(0.85) ? .expense : .income
        let amount = g.won()
        var e = LedgerEntry(
            occurredAt: base.addingTimeInterval(Double(g.int(0...864_000))), amount: amount, amountKRW: g.bool(0.95) ? amount : nil,
            kind: kind, title: "t", payer: g.bool(0.4) ? nil : g.pick(people + names), tripID: g.bool(0.9) ? trip : "other",
            source: g.pick([.manual, .assistant, .message, .receipt]),
            shareNames: g.bool(0.4) ? nil : (g.bool(0.1) ? [] : Array(g.shuffled(people + names).prefix(g.int(1...4)))),
            transfer: g.bool(0.05) ? LedgerTransfer(kind: g.pick([.funding, .settlement]), tripID: trip) : nil,
            canceledAt: g.bool(0.1) ? base : nil
        )
        e.shareChosen = g.bool(0.3) ? true : (g.bool(0.5) ? false : nil)
        return e
    }

    private func trip(_ g: inout Gen) -> LedgerTrip {
        let members = Array(g.shuffled(names).prefix(g.int(0...5)))
        return LedgerTrip(id: "trip", name: "여행", start: base, end: base.addingTimeInterval(864_000), members: members)
    }

    private func apply(_ transfers: [LedgerSplit.Transfer], to balances: [String: Int]) -> [String: Int] {
        var result = balances
        for t in transfers {
            result[t.from, default: 0] += t.amount
            result[t.to, default: 0] -= t.amount
        }
        return result
    }

    // MARK: - 원 단위 나누기

    func testEvenSplitAlwaysAddsUpAndDiffersByAtMostOneWon() {
        forAll("even") { g, run in
            let people = (0..<g.int(1...9)).map { _ in g.pick(names) }
            let total = g.int(-5_000_000...5_000_000)
            let payer = g.pick(people + ["밖"])
            let shares = LedgerSplit.even(total, among: people, payer: payer)
            XCTAssertEqual(shares.count, people.count, "run \(run)")
            XCTAssertEqual(shares.reduce(0, +), total, "몫의 합 = 지출, run \(run)")
            XCTAssertLessThanOrEqual((shares.max() ?? 0) - (shares.min() ?? 0), 1, "1원 넘게 차이 나지 않음, run \(run)")
            if total > 0, let i = people.firstIndex(of: payer) { XCTAssertEqual(shares[i], shares.max(), "남는 원은 낸 사람부터, run \(run)") }
        }
        XCTAssertEqual(LedgerSplit.even(100, among: [], payer: "a"), [])
    }

    func testWonIsTotalAndRounds() {
        for value in [Double.nan, .infinity, -.infinity, 1e300, -1e300] { XCTAssertEqual(LedgerSplit.won(value), 0) }
        forAll("won") { g, _ in
            let value = Double(g.int(-1_000_000_000...1_000_000_000)) / 100
            XCTAssertEqual(LedgerSplit.won(value), Int(value.rounded()))
        }
    }

    // MARK: - 최소 송금

    func testTransfersSettleEveryBalanceWithFewTransfers() {
        forAll("transfers") { g, run in
            let count = g.int(0...14)
            var balances: [String: Int] = [:]
            var order: [String] = []
            for i in 0..<count {
                let name = "p\(i)"
                order.append(name)
                balances[name] = g.bool(0.2) ? 0 : g.int(-200_000...200_000)
            }
            // 합을 0으로 맞춘다(실제 장부는 늘 0, 아래 시트 시험이 확인).
            if let last = order.last { balances[last, default: 0] -= balances.values.reduce(0, +) }
            let shuffledOrder = g.shuffled(order)
            let transfers = LedgerSplit.transfers(balances, order: shuffledOrder)
            let settled = apply(transfers, to: balances)
            XCTAssertTrue(settled.values.allSatisfy { $0 == 0 }, "송금 뒤 모두 0, run \(run): \(balances)")
            XCTAssertTrue(transfers.allSatisfy { $0.amount > 0 && $0.from != $0.to }, "run \(run)")
            let nonzero = balances.values.filter { $0 != 0 }.count
            XCTAssertLessThanOrEqual(transfers.count, max(0, nonzero - 1), "송금은 n−1건 이하, run \(run)")
            for t in transfers {
                XCTAssertLessThan(balances[t.from] ?? 0, 0, "줄 사람만 보냄, run \(run)")
                XCTAssertGreaterThan(balances[t.to] ?? 0, 0, "받을 사람만 받음, run \(run)")
            }
            XCTAssertEqual(transfers, LedgerSplit.transfers(balances, order: shuffledOrder), "같은 입력은 같은 결과, run \(run)")
        }
    }

    func testZeroSumGroupsPartitionTheNonZeroPeople() {
        forAll("groups") { g, run in
            let count = g.int(4...12)
            var nets = (0..<count).map { (name: "p\($0)", net: g.int(-50...50)) }
            nets[count - 1].net -= nets.reduce(0) { $0 + $1.net }
            guard let groups = LedgerSplit.zeroSumGroups(nets) else {
                let nonzero = nets.filter { $0.net != 0 }.count
                XCTAssertTrue(nonzero < 4 || nonzero > 12, "4~12명이고 합 0이면 묶음이 있음, run \(run)")
                return
            }
            let flat = groups.flatMap { $0 }
            XCTAssertEqual(Set(flat).count, flat.count, "겹치지 않음, run \(run)")
            XCTAssertEqual(Set(flat), Set(nets.indices.filter { nets[$0].net != 0 }), "0 아닌 사람을 다 덮음, run \(run)")
            for group in groups { XCTAssertEqual(group.reduce(0) { $0 + nets[$1].net }, 0, "묶음 합 0, run \(run)") }
        }
    }

    // MARK: - 여행 장부 정산

    func testTripSheetBalancesAlwaysSumToZeroAndTransfersSettleThem() {
        forAll("sheet") { g, run in
            let trip = trip(&g)
            let people = trip.everyone
            let entries = (0..<g.int(0...25)).map { _ in entry(&g, trip: trip.id, people: people) }
            let sheet = LedgerTripMath.sheet(trip, entries: entries)
            let balances = sheet.balances.mapValues { Int($0) }
            XCTAssertEqual(balances.values.reduce(0, +), 0, "잔액 합 0(STL1111A01), run \(run)")
            let settled = apply(sheet.transfers.map { .init(from: $0.from, to: $0.to, amount: Int($0.amountKRW)) }, to: balances)
            XCTAssertTrue(settled.values.allSatisfy { $0 == 0 }, "정산 뒤 모두 0, run \(run)")

            let counted = entries.filter { $0.tripID == trip.id && $0.transfer == nil }
            let expenses = counted.filter { $0.kind == .expense }.reduce(0) { $0 + LedgerSplit.won($1.countedKRW) }
            XCTAssertLessThanOrEqual(sheet.myCost, Double(expenses), "내 몫 ≤ 지출 합, run \(run)")
            XCTAssertLessThanOrEqual(sheet.sharedTotal, Double(expenses), "공금 ≤ 지출 합, run \(run)")
            XCTAssertGreaterThanOrEqual(sheet.myCost, 0, "run \(run)")
            // 내 차액 = 내가 낸 돈 − 내 몫 − 친구에게 미리 받은 돈.
            XCTAssertEqual(sheet.balances[LedgerTrip.me] ?? 0, sheet.myPaid - sheet.myCost - sheet.receivedFromOthers, "run \(run)")
            // 정산 뒤 남는 돈 = 손에 남은 돈 + 받을 돈 − 줄 돈. 일상과 이미 오간 정산은 손에 든 돈에서 뺀다(LTR1214A02).
            XCTAssertEqual(sheet.leftover, sheet.cashLeft - sheet.settled + sheet.receivable - sheet.payable, accuracy: 0.5, "run \(run)")
        }
    }

    func testTripSheetIgnoresCanceledPaymentsAndEntryOrder() {
        forAll("sheet-order") { g, run in
            let trip = trip(&g)
            let entries = (0..<g.int(1...20)).map { _ in entry(&g, trip: trip.id, people: trip.everyone) }
            let sheet = LedgerTripMath.sheet(trip, entries: entries)
            let nonzero: (LedgerTripSheet) -> [String: Double] = { $0.balances.filter { $0.value != 0 } }
            let shuffled = LedgerTripMath.sheet(trip, entries: g.shuffled(entries))
            XCTAssertEqual(nonzero(shuffled), nonzero(sheet), "기록 순서와 무관, run \(run)")
            XCTAssertEqual(shuffled.myCost, sheet.myCost, "run \(run)")
            XCTAssertEqual(shuffled.myPaid, sheet.myPaid, "run \(run)")
            XCTAssertEqual(shuffled.receivedFromOthers, sheet.receivedFromOthers, "run \(run)")
            XCTAssertEqual(shuffled.otherIncome, sheet.otherIncome, accuracy: 0.001, "run \(run)")
            let live = LedgerTripMath.sheet(trip, entries: entries.filter { $0.canceledAt == nil })
            XCTAssertEqual(nonzero(live), nonzero(sheet), "취소된 결제는 빠짐(LCN1111A01), run \(run)")
            XCTAssertEqual(live.myCost, sheet.myCost, "run \(run)")
        }
    }

    func testAutomaticEntriesWithoutShareChoiceCountOnlyForMe() {
        forAll("auto-share") { g, run in
            var e = entry(&g, trip: "trip", people: ["@me", "민수"])
            e.shareNames = nil
            e.source = g.pick([.assistant, .message, .receipt])
            e.shareChosen = g.bool() ? false : nil
            XCTAssertEqual(e.effectiveShareNames, [LedgerTrip.me], "TSA1117A01, run \(run)")
            e.shareChosen = true
            XCTAssertNil(e.effectiveShareNames, "run \(run)")
        }
    }

    // MARK: - 일상 정산(LedgerSettlement)

    func testSettlementTransfersMatchPaidMinusShare() {
        forAll("settlement") { g, run in
            let people = Array(g.shuffled(names).prefix(g.int(0...5)))
            let entries = (0..<g.int(0...15)).map { _ in entry(&g, trip: "t", people: people) }
            let transfers = LedgerSettlement.transfers(entries, people: people, me: LedgerTrip.me)
            var net: [String: Int] = [:]
            for t in transfers {
                net[t.from, default: 0] -= Int(t.amountKRW)
                net[t.to, default: 0] += Int(t.amountKRW)
            }
            XCTAssertEqual(net.values.reduce(0, +), 0, "run \(run)")
            let expenseTotal = entries.filter { $0.kind == .expense }.reduce(0) { $0 + abs(LedgerSplit.won($1.countedKRW)) }
            XCTAssertLessThanOrEqual(transfers.reduce(0) { $0 + Int($1.amountKRW) }, expenseTotal, "송금 합 ≤ 지출 합, run \(run)")
            XCTAssertTrue(transfers.allSatisfy { $0.amountKRW > 0 && $0.from != $0.to }, "run \(run)")
            // 끝 빈칸 이름(REV1117A04)은 「나」로 바뀌지 않는다.
            XCTAssertFalse(transfers.contains { $0.from.hasSuffix(" ") || $0.to.hasPrefix(" ") }, "다듬은 이름만, run \(run)")
        }
    }

    /// REV1130A02: 「나」 이름 끝에 빈칸이 있고 낸 사람이 비어 있어도 다듬은 「나」로 세어 끝전까지 맞는다.
    func testUntrimmedMeStillPaysAsTheTrimmedMember() {
        let paid = LedgerEntry(occurredAt: base, amount: 10_001, amountKRW: 10_001, kind: .expense, title: "t", payer: nil, tripID: "t",
                               source: .manual, shareNames: nil, transfer: nil, canceledAt: nil)
        let transfers = LedgerSettlement.transfers([paid], people: ["민수"], me: "나 ")
        XCTAssertFalse(transfers.contains { $0.from == "나 " || $0.to == "나 " }, "다듬지 않은 키가 생기지 않는다")
        XCTAssertEqual(transfers.map(\.to), ["나"])
        XCTAssertEqual(transfers.reduce(0) { $0 + Int($1.amountKRW) }, 5_000, "민수 몫만 보낸다(끝전은 낸 사람 몫)")
    }

    // MARK: - 환전 선입선출(L8)

    private func lots(_ g: inout Gen) -> [LedgerExchange] {
        (0..<g.int(0...5)).map { _ in
            LedgerExchange(
                id: g.uuid(), occurredAt: base.addingTimeInterval(Double(g.int(0...100) * 3_600)), currency: g.pick(["USD", "usd", "JPY", "KRW"]),
                amount: g.bool(0.1) ? g.pick([0, -5, .nan]) : Double(g.int(1...100_000)) / 100,
                krwPerUnit: g.bool(0.05) ? g.pick([0, .infinity]) : Double(g.int(800...1_500)), createdAt: base
            )
        }
    }

    private func spends(_ g: inout Gen) -> [LedgerExchangeLots.Spend] {
        (0..<g.int(0...12)).map { _ in
            LedgerExchangeLots.Spend(
                id: g.uuid(), occurredAt: base.addingTimeInterval(Double(g.int(0...100) * 3_600)), createdAt: base,
                currency: g.pick(["USD", "JPY", "EUR"]), amount: g.bool(0.05) ? g.pick([0, -1]) : Double(g.int(1...20_000)) / 100
            )
        }
    }

    func testExchangeLotsConserveForeignMoney() {
        let eps = 1e-6
        forAll("lots") { g, run in
            let lots = lots(&g), spends = spends(&g)
            let covers = LedgerExchangeLots.allocate(spends, lots: lots)
            let left = LedgerExchangeLots.remaining(spends, lots: lots)
            let usable = lots.filter(\.isUsable)
            for spend in spends {
                guard let cover = covers[spend.id] else { continue }
                XCTAssertGreaterThan(cover.covered, 0, "run \(run)")
                XCTAssertLessThanOrEqual(cover.covered, spend.amount + eps, "지출보다 많이 덮지 않음, run \(run)")
                let earlier = usable.filter { $0.currency == spend.currency && $0.occurredAt <= spend.occurredAt }
                XCTAssertLessThanOrEqual(cover.covered, earlier.reduce(0) { $0 + $1.amount } + eps, "지출 뒤 환전은 안 씀, run \(run)")
                let rates = earlier.map(\.krwPerUnit)
                XCTAssertGreaterThanOrEqual(cover.krw, cover.covered * (rates.min() ?? 0) - eps, "run \(run)")
                XCTAssertLessThanOrEqual(cover.krw, cover.covered * (rates.max() ?? 0) + eps, "환율 사이, run \(run)")
            }
            for currency in Set(usable.map(\.currency)) {
                let received = usable.filter { $0.currency == currency }.reduce(0) { $0 + $1.amount }
                let used = spends.filter { $0.currency == currency }.reduce(0) { $0 + (covers[$1.id]?.covered ?? 0) }
                let rest = usable.filter { $0.currency == currency }.reduce(0) { $0 + (left[$1.id] ?? .nan) }
                XCTAssertEqual(used + rest, received, accuracy: 1e-4, "쓴 돈 + 남은 돈 = 받은 돈, run \(run)")
                XCTAssertTrue(usable.filter { $0.currency == currency }.allSatisfy { (left[$0.id] ?? -1) >= -eps && (left[$0.id] ?? .infinity) <= $0.amount + eps }, "run \(run)")
            }
            XCTAssertTrue(lots.filter { !$0.isUsable }.allSatisfy { left[$0.id] == nil }, "못 쓰는 환전은 남은 돈 목록에 없음, run \(run)")
            XCTAssertEqual(LedgerExchangeLots.allocate(g.shuffled(spends), lots: g.shuffled(lots)), covers, "입력 순서와 무관, run \(run)")
        }
    }

    func testSpendKRWIsWholeWonBetweenRatesAndNilOnlyWhenRateMissing() {
        forAll("krw") { g, run in
            let amount = Double(g.int(1...100_000)) / 100
            let covered = g.bool(0.3) ? 0 : min(amount, Double(g.int(0...100_000)) / 100)
            let rate = Double(g.int(800...1_500))
            let cover = covered > 0 ? LedgerExchangeLots.Cover(covered: covered, krw: covered * rate) : nil
            let fallback: Double? = g.bool(0.2) ? nil : Double(g.int(800...1_500))
            let krw = LedgerExchangeLots.krw(amount: amount, cover: cover, fallback: fallback)
            if fallback == nil, amount - covered > 1e-9 {
                XCTAssertNil(krw, "모르는 환율로 지어내지 않음, run \(run)")
                return
            }
            guard let krw else { return XCTFail("run \(run)") }
            XCTAssertEqual(krw, krw.rounded(), "원 단위, run \(run)")
            let exact = covered * rate + (amount - covered) * (fallback ?? 0)
            XCTAssertLessThanOrEqual(abs(krw - exact), 0.5 + 1e-6, "반올림 오차는 0.5원 이하, run \(run)")
        }
    }

    // MARK: - 하루 환율

    func testDailyRateIsAlwaysPositiveAndFiniteOrMissing() {
        let odd: [Double] = [0, -1, .nan, .infinity, -.infinity, 1e-300, 1_350, 0.0089]
        forAll("fx") { g, run in
            let code = g.pick(["USD", "jpy", "KRW", "EUR"])
            var rates: [String: Double] = [:]
            for key in ["KRW", "USD", "JPY"] where g.bool(0.8) { rates[key] = g.pick(odd) }
            let table: LedgerFX.Table? = g.bool(0.9) ? .init(base: "USD", rates: rates, day: "2026-11-30") : nil
            var manual: [String: Double] = [:]
            if g.bool(0.3) { manual[code.uppercased()] = g.pick(odd) }
            let lots = g.bool(0.3) ? [LedgerExchange(occurredAt: base, currency: code, amount: 10, krwPerUnit: 1_300)] : []
            for value in [LedgerFX.krwPerUnit(code, table: table, manual: manual), LedgerFX.krwPerUnit(code, table: table, manual: manual, exchanges: lots)] {
                if let value { XCTAssertTrue(value.isFinite && value > 0, "환율은 유한한 양수이거나 없음: \(value), \(code) \(rates) \(manual), run \(run)") }
            }
            if code.uppercased() == "KRW" { XCTAssertEqual(LedgerFX.krwPerUnit(code, table: table, manual: manual), 1) }
        }
    }

    // MARK: - 저장 왕복

    func testEntryRoundTripsThroughJSON() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        try forAll("codable") { g, run in
            let e = entry(&g, trip: "trip", people: names)
            let back = try decoder.decode(LedgerEntry.self, from: encoder.encode(e))
            XCTAssertEqual(back, e, "run \(run)")
        }
    }
}

private extension String {
    /// 실행마다 바뀌지 않는 해시(Swift `hashValue`는 실행마다 다르다).
    var hashValueStable: Int64 {
        var h: UInt64 = 1_469_598_103_934_665_603
        for byte in utf8 { h = (h ^ UInt64(byte)) &* 1_099_511_628_211 }
        return Int64(bitPattern: h >> 1)
    }
}
