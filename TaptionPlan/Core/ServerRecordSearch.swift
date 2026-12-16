import CryptoKit
import Foundation
import TaptionAssistantKit

// 서버 의미 검색(VYG1124A01, QTA1124A01 18절 대표 확정 2026-11-24 10:05). 유료·베타만, 설정 스위치(기본 꺼짐)를 켰을 때만 쓴다.
// 지금 하는 일은 기록 질문 2단 검색(RQY1123A01)의 후보 순서 다시 매기기 하나다: 질문과 후보의 짧은 글(날짜·종류·제목·장소 이름·금액)을
// 중계 서버 `/search/rerank`로 보내 Voyage AI 리랭크 순서만 받는다. 후보에 없던 기록은 생기지 않고, 실패하면 기기 순서 그대로다.
// 스위치가 꺼져 있거나 무료면 네트워크를 부르지 않는다.

/// 스위치 상태(기기 UserDefaults)와 누가 볼 수 있는지.
enum ServerSearchSettings {
    static let enabledKey = "serverSearchEnabled"

    enum Access: Equatable {
        /// 유료·베타: 스위치를 그린다.
        case available
        /// 무료: 스위치 없이 「기기 안 검색만」 한 줄.
        case onDeviceOnly
        /// 플랜을 아직 모른다(오프라인 첫 실행·옛 서버): 아무것도 그리지 않는다.
        case unknown
    }

    static func access(_ snapshot: AssistantQuotaStore.Snapshot?) -> Access {
        guard let quota = snapshot?.quota, quota.isWeekly else { return .unknown }
        return quota.hasProAccess ? .available : .onDeviceOnly
    }

    /// 지금 서버 검색을 써도 되는지: 유료·베타이고 사용자가 켰을 때만.
    static func isOn(_ snapshot: AssistantQuotaStore.Snapshot?, defaults: UserDefaults = .standard) -> Bool {
        access(snapshot) == .available && defaults.bool(forKey: enabledKey)
    }
}

// MARK: 보내기 전 거르기

/// 서버(`voyage.js` `sendable`)와 같은 규칙을 기기에서 먼저 본다. 걸리면 그 글은 아예 보내지 않는다.
enum ServerSearchFilter {
    private static let patterns = [
        #"-?\d{1,3}\.\d{3,}\s*[,/\s]\s*-?\d{1,3}\.\d{3,}"#,  // 위도·경도 쌍
        #"\d{2,4}[-.\s]\d{3,4}[-.\s]\d{4}"#,                 // 전화
        #"\d{4}[\s-]\d{4}[\s-]\d{4}"#,                       // 끊어 쓴 카드
    ]

    static func sendable(_ text: String) -> Bool {
        // 전각 숫자(０~９)·전각 ＠도 반각으로 보고 센다.
        let flat = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        guard !flat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !flat.contains("@") else { return false }
        if patterns.contains(where: { flat.range(of: $0, options: .regularExpression) != nil }) { return false }
        var run = 0
        for character in flat {
            run = character.isASCII && character.isNumber ? run + 1 : 0
            if run > 4 { return false }   // 네 자리 넘게 이어진 숫자(카드·계좌)
        }
        // 줄표로 끊어 쓴 계좌: 날짜(2026-11-24, 8자리)는 지나가고 9자리부터 막는다.
        for group in flat.split(whereSeparator: { !($0.isASCII && $0.isNumber) && $0 != "-" }) {
            if group.contains("-"), group.filter(\.isNumber).count >= 9 { return false }
        }
        return true
    }
}

// MARK: 후보 글

enum ServerSearchCandidate {
    static let titleLimit = 80
    static let placeLimit = 60

