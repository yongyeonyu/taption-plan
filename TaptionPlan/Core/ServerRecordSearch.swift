import CryptoKit
import Foundation
import TaptionAssistantKit

// 서버 의미 검색(VYG1124A01, QTA1124A01 18절 대표 확정 2026-11-24 10:05). 유료·베타만, 설정 스위치(기본 꺼짐)를 켰을 때만 쓴다.
// 기본 동의는 후보 재정렬에만 쓴다: 질문과 후보의 짧은 글(날짜·종류·제목·장소 이름·금액)을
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

/// 서버 의미 색인. 묶음 갱신은 별도 동의가 있을 때만 한다.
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

    private static var writes = 0
    private static var syncing = false
    private static var remainingBatches: Task<Void, Never>?

    private static var cachedHits: (key: SHA256.Digest, ids: [String], until: Date)?
    private static let resumeKey = "semanticResumeOwnerV1"
    private var ownerHash: Data? {
        env.defaults.string(forKey: AssistantRegistration.registeredKey).map { Data(SHA256.hash(data: Data($0.utf8))) }
    }
    var shouldResume: Bool {
        allowed && ownerHash != nil && env.defaults.data(forKey: Self.resumeKey) == ownerHash
    }

    static func stopIndexing() {
        remainingBatches?.cancel()
        remainingBatches = nil
    }
    func deleteAll() async -> Bool {
        Self.stopIndexing()
        Self.cachedHits = nil
        env.defaults.removeObject(forKey: Self.resumeKey)
        while Self.writes > 0 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return await send("/search/erase", method: "DELETE", body: nil)?.status == 200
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

// 기존 재정렬 동의와 분리한다. 사용자가 미니채팅에서 의미 검색을 요청할 때만 동기화한다.
enum PersonalSemanticIndex {
    static let enabledKey = "personalSemanticIndexV1"
    static let pendingKey = "personalSemanticErasePending"
    struct Document: Encodable, Sendable {
        let docId: String
        let kind: String
        let day: String
        let text: String
    }
    struct Candidate: Sendable {
        let document: Document
        let item: AssistantRecordResult.Item
    }

    static func safe(_ text: String) -> Bool {
        ServerSearchFilter.sendable(text) && !AssistantActivityBuilder.isAddressLike(text)
            && text.range(of: #"[+-]?\d{1,3}\.\d{3,}"#, options: .regularExpression) == nil
    }

    nonisolated static func sample(_ rows: [Candidate]) -> [Candidate] {
        guard rows.count > 3000 else { return rows }
        // 안정적인 해시 순서로 뽑아 새 기록 하나 때문에 과거 표본 전체가 교체되지 않게 한다.
        return Array(rows.prefix(2400)) + rows.dropFirst(2400).sorted { $0.document.docId < $1.document.docId }.prefix(600)
    }

    @concurrent static func prepare(_ rows: [Candidate], owner: String, query: String) async -> ([Candidate], SHA256.Digest, [Candidate]) {
        let key = SHA256.hash(data: Data(([owner, query] + rows.map { $0.document.docId }).joined(separator: "\u{0}").utf8))
        let tokens = MapHomeRecordSearch.tokens(query)
        let exact = rows.lazy.filter { MapHomeRecordSearch.matches(tokens, [$0.document.text]) }.prefix(10)
        return (sample(rows), key, Array(exact))
    }

    @concurrent static func candidates(_ data: AssistantRecordQueryEngine.Sources, calendar: Calendar) async -> [Candidate] {
        typealias Engine = AssistantRecordQueryEngine
        var rows: [(AssistantRecordQuery.Kind, AssistantRecordResult.Item)] = []
        for stay in data.stays where !stay.displayName.isEmpty {
            rows.append((.activity, .init(date: Engine.dayText(stay.span.start, calendar), title: stay.displayName)))
        }
        for memo in data.memos where !memo.isSticker && ServerSearchFilter.sendable(memo.text) {
            rows.append((.memos, .init(date: Engine.dayText(memo.occurredAt, calendar), title: memo.text)))
        }
        for kind in [AssistantRecordQuery.Kind.ledger, .schedule, .trips] {
            let result = Engine.run(.init(kind: kind), sources: data, now: .now, calendar: calendar, limit: Int.max)
            rows += result.items.map { (kind, $0) }
        }
        var seen = Set<String>(), result = [Candidate]()
        for (kind, item) in rows.sorted(by: { $0.1.date > $1.1.date }) {
            guard !Task.isCancelled else { break }
            guard safe(item.title), item.title.utf8.count < 32768 else { continue }
            let text = String(item.title.prefix(80))
            let digest = SHA256.hash(data: Data("\(kind.rawValue)|\(item.date)|\(text)".utf8))
            let id = "v1-" + digest.prefix(24).map { String(format: "%02x", $0) }.joined()
            if seen.insert(id).inserted {
                var local = item
                local.title = text
                result.append(Candidate(document: Document(docId: id, kind: kind.rawValue, day: item.date, text: text), item: local))
            }
        }
        return result
    }
}

extension RelayServerSearch {
    private struct Catalog: Decodable { let ids: [String] }
    private struct Embeddings: Decodable { let vectors: [[Float]?]? }
    private struct Hits: Decodable {
        struct Hit: Decodable { let docId: String }
        let hits: [Hit]
    }
    private struct QueryBody: Encodable { let vector: [Float]; let topK: Int }
    private struct EmbedBody: Encodable { let texts: [String]; let inputType: String }
    private struct BatchAnswer: Decodable { let indexed: Int }

    private var allowed: Bool {
        let defaults = UserDefaults.standard
        return !Task.isCancelled && AssistantAIConsent.current().cloud &&
            ServerSearchSettings.isOn(AssistantQuotaStore.shared.load()) &&
            defaults.bool(forKey: PersonalSemanticIndex.enabledKey) &&
            !defaults.bool(forKey: PersonalSemanticIndex.pendingKey)
    }

    private func post<Body: Encodable, Answer: Decodable>(_ path: String, _ value: Body, as: Answer.Type) async -> Answer? {
        guard allowed, let body = try? JSONEncoder().encode(value),
              let reply = await send(path, method: "POST", body: body), reply.status == 200, allowed else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: reply.data)
    }

    private func uploadBatch(_ docs: [PersonalSemanticIndex.Document]) async -> Bool {
        Self.writes += 1
        defer { Self.writes -= 1 }
        let reply = await post("/search/batch", ["documents": docs], as: BatchAnswer.self)
        return reply?.indexed == docs.count
    }

    struct SemanticMatches {
        let items: [AssistantRecordResult.Item]
        let buildingIndex: Bool
    }

    func semantic(_ query: String, data: AssistantRecordQueryEngine.Sources) async -> SemanticMatches? {
        await synchronize(query, data: data)
    }

    func resume(_ data: AssistantRecordQueryEngine.Sources) async {
        guard shouldResume else { return }
        _ = await synchronize(nil, data: data)
    }

    private func synchronize(_ request: String?, data: AssistantRecordQueryEngine.Sources) async -> SemanticMatches? {
        let query = request ?? ""
        guard allowed, !Self.syncing, request == nil || (query.count <= 200 && PersonalSemanticIndex.safe(query)) else { return nil }
        guard let owner = env.defaults.string(forKey: AssistantRegistration.registeredKey) else { return nil }
        Self.stopIndexing()
        Self.syncing = true
        defer { Self.syncing = false }
        let all = await PersonalSemanticIndex.candidates(data, calendar: .current)
        guard allowed else { return nil }
        let (rows, cacheKey, exact) = await PersonalSemanticIndex.prepare(all, owner: owner, query: query)
        guard allowed else { return nil }
        guard owner == env.defaults.string(forKey: AssistantRegistration.registeredKey) else { return nil }
        let local = Dictionary(uniqueKeysWithValues: rows.map { ($0.document.docId, $0.item) })
        if request != nil, let cache = Self.cachedHits, cache.key == cacheKey, cache.until > .now {
            let items = cache.ids.compactMap { id in local[id] ?? exact.first { $0.document.docId == id }?.item }
            return .init(items: items, buildingIndex: false)
        }
        guard let catalog = await post("/search/catalog", ["remove": [String]()], as: Catalog.self) else { return nil }
        let known = Set(catalog.ids)
        let stale = known.filter { $0.hasPrefix("v1-") && local[$0] == nil }.sorted()
        for i in stride(from: 0, to: stale.count, by: 500) {
            guard owner == env.defaults.string(forKey: AssistantRegistration.registeredKey),
                  await post("/search/catalog", ["remove": Array(stale[i...].prefix(500))], as: Catalog.self) != nil else { return nil }
        }
        let pending = rows.map(\.document).filter { !known.contains($0.docId) }
        // 첫 묶음만 기다린다. 나머지는 분당 20회 제한을 공유하는 다른 기능에 여유를 남긴다.
        let size = 32
        guard allowed, owner == env.defaults.string(forKey: AssistantRegistration.registeredKey) else { return nil }
        if pending.isEmpty { env.defaults.removeObject(forKey: Self.resumeKey) }
        else { env.defaults.set(ownerHash, forKey: Self.resumeKey) }
        guard !local.isEmpty else { return .init(items: [], buildingIndex: false) }
        guard owner == env.defaults.string(forKey: AssistantRegistration.registeredKey) else { return nil }
        if !pending.isEmpty, !(await uploadBatch(Array(pending.prefix(size)))) { return nil }
        if pending.count > size {
            Self.remainingBatches = Task { @MainActor in
                for i in stride(from: size, to: pending.count, by: size) {
                    do { try await Task.sleep(for: .seconds(6)) } catch { return }
                    guard allowed, owner == env.defaults.string(forKey: AssistantRegistration.registeredKey),
                          await uploadBatch(Array(pending[i...].prefix(size))) else { return }
                }
                if allowed, owner == env.defaults.string(forKey: AssistantRegistration.registeredKey) {
                    env.defaults.removeObject(forKey: Self.resumeKey)
                }
            }
        } else { env.defaults.removeObject(forKey: Self.resumeKey) }
        guard request != nil, owner == env.defaults.string(forKey: AssistantRegistration.registeredKey) else { return nil }
        guard let embedding = await post("/search/embed", EmbedBody(texts: [query], inputType: "query"), as: Embeddings.self),
              let vectors = embedding.vectors, vectors.count == 1, let vector = vectors[0], vector.count == 1024,
              let result = await post("/search/query", QueryBody(vector: vector, topK: 10), as: Hits.self) else { return nil }
        // Atlas 색인 반영을 기다리는 동안 새 기록의 정확한 단어 일치도 함께 보여 준다.
        var seen = Set<String>()
        guard allowed, owner == env.defaults.string(forKey: AssistantRegistration.registeredKey) else { return nil }
        var ids = [String]()
        var items = [AssistantRecordResult.Item]()
        for row in exact {
            seen.insert(row.document.docId)
            ids.append(row.document.docId)
            items.append(row.item)
        }
        for hit in result.hits where items.count < 10 && seen.insert(hit.docId).inserted {
            guard let item = local[hit.docId] else { continue }
            ids.append(hit.docId)
            items.append(item)
        }
        if pending.isEmpty {
            Self.cachedHits = (cacheKey, ids, Date.now.addingTimeInterval(60))
        }
        return .init(items: items, buildingIndex: pending.count > size)
    }
}
