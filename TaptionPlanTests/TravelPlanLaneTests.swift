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
}
