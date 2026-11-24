import Foundation
import Testing
@testable import TaptionAssistantKit

/// QTA1124A01 15절 18~20·23: 한도 v2 읽기, pro_required 폴백, 평생 소진, 요청 종류 판단.
struct AssistantQuotaV2Tests {
    @Test func decodeReadsWeeklyLifetimeAndTrial() throws {
        let pro = Data(#"{"format":"bokki-ai-command-result","reqId":"req_23456789ABCDEFGH","reply":"ok","quota":{"scope":"week","limit":100,"used":12,"remaining":88,"resetAt":"2026-12-01T09:12:00.000Z","plan":"pro","lifetime":{"used":12,"limit":5200,"remaining":5188},"trial":null}}"#.utf8)
        let quota = try #require(try AssistantCommandGateway.decode(status: 200, data: pro).get().quota)
        #expect(quota.limit == 100 && quota.used == 12 && quota.remaining == 88)
        #expect(quota.lifetimeLimit == 5200 && quota.lifetimeUsed == 12)
        #expect(quota.trialDaysLeft == nil && quota.isWeekly && quota.hasProAccess)

        let free = Data(#"{"scope":"week","limit":5,"used":2,"remaining":3,"resetAt":"2026-11-27T09:12:00.000Z","plan":"free","lifetime":{"used":null,"limit":null,"remaining":null},"trial":{"endsAt":"2026-12-18T00:00:00.000Z","daysLeft":24}}"#.utf8)
        let trial = try #require(AssistantCommandGateway.quota(in: free))
        #expect(trial.trialDaysLeft == 24 && trial.lifetimeLimit == nil && trial.isWeekly && !trial.hasProAccess)

        let beta = Data(#"{"quota":{"scope":"week","limit":100,"used":0,"remaining":100,"plan":"pro","beta":true,"lifetime":{"used":null,"limit":null,"remaining":null},"trial":null}}"#.utf8)
        let b = try #require(AssistantCommandGateway.quota(in: beta))
        #expect(b.beta && b.hasProAccess && b.lifetimeLimit == nil)
    }

    @Test func oldResponseStillReadsAndIsNotWeekly() throws {
        let old = Data(#"{"remaining":4,"resetAt":"2026-11-22T15:00:00.000Z","plan":"free","daily":{"limit":5}}"#.utf8)
        let quota = try #require(AssistantCommandGateway.quota(in: old))
        #expect(quota.remaining == 4 && quota.limit == nil && !quota.isWeekly)
    }

    @Test func proRequiredIsNotNotConnectedAndFallsBack() {
        let trial = AssistantCommandGateway.decode(status: 403, data: Data(#"{"error":"pro_required","code":"trial_expired","fallback":"on_device"}"#.utf8))
        #expect(trial == .failure(.proRequired(reason: "trial_expired")))
        #expect(AssistantCommandGateway.Failure.proRequired(reason: nil).fallsBackOnDevice)
        #expect(AssistantCommandGateway.decode(status: 403, data: Data(#"{"error":"forbidden"}"#.utf8)) == .failure(.notConnected))
        #expect(AssistantConverse.decode(status: 403, data: Data(#"{"error":"pro_required","code":"trial_expired"}"#.utf8)) == .failure(.proRequired(reason: "trial_expired")))
    }

    @Test func lifetimeAndBudgetMapToTheirOwnCases() {
        let lifetime = AssistantCommandGateway.decode(status: 429, data: Data(#"{"error":"quota_exceeded","scope":"lifetime","fallback":"on_device"}"#.utf8))
        #expect(lifetime == .failure(.lifetimeExceeded))
        let week = AssistantCommandGateway.decode(status: 429, data: Data(#"{"error":"quota_exceeded","scope":"week","resetAt":"r"}"#.utf8))
        #expect(week == .failure(.quotaExceeded(resetAt: "r")))
        #expect(AssistantCommandGateway.decode(status: 503, data: Data(#"{"error":"budget_paused","code":"budget_paused"}"#.utf8)) == .failure(.budgetPaused))
        #expect(AssistantCommandGateway.Failure.budgetPaused.fallsBackOnDevice)
        #expect(AssistantConverse.decode(status: 503, data: Data(#"{"error":"budget_paused"}"#.utf8)) == .failure(.budgetPaused))
    }

    @Test func quotaInErrorBodyIsReadForTheWidget() throws {
        let body = Data(#"{"error":"quota_exceeded","scope":"week","quota":{"scope":"week","limit":5,"used":5,"remaining":0,"plan":"free","lifetime":{"used":null,"limit":null,"remaining":null},"trial":{"daysLeft":3}}}"#.utf8)
        let quota = try #require(AssistantCommandGateway.quota(in: body))
        #expect(quota.remaining == 0 && quota.trialDaysLeft == 3)
        #expect(AssistantCommandGateway.quota(in: Data(#"{"error":"rate_limited","retryAfter":5}"#.utf8)) == nil)
    }

    @Test func storeKeepsLastValueAndTime() throws {
        let store = AssistantQuotaStore(suiteName: "quota-v2-test-\(UUID().uuidString)")
        #expect(store.load() == nil)
        let quota = AssistantCommandGateway.Quota(remaining: 88, resetAt: nil, plan: "pro", limit: 100, scope: "week", isWeekly: true)
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        store.save(quota, at: at)
        #expect(store.load() == .init(quota: quota, checkedAt: at))
        store.clear()
        #expect(store.load() == nil)
    }

    @Test func routeTableFollowsRequestKindOnly() {
        typealias R = AssistantRequestRoute
        #expect(R.reason(for: "점심 12,000원 썼어") == .expense)
        #expect(R.reason(for: "내일 3시 치과 일정 추가") == .plan)
        #expect(R.reason(for: "아까 거기 주차비 2천 원") == .expense)
        #expect(R.reason(for: "내일 3시 치과") == .plan)
        #expect(R.reason(for: "다음 달 부산 여행 코스 짜 줘") == .travel)
        #expect(R.reason(for: "오늘 요약해 줘") == .shortSummary)
        #expect(R.reason(for: "지난달 카페 몇 번 갔어?") == .crossApp)
        #expect(R.reason(for: "말풍선 바꿔 줘") == .bubble)
        #expect(R.reason(for: "고양이는 왜 상자를 좋아해?") == .freeform)
        for reason in R.Reason.allCases {
            let expected: R.Decision = [.expense, .bubble, .plan, .classify, .shortSummary, .parse, .normalize].contains(reason) ? .onDevice : .server
            #expect(reason.decision == expected)
        }
    }

    @Test func commandBodyCarriesRouteReasonWithoutText() throws {
        let base = AssistantConverse.Context(today: "2026-11-24", timeZone: "Asia/Seoul", language: "ko")
        let context = AssistantCommandGateway.Context(base: base, tz: "Asia/Seoul")
        let data = try #require(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "부산 여행 계획 짜 줘", turns: [], context: context))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((object["route"] as? [String: String]) == ["decided": "server", "reason": "travel"])
    }
}