    /// 후보 한 줄의 짧은 글: 날짜 · 종류 · 제목(메모는 이미 80자 조각) · 장소 이름 · 금액. 시각·좌표·주소·계좌는 넣지 않는다.
    /// 거르기에 걸리면 nil(그 후보는 보내지 않고 기기 순서 자리를 지킨다).
    static func text(_ item: AssistantRecordResult.Item, kind: AssistantRecordQuery.Kind) -> String? {
        var parts = [item.date, kind.rawValue, String(item.title.prefix(titleLimit))]
        if let place = item.place, !place.isEmpty { parts.append(String(place.prefix(placeLimit))) }
        if let amount = item.amountKRW, amount.isFinite { parts.append("₩" + Int(amount.rounded()).formatted(.number.locale(Locale(identifier: "en_US")))) }
        let text = parts.map { $0.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
        return ServerSearchFilter.sendable(text) ? text : nil
    }

    /// 보낸 후보 자리(`positions`)끼리만 순서를 바꾼다. `ranking`은 보낸 글의 자리(0부터)를 관련 높은 순으로 준 것.
    /// 범위 밖·겹친 자리는 버리고, 순위에 없는 보낸 후보는 원래 순서로 뒤에 붙인다. 보내지 않은 후보는 제자리.
    static func reorder<Item>(_ items: [Item], positions: [Int], ranking: [Int]) -> [Item] {
        var seen = Set<Int>()
        let ranked = ranking.filter { (0..<positions.count).contains($0) && seen.insert($0).inserted }
        let order = ranked + (0..<positions.count).filter { !seen.contains($0) }
        var out = items
        for (slot, sent) in zip(positions, order) { out[slot] = items[positions[sent]] }
        return out
    }
}

// MARK: 전송

/// `/search/rerank`를 부르는 자리. 시험은 가짜를 넣는다.
@MainActor
protocol ServerSearchTransport {
    /// 보낸 글의 자리(0부터)를 관련 높은 순으로. 실패·저하(`scores: null`)·429·503·시간 초과면 nil.
    func rerank(query: String, documents: [String]) async -> [Int]?
}

/// 서버 의미 색인(Atlas, QTA1124A01 18-6)이 들어올 자리. 지금 서버 저장소는 닫혀 있어(`/search/index` 503 `search_unavailable`)
/// 앱은 기록 벡터를 올리지 않고 `deleteAll`만 부른다. 색인기는 이 프로토콜의 `upsert`를 부르는 쪽으로 붙인다.
@MainActor
protocol ServerSearchIndexing {
    func upsert(_ document: ServerSearchIndexDocument) async -> Bool
    /// 그 소유자 문서 전부 지우기(스위치 끄기 = 삭제). 서버가 지웠거나 지울 것이 없다고 답하면 true.
    func deleteAll() async -> Bool
}

/// `/search/index` 한 건. 원문은 없고 벡터와 최소 메타데이터만(18-2).
struct ServerSearchIndexDocument: Equatable, Sendable {
    var docID: String
    var kind: String
    /// `YYYY-MM-DD`
    var day: String
    var vector: [Float]
}

/// 중계 서버(주인 키)로 부르는 실제 구현.
@MainActor
struct RelayServerSearch: ServerSearchTransport, ServerSearchIndexing {
    static let timeout: TimeInterval = 10
    var env: AssistantRegistration.Environment = .live

    func rerank(query: String, documents: [String]) async -> [Int]? {
        let body = try? JSONEncoder().encode(RerankBody(query: query, documents: documents, topK: documents.count))
        guard let reply = await send("/search/rerank", method: "POST", body: body), reply.status == 200,
              let answer = try? JSONDecoder().decode(RerankAnswer.self, from: reply.data) else { return nil }
        return answer.scores.compactMap(\.index)
    }

    func upsert(_ document: ServerSearchIndexDocument) async -> Bool {
        let body = try? JSONEncoder().encode(IndexBody(docId: document.docID, kind: document.kind, day: document.day,
                                                       vector: document.vector.map(Double.init)))
        return await send("/search/index", method: "POST", body: body)?.status == 200
    }

    /// 503 `search_unavailable`(저장소가 아직 닫힘)·403(무료)은 서버에 이 기기 문서가 없다는 뜻이라 지운 것으로 본다.
    func deleteAll() async -> Bool {
        guard let status = await send("/search/index", method: "DELETE", body: nil)?.status else { return false }
        return status == 200 || status == 403 || status == 503
    }

    // 요청·답 모양(TDB1213A02). 답의 `index`는 소수로 와도 정수로 읽고, 읽지 못한 항목은 건너뛴다(예전과 같음).
    private struct RerankBody: Encodable { let query: String; let documents: [String]; let topK: Int }
    private struct IndexBody: Encodable { let docId: String; let kind: String; let day: String; let vector: [Double] }
    struct RerankAnswer: Decodable {
        struct Score: Decodable {
            let index: Int?
            private enum CodingKeys: String, CodingKey { case index }
            init(from decoder: Decoder) throws {
                // 정수도 Double로 읽힌다. 객체가 아니거나 칸이 없으면 nil.
                index = (try? decoder.container(keyedBy: CodingKeys.self).decode(Double.self, forKey: .index))
                    .flatMap { Int(exactly: $0.rounded(.towardZero)) }
            }
        }
        let scores: [Score]
    }

