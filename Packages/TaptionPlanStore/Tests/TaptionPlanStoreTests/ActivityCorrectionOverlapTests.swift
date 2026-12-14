import XCTest
import TaptionPlanCore
@testable import TaptionPlanStore

final class ActivityCorrectionOverlapTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_797_200_000)
    private func at(_ minutes: Double) -> Date { base.addingTimeInterval(minutes * 60) }

    func testReplacingActivityPreservesExistingSpanAndFallsBackToOriginalSpan() {
        let option = ActivityCorrectionOption(
            id: "study", title: "공부", behavior: "study", categoryID: "study",
            systemImage: "book", isAutomatic: false, isCustom: false
        )
        let fallback = TimeSpan(start: at(0), end: at(60))
        let created = ActivityCorrectionEngine.replacingActivity(in: nil, with: option, fallbackSpan: fallback)
        XCTAssertEqual(created.startedAt, at(0))
        XCTAssertEqual(created.endedAt, at(60))

        let editedSpan = ActivityCorrection(title: "업무", behavior: "work", categoryID: "work", startedAt: at(5), endedAt: at(55))
        let kept = ActivityCorrectionEngine.replacingActivity(in: editedSpan, with: option, fallbackSpan: fallback)
        XCTAssertEqual(kept.startedAt, at(5))
        XCTAssertEqual(kept.endedAt, at(55))
    }

    func testOrphanedCorrectionReattachesByTimeOverlapWhenBoundaryShifts() {
        let oldID = UUID()
        let correction = ActivityCorrection(
            title: "독서", behavior: "hobby", categoryID: "hobby",
            startedAt: at(0), endedAt: at(60)
        )
        // 경계가 3분 밀려 새 ID가 생겼지만 겹침 비율 57/63 ≈ 90.5% >= 60%
        let shifted = ActualRecord(
            id: UUID(), planID: nil, title: "머무름", categoryID: "activity",
            startedAt: at(3), endedAt: at(63), source: .location, behavior: "unknown_stay"
        )
        // 겹침이 적은 다른 기록(15/60 = 25% < 60%)
        let unrelated = ActualRecord(
            id: UUID(), planID: nil, title: "걷기", categoryID: "movement",
            startedAt: at(45), endedAt: at(90), source: .motion, behavior: "walking"
        )
        // 수동 기록은 고아 교정 대상이 아니다.
        let manual = ActualRecord(
            id: UUID(), planID: nil, title: "직접 입력", categoryID: "work",
            startedAt: at(0), endedAt: at(60), source: .manual, behavior: "work"
        )

        let applied = ActivityCorrectionEngine.applying(
            [oldID: correction],
            to: [shifted, unrelated, manual]
        )
        XCTAssertEqual(applied[0].title, "독서")
        XCTAssertEqual(applied[0].categoryID, "hobby")
        XCTAssertTrue(applied[0].manuallyCorrected)
        XCTAssertEqual(applied[0].startedAt, at(3), "시간 겹침 매칭은 새 경계를 보존한다")
        XCTAssertEqual(applied[0].endedAt, at(63))

        XCTAssertEqual(applied[1].title, "걷기")
        XCTAssertFalse(applied[1].manuallyCorrected)

        XCTAssertEqual(applied[2].title, "직접 입력")
    }

    func testOccupiedCorrectionDoesNotLeakToOverlappingRecord() {
        let original = ActualRecord(
            id: UUID(), planID: nil, title: "머무름", categoryID: "activity",
            startedAt: at(0), endedAt: at(60), source: .location, behavior: "unknown_stay"
        )
        let neighbor = ActualRecord(
            id: UUID(), planID: nil, title: "식사", categoryID: "eating",
            startedAt: at(5), endedAt: at(55), source: .location, behavior: "meal"
        )
        let correction = ActivityCorrection(
            title: "회의", behavior: "meeting", categoryID: "work",
            startedAt: at(0), endedAt: at(60)
        )
        let applied = ActivityCorrectionEngine.applying(
            [original.id: correction],
            to: [original, neighbor]
        )
        XCTAssertEqual(applied[0].title, "회의")
        XCTAssertEqual(applied[1].title, "식사", "이미 ID로 매칭된 교정은 다른 겹치는 기록에 적용되지 않는다")
    }
}
