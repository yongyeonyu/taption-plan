import Synchronization
import XCTest
@testable import TaptionPlan

/// ALG1124A01 5절·7절(앱 9~14): 공용 검색 `GET /search/public`의 앱 쪽 규칙. 서버는 가짜 전송으로 바꾼다. 도시·장소는 전부 시험용 가짜다.
final class TripPublicSearchTests: XCTestCase {
    private final class FakeTransport: TripPublicSearchTransport, Sendable {
        private let calls = Mutex<[TripPublicSearchQuery]>([])
        let hits: [TripPublicSearchHit]?
        let slowText: String?
        init(hits: [TripPublicSearchHit]? = [TripPublicSearchTests.hit("a")], slowText: String? = nil) {
            self.hits = hits; self.slowText = slowText
        }
        var queries: [TripPublicSearchQuery] { calls.withLock { $0 } }
        func search(_ query: TripPublicSearchQuery) async -> [TripPublicSearchHit]? {
            calls.withLock { $0.append(query) }
            if query.text == slowText { try? await Task.sleep(nanoseconds: 300_000_000) }
            return hits.map { list in list.map { var hit = $0; hit.name = query.text; return hit } }
        }
    }

    private final class Clock: Sendable {
        private let value = Mutex(Date(timeIntervalSince1970: 1_790_000_000))
        var now: Date { value.withLock { $0 } }
        func advance(_ seconds: TimeInterval) { value.withLock { $0 += seconds } }
    }

    static func hit(_ id: String, lat: Double? = 10, lng: Double? = 20) -> TripPublicSearchHit {
        TripPublicSearchHit(index: "trip_packs_v1", objectID: "fixture-city:1:\(id)", kind: "place", city: "fixture-city",
                            name: "가게\(id)", nameKo: "가게\(id)", category: "restaurant", area: "예시구", country: nil, lat: lat, lng: lng)
    }

    private func suite() -> String { "TripPublicSearchTests-\(UUID().uuidString)" }

    private func engine(_ transport: FakeTransport, suite: String? = nil, clock: Clock = Clock()) -> TripPublicSearch {
        let defaults = UserDefaults(suiteName: suite ?? self.suite())!
        return TripPublicSearch(transport: transport, defaults: defaults, debounceNanoseconds: 1_000_000, now: { clock.now })
    }

    // 9. 2자 미만(과 서버가 받지 않는 긴 검색어)은 호출하지 않는다.
    func testShortOrTooLongQueriesMakeNoNetworkCall() async {
        let transport = FakeTransport()
        let search = engine(transport)
        let empty = await search.search("   ")
        let one = await search.debouncedSearch(" 가 ")
        let long = await search.search(String(repeating: "가", count: TripPublicSearch.maximumCharacters + 1))
        XCTAssertNil(empty); XCTAssertNil(one); XCTAssertNil(long)
        XCTAssertTrue(transport.queries.isEmpty)
        let two = await search.search("라멘")
        XCTAssertEqual(two?.count, 1)
        XCTAssertEqual(transport.queries.map(\.text), ["라멘"])
    }

