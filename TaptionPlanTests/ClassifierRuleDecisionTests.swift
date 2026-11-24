import XCTest
@testable import TaptionPlan

/// 대표 결정 2026-11-24(리뷰 D2·D4): 순수 판정 규칙.
final class ClassifierRuleDecisionTests: XCTestCase {
    func testWalkingWorkoutIsNotAuthoritativeAtVehicleSpeed() {
        XCTAssertTrue(TravelModeClassifier.workoutContradictsSpeed(.walking, averageSpeed: 15), "걷기 운동 켠 채 운전(54km/h)")
        XCTAssertTrue(TravelModeClassifier.workoutContradictsSpeed(nil, averageSpeed: 12))
        XCTAssertFalse(TravelModeClassifier.workoutContradictsSpeed(.walking, averageSpeed: 1.4))
        XCTAssertFalse(TravelModeClassifier.workoutContradictsSpeed(.running, averageSpeed: 4.5))
        XCTAssertFalse(TravelModeClassifier.workoutContradictsSpeed(.cycling, averageSpeed: 9), "자전거 32km/h는 그대로")
        XCTAssertTrue(TravelModeClassifier.workoutContradictsSpeed(.cycling, averageSpeed: 22))
    }

    func testMealWordsNoLongerCatchTimeOfDayOrNames() {
        XCTAssertFalse(StationaryContextClassifier.containsMealWord("저녁 회의"))
        XCTAssertFalse(StationaryContextClassifier.containsMealWord("아침햇살 카페"))
        XCTAssertFalse(StationaryContextClassifier.containsMealWord("점심 미팅 준비 자료 검토하기"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("팀 점심 식사"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("저녁"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("가족 회식"))
        XCTAssertTrue(StationaryContextClassifier.containsMealWord("Lunch with Mina"))
    }
}
