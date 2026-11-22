import Foundation
import Testing
@testable import TaptionAssistantKit
import TaptionRules

/// AIG1122A01 Step 3: 미니 채팅 → `/ai/command` 본문·답 읽기. 값은 모두 가짜다.
struct AssistantCommandGatewayTests {
    private let base = AssistantConverse.Context(today: "2026-11-22", timeZone: "+09:00", language: "ko", region: "가짜시")

    private func object(_ data: Data?) throws -> [String: Any] {
        let data = try #require(data)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func requestIDsMatchTheServerAlphabet() {
        for _ in 0..<50 {
            let id = AssistantCommandGateway.newRequestID()
            #expect(AssistantCommandGateway.isRequestID(id))
            #expect(!id.dropFirst(4).contains { "0O1lI".contains($0) })
        }
        #expect(!AssistantCommandGateway.isRequestID("req_short"))
        #expect(!AssistantCommandGateway.isRequestID("usr_23456789ABCDEFGH"))
    }

    @Test func bodyCarriesPlaceNamesOnlyAndScrubsText() throws {
        let context = AssistantCommandGateway.Context(
            base: base, tz: "Asia/Seoul", placeName: "가짜 주차장",
            recent: [.init(start: "13:10", end: "13:40", kind: "visit", placeName: "가짜 카페 37.12345, 127.12345"), .init(start: "bad", kind: "visit")],
            schedule: [.init(start: "2026-11-22T18:00+09:00", title: "가짜 저녁")],
            memos: [.init(time: "12:00", text: "우산")]
        )
        let id = AssistantCommandGateway.newRequestID()
        let body = try object(AssistantCommandGateway.body(reqID: id, text: "아까 거기 주차비 이천 원, 카드 4111 1111 1111 1111", turns: [.init(role: .assistant, text: "네")], context: context))
        #expect(body["format"] as? String == "bokki-ai-command")
        #expect(body["reqId"] as? String == id)
        let text = String(data: try JSONSerialization.data(withJSONObject: body), encoding: .utf8) ?? ""
        #expect(!text.contains("4111 1111 1111") && !text.contains("37.12345"))
        #expect(!text.contains("latitude") && !text.contains("\"lat\""))
        let ctx = try #require(body["context"] as? [String: Any])
        #expect(ctx["placeName"] as? String == "가짜 주차장")
        #expect(ctx["tz"] as? String == "Asia/Seoul")
        #expect((ctx["recent"] as? [[String: String]])?.count == 1)
        #expect((ctx["schedule"] as? [[String: String]])?.first?["title"] == "가짜 저녁")
    }

    @Test func bodyRefusesEmptyTextOrBadID() {
        let context = AssistantCommandGateway.Context(base: base, tz: "Asia/Seoul")
        #expect(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "  ", turns: [], context: context) == nil)
        #expect(AssistantCommandGateway.body(reqID: "req_x", text: "안녕", turns: [], context: context) == nil)
    }

    @Test func decodeReadsExecutionCommandsDraftAndQuota() throws {
        let data = Data(#"{"format":"bokki-ai-command-result","version":1,"reqId":"req_23456789ABCDEFGH","source":"built_in_ai","reply":"넣을까요?","intent":"record","confidence":0.6,"execution":"confirm","confirmText":"가짜 주차장 2,000원 등록할까요?","commands":[{"format":"bokki-command","version":1,"id":"c1","action":"addExpense","amount":2000,"title":"주차"}],"draft":{"is_draft":true,"trip":{"format":"bokki-trip","version":1,"is_draft":true,"items":[]}},"quota":{"remaining":4,"resetAt":"2026-11-22T15:00:00.000Z","plan":"free"}}"#.utf8)
        let result = try AssistantCommandGateway.decode(status: 200, data: data).get()
        #expect(result.execution == .confirm)
        #expect(result.confirmText?.contains("2,000원") == true)
        #expect(result.commandCount == 1)
        #expect(result.draftTripJSON?.contains("bokki-trip") == true)
        #expect(result.quota == .init(remaining: 4, resetAt: "2026-11-22T15:00:00.000Z", plan: "free"))
    }

    @Test func decodeMapsFailuresAndFallback() {
        let quota = AssistantCommandGateway.decode(status: 429, data: Data(#"{"error":"quota_exceeded","fallback":"on_device","resetAt":"x"}"#.utf8))
        #expect(quota == .failure(.quotaExceeded(resetAt: "x")))
        #expect(AssistantCommandGateway.decode(status: 429, data: Data(#"{"error":"upstream_throttled","retryAfter":30}"#.utf8)) == .failure(.limited(retryAfter: 30)))
        #expect(AssistantCommandGateway.decode(status: 409, data: Data()) == .failure(.duplicate))
        #expect(AssistantCommandGateway.decode(status: 409, data: Data(#"{"error":"duplicate_request","status":"done"}"#.utf8)) == .failure(.duplicate))
        // 아직 처리 중인 같은 reqId는 버리지 않고 잠시 뒤 다시 보낸다(오프라인 큐).
        #expect(AssistantCommandGateway.decode(status: 409, data: Data(#"{"error":"duplicate_request","status":"in_progress"}"#.utf8)) == .failure(.limited(retryAfter: 60)))
        #expect(AssistantCommandGateway.decode(status: 503, data: Data()) == .failure(.unavailable))
        #expect(AssistantCommandGateway.decode(status: 200, data: Data(#"{"reply":"x"}"#.utf8)) == .failure(.server))
        #expect(AssistantCommandGateway.Failure.unavailable.fallsBackOnDevice)
        #expect(AssistantCommandGateway.Failure.quotaExceeded(resetAt: nil).fallsBackOnDevice)
        #expect(!AssistantCommandGateway.Failure.rejected.fallsBackOnDevice)
    }
}

struct AssistantAIConsentTests {
    private func defaults() -> UserDefaults {
        let name = "consent-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func asksOnceAndRemembersTheAnswer() {
        let d = defaults()
        #expect(AssistantAIConsent.needsAsking(d))
        AssistantAIConsent.decline(d)
        #expect(!AssistantAIConsent.needsAsking(d))
        #expect(AssistantAIConsent.current(d) == .init(cloud: false, learning: false, declined: true))
        AssistantAIConsent.accept(learning: true, d)
        #expect(AssistantAIConsent.current(d) == .init(cloud: true, learning: true))
        AssistantAIConsent.reset(d)
        #expect(AssistantAIConsent.needsAsking(d))
    }

    @Test func bodyCarriesTheLearningChoiceOnly() throws {
        let base = AssistantConverse.Context(today: "2026-11-22", timeZone: "+09:00", language: "ko")
        let data = try #require(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "안녕", turns: [],
                                                             context: .init(base: base, tz: "Asia/Seoul", learningConsent: true)))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((object["consent"] as? [String: Bool]) == ["learning": true])
    }
}

struct AssistantCommandOfflineQueueTests {
    private func queue() -> AssistantCommandOfflineQueue {
        let name = "offline-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return AssistantCommandOfflineQueue(defaults: defaults)
    }

