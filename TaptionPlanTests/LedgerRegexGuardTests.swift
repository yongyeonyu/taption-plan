import XCTest
@testable import TaptionPlan

/// S4: 결제 문자 규칙 정규식의 위험 검사(서버와 같은 견본)와 맞춤 시간 상한.
final class LedgerRegexGuardTests: XCTestCase {
    private struct Fixture: Decodable {
        struct Bad: Decodable { let pattern: String; let why: String }
        let good: [String]
        let bad: [Bad]
    }

    private let sample = "[Web발신]\n신한카드(1*2*) 승인 홍*동 12,000원(일시불) 11/12 08:41 스타벅스"
    private let pattern = #"신한카드\([\d*]+\) 승인 \S+ (?<amount>[\d,]+)원\(\S+\) (?<month>\d+)/(?<day>\d+) (?<hour>\d+):(?<minute>\d+) (?<merchant>.+)"#

    private func defaults() -> UserDefaults {
        let name = "LedgerRegexGuardTests.\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return store
    }

    /// 서버 `patternRisk`와 같은 견본(`server/trip-relay/test/fixtures/regex-guard.json`)에서 같은 답을 낸다.
    func testSameVerdictsAsTheServerFixture() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Mac 소스의 서버 견본을 읽는 시험이라 실기기에서는 건너뜀")
        #endif
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("server/trip-relay/test/fixtures/regex-guard.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: file))
        XCTAssertFalse(fixture.good.isEmpty)
        XCTAssertFalse(fixture.bad.isEmpty)
        for good in fixture.good { XCTAssertNil(LedgerRegexGuard.risk(good), good) }
        for bad in fixture.bad { XCTAssertEqual(LedgerRegexGuard.risk(bad.pattern), bad.why, bad.pattern) }
    }

    /// 명령(addPaymentRule)·규칙 동기화·공통 규칙이 모두 지나는 `validated`가 위험한 꼴을 거른다. 정상 규칙은 그대로 받는다.
    func testValidatedRejectsDangerousPatternsAndKeepsNormalOnes() throws {
        XCTAssertNoThrow(try LedgerMessageRules.validated(name: "신한카드", pattern: pattern, sample: sample, kind: .expense).get())
        for bad in [#"(?<amount>[\d,]+)원(\S+ ?)+"#, #"(?<amount>[\d,]+)원(a?){25}a{25}"#, #"(?<amount>[\d,]+)원.*.*.*.*.*x"#,
                    #"(?<amount>[\d,]+)원\Q[\E(a+)+"#, #"(?<amount>[\d,]+)원(?#[)(a+)+]"#, #"(?<amount>[\d,]+)원a{5000}"#, #"(a)\1(?<amount>\d+)"#] {
            XCTAssertEqual(LedgerMessageRules.validated(name: "카드", pattern: bad, sample: sample, kind: .expense), .failure(.badPattern), bad)
            XCTAssertNil(LedgerMessageRules.rule(name: "카드", pattern: bad, sample: sample, kind: nil), bad)
        }
    }

    /// 검사 전 빌드에서 저장됐거나 백업으로 돌아온 위험한 규칙은 읽기에서 건너뛰고, 그 뒤의 정상 규칙은 쓴다.
    func testStoredDangerousRuleIsSkippedWhenReading() throws {
        let store = defaults()
        let good = try LedgerMessageRules.validated(name: "신한카드", pattern: pattern, sample: sample, kind: .expense).get()
        let evil = LedgerMessageRules.Rule(name: "나쁜", pattern: "(?<amount>(a|a)+)$", sample: "a", kind: .expense)
        store.set(try JSONEncoder().encode([good, evil]), forKey: LedgerMessageRules.key)
        let attack = String(repeating: "a", count: 40) + "!"
        let started = Date()
        XCTAssertNil(LedgerMessageRules.match(attack, defaults: store))
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
        guard case let .draft(draft, _)? = LedgerMessageRules.match(sample, defaults: store) else { return XCTFail("the normal rule still reads") }
        XCTAssertEqual(draft.amount, 12_000)
        XCTAssertNil(LedgerMessageRules.match(String(repeating: "가", count: 1_001), defaults: store), "over 1,000 characters is not read")
    }

    /// 검사를 비켜 간 정규식이라도 맞춤은 시간 상한에서 멈춘다.
    func testIgnoreNeedsARealMatchEvenForStoredRules() throws {
        let store = UserDefaults(suiteName: UUID().uuidString)!
        let example = "가상 배송 도착"
        for broad in [".*", "^", "(?=가상)"] {
            XCTAssertThrowsError(try LedgerMessageRules.validated(name: "건너뛰기", pattern: broad,
                sample: example, kind: .ignore).get())
            LedgerMessageRules.add(.init(name: "복원", pattern: broad, sample: example, kind: .ignore), defaults: store)
        }
        XCTAssertNil(LedgerMessageRules.match("가상 결제 500원", defaults: store))
        let shipping = try LedgerMessageRules.validated(name: "배송", pattern: "배송 도착",
            sample: example, kind: .ignore).get()
        LedgerMessageRules.add(shipping, defaults: store)
        guard case .ignore? = LedgerMessageRules.match(example, defaults: store) else { return XCTFail() }
        XCTAssertNil(LedgerMessageRules.match("가상 결제 500원", defaults: store))
    }

    func testMatchingStopsAtTheTimeBudget() throws {
        let regex = try NSRegularExpression(pattern: "(a+)+$")
        let text = String(repeating: "a", count: 40) + "!"
        let started = Date()
        XCTAssertNil(LedgerRegexGuard.firstMatch(regex, in: text, budget: 0.1))
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        let plain = try NSRegularExpression(pattern: #"(?<amount>[\d,]+)원"#)
        XCTAssertNotNil(LedgerRegexGuard.firstMatch(plain, in: "결제 12,000원"))
    }
}
