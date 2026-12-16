import Foundation

/// 공용 검색(ALG1124A01 5절). 상단 통합 검색의 「여행 팩·도시」 칸을 채운다.
/// - 앱은 Algolia 키 없이 중계 서버(`GET /search/public`)에만 묻는다. 서버가 검색 키로 대신 찾고 검색 수를 센다.
/// - 보내는 것은 검색어·도시·분류·개수뿐이다. 현재 위치·좌표·기기 식별자·기록 원문은 보내지 않는다(geo-search 금지).
/// - 실패·저하(`degraded`)·오프라인·몫 없음은 모두 nil이라 칸을 그리지 않는다. 오류 문구·재시도 독촉은 없다.
/// - 기기 하루 몫은 도시 팩 검색과 같은 `TripPackSearchBudget`을 나눠 쓴다(새 저장 키 없음).

struct TripPublicSearchHit: Decodable, Equatable, Identifiable, Sendable {
    var index: String
    var objectID: String
    var kind: String
    var city: String
    var name: String?
    var nameKo: String?
    var category: String?
    var area: String?
    var country: String?
    /// 팩 항목의 공개 장소 좌표(도시 문서에는 없다). 사용자 좌표가 아니다.
    var lat: Double?
    var lng: Double?

    var id: String { index + "|" + objectID }
    var isCity: Bool { kind == "city" }
}

struct TripPublicSearchQuery: Hashable, Sendable {
    var text: String
    var city: String?
    var kind: String?
    var limit: Int

    var cacheKey: String { "\(text.lowercased())|\(city ?? "")|\(kind ?? "")" }
}

/// 서버 호출. 시험에서는 가짜로 바꾼다. 실패·시간 초과·`degraded`는 nil.
protocol TripPublicSearchTransport: Sendable {
    func search(_ query: TripPublicSearchQuery) async -> [TripPublicSearchHit]?
}

actor TripPublicSearch {
    static let shared = TripPublicSearch()
    static let minimumCharacters = 2
    /// 지시서 5-1의 상한은 100자지만 서버(`PUBLIC_LIMITS.queryChars`)는 60자를 넘으면 422라, 몫을 버리지 않게 60자에서 멈춘다.
    static let maximumCharacters = 60
    static let debounceNanoseconds: UInt64 = 400_000_000
    static let cacheLifetime: TimeInterval = 600
    static let cacheLimit = 40
    static let defaultLimit = MapHomeRecordSearch.perSection

    private struct CacheEntry { var hits: [TripPublicSearchHit]; var at: Date }

    private let transport: any TripPublicSearchTransport
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let debounce: UInt64
    private var cache: [String: CacheEntry] = [:]
    private var generation = 0

    init(
        transport: any TripPublicSearchTransport = TripPublicSearchLive(), defaults: UserDefaults = .standard,
        debounceNanoseconds: UInt64 = TripPublicSearch.debounceNanoseconds, now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.transport = transport
        self.defaults = defaults
        self.debounce = debounceNanoseconds
        self.now = now
    }

    /// 입력이 멈춘 뒤에 찾는다. 그 사이 새 검색어가 오면(generation이 바뀌면) 이 검색의 답은 버린다.
    func debouncedSearch(_ text: String, city: String? = nil, kind: String? = nil) async -> [TripPublicSearchHit]? {
        generation += 1
        let mine = generation
        guard let query = Self.query(text, city: city, kind: kind) else { return nil }
        if let hit = freshEntry(query) { return hit.hits.isEmpty ? nil : hit.hits }
        do { try await Task.sleep(nanoseconds: debounce) } catch { return nil }
        guard !Task.isCancelled, mine == generation else { return nil }
        let hits = await search(text, city: city, kind: kind)
        guard !Task.isCancelled, mine == generation else { return nil }
        return hits
    }

    private func freshEntry(_ query: TripPublicSearchQuery) -> CacheEntry? {
        guard let hit = cache[query.cacheKey], now().timeIntervalSince(hit.at) < Self.cacheLifetime else { return nil }
        return hit
    }

    /// 바로 찾는다(디바운스 없음). 결과가 없거나 실패하면 nil.
    func search(_ text: String, city: String? = nil, kind: String? = nil) async -> [TripPublicSearchHit]? {
        guard let query = Self.query(text, city: city, kind: kind) else { return nil }
        if let hit = freshEntry(query) {
            return hit.hits.isEmpty ? nil : hit.hits
        }
        guard TripPackSearchBudget.spend(defaults: defaults, now: now()),
              let hits = await transport.search(query) else { return nil }
        cache[query.cacheKey] = CacheEntry(hits: hits, at: now())
        if cache.count > Self.cacheLimit, let oldest = cache.min(by: { $0.value.at < $1.value.at })?.key { cache[oldest] = nil }
        return hits.isEmpty ? nil : hits
    }

    /// 짧거나 긴 검색어는 호출하지 않는다(nil).
    nonisolated static func query(_ text: String, city: String?, kind: String?) -> TripPublicSearchQuery? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (minimumCharacters...maximumCharacters).contains(trimmed.count) else { return nil }
        return TripPublicSearchQuery(text: trimmed, city: city, kind: kind, limit: defaultLimit)
    }
}

