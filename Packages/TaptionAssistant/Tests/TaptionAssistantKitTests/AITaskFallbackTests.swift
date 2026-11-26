import Foundation
import Testing
import TaptionAssistantProtocol
@testable import TaptionAssistantKit

/// AIG1126A01: 외부 AI 우선 → 내장 AI 폴백의 앱 쪽 계약, 명령 수락, 학습 오답 노트(이동 수단·음성 다시 말하기). 값은 모두 가짜다.
struct AITaskFallbackTests {
    private func defaults() -> UserDefaults {
        let name = "fallback-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func quota(plan: String, weekly: Bool = true) -> AssistantQuotaStore.Snapshot {
        .init(quota: .init(remaining: 10, resetAt: nil, plan: plan, isWeekly: weekly), checkedAt: .now)
    }

    private func object(_ data: Data?) throws -> [String: Any] {
        let data = try #require(data)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func onlyConsentedProCallsTheFallback() {
        let yes = AssistantAIConsent(cloud: true, learning: false)
        let no = AssistantAIConsent(cloud: false, learning: false)
        #expect(AITaskFallback.isEligible(consent: yes, quota: quota(plan: "pro")))
        #expect(!AITaskFallback.isEligible(consent: no, quota: quota(plan: "pro")))
        #expect(!AITaskFallback.isEligible(consent: yes, quota: quota(plan: "free")))
        #expect(!AITaskFallback.isEligible(consent: yes, quota: quota(plan: "pro", weekly: false)), "옛 서버 응답이면 부르지 않는다")
        #expect(!AITaskFallback.isEligible(consent: yes, quota: nil))
    }

    @Test func bodyMatchesTheServerContract() throws {
        #expect(AITaskFallback.body(consent: .init(cloud: false, learning: false)) == nil)
        let body = try object(AITaskFallback.body(consent: .init(cloud: true, learning: true), timeZone: TimeZone(identifier: "Asia/Seoul")!))
        #expect(body["format"] as? String == "bokki-ai-fallback")
        #expect(body["version"] as? Int == 1)
        #expect(body["tz"] as? String == "Asia/Seoul")
        let consent = try #require(body["consent"] as? [String: Bool])
        #expect(consent == ["serverAI": true, "learning": true])
    }