    private func send(_ path: String, method: String, body: Data?) async -> (status: Int, data: Data)? {
        guard env.host != nil, AssistantRegistration.isReady(env),
              let request = TripRelay.commandRequest(path, method: method, body: body, env: env, timeout: Self.timeout) else { return nil }
        let session = env.session
        // 429를 기다리며 질문을 붙잡지 않는다(실패는 기기 순서로).
        return await TripRelay.$singleAttempt.withValue(true) { await TripRelay.send(request, session: session) }
    }
}

// MARK: 그날 캐시

/// 같은 질문·같은 후보 묶음의 순서를 그날 안에서 다시 쓴다(VYG 3-6). 기기 UserDefaults, 날이 바뀌면 비운다.
struct ServerSearchRerankCache {
    static let key = "serverSearchRerankCache.v1"
    static let limit = 200
    var defaults: UserDefaults = .standard

    static func entryKey(question: String, documents: [String]) -> String {
        let normalized = question.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let digest = SHA256.hash(data: Data(([normalized] + documents).joined(separator: "\u{1F}").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func ranking(question: String, documents: [String], day: String) -> [Int]? {
        guard let stored = defaults.dictionary(forKey: Self.key), stored["day"] as? String == day else { return nil }
        return (stored["entries"] as? [String: [Int]])?[Self.entryKey(question: question, documents: documents)]
    }

    func save(_ ranking: [Int], question: String, documents: [String], day: String) {
        let stored = defaults.dictionary(forKey: Self.key)
        var entries = stored?["day"] as? String == day ? (stored?["entries"] as? [String: [Int]] ?? [:]) : [:]
        if entries.count >= Self.limit { entries.removeAll() }
        entries[Self.entryKey(question: question, documents: documents)] = ranking
        defaults.set(["day": day, "entries": entries], forKey: Self.key)
    }

    func clear() { defaults.removeObject(forKey: Self.key) }
}

// MARK: 순서 다시 매기기

@MainActor
struct ServerRecordRerank {
    static let candidateLimit = 50
    static let questionLimit = 500

    var transport: any ServerSearchTransport
    var cache = ServerSearchRerankCache()

    /// 스위치가 켜진 유료·베타일 때만. 아니면 nil(네트워크 0회).
    static func live(defaults: UserDefaults = .standard, quota: AssistantQuotaStore = .shared) -> Self? {
        guard ServerSearchSettings.isOn(quota.load(), defaults: defaults) else { return nil }
        return Self(transport: RelayServerSearch(), cache: ServerSearchRerankCache(defaults: defaults))
    }

    /// 후보의 순서만 바꾼다. 보낼 후보가 둘 미만·질문이 걸러짐·실패면 받은 순서 그대로.
    func order(question: String, items: [AssistantRecordResult.Item], kind: AssistantRecordQuery.Kind, day: String) async -> [AssistantRecordResult.Item] {
        let query = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.questionLimit))
        guard ServerSearchFilter.sendable(query) else { return items }
        var positions: [Int] = [], documents: [String] = []
        for (index, item) in items.prefix(Self.candidateLimit).enumerated() {
            guard let text = ServerSearchCandidate.text(item, kind: kind) else { continue }
            positions.append(index)
            documents.append(text)
        }
        guard documents.count > 1 else { return items }
        if let cached = cache.ranking(question: query, documents: documents, day: day) {
            return ServerSearchCandidate.reorder(items, positions: positions, ranking: cached)
        }
        guard let ranking = await transport.rerank(query: query, documents: documents) else { return items }
        cache.save(ranking, question: query, documents: documents, day: day)
        return ServerSearchCandidate.reorder(items, positions: positions, ranking: ranking)
    }
}

extension AssistantRecordQueryEngine {
    /// 기록 질문 결과를 서버 의미 검색 순서로(켠 유료·베타만). 후보 50건에서 순서를 매긴 뒤 AI에 싣는 상위 10건만 남긴다.
    /// 목록이 아닌 답(합계·최댓값·건수·D-day·하루 지표)은 순서가 답을 바꾸지 않아 부르지 않는다. 총 N건·값은 그대로다.
    @MainActor
    static func reranked(_ query: Query, question: String, sources: Sources, now: Date, calendar: Calendar,
                         using rerank: ServerRecordRerank, candidates: Result? = nil) async -> Result {
        let wide = candidates ?? run(query, sources: sources, now: now, calendar: calendar, limit: ServerRecordRerank.candidateLimit)
        var result = wide
        result.items = Array(wide.items.prefix(Result.maxItems))
        guard wide.aggregation == .list, !isDayMetric(query), wide.items.count > 1 else { return result }
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let ordered = await rerank.order(question: question, items: wide.items, kind: wide.kind, day: day)
        result.items = Array(ordered.prefix(Result.maxItems))
        return result
    }
}
