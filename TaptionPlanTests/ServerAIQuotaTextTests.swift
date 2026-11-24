import XCTest
@testable import TaptionPlan

/// QTA1124A01 15절 20~22·24: 위젯 문구, 평생 줄, 외부 AI 연결 잠금.
final class ServerAIQuotaTextTests: XCTestCase {
    private typealias Quota = AssistantCommandGateway.Quota
    private let ko = MapHomeLanguage.korean

    private func pro(_ remaining: Int, lifetime: Int? = 5200, beta: Bool = false) -> Quota {
        Quota(remaining: remaining, resetAt: "2026-12-01T09:12:00.000Z", plan: "pro", limit: 100, used: 100 - remaining, scope: "week",
              lifetimeUsed: lifetime == nil ? nil : 12, lifetimeLimit: lifetime, beta: beta, isWeekly: true)
    }

    private func free(_ remaining: Int, days: Int) -> Quota {
        Quota(remaining: remaining, resetAt: "2026-11-27T09:12:00.000Z", plan: "free", limit: 5, used: 5 - remaining, scope: "week",
              trialDaysLeft: days, isWeekly: true)
    }

    func testProAndFreeLinesUseRemainingOverLimit() {
        XCTAssertEqual(ServerAIQuotaText.line(pro(88), language: ko), .init(text: "이번 주 서버 AI 88 / 100 남음", isLow: false))
        XCTAssertEqual(ServerAIQuotaText.line(free(3, days: 24), language: ko), .init(text: "이번 주 서버 AI 3 / 5 남음 · 체험 24일 남음", isLow: false))
        XCTAssertEqual(ServerAIQuotaText.line(pro(88), language: .english)?.text, "88 of 100 server AI left this week")
    }

    func testLowRemainingChangesTheWordsNotOnlyTheColor() throws {
        let low = try XCTUnwrap(ServerAIQuotaText.line(pro(20), language: ko))
        XCTAssertTrue(low.isLow)
        XCTAssertTrue(low.text.hasSuffix("곧 다 써요"))
        XCTAssertTrue(try XCTUnwrap(ServerAIQuotaText.line(free(1, days: 10), language: ko)).isLow)
        XCTAssertFalse(try XCTUnwrap(ServerAIQuotaText.line(pro(21), language: ko)).isLow)
    }

    func testZeroKeepsTheLineAndTrialEndSaysSo() throws {
        let zero = try XCTUnwrap(ServerAIQuotaText.line(pro(0), language: ko))
        XCTAssertTrue(zero.text.hasPrefix("이번 주 서버 AI는 다 썼어요"))
        XCTAssertTrue(zero.text.contains("다시 열려요"))
        XCTAssertEqual(ServerAIQuotaText.line(free(5, days: 0), language: ko)?.text, "서버 AI 체험 종료 · 기기에서 계속 무료")
    }

    func testUnknownOrOldValuesDrawNothing() {
        XCTAssertNil(ServerAIQuotaText.line(nil, language: ko))
        XCTAssertNil(ServerAIQuotaText.line(Quota(remaining: 0, resetAt: nil, plan: "free"), language: ko), "옛 응답을 0 / 한도로 그리지 않는다")
    }

    func testLifetimeLineOnlyWhenThereIsALifetimeLimit() {
        XCTAssertEqual(ServerAIQuotaText.lifetime(pro(88), language: ko), "평생 남은 서버 AI 5,188회")
        XCTAssertNil(ServerAIQuotaText.lifetime(pro(88, lifetime: nil, beta: true), language: ko))
        XCTAssertNil(ServerAIQuotaText.lifetime(free(3, days: 24), language: ko))
    }

    func testFailureCopyIsHonestAndHasNoPrice() {
        let trial = ServerAIQuotaText.failure(.proRequired(reason: "trial_expired"), language: ko, weekly: true)
        XCTAssertEqual(trial, "기기 AI는 계속 무료예요. 복잡한 대화와 여행 계획은 구매 후 쓸 수 있어요.")
        XCTAssertEqual(ServerAIQuotaText.failure(.lifetimeExceeded, language: ko, weekly: true), "구매하신 서버 AI를 다 썼어요. 기기에서 무료로 계속 됩니다.")
        XCTAssertEqual(ServerAIQuotaText.failure(.quotaExceeded(resetAt: nil), language: ko, weekly: true), "이번 주 서버 AI는 다 썼어요. 기기에서 무료로 계속 됩니다.")
        for failure: AssistantCommandGateway.Failure in [.proRequired(reason: nil), .lifetimeExceeded, .budgetPaused, .quotaExceeded(resetAt: nil)] {
            let text = ServerAIQuotaText.failure(failure, language: ko, weekly: true) ?? ""
            XCTAssertFalse(text.contains("₩") || text.contains("$"), "가격을 넣지 않는다")
            XCTAssertFalse(text.contains("예산"), "서버 사정을 설명하지 않는다")
        }
        XCTAssertNil(ServerAIQuotaText.failure(.network, language: ko, weekly: true))
    }

    func testConnectionAccessFollowsServerPlanOnly() {
        typealias Snapshot = AssistantQuotaStore.Snapshot
        XCTAssertEqual(ServerAIConnectionAccess.from(nil), .unknown)
        XCTAssertEqual(ServerAIConnectionAccess.from(Snapshot(quota: free(3, days: 24), checkedAt: .now)), .locked)
        XCTAssertEqual(ServerAIConnectionAccess.from(Snapshot(quota: pro(88), checkedAt: .now)), .open)
        XCTAssertEqual(ServerAIConnectionAccess.from(Snapshot(quota: pro(88, lifetime: nil, beta: true), checkedAt: .now)), .open)
        // 옛 서버 응답(주 창 이전): 지금처럼 연다. 베타 플래그가 배포되기 전 테스터가 끊기지 않게(4-4 배포 순서).
        XCTAssertEqual(ServerAIConnectionAccess.from(Snapshot(quota: Quota(remaining: 4, resetAt: nil, plan: "free"), checkedAt: .now)), .open)
    }
}
