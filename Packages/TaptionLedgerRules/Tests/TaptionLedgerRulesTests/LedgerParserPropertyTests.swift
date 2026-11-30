import Foundation
import XCTest
import TaptionLedgerCore
@testable import TaptionLedgerRules

/// 결제 문자·메모 금액 읽기 속성 시험(PBT1130A01). 카드사 문자 틀에 무작위 금액·가게·시각을 넣어
/// 「적힌 금액 그대로 읽는다」, 아무 글자나 넣어도 「금액은 유한한 양수이거나 없다」를 확인한다.
/// 회차는 `LEDGER_PBT_RUNS`(기본 2,000).
final class LedgerParserPropertyTests: XCTestCase {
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

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    private func comma(_ value: Int) -> String {
        let digits = String(value)
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return out
    }

    private let merchants = ["스타벅스", "김밥천국", "메가커피", "GS25", "이마트", "다이소", "올리브영", "CU편의점"]

    func testCardMessagesReadTheWrittenAmount() throws {
        var g = Gen(state: 0xCA4D_1130)
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 20))!
        for run in 0..<Self.runs {
            let amount = g.int(100...49_999_999)
            let won = comma(amount)
            let shop = g.pick(merchants)
            let hh = String(format: "%02d", g.int(0...19)), mm = String(format: "%02d", g.int(0...59))
            let day = String(format: "11/%02d", g.int(1...29))
            let total = comma(g.int(amount...99_999_999))
            let cancel = g.int(0...4) == 0
            let templates = [
                "[Web발신]\n신한카드(\(g.int(1000...9999)))\(cancel ? "승인취소" : "승인") 홍*동 \(won)원(일시불)\(day) \(hh):\(mm) \(shop) 누적\(total)원",
                "KB국민카드\(g.int(1000...9999))\(cancel ? "승인취소" : "승인")\n홍*동님\n\(won)원 일시불\n\(day) \(hh):\(mm)\n\(shop)\n누적\(total)원",
                "현대카드 \(cancel ? "승인취소" : "승인") 홍*동 \(won)원 일시불 \(day) \(hh):\(mm) \(shop) 누적\(total)원",
                "삼성\(g.int(1000...9999))\(cancel ? "승인취소" : "승인") 홍*동 \(won)원 \(day) \(hh):\(mm) \(shop)"
            ]
            let text = g.pick(templates)
            let draft = try XCTUnwrap(LedgerMessageParser.parse(text, now: now, calendar: calendar), "읽지 못함, run \(run): \(text)")
            XCTAssertEqual(draft.amount, Double(amount), "적힌 금액(누적 아님), run \(run): \(text)")
            XCTAssertEqual(draft.currency, "KRW", "run \(run)")
            XCTAssertEqual(draft.isCancel, cancel, "run \(run): \(text)")
            if let at = draft.occurredAt { XCTAssertLessThanOrEqual(at, now.addingTimeInterval(86_400), "미래 날짜로 읽지 않음, run \(run): \(text)") }
            let entry = LedgerMessageParser.entry(draft, now: now)
            XCTAssertEqual(entry.kind, cancel ? .income : .expense, "run \(run)")
            XCTAssertEqual(entry.effectiveShareNames, [LedgerTrip.me], "자동 기록은 나만(TSA1117A01), run \(run)")
        }
    }

    func testMemoReadsWrittenWonAmount() {
        var g = Gen(state: 0x3E30_1130)
        for run in 0..<Self.runs {
            let amount = g.int(1...99_999_999)
            let text = "\(g.pick(merchants)) \(g.pick([comma(amount), String(amount)]))\(g.pick(["원", " 원"]))"
            let found = LedgerMemoAmount.find(text)
            XCTAssertEqual(found?.amount, Double(amount), "run \(run): \(text)")
            XCTAssertEqual(found?.currency, "KRW", "run \(run)")
        }
    }

    func testCodesAndPhoneNumbersAreNeverMoney() {
        var g = Gen(state: 0xC0DE_1130)
        for run in 0..<Self.runs {
            let code = String(g.int(100_000...999_999))
            let phone = "010-\(g.int(1000...9999))-\(g.int(1000...9999))"
            for text in ["현관 비번 \(code)", "인증번호 \(code)", "\(g.pick(merchants)) 연락처 \(phone) 4500", "\(g.int(1...12))시 \(g.int(10...59))분 회의", "좌석 \(g.int(1000...9999))"] {
                XCTAssertNil(LedgerMemoAmount.find(text), "금액이 아닌 숫자, run \(run): \(text)")
            }
        }
    }

    /// 아무 글자나 넣어도 죽지 않고, 읽은 금액은 늘 유한한 양수다.
    func testArbitraryTextNeverYieldsBadAmounts() {
        var g = Gen(state: 0xF022_1130)
        let pieces = ["원", "₩", "$", "¥", "€", "엔", "달러", "유로", "USD", "JPY", ",", ".", "-", ":", "/", " ", "\n", "승인", "취소", "누적", "카드", "출금",
                      "수입", "월급", "+", "0", "1", "9", "000", "999,999", "1e9", "nan", "inf", "١٢٣", "１２３", "🙂", "e", "E", "x"]
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 20))!
        for run in 0..<Self.runs {
            let text = (0..<g.int(0...24)).map { _ in g.pick(pieces) }.joined()
            if let found = LedgerMemoAmount.find(text) {
                XCTAssertTrue(found.amount.isFinite && found.amount > 0, "메모 금액 \(found.amount), run \(run): \(text)")
                XCTAssertFalse(found.title.isEmpty, "run \(run)")
            }
            if let draft = LedgerMessageParser.parse(text, now: now, calendar: calendar) {
                XCTAssertTrue(draft.amount.isFinite && draft.amount > 0, "문자 금액 \(draft.amount), run \(run): \(text)")
            }
            if let read = LedgerMessageParser.amount(text) {
                XCTAssertTrue(read.value.isFinite && read.value > 0, "금액 \(read.value), run \(run): \(text)")
            }
        }
    }

    /// 같은 결제가 문자·앱 알림으로 여러 번(앞뒤 10분 안) 와도 장부에는 한 건(LRV1111A01·RVW1124A02).
    /// 취소가 여러 번 와도 원래 결제를 한 번만 취소로 표시하고, 다른 결제는 건드리지 않는다(LCN1111A01).
    func testRepeatedPaymentAndCancelAlertsChangeTheLedgerOnce() {
        var g = Gen(state: 0xD0B1_1130)
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 9))!
        for run in 0..<Self.runs {
            var book: [LedgerEntry] = []
            // 서로 다른 결제 몇 건(금액이나 시각이 달라 같은 결제가 아님).
            var payments: [(amount: Double, at: Date, shop: String)] = []
            for i in 0..<g.int(1...5) {
                payments.append((Double(g.int(1...500) * 100 + i), start.addingTimeInterval(Double(i) * 7_200 + Double(g.int(0...3_000))), g.pick(merchants)))
            }
            // 알림 도착: 결제마다 1~3번, 시각은 ±5분 흔들림. 순서는 섞는다.
            var alerts: [LedgerEntry] = []
            for p in payments {
                for _ in 0..<g.int(1...3) {
                    alerts.append(LedgerEntry(occurredAt: p.at.addingTimeInterval(Double(g.int(-300...300))), amount: p.amount, amountKRW: p.amount, title: g.int(0...5) == 0 ? "결제" : p.shop, source: .message))
                }
            }
            for alert in g.shuffled(alerts) where LedgerMessageParser.duplicateVerdict(alert, in: book) == .none { book.append(alert) }
            XCTAssertEqual(book.count, payments.count, "결제마다 한 건, run \(run)")
            XCTAssertEqual(Set(book.map(\.amount)), Set(payments.map(\.amount)), "run \(run)")

            // 첫 결제의 취소가 1~3번 온다.
            let target = payments[0]
            for _ in 0..<g.int(1...3) {
                let cancel = LedgerEntry(occurredAt: target.at.addingTimeInterval(3_600 + Double(g.int(0...300))), amount: target.amount, title: target.shop, source: .message)
                guard !LedgerMessageParser.cancelAlreadyApplied(cancel, in: book) else { continue }
                if let original = LedgerMessageParser.canceledOriginal(for: cancel, in: book), let index = book.firstIndex(where: { $0.id == original.id }) {
                    book[index].canceledAt = cancel.occurredAt
                }
            }
            XCTAssertEqual(book.filter { $0.canceledAt != nil }.count, 1, "한 번만 취소, run \(run)")
            XCTAssertEqual(book.first { $0.canceledAt != nil }?.amount, target.amount, "그 결제를 취소, run \(run)")
            let total = book.reduce(0) { $0 + $1.countedKRW }
            XCTAssertEqual(total, payments.reduce(0) { $0 + $1.amount } - target.amount, "합계 = 결제 합 − 취소한 결제, run \(run)")
        }
    }
}