    @Test func readsTheReplyAndThrottles() {
        let reply = Data(#"{"format":"bokki-ai-fallback-result","version":1,"handled":[{"id":"a","kind":"payment_text","status":"done","commands":1}],"waiting":2,"blocked":"quota_exceeded"}"#.utf8)
        #expect(AITaskFallback.decode(reply) == .init(handled: 1, blocked: "quota_exceeded"))
        #expect(AITaskFallback.decode(Data(#"{"format":"x","handled":[]}"#.utf8)) == nil)
        let d = defaults()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(AITaskFallback.takeTurn(now: start, defaults: d))
        #expect(!AITaskFallback.takeTurn(now: start.addingTimeInterval(60), defaults: d))
        #expect(AITaskFallback.takeTurn(now: start.addingTimeInterval(AITaskFallback.minimumInterval), defaults: d))
        #expect(AITaskFallback.takeTurn(now: start.addingTimeInterval(-10), defaults: d), "시계가 뒤로 가면 다시 허락")
    }

    @Test func builtInCommandsNeedServerAIConsent() {
        let builtIn = AssistantCommand(id: "b", action: .deleteMemo(memoID: "m"), keyID: "builtin", source: "built_in_ai")
        let spoofed = AssistantCommand(id: "s", action: .deleteMemo(memoID: "m"), keyID: "builtin", source: "rest")
        let live = AssistantCommand(id: "l", action: .deleteMemo(memoID: "m"), keyID: "k1", source: "rest")
        let batch = AssistantCommandBatch(commands: [builtIn, spoofed, live], invalidIDs: [])
        let off = AssistantKeyFilter.split(batch, active: ["k1"])
        #expect(off.kept.commands.map(\.id) == ["l"])
        #expect(off.inactiveIDs == ["b", "s"])
        let on = AssistantKeyFilter.split(batch, active: ["k1"], builtIn: true)
        #expect(on.kept.commands.map(\.id) == ["b", "l"], "출처가 다르면 builtin 이름이어도 연결이 아니다")
    }

    @Test func learningCanBeTurnedOffAlone() {
        let d = defaults()
        AssistantAIConsent.setLearning(true, d)
        #expect(!AssistantAIConsent.current(d).learning, "서버 AI 동의 없이는 켜지 않는다")
        AssistantAIConsent.accept(learning: true, d)
        AssistantAIConsent.setLearning(false, d)
        #expect(AssistantAIConsent.current(d) == .init(cloud: true, learning: false))
    }

    @Test func travelModeAndVoiceRetryFeedback() throws {
        #expect(AssistantLearningFeed.travelModeBody(inferred: "car", corrected: "bus", learning: false) == nil)
        #expect(AssistantLearningFeed.travelModeBody(inferred: "car", corrected: "car", learning: true) == nil)
        let travel = try object(AssistantLearningFeed.travelModeBody(inferred: "car", corrected: "bus", line: "가짜22", learning: true))
        #expect(travel["taskType"] as? String == "travel_mode")
        #expect(travel["aiOutput"] as? [String: String] == ["mode": "car"])
        #expect(travel["corrected"] as? [String: String] == ["mode": "bus", "line": "가짜22"])

        #expect(AssistantLearningFeed.voiceRetryBody(heard: "가짜", retried: "가짜", action: nil, learning: true) == nil)
        let voice = try object(AssistantLearningFeed.voiceRetryBody(
            heard: "가짜 커피 사천", retried: "가짜커피 4500원 " + String(repeating: "가", count: 120), action: "addExpense", learning: true))
        #expect(voice["taskType"] as? String == "voice_retry")
        let fixed = try #require(voice["corrected"] as? [String: String])
        #expect(fixed["action"] == "addExpense")
        #expect(fixed["text"]?.count == AssistantLearningFeed.maxVoiceText)
    }

    @Test func voiceRetryPairsOnlyAQuickSpokenRetry() {
        var retry = AssistantLearningFeed.VoiceRetry()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        retry.noteMiss("가짜 커피", at: start)
        #expect(retry.resolve(fromVoice: true, changed: true, at: start.addingTimeInterval(30)) == "가짜 커피")
        #expect(retry.resolve(fromVoice: true, changed: true, at: start.addingTimeInterval(31)) == nil, "한 번 보고 잊는다")
        retry.noteMiss("가짜 커피", at: start)
        #expect(retry.resolve(fromVoice: false, changed: true, at: start.addingTimeInterval(10)) == nil, "글로 다시 쓴 것은 음성 실패가 아니다")
        retry.noteMiss("가짜 커피", at: start)
        #expect(retry.resolve(fromVoice: true, changed: true, at: start.addingTimeInterval(AssistantLearningFeed.VoiceRetry.window + 1)) == nil)
    }

    @Test func voiceRetryPairsOnlySimilarSentences() {
        typealias Retry = AssistantLearningFeed.VoiceRetry
        #expect(Retry.resembles("코피 4500원", "커피 4500원"))
        #expect(Retry.resembles("내일 치가", "내일 치과 일정"))
        #expect(!Retry.resembles("안녕", "커피 4500원"))
        #expect(!Retry.resembles("오늘 기분 어때", "점심 12000원"))
        #expect(!Retry.resembles("네", "네"))
    }

    @Test func networkReturnOnlyAfterADrop() {
        #expect(!AssistantNetworkReturn.isReturn(previous: nil, now: true), "처음 상태는 알리지 않는다")
        #expect(!AssistantNetworkReturn.isReturn(previous: true, now: true))
        #expect(!AssistantNetworkReturn.isReturn(previous: true, now: false))
        #expect(AssistantNetworkReturn.isReturn(previous: false, now: true))
    }
}
