import XCTest
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
@testable import TaptionPlan

/// AIG1122A01 Step 4: 상단 통합 검색의 「내 기록」 칸(기기 안, AI 없음)과 문장형 질문 가르기. 값은 모두 가짜다.
@MainActor
final class MapHomeRecordSearchTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_795_000_000)
    private func at(_ hours: Double) -> Date { base.addingTimeInterval(hours * 3_600) }

    func testKeywordFindsEverySectionWithoutTheModel() {
        let plans = [PlanRecord(title: "가짜 주차장 들르기", span: TimeSpan(start: at(1), end: at(2)), categoryID: "etc"),
                     PlanRecord(title: "회의", span: TimeSpan(start: at(3), end: at(4)), categoryID: "work")]
        let stays = [PlaceStay(placeKey: "p", displayName: "가짜 주차장", span: TimeSpan(start: at(-30), end: at(-29)), confidence: .high, isConfirmed: true),
                     PlaceStay(placeKey: "p", displayName: "가짜 주차장", span: TimeSpan(start: at(-5), end: at(-4)), confidence: .high, isConfirmed: true)]
        let memos = [ActionMemo(occurredAt: at(-2), kind: .idea, text: "가짜주차장 2층이 싸다")]
        let ledger = [LedgerEntry(occurredAt: at(-4), amount: 2_000, title: "가짜 주차장"),
                      LedgerEntry(occurredAt: at(-29), amount: 3_000, title: "가짜 주차장"),
                      LedgerEntry(occurredAt: at(-1), amount: 9_000, title: "점심")]
        let sections = MapHomeRecordSearch.search("가짜 주차장", plans: plans, stays: stays, memos: memos, ledger: ledger, language: .korean)
        XCTAssertEqual(sections.map(\.kind), [.schedule, .visit, .memo, .ledger])
        let visit = sections[1]
        XCTAssertEqual(visit.hits.count, 1, "같은 곳은 한 줄로 묶는다")
        XCTAssertTrue(visit.hits[0].detail.contains("2번"))
        XCTAssertEqual(visit.hits[0].date, at(-5))
        XCTAssertEqual(sections[3].totalKRW, 5_000)
        XCTAssertEqual(sections[3].hits.first?.date, at(-4), "최근 것이 먼저")
    }

    func testAllTokensMustMatchAndCanceledEntriesAreLeftOut() {
        var canceled = LedgerEntry(occurredAt: at(0), amount: 1_000, title: "가짜 카페")
        canceled.canceledAt = at(1)
        let ledger = [canceled, LedgerEntry(occurredAt: at(0), amount: 4_500, title: "가짜 카페 라떼")]
        let sections = MapHomeRecordSearch.search("카페 라떼", plans: [], stays: [], memos: [], ledger: ledger, language: .korean)
        XCTAssertEqual(sections.first?.hits.count, 1)
        XCTAssertTrue(MapHomeRecordSearch.search("  ", plans: [], stays: [], memos: [], ledger: ledger, language: .korean).isEmpty)
    }

    func testQuestionsAreToldApartFromKeywords() {
        XCTAssertTrue(MapHomeRecordSearch.looksLikeQuestion("지난달 주차비 얼마 썼지?"))
        XCTAssertTrue(MapHomeRecordSearch.looksLikeQuestion("지난주 토요일에 간 카페 이름이 뭐였지"))
        XCTAssertTrue(MapHomeRecordSearch.looksLikeQuestion("how much did I spend on parking"))
        XCTAssertFalse(MapHomeRecordSearch.looksLikeQuestion("부평 주차장"))
        XCTAssertFalse(MapHomeRecordSearch.looksLikeQuestion("카페"))
    }
}
