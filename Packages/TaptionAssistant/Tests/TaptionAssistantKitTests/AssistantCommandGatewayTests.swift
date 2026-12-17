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
    @Test func weatherGoesIntoContextAsSummaryWithoutCoordinates() throws {
        var context = AssistantCommandGateway.Context(base: base, tz: "Asia/Seoul", placeName: "가짜역")
        var hours: [AssistantCommandGateway.Weather.Hour] = []
        for offset in 0..<8 {
            hours.append(AssistantCommandGateway.Weather.Hour(time: String(format: "%02d:00", 9 + offset), tempC: Double(offset), condition: "비", precipChance: 0.9))
        }
        hours.append(AssistantCommandGateway.Weather.Hour(time: "bad", tempC: 1))
        context.weather = AssistantCommandGateway.Weather(tempC: 3.04, condition: "비", minC: 2, maxC: 13.26, precipChance: 0.934, observedAt: "08:30", hourlySummary: hours)
        let body = try object(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "우산 필요해?", turns: [], context: context))
        let ctx = try #require(body["context"] as? [String: Any])
        let weather = try #require(ctx["weather"] as? [String: Any])
        #expect(weather["tempC"] as? Double == 3)
        #expect(weather["maxC"] as? Double == 13.3)
        #expect(weather["precipChance"] as? Double == 0.93)
        #expect(weather["condition"] as? String == "비")
        #expect(weather["observedAt"] as? String == "08:30")
        #expect(weather["feelsLikeC"] == nil)
        let sent = try #require(weather["hourlySummary"] as? [[String: Any]])
        #expect(sent.count == 6)
        #expect(sent.first?["time"] as? String == "09:00")
        let text = String(decoding: try #require(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "우산", turns: [], context: context)), as: UTF8.self)
        #expect(!text.contains("lat") && !text.contains("lng") && !text.contains("latitude"))
        context.weather = AssistantCommandGateway.Weather()
        let empty = try object(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "우산", turns: [], context: context))
        #expect((empty["context"] as? [String: Any])?["weather"] == nil)
    }

    @Test func searchResultIsDecodedWithPlaceCoordinates() throws {
        let json = #"{"format":"bokki-ai-command-result","reqId":"req_abcdefghjkmnpqrs","reply":"찾아봤어요","intent":"search","execution":"none","commands":[],"#
            + #""search":{"scope":"trip_pack","query":"라멘","city":"tokyo","source":"algolia","notice":"algolia_not_configured","results":[{"name":"가짜 라멘","address":"가짜구","category":"food","lat":35.66,"lng":139.7},{"name":"좌표 없음"},{"name":"","lat":1,"lng":2},{"name":"틀린 좌표","lat":135,"lng":1}]}}"#
        let result = try AssistantCommandGateway.decode(status: 200, data: Data(json.utf8)).get()
        let search = try #require(result.search)
        #expect(search.scope == .tripPack)
        #expect(search.city == "tokyo")
        #expect(search.notice == "algolia_not_configured")
        #expect(search.results.map(\.name) == ["가짜 라멘", "좌표 없음", "틀린 좌표"])
        #expect(search.results[0].latitude == 35.66 && search.results[0].longitude == 139.7)
        #expect(search.results[2].latitude == nil)
        let records = #"{"format":"bokki-ai-command-result","reqId":"req_abcdefghjkmnpqrs","reply":"x","search":{"scope":"records","query":"병원"}}"#
        #expect(try AssistantCommandGateway.decode(status: 200, data: Data(records.utf8)).get().search == .init(scope: .records, query: "병원"))
        let none = #"{"format":"bokki-ai-command-result","reqId":"req_abcdefghjkmnpqrs","reply":"x","search":{"scope":"web","query":"x"}}"#
        #expect(try AssistantCommandGateway.decode(status: 200, data: Data(none.utf8)).get().search == nil)
    }

    @Test func slowAnswersAreNotReportedAsNoConnection() {
        #expect(AssistantCommandGateway.failure(sending: URLError(.timedOut)) == .timeout)
        #expect(AssistantCommandGateway.failure(sending: URLError(.notConnectedToInternet)) == .network)
        #expect(AssistantCommandGateway.decode(status: 504, data: Data(#"{"error":"ai_timeout","fallback":"on_device"}"#.utf8)) == .failure(.timeout))
    }

    /// RQY1123A01: records 검색에 붙은 조건(record)을 읽고, 틀린 칸은 버린다.
    @Test func recordQueryIsDecodedFromRecordsSearch() throws {
        let json = #"{"format":"bokki-ai-command-result","reqId":"req_abcdefghjkmnpqrs","reply":"x","search":{"scope":"records","query":"커피","#
            + #""record":{"kind":"ledger","aggregation":"list","keyword":" 커피 ","amount":7000,"relative":"this_month","from":"11월","categoryId":"bad id!","metric":"nope"}}}"#
        let record = try #require(try AssistantCommandGateway.decode(status: 200, data: Data(json.utf8)).get().search?.record)
        #expect(record == AssistantRecordQuery(kind: .ledger, aggregation: .list, relative: .thisMonth, keyword: "커피", amount: 7000))
        #expect(AssistantRecordQuery.parse(["kind": "web"], query: "x") == nil)
        #expect(AssistantRecordQuery.parse(["kind": "activity", "metric": "steps", "aggregation": "max"], query: "x")?.metric == .steps)
    }

    /// 2차 왕복 본문: 결과는 10건까지, 요약은 범위 안 숫자만, 1차 요청 ID는 followUp으로.
    @Test func followUpBodyCarriesTheResultAndSummaries() throws {
        var context = AssistantCommandGateway.Context(base: .init(today: "2026-11-23", timeZone: "+09:00", language: "ko"), tz: "Asia/Seoul")
        let items = (1...15).map { AssistantRecordResult.Item(date: "2026-11-\(String(format: "%02d", $0))", time: "25:00", title: "가짜 \($0)", amountKRW: 1000) }
        context.recordResult = AssistantRecordResult(kind: .ledger, aggregation: .list, total: 15, value: 15000, unit: "KRW", items: items)
        context.todaySummary = AssistantDaySummary(steps: 100, sleepMinutes: 5000, categories: [.init(id: "meal", title: "식사", minutes: 30), .init(id: "bad id!", title: "x", minutes: 3)])
        let first = AssistantCommandGateway.newRequestID()
        let body = try object(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "커피", turns: [], context: context, followUp: first))
        #expect(body["followUp"] as? String == first)
        let ctx = try #require(body["context"] as? [String: Any])
        let result = try #require(ctx["recordResult"] as? [String: Any])
        #expect((result["items"] as? [[String: Any]])?.count == 10)
        #expect((result["items"] as? [[String: Any]])?.first?["time"] == nil, "틀린 시각은 뺀다")
        #expect(result["total"] as? Int == 15)
        let today = try #require(ctx["todaySummary"] as? [String: Any])
        #expect(today["sleepMinutes"] == nil)
        #expect((today["categories"] as? [[String: Any]])?.count == 1)
        let same = try object(AssistantCommandGateway.body(reqID: first, text: "커피", turns: [], context: context, followUp: first))
        #expect(same["followUp"] == nil, "자기 자신은 followUp이 아니다")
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

    @Test func sessionIDContinuesAcrossTurnsExpiresAndClearsOnFollowUpOrReset() throws {
        let suite = "AssistantCommandGatewayTests.session.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let tracker = AssistantCommandGateway.SessionTracker(suiteName: suite)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(tracker.activeSessionID(now: now) == nil)

        let sessionID = "ses-0123456789abcdef0123456789abcdef"
        #expect(AssistantCommandGateway.isSessionID(sessionID))
        #expect(!AssistantCommandGateway.isSessionID("ses-UPPERCASE0123456789abcdef0123456"))
        #expect(!AssistantCommandGateway.isSessionID("ses-short"))

        // 1차 응답에서 받은 session을 기록하면 같은 대화의 다음 요청 본문에 sessionId가 실린다.
        let replyJSON = Data(#"{"format":"bokki-ai-command-result","version":1,"reqId":"req_23456789ABCDEFGH","source":"built_in_ai","reply":"초안 만들었어요.","intent":"travel","confidence":0.9,"execution":"confirm","session":{"id":"ses-0123456789abcdef0123456789abcdef","turns":1,"resumed":false,"saved":true,"expiresInSeconds":1800}}"#.utf8)
        let decoded = try AssistantCommandGateway.decode(status: 200, data: replyJSON).get()
        #expect(decoded.session == .init(id: sessionID, turns: 1, resumed: false, saved: true, expiresInSeconds: 1800))
        tracker.accept(decoded.session, now: now)
        #expect(tracker.activeSessionID(now: now.addingTimeInterval(600)) == sessionID)

        // 세션이 없는 정형 응답(nil)이 중간에 와도 활성 세션은 그대로 유지된다.
        tracker.accept(nil, now: now.addingTimeInterval(600))
        #expect(tracker.activeSessionID(now: now.addingTimeInterval(600)) == sessionID)

        let base = AssistantConverse.Context(today: "2026-11-22", timeZone: "+09:00", language: "ko", region: "가짜시")
        let context = AssistantCommandGateway.Context(base: base, tz: "Asia/Seoul")
        let req1 = AssistantCommandGateway.newRequestID()
        let req2 = AssistantCommandGateway.newRequestID()
        let nextData = try #require(AssistantCommandGateway.body(
            reqID: req2, text: "둘째 날은 바다 쪽으로 바꿔줘", turns: [], context: context,
            sessionID: tracker.activeSessionID(now: now.addingTimeInterval(600))
        ))
        let nextBody = try #require(try JSONSerialization.jsonObject(with: nextData) as? [String: Any])
        #expect(nextBody["sessionId"] as? String == sessionID)

        // 2차 왕복(followUp)에는 sessionId를 싣지 않는다.
        let followUpData = try #require(AssistantCommandGateway.body(
            reqID: req2, text: "어제 얼마나 걸었어?", turns: [], context: context,
            followUp: req1, sessionID: sessionID
        ))
        let followUpBody = try #require(try JSONSerialization.jsonObject(with: followUpData) as? [String: Any])
        #expect(followUpBody["followUp"] as? String == req1)
        #expect(followUpBody["sessionId"] == nil)

        // 30분 만료 뒤에는 자동으로 비워지고, unreadable 오류나 clear()에서도 비워진다.
        #expect(tracker.activeSessionID(now: now.addingTimeInterval(1801)) == nil)
        tracker.accept(decoded.session, now: now)
        tracker.accept(.init(id: sessionID, saved: false, error: "session_unreadable"), now: now)
        #expect(tracker.activeSessionID(now: now) == nil)
        tracker.accept(decoded.session, now: now)
        tracker.clear()
        #expect(tracker.activeSessionID(now: now) == nil)
    }

}
