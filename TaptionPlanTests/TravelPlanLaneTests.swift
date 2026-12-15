import TaptionPlanStore
import XCTest
@testable import TaptionPlan

/// TVQ1112A01(대표 결정 2026-11-29 「반씩 나란히」): 같은 열에서 시간이 겹친 칸의 자리.
final class TravelPlanLaneTests: XCTestCase {
    private func block(_ id: String, _ start: Int, _ end: Int, column: Int = 0) -> TravelPlanTableModel.Block {
        TravelPlanTableModel.Block(id: id, column: column, startMinute: start, endMinute: end, title: id, status: .pending)
    }

    private func lanes(_ blocks: [TravelPlanTableModel.Block]) -> [String: [Int]] {
        Dictionary(uniqueKeysWithValues: TravelPlanTableModel.assignLanes(blocks).map { ($0.id, [$0.lane, $0.laneCount]) })
    }

    func testTwoOverlappingBlocksSplitTheColumnInHalf() {
        let result = lanes([block("ramen", 690, 750), block("cafe", 720, 780), block("shrine", 600, 675)])
        XCTAssertEqual(result["ramen"], [0, 2])
        XCTAssertEqual(result["cafe"], [1, 2])
        XCTAssertEqual(result["shrine"], [0, 1], "a block that overlaps nothing keeps the full width")
    }

    func testTouchingBlocksAreNotOverlapping() {
        let result = lanes([block("a", 600, 660), block("b", 660, 720)])
        XCTAssertEqual(result["a"], [0, 1])
        XCTAssertEqual(result["b"], [0, 1])
    }

    func testChainReusesAFreedLaneAndSharesTheCount() {
        // a 10:00–12:00, b 10:30–11:00, c 11:15–11:45: b가 끝난 칸을 c가 다시 쓰고, 묶음은 두 칸.
        let result = lanes([block("a", 600, 720), block("b", 630, 660), block("c", 675, 705)])
        XCTAssertEqual(result["a"], [0, 2])
        XCTAssertEqual(result["b"], [1, 2])
        XCTAssertEqual(result["c"], [1, 2])
    }

    func testThreeAtOnceAndOtherColumnsStayApart() {
        let result = lanes([block("a", 600, 700), block("b", 610, 700), block("c", 620, 700), block("x", 600, 700, column: 1)])
        XCTAssertEqual(result["a"], [0, 3])
        XCTAssertEqual(result["b"], [1, 3])
        XCTAssertEqual(result["c"], [2, 3])
        XCTAssertEqual(result["x"], [0, 1], "a block in another column is not squeezed")
    }

    /// TVS1112A01(대표 결정 「도장마다 다르게」): 도장 잉크는 세 색 안에서 일정마다 고정.
    func testStampInkIsStablePerItemAndUsesAllThreeInks() {
        XCTAssertEqual(TravelInk.stampHex(for: "item-1"), TravelInk.stampHex(for: "item-1"))
        let used = Set((0..<30).map { TravelInk.stampHex(for: "item-\($0)") })
        XCTAssertEqual(used, Set(TravelInk.stampHexes))
    }

    /// TVW1112A01: 날짜 없는 여행에 일정이 없으면 빈 시간 막대를 숨긴다.
    func testEmptyWishTripHidesTheMiniRail() {
        let empty = TravelPlanTableModel(blocks: [], actuals: [], nowMinute: nil)
        XCTAssertFalse(TravelMiniRail.isShown(isWish: true, table: empty))
        XCTAssertTrue(TravelMiniRail.isShown(isWish: false, table: empty), "a dated trip keeps the rail as the way to open the table")
        let planned = TravelPlanTableModel(blocks: [block("a", 600, 660)], actuals: [], nowMinute: nil)
        XCTAssertTrue(TravelMiniRail.isShown(isWish: true, table: planned))
    }

    // MARK: - TUX1215A02 (확정 시안 ② 세로 시간표 · ③ 카드 편집 판)

    func testOverviewRailMapsYToMinuteAndVisibleSpan() {
        // 위·아래 여백 6pt 안쪽(총 100pt)을 0~1439분으로 매핑한다.
        XCTAssertEqual(TravelPlanOverviewRail.minute(atY: 0, height: 112), 0)
        XCTAssertEqual(TravelPlanOverviewRail.minute(atY: 6, height: 112), 0)
        XCTAssertEqual(TravelPlanOverviewRail.minute(atY: 56, height: 112), 720)
        XCTAssertEqual(TravelPlanOverviewRail.minute(atY: 106, height: 112), 1_439)
        XCTAssertEqual(TravelPlanOverviewRail.minute(atY: 200, height: 112), 1_439)
        XCTAssertEqual(TravelPlanOverviewRail.minute(atY: 10, height: 8), 0, "유효 높이가 없으면 0으로 안전 반환")

        XCTAssertEqual(TravelPlanOverviewRail.visibleMinutes(viewportHeight: 360, minuteHeight: 0.9), 400)
        XCTAssertEqual(TravelPlanOverviewRail.visibleMinutes(viewportHeight: 10, minuteHeight: 1.0), 30, "최소 30분 하한")
        XCTAssertEqual(TravelPlanOverviewRail.visibleMinutes(viewportHeight: 3_000, minuteHeight: 0.9), 1_440, "하루 상한")
        XCTAssertEqual(TravelPlanOverviewRail.visibleMinutes(viewportHeight: 300, minuteHeight: 0), 240)
    }

