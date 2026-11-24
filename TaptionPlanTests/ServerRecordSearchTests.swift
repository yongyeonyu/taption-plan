import XCTest
import TaptionAssistantKit
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
@testable import TaptionPlan

/// VYG1124A01 앱 쪽(QTA1124A01 18절): 서버 의미 검색은 켠 유료·베타만, 리랭크는 후보 순서만 바꾸고 실패하면 기기 순서다. 값은 모두 가짜다.
@MainActor
final class ServerRecordSearchTests: XCTestCase {
    private final class FakeTransport: ServerSearchTransport, ServerSearchIndexing {
        var calls: [(query: String, documents: [String])] = []
        var deletes = 0
        var reply: (([String]) -> [Int]?) = { Array($0.indices.reversed()) }
        func rerank(query: String, documents: [String]) async -> [Int]? {
            calls.append((query, documents))
            return reply(documents)
        }
        func upsert(_ document: ServerSearchIndexDocument) async -> Bool { false }
        func deleteAll() async -> Bool { deletes += 1; return true }
    }

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    private var defaults: UserDefaults!
    private let suite = "ServerRecordSearchTests"

    override func setUp() {
        super.setUp()
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        UserDefaults().removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func at(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }
    private var now: Date { at(11, 24, 20) }

    private var sources: AssistantRecordQueryEngine.Sources {
        var sources = AssistantRecordQueryEngine.Sources()
        // 가짜 카페 14곳(10건 넘게) + 걸러져야 할 메모 둘.
        sources.ledger = (1...14).map { index in
            LedgerEntry(occurredAt: at(11, index, 9), amount: Double(1_000 * index), category: .cafe, title: "가짜 카페 \(index)호점", place: "가짜 동네")
        }
        sources.memos = [
            ActionMemo(occurredAt: at(11, 3), kind: .nextAction, text: "가짜 카페 좌표 37.12345, 127.12345"),
            ActionMemo(occurredAt: at(11, 2), kind: .nextAction, text: "가짜 카페 사장님 010-0000-0000"),
            ActionMemo(occurredAt: at(11, 1), kind: .nextAction, text: "가짜 카페 조용함"),
        ]
        return sources
    }

    private func rerank(_ transport: FakeTransport) -> ServerRecordRerank {
        ServerRecordRerank(transport: transport, cache: ServerSearchRerankCache(defaults: defaults))
    }

    private func quota(plan: String, weekly: Bool = true) -> AssistantQuotaStore.Snapshot {
        .init(quota: .init(remaining: 10, resetAt: nil, plan: plan, limit: 20, isWeekly: weekly), checkedAt: now)
    }

    // MARK: 스위치

    func testSwitchOffMakesNoCallsAndKeepsResults() {
        let store = AssistantQuotaStore(suiteName: suite)
        store.save(quota(plan: "pro").quota)
        XCTAssertNil(ServerRecordRerank.live(defaults: defaults, quota: store), "기본은 꺼짐")
        defaults.set(true, forKey: ServerSearchSettings.enabledKey)
        XCTAssertNotNil(ServerRecordRerank.live(defaults: defaults, quota: store))
        store.save(quota(plan: "free").quota)
        XCTAssertNil(ServerRecordRerank.live(defaults: defaults, quota: store), "무료는 켜 둔 값이 남아 있어도 쓰지 않는다")
    }

    func testFreePlanHidesSwitch() {
        XCTAssertEqual(ServerSearchSettings.access(quota(plan: "free")), .onDeviceOnly)
        XCTAssertEqual(ServerSearchSettings.access(quota(plan: "pro")), .available)
        XCTAssertEqual(ServerSearchSettings.access(quota(plan: "pro", weekly: false)), .unknown, "옛 서버 규격은 플랜을 모른다")
        XCTAssertEqual(ServerSearchSettings.access(nil), .unknown)
    }

    // MARK: 리랭크

    func testRerankReordersOnlyWithinCandidates() async {
        let query = AssistantRecordQuery(kind: .ledger, keyword: "가짜 카페")
        let plain = AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar)
        let transport = FakeTransport()
        let result = await AssistantRecordQueryEngine.reranked(query, question: "조용한 카페 어디였지?", sources: sources, now: now, calendar: calendar,
                                                               using: rerank(transport))
        XCTAssertEqual(transport.calls.count, 1)
        XCTAssertEqual(transport.calls.first?.documents.count, 14, "10건이 아니라 후보 전체(최대 50)를 보낸다")
        XCTAssertEqual(result.total, plain.total)
        XCTAssertEqual(result.value, plain.value)
        XCTAssertEqual(result.items.count, AssistantRecordResult.maxItems)
        // 뒤집은 순서: 가장 오래된 1호점이 맨 앞.
        XCTAssertEqual(result.items.first?.title, "가짜 카페 1호점")
        let all = Set(AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar, limit: 50).items.map(\.title))
        XCTAssertTrue(Set(result.items.map(\.title)).isSubset(of: all), "후보에 없던 기록은 생기지 않는다")
    }

    func testBadRankingCannotAddOrDuplicate() {
        let items = ["a", "b", "c", "d"]
        XCTAssertEqual(ServerSearchCandidate.reorder(items, positions: [0, 1, 3], ranking: [2, 2, 9, -1, 0]), ["d", "a", "c", "b"],
                       "범위 밖·겹친 자리는 버리고, 순위에 없는 b는 뒤에, 보내지 않은 c는 제자리")
    }

    func testFailureKeepsOriginalOrder() async {
        let query = AssistantRecordQuery(kind: .ledger, keyword: "가짜 카페")
        let plain = AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar)
        let transport = FakeTransport()
        transport.reply = { _ in nil }
        let result = await AssistantRecordQueryEngine.reranked(query, question: "조용한 카페", sources: sources, now: now, calendar: calendar,
                                                               using: rerank(transport))
        XCTAssertEqual(transport.calls.count, 1)
        XCTAssertEqual(result, plain)
        // 실패는 캐시하지 않는다: 다음 질문에서 다시 부른다.
        _ = await AssistantRecordQueryEngine.reranked(query, question: "조용한 카페", sources: sources, now: now, calendar: calendar, using: rerank(transport))
        XCTAssertEqual(transport.calls.count, 2)
    }

    func testSameQuestionSameDayIsCached() async {
        let query = AssistantRecordQuery(kind: .ledger, keyword: "가짜 카페")
        let transport = FakeTransport()
        let first = await AssistantRecordQueryEngine.reranked(query, question: "조용한  카페", sources: sources, now: now, calendar: calendar, using: rerank(transport))
        let second = await AssistantRecordQueryEngine.reranked(query, question: "조용한 카페", sources: sources, now: now, calendar: calendar, using: rerank(transport))
        XCTAssertEqual(transport.calls.count, 1)
        XCTAssertEqual(first, second)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        _ = await AssistantRecordQueryEngine.reranked(query, question: "조용한 카페", sources: sources, now: tomorrow, calendar: calendar, using: rerank(transport))
        XCTAssertEqual(transport.calls.count, 2, "날이 바뀌면 다시 부른다")
    }

    func testAggregatesAndSingleCandidateMakeNoCalls() async {
        let transport = FakeTransport()
        for query in [AssistantRecordQuery(kind: .ledger, aggregation: .sum, keyword: "가짜 카페"),
                      AssistantRecordQuery(kind: .ledger, aggregation: .count, keyword: "가짜 카페"),
                      AssistantRecordQuery(kind: .ledger, keyword: "가짜 카페 12호점"),
                      AssistantRecordQuery(kind: .ledger, keyword: "없는 가게")] {
            let plain = AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar)
            let result = await AssistantRecordQueryEngine.reranked(query, question: "얼마 썼지", sources: sources, now: now, calendar: calendar, using: rerank(transport))
            XCTAssertEqual(result, plain)
        }
        XCTAssertEqual(transport.calls.count, 0)
    }

    // MARK: 보내는 글

    func testPayloadHasNoFilteredPatterns() async {
        let query = AssistantRecordQuery(kind: .memos, keyword: "가짜 카페")
        let transport = FakeTransport()
        _ = await AssistantRecordQueryEngine.reranked(query, question: "조용한 카페", sources: sources, now: now, calendar: calendar, using: rerank(transport))
        // 좌표·전화가 든 메모 둘은 빠지고 하나만 남아 보내지 않는다(둘 미만).
        XCTAssertEqual(transport.calls.count, 0)

        let ledgerQuery = AssistantRecordQuery(kind: .ledger, keyword: "가짜 카페")
        _ = await AssistantRecordQueryEngine.reranked(ledgerQuery, question: "조용한 카페", sources: sources, now: now, calendar: calendar, using: rerank(transport))
        let sent = transport.calls.flatMap { [$0.query] + $0.documents }
        XCTAssertFalse(sent.isEmpty)
        for text in sent {
            XCTAssertTrue(ServerSearchFilter.sendable(text), text)
            XCTAssertNil(text.range(of: #"\d{5,}"#, options: .regularExpression), text)
            XCTAssertFalse(text.contains("@"), text)
            XCTAssertFalse(text.contains(":"), "시각은 보내지 않는다: \(text)")
        }
        XCTAssertEqual(transport.calls.last?.documents.first, "2026-11-14 · ledger · 가짜 카페 14호점 · 가짜 동네 · ₩14,000")
    }

    func testFilterRules() {
        for bad in ["37.12345, 127.12345", "카드 1234 5678 9012", "010-0000-0000", "a@b.co", "번호 123456", "１２３４５", "계좌 123-456-789", "가＠나.com"] {
            XCTAssertFalse(ServerSearchFilter.sendable(bad), bad)
        }
        for good in ["2026-11-24 · ledger · 가짜 카페", "₩30,000", "1234번 버스"] {
            XCTAssertTrue(ServerSearchFilter.sendable(good), good)
        }
        XCTAssertNil(ServerSearchCandidate.text(.init(date: "2026-11-01", title: "가짜 카페 37.12345,127.12345"), kind: .memos))
    }

    func testQuestionWithFilteredPatternIsNotSent() async {
        let transport = FakeTransport()
        let query = AssistantRecordQuery(kind: .ledger, keyword: "가짜 카페")
        let plain = AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar)
        let result = await AssistantRecordQueryEngine.reranked(query, question: "010-0000-0000 가게 어디", sources: sources, now: now, calendar: calendar,
                                                               using: rerank(transport))
        XCTAssertEqual(transport.calls.count, 0)
        XCTAssertEqual(result, plain)
    }

    func testRunWithWiderLimitKeepsDefaultSameAsBefore() {
        let query = AssistantRecordQuery(kind: .ledger, keyword: "가짜 카페")
        let narrow = AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar)
        let wide = AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar, limit: 50)
        XCTAssertEqual(narrow.items.count, 10)
        XCTAssertEqual(wide.items.count, 14)
        XCTAssertEqual(Array(wide.items.prefix(10)), narrow.items)
    }
}
