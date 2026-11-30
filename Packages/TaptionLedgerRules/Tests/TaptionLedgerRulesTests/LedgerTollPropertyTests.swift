import Foundation
import XCTest
import TaptionLedgerCore
@testable import TaptionLedgerRules

/// 통행료·직접 넣은 환율 속성 시험(PBT1130A02). 회차는 `LEDGER_PBT_RUNS`(기본 2,000).
final class LedgerTollPropertyTests: XCTestCase {
    private static let runs = ProcessInfo.processInfo.environment["LEDGER_PBT_RUNS"].flatMap(Int.init) ?? 2_000

    private struct Gen {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func int(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % (UInt64(range.upperBound - range.lowerBound) + 1)) }
        mutating func pick<T>(_ items: [T]) -> T { items[int(0...(items.count - 1))] }
        mutating func shuffled<T>(_ items: [T]) -> [T] {
            var copy = items
            for i in stride(from: copy.count - 1, to: 0, by: -1) { copy.swapAt(i, int(0...i)) }
            return copy
        }
    }

    private let rates: [Double] = [0, 0.2, 0.3, 0.4, 0.5, -0.05]

    /// 할인 금액은 10원 단위, 0 이상, 할인이면 요금 이하·할증이면 요금 이상, 요금이 커지면 줄지 않는다.
    func testDiscountedTollIsTenWonRoundedAndMonotone() {
        var g = Gen(state: 0x7011_1130)
        for run in 0..<Self.runs {
            let base = Double(g.int(1...5_000) * 10)
            let rate = g.pick(rates)
            let amount = LedgerTollDiscount.amount(base: base, rate: rate)
            XCTAssertEqual(amount.truncatingRemainder(dividingBy: 10), 0, "10원 단위, run \(run)")
            XCTAssertGreaterThanOrEqual(amount, 0, "run \(run)")
            if rate >= 0 { XCTAssertLessThanOrEqual(amount, base, "할인은 요금 이하, run \(run)") }
            else { XCTAssertGreaterThanOrEqual(amount, base, "할증은 요금 이상, run \(run)") }
            XCTAssertLessThanOrEqual(abs(amount - base * (1 - rate)), 5, "반올림 오차 5원 이하, run \(run)")
            XCTAssertGreaterThanOrEqual(LedgerTollDiscount.amount(base: base + 10, rate: rate), amount, "요금이 오르면 줄지 않음, run \(run)")
        }
    }

    /// 할인된 금액에서 되찾은 요금으로 다시 할인하면 같은 금액(다음 이동에 넣는 금액이 흔들리지 않음).
    /// 되찾은 요금 자체는 10원 단위 반올림 때문에 원래 요금과 10원까지 다를 수 있다(예: 1,110원 50% → 560원 → 1,120원).
    func testRecoveredBaseReproducesTheSameDiscountedAmount() {
        var g = Gen(state: 0xBA5E_1130)
        var drift = 0
        for run in 0..<Self.runs {
            let base = Double(g.int(1...5_000) * 10)
            let rate = g.pick(rates)
            let amount = LedgerTollDiscount.amount(base: base, rate: rate)
            let recovered = LedgerTollDiscount.base(from: amount, rate: rate)
            XCTAssertLessThanOrEqual(abs(recovered - base), 10, "되찾은 요금은 10원 안, run \(run): \(base) \(rate)")
            XCTAssertEqual(LedgerTollDiscount.amount(base: recovered, rate: rate), amount, "다시 할인해도 같은 금액, run \(run): \(base) \(rate)")
            if recovered != base { drift += 1 }
            // 실제 통행료(100원 단위)는 되찾은 요금이 정확하다.
            let real = Double(g.int(1...500) * 100)
            XCTAssertEqual(LedgerTollDiscount.base(from: LedgerTollDiscount.amount(base: real, rate: rate), rate: rate), real, "100원 단위 요금, run \(run): \(real) \(rate)")
        }
        print("PBT toll base drift (10원 단위 요금) \(drift)/\(Self.runs)")
    }

    /// 같은 이동에 여러 번 들어간 자동 통행료를 지우면: 손으로 넣은 것은 그대로, 한 번 더 걸러도 지울 것이 없다, 남는 건수는 입력 순서와 무관.
    func testTollDuplicateCleanupKeepsManualEntriesAndIsIdempotent() {
        var g = Gen(state: 0xD0D0_1130)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for run in 0..<Self.runs {
            var entries: [LedgerEntry] = []
            for drive in 0..<g.int(1...5) {
                let at = base.addingTimeInterval(Double(drive) * 10_800)
                let note = "\(LedgerTollRepeat.autoNotes[0]) · 집 → 회사"
                let amount = Double(g.int(5...30) * 100)
                for _ in 0..<g.int(1...3) {
                    entries.append(LedgerEntry(occurredAt: at.addingTimeInterval(Double(g.int(0...600))), amount: amount, category: .transport, title: "출근 통행료", note: note))
                }
                if g.int(0...2) == 0 { entries.append(LedgerEntry(occurredAt: at, amount: amount, category: .transport, title: "출근 통행료", note: "직접")) }
            }
            let extra = Set(LedgerTollRepeat.duplicates(in: entries))
            let manual = Set(entries.filter { !LedgerTollRepeat.isAuto($0) }.map(\.id))
            XCTAssertTrue(extra.isDisjoint(with: manual), "손으로 넣은 통행료는 지우지 않음, run \(run)")
            let left = entries.filter { !extra.contains($0.id) }
            XCTAssertTrue(LedgerTollRepeat.duplicates(in: left).isEmpty, "한 번 더 걸러도 지울 것 없음, run \(run)")
            XCTAssertEqual(LedgerTollRepeat.duplicates(in: g.shuffled(entries)).count, extra.count, "입력 순서와 무관, run \(run)")
            let autoDrives = Set(entries.filter(LedgerTollRepeat.isAuto).map { $0.amount }).count
            XCTAssertLessThanOrEqual(left.filter(LedgerTollRepeat.isAuto).count, entries.filter(LedgerTollRepeat.isAuto).count)
            XCTAssertGreaterThanOrEqual(left.filter(LedgerTollRepeat.isAuto).count, min(1, autoDrives), "자동 통행료가 모두 사라지지 않음, run \(run)")
        }
    }

    /// 직접 넣은 환율의 기한은 늘 그 날 뒤, 쓸 수 있는 환율은 유한한 양수이고 기한 전인 것뿐.
    func testManualRateWindowNeverEndsBeforeTheDayAndOnlyKeepsGoodRates() {
        var g = Gen(state: 0xFA7E_1130)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        for run in 0..<Self.runs {
            let trips = (0..<g.int(0...4)).map { i -> LedgerTrip in
                let start = base.addingTimeInterval(Double(g.int(-20...20)) * 86_400)
                return LedgerTrip(id: "t\(i)", name: "여행", start: start, end: start.addingTimeInterval(Double(g.int(0...10)) * 86_400))
            }
            let date = base.addingTimeInterval(Double(g.int(-30 * 86_400...30 * 86_400)))
            let until = LedgerManualRateWindow.until(for: date, tripID: g.int(0...1) == 0 ? nil : "t\(g.int(0...4))", trips: trips, calendar: calendar)
            XCTAssertGreaterThan(until, calendar.startOfDay(for: date), "기한은 그 날 0시 뒤, run \(run)")
            XCTAssertEqual(calendar.startOfDay(for: until), until, "기한은 0시, run \(run)")
            let raw: [String: Double] = ["USD": g.pick([1_350, 0, -1, .nan, .infinity]), "JPY": 9.1, "EUR": 1_500]
            let deadlines: [String: Date] = ["USD": until, "JPY": base.addingTimeInterval(-1)]
            let now = base.addingTimeInterval(Double(g.int(-86_400...86_400)))
            let active = LedgerManualRateWindow.active(raw, until: deadlines, trips: trips, now: now, calendar: calendar)
            XCTAssertTrue(active.values.allSatisfy { $0.isFinite && $0 > 0 }, "run \(run)")
            if now >= base { XCTAssertNil(active["JPY"], "기한 지난 환율은 버림, run \(run)") }
            if let usd = active["USD"] { XCTAssertTrue(now < until && usd == 1_350, "run \(run)") }
        }
    }
}
