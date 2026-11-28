import XCTest
@testable import TaptionDayEngine

/// 앱에서 옮긴 하루 엔진(PKG1128A05)이 패키지 단독으로 빌드·동작하는지 본다.
final class DayPhaseTests: XCTestCase {
    func testActivityCategoryMapsToTimelineRow() {
        XCTAssertEqual(DayPhase.phase(forActivityCategory: "workout"), .exercise)
        XCTAssertEqual(DayPhase.phase(forActivityCategory: "sleep"), .sleep)
        XCTAssertEqual(DayPhase.phase(forActivityCategory: "shopping"), .activity)
    }

    func testExerciseOutranksSleepAndSleepOutranksWork() {
        XCTAssertGreaterThan(DayPhase.exercise.precedence, DayPhase.sleep.precedence)
        XCTAssertGreaterThan(DayPhase.sleep.precedence, DayPhase.work.precedence)
        XCTAssertEqual(DayPhase.unconfirmed.precedence, 0)
    }
}