    @MainActor
    func testCardDisplayShowsOnlyPlaceAndMoneyUnlessLifted() {
        var b = block("spot", 540, 630)
        b.title = "샘플 카페"
        b.planned = 15_000

        // 평소 큰 칸: 시각 글자 없음, 2줄 배치, 예상 지출에 ≈ 접두사
        let tall = TravelPlanCardDisplay.make(b, start: 540, end: 630, height: 81, isLifted: false, isTight: false, language: .korean)
        XCTAssertEqual(tall.title, "샘플 카페")
        XCTAssertNil(tall.timeRangeText)
        XCTAssertFalse(tall.showsInlineMoney)
        XCTAssertTrue(tall.isPlannedMoney)
        XCTAssertTrue(tall.moneyText?.hasPrefix("≈ ") == true)

        // 평소 짧은 칸: 한 줄에 장소와 비용 나란히, 실제 지출 우선
        b.spent = 18_000
        let short = TravelPlanCardDisplay.make(b, start: 540, end: 570, height: 27, isLifted: false, isTight: true, language: .korean)
        XCTAssertTrue(short.showsInlineMoney)
        XCTAssertFalse(short.isPlannedMoney)
        XCTAssertTrue(short.isTight)
        XCTAssertTrue(short.moneyText?.hasPrefix("≈ ") == false)

        // 끌어 옮기는 중: 시각 범위 표시, 한 줄 비용 숨김
        let lifted = TravelPlanCardDisplay.make(b, start: 570, end: 660, height: 81, isLifted: true, isTight: false, language: .korean)
        XCTAssertEqual(lifted.timeRangeText, "09:30–11:00")
        XCTAssertFalse(lifted.showsInlineMoney)
    }

    func testQuickEntryUndoStackTracksSavesAndNetChanges() {
        var undo = TravelQuickEntryUndo()
        let s0 = TravelQuickEntryUndo.State(text: "샘플 식당", kind: .meal, startMinute: 720, duration: 60, place: nil, note: "", colorHex: nil, plannedSpend: "")
        let s1 = TravelQuickEntryUndo.State(text: "샘플 식당", kind: .meal, startMinute: 720, duration: 90, place: nil, note: "", colorHex: nil, plannedSpend: "")
        let s2 = TravelQuickEntryUndo.State(text: "샘플 식당", kind: .meal, startMinute: 720, duration: 90, place: nil, note: "", colorHex: nil, plannedSpend: "25000")

        undo.begin(s0)
        XCTAssertFalse(undo.canUndo)
        XCTAssertFalse(undo.hasNetChange)

        undo.recordSave(s0)
        XCTAssertFalse(undo.canUndo, "같은 상태 재저장은 쌓지 않는다")

        undo.recordSave(s1)
        undo.recordSave(s2)
        XCTAssertTrue(undo.canUndo)
        XCTAssertTrue(undo.hasNetChange)

        XCTAssertEqual(undo.popUndo(), s1)
        XCTAssertTrue(undo.canUndo)
        XCTAssertTrue(undo.hasNetChange)

        XCTAssertEqual(undo.popUndo(), s0)
        XCTAssertFalse(undo.canUndo)
        XCTAssertFalse(undo.hasNetChange, "처음 상태로 모두 되돌리면 순 변경 없음")
        XCTAssertNil(undo.popUndo())
    }

    func testPlanHistoryEditStepInvertsBeforeAndAfterWithPlaces() {
        let t0 = Date(timeIntervalSince1970: 1_780_000_000)
        let before = TravelTripItem(tripID: "t1", itemID: "i1", kind: "sight", title: "가상 공원", start: t0, end: t0.addingTimeInterval(3_600), startOffsetSeconds: 32_400, endOffsetSeconds: 32_400, planID: nil, plannedSpendKRW: 10_000)
        var after = before
        after.title = "가상 미술관"
        after.end = t0.addingTimeInterval(7_200)
        after.plannedSpendKRW = 20_000
        let placeA = TravelItemPlace(name: "가상 공원", latitude: 35.0001, longitude: 129.0001)
        let placeB = TravelItemPlace(name: "가상 미술관", latitude: 35.0020, longitude: 129.0020)

        var history = TravelPlanHistory()
        let step = TravelPlanHistory.Step.edited(before: before, beforePlace: placeA, after: after, afterPlace: placeB)
        history.record(step)
        XCTAssertTrue(history.canUndo)
        XCTAssertEqual(history.summary, "✎ 가상 미술관")

        let undone = history.undo()
        XCTAssertEqual(undone?.edit?.before, after)
        XCTAssertEqual(undone?.edit?.after, before)
        XCTAssertEqual(undone?.edit?.beforePlace, placeB)
        XCTAssertEqual(undone?.edit?.afterPlace, placeA)

        let redone = history.redo()
        XCTAssertEqual(redone?.edit?.before, before)
        XCTAssertEqual(redone?.edit?.after, after)
        XCTAssertEqual(redone?.edit?.beforePlace, placeA)
        XCTAssertEqual(redone?.edit?.afterPlace, placeB)
    }
}
