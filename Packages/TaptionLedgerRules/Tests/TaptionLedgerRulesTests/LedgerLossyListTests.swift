import Foundation
import XCTest
@testable import TaptionLedgerRules

/// 못 읽는 원소 하나가 규칙·문자함 목록 전체를 지우지 않는지 본다(DBG1212A01).
final class LedgerLossyListTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""

    override func setUp() {
        super.setUp()
        suiteName = "LedgerLossyListTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    /// 두 번째 원소의 `field`를 앞으로 생길지 모를 값으로 바꿔 저장한다.
    private func storeWithBrokenSecond<T: Encodable>(_ list: [T], key: String, field: String) throws {
        let data = try JSONEncoder().encode(list)
        var array = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        array[1][field] = "futureValue"
        defaults.set(try JSONSerialization.data(withJSONObject: array), forKey: key)
    }

    func testRulesSkipOnlyUndecodableElement() throws {
        let good = LedgerMessageRules.Rule(name: "A", pattern: "(?<amount>\\d+)원", sample: "100원", kind: .expense)
        let bad = LedgerMessageRules.Rule(name: "B", pattern: "(?<amount>\\d+)엔", sample: "100엔", kind: .expense)
        let later = LedgerMessageRules.Rule(name: "C", pattern: "(?<amount>\\d+)불", sample: "100불", kind: .income)
        try storeWithBrokenSecond([good, bad, later], key: LedgerMessageRules.key, field: "kind")

        XCTAssertEqual(LedgerMessageRules.rules(defaults).map(\.id), [good.id, later.id])
    }

    func testInboxItemsSkipOnlyUndecodableElement() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let first = PaymentInbox.Item(text: "가", receivedAt: now, outcome: .added, message: "")
        let broken = PaymentInbox.Item(text: "나", receivedAt: now, outcome: .review, message: "")
        let third = PaymentInbox.Item(text: "다", receivedAt: now, outcome: .unread, message: "")
        try storeWithBrokenSecond([first, broken, third], key: PaymentInbox.key, field: "outcome")

        XCTAssertEqual(PaymentInbox.items(defaults, now: now).map(\.id), [first.id, third.id])
    }
}