/// 검색 전용 키로 중계 서버의 검색 경로를 부른다(REF1130A01: 공개 검색·여행 묶음 검색이 같은 코드를 따로 갖고 있었다).
/// 서버 주소를 먼저 보고 키를 받는다(주소가 없으면 등록하지 않는다). 401이면 키를 버리게 알리고, 200일 때만 몸통을 준다.
enum TripSearchRelayCall {
    static func get(_ path: String, query: [URLQueryItem], timeout: TimeInterval) async -> Data? {
        guard let url = TripRelay.url(path, query: query), let token = await AssistantRegistration.searchToken() else { return nil }
        let request = TripRelay.bearerRequest(url, token: token, timeout: timeout)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
        if status == 401 { await AssistantRegistration.searchTokenRejected() }
        return status == 200 ? data : nil
    }
}

/// 실제 호출: 설치마다의 검색 전용 키로 `GET /search/public`. 서버 주소·키가 없거나 실패하면 nil.
struct TripPublicSearchLive: TripPublicSearchTransport {
    static let timeout: TimeInterval = 3

    private struct Reply: Decodable {
        var hits: [TripPublicSearchHit]
        var degraded: Bool?
    }

    func search(_ query: TripPublicSearchQuery) async -> [TripPublicSearchHit]? {
        guard let data = await TripSearchRelayCall.get("/search/public", query: Self.items(query), timeout: Self.timeout) else { return nil }
        return Self.decode(data)
    }

    /// 검색어·도시·분류·개수만. 좌표·위치·식별자 칸은 없다.
    static func items(_ query: TripPublicSearchQuery) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "q", value: query.text), URLQueryItem(name: "limit", value: String(query.limit))]
        if let city = query.city { items.append(URLQueryItem(name: "city", value: city)) }
        if let kind = query.kind { items.append(URLQueryItem(name: "kind", value: kind)) }
        return items
    }

    /// `degraded`(키 없음·상류 실패)는 실패와 같다.
    static func decode(_ data: Data) -> [TripPublicSearchHit]? {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.degraded != true else { return nil }
        return reply.hits
    }
}

/// 화면이 든 공용 검색 답. 지금 검색어와 같은 답만 보이므로, 새 답이 오기 전에는 칸을 그리지 않는다.
struct MapHomeTripSearchHits: Equatable {
    var query = ""
    var hits: [TripPublicSearchHit] = []

    func visible(for current: String) -> [TripPublicSearchHit] {
        !current.isEmpty && current == query ? hits : []
    }
}