    // 10. 시간 초과·오프라인(nil)·degraded는 칸이 없고, 내 기록 칸의 줄 수는 그대로다.
    func testFailuresAndDegradedRepliesDrawNoSection() async throws {
        let failed = await engine(FakeTransport(hits: nil)).debouncedSearch("라멘")
        XCTAssertNil(failed)
        let empty = await engine(FakeTransport(hits: [])).search("라멘")
        XCTAssertNil(empty, "결과 0건도 칸을 그리지 않는다")

        let degraded = Data(#"{"hits":[],"source":"local","degraded":true,"notice":"algolia_failed"}"#.utf8)
        XCTAssertNil(TripPublicSearchLive.decode(degraded))
        let ok = Data(#"{"format":"bokki-search","version":1,"hits":[{"index":"trip_public_v1","objectID":"city:fixture-city:1","kind":"city","city":"fixture-city","version":1,"name":"Fixture","nameKo":"가짜시","country":"XX","count":3}],"total":1,"source":"algolia","degraded":false}"#.utf8)
        let decoded = try XCTUnwrap(TripPublicSearchLive.decode(ok))
        XCTAssertEqual(decoded.map(\.isCity), [true])
        XCTAssertNil(decoded.first?.lat)
        XCTAssertNil(TripPublicSearchLive.decode(Data("not json".utf8)))

        let state = MapHomeTripSearchHits()
        XCTAssertTrue(state.visible(for: "라멘").isEmpty, "답이 오기 전에는 칸이 없다")
        let section = MapHomeRecordSearch.Section(kind: .memo, hits: [MapHomeRecordSearch.Hit(id: "memo:1", kind: .memo, title: "라멘", detail: "", date: .now)], count: 1)
        XCTAssertEqual(MapHomeRecordSearch.rowCount(sections: [section], tripHits: state.visible(for: "라멘").count, showsAskAI: true), 3)
    }

    // 11. 이전 검색어의 늦은 답은 버린다.
    func testLateResponseForAnOlderQueryIsDropped() async {
        let transport = FakeTransport(slowText: "라멘")
        let search = engine(transport)
        let older = Task { await search.debouncedSearch("라멘") }
        for _ in 0..<200 where transport.queries.isEmpty { try? await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(transport.queries.map(\.text), ["라멘"], "앞 검색이 전송까지 갔다")
        let newer = await search.debouncedSearch("우동")
        let late = await older.value
        XCTAssertNil(late, "검색어가 바뀐 뒤 온 이전 답은 버린다")
        XCTAssertEqual(newer?.first?.name, "우동")

        let state = MapHomeTripSearchHits(query: "우동", hits: newer ?? [])
        XCTAssertTrue(state.visible(for: "우동라").isEmpty, "지금 검색어와 다른 답은 보이지 않는다")
        XCTAssertEqual(state.visible(for: "우동").count, 1)
    }

    // 12. 하루 60회(도시 팩 검색과 같은 몫)를 넘으면 호출하지 않는다.
    func testSharedDailyBudgetStopsCalls() async {
        let name = suite()
        let store = UserDefaults(suiteName: name)!
        let clock = Clock()
        store.set(["day": TripPackSearchBudget.today(clock.now), "count": TripPackSearchBudget.dailyLimit - 1], forKey: TripPackSearchBudget.storageKey)
        let transport = FakeTransport()
        let search = engine(transport, suite: name, clock: clock)
        let last = await search.search("라멘")
        XCTAssertNotNil(last)
        XCTAssertEqual(TripPackSearchBudget.stored(store).count, TripPackSearchBudget.dailyLimit, "공용 검색도 같은 몫을 쓴다")
        let over = await search.search("우동")
        XCTAssertNil(over)
        XCTAssertEqual(transport.queries.count, 1, "몫이 없으면 전송하지 않는다")
        clock.advance(86_400)
        let nextDay = await search.search("우동")
        XCTAssertNotNil(nextDay, "날이 바뀌면 다시 쓴다")
    }

    // 13. 10분 안의 같은 검색은 캐시를 쓴다(전송 1회).
    func testSameSearchWithinTenMinutesUsesTheCache() async {
        let transport = FakeTransport()
        let clock = Clock()
        let search = engine(transport, clock: clock)
        _ = await search.search("라멘")
        _ = await search.search(" 라멘 ")
        clock.advance(TripPublicSearch.cacheLifetime - 1)
        _ = await search.search("라멘")
        XCTAssertEqual(transport.queries.count, 1)
        clock.advance(2)
        _ = await search.search("라멘")
        XCTAssertEqual(transport.queries.count, 2, "10분이 지나면 다시 묻는다")
        _ = await search.search("라멘", kind: "city")
        XCTAssertEqual(transport.queries.count, 3, "분류가 다르면 다른 검색이다")
    }

    func testCacheKeepsAtMostFortyEntries() async {
        let transport = FakeTransport()
        let clock = Clock()
        let search = engine(transport, clock: clock)
        for i in 0...TripPublicSearch.cacheLimit {
            _ = await search.search("검색\(i)")
            clock.advance(1)
        }
        _ = await search.search("검색0")
        XCTAssertEqual(transport.queries.count, TripPublicSearch.cacheLimit + 2, "가장 오래된 것부터 밀려난다")
    }

    // 14. 행 수·높이 계산이 새 칸(제목 1줄 + 결과)을 포함한다.
    func testRowCountAndHeightIncludeTheTripSection() {
        let section = MapHomeRecordSearch.Section(kind: .schedule, hits: [
            MapHomeRecordSearch.Hit(id: "plan:1", kind: .schedule, title: "가짜 일정", detail: "", date: .now),
        ], count: 1)
        let without = MapHomeRecordSearch.rowCount(sections: [section], tripHits: 0, showsAskAI: false)
        let with = MapHomeRecordSearch.rowCount(sections: [section], tripHits: 2, showsAskAI: true)
        XCTAssertEqual(without, 2)
        XCTAssertEqual(with, 6)
        XCTAssertEqual(MapHomeSearchLayoutMath.searchResultsHeight(resultCount: with) - MapHomeSearchLayoutMath.searchResultsHeight(resultCount: without),
                       4 * MapHomeSearchLayoutMath.searchRowHeight, "제목 1줄 + 결과 2줄 + AI 1줄")
        XCTAssertEqual(MapHomeSearchLayoutMath.searchResultsHeight(resultCount: 10), MapHomeSearchLayoutMath.searchResultsMaximumHeight, "상한은 그대로")
    }

    /// 보내는 것은 검색어·도시·분류·개수뿐이다.
    func testQueryCarriesOnlyTextCityKindAndLimit() throws {
        let query = try XCTUnwrap(TripPublicSearch.query(" 라멘 ", city: "fixture-city", kind: "place"))
        let names = TripPublicSearchLive.items(query).map(\.name)
        XCTAssertEqual(Set(names), ["q", "city", "kind", "limit"])
        XCTAssertEqual(TripPublicSearchLive.items(query).first?.value, "라멘")
        let plain = try XCTUnwrap(TripPublicSearch.query("라멘", city: nil, kind: nil))
        XCTAssertEqual(TripPublicSearchLive.items(plain).map(\.name), ["q", "limit"])
    }
}