    @Test func keepsItemsInOrderDropsDuplicatesAndExpires() {
        let q = queue()
        let start = Date.now.addingTimeInterval(-60)
        q.add("주차비 2천 원", now: start)
        q.add("메모: 우산", now: start.addingTimeInterval(10))
        q.add("주차비 2천 원", now: start.addingTimeInterval(20))
        #expect(q.items(now: start.addingTimeInterval(30)).map(\.text) == ["메모: 우산", "주차비 2천 원"])
        #expect(q.items(now: start.addingTimeInterval(30)).allSatisfy { AssistantCommandGateway.isRequestID($0.reqID) })
        #expect(q.items(now: start.addingTimeInterval(4 * 86_400)).isEmpty)
        q.remove(text: "메모: 우산")
        #expect(q.items(now: start.addingTimeInterval(30)).count == 1)
    }

    @Test func capsTheQueue() {
        let q = queue()
        for i in 0..<30 { q.add("말 \(i)") }
        #expect(q.items().count == AssistantCommandOfflineQueue.limit)
        #expect(q.items().last?.text == "말 29")
    }

    @Test func tierOneHandlesQuickMemosWithoutTheServer() {
        #expect(AssistantCommandOfflineQueue.tier("메모: 우산 챙기기") == .onDeviceMemo("우산 챙기기"))
        #expect(AssistantCommandOfflineQueue.tier("아까 거기 주차비 2천 원") == .server)
    }
}

/// AIG1122A01 Step 5: 오답 노트·승인 규칙. 값은 모두 가짜다.
struct AssistantLearningFeedTests {
    typealias E = AssistantLearningFeed.Expense

    @Test func correctionFindsTheChangedCategoryOnly() {
        let a = E(title: "가짜관리단", category: "living"), b = E(title: "가짜관리단", category: "transport")
        #expect(AssistantLearningFeed.correction(from: [a], to: [b])?.corrected == b)
        #expect(AssistantLearningFeed.correction(from: [a], to: [a]) == nil)
        #expect(AssistantLearningFeed.correction(from: [a, E(title: "가짜카페", category: "cafe")], to: [E(title: "가짜카페", category: "food")])?.ai.title == "가짜카페")
        #expect(AssistantLearningFeed.correction(from: [a, a], to: [E(title: "다른", category: "food")]) == nil)
        // 가게를 바꾼 수정은 분류 오답이 아니다. 이름을 조금 다듬은 것은 같은 가게로 본다.
        #expect(AssistantLearningFeed.correction(from: [E(title: "가짜카페", category: "cafe")], to: [E(title: "가짜편의점", category: "living")]) == nil)
        #expect(AssistantLearningFeed.correction(from: [E(title: "가짜카페", category: "cafe")], to: [E(title: "가짜카페 강남점", category: "food")])?.corrected.category == "food")
    }

    @Test func feedbackNeedsLearningConsentAndCarriesNameAndCategoryOnly() throws {
        let a = E(title: "가짜관리단", category: "living"), b = E(title: "가짜관리단", category: "transport")
        #expect(AssistantLearningFeed.feedbackBody(ai: a, corrected: b, learning: false) == nil)
        let data = try #require(AssistantLearningFeed.feedbackBody(ai: a, corrected: b, learning: true))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["taskType"] as? String == "ledger_category")
        #expect((object["consent"] as? [String: Bool]) == ["learning": true])
        #expect((object["aiOutput"] as? [String: String]) == ["action": "addExpense", "title": "가짜관리단", "category": "living"])
        #expect((object["corrected"] as? [String: String]) == ["title": "가짜관리단", "category": "transport"])
    }

    @Test func rulesBecomeMerchantCategoryRules() throws {
        let data = Data(#"{"rules":[{"pattern":"가짜웰빙타운관리단","title":"가짜웰빙타운 주차장","category":"transport","confidence":0.9},{"pattern":"x","category":"food"},{"pattern":"가짜가게","category":"nope"}]}"#.utf8)
        let rules = try #require(AssistantLearningFeed.decodeRules(data))
        #expect(rules.count == 1)
        let hit = RuleEngine.merchantCategory(merchant: "가짜웰빙타운관리단 B2", rules: rules)
        #expect(hit?.category == "transport")
        #expect(hit?.title == "가짜웰빙타운 주차장")
        #expect(AssistantLearningFeed.decodeRules(Data("nope".utf8)) == nil)
    }
}
