import XCTest
@testable import TaptionPlan

/// RFT1125A03: 홈 화면 시트·패널 하나로 묶기. 사진 링 가림 목록과 바꿈 규칙.
final class MapHomePresentationTests: XCTestCase {
    func testCaseCountIsTwentyNine() {
        XCTAssertEqual(MapHomePresentation.allCases.count, 29)
    }

    /// 묶기 전 `isPhotoRingCovered`가 보던 17개와 같은 목록이다.
    func testPhotoRingCoverageMatchesFormerList() {
        let covered: Set<MapHomePresentation> = [
            .calendar, .daySummary, .dailyCard,
            .recordingOptions, .playbackVideo, .carAudio, .salarySettings, .strideCalibration,
            .transitLocations, .searchPinMenu, .alarmSettings, .mapAttribution, .placeBook,
            .calendarConnect, .dataProtection, .categoryAdd, .unconfirmedReview
        ]
        XCTAssertEqual(Set(MapHomePresentation.allCases.filter(\.coversPhotoRing)), covered)
    }

    func testBubbleAndWidePanelsSwitchWithoutWaiting() {
        XCTAssertFalse(MapHomePresentation.needsSettle(from: .calendar, to: .daySummary))
        XCTAssertFalse(MapHomePresentation.needsSettle(from: .dailyCard, to: .calendar))
        XCTAssertFalse(MapHomePresentation.needsSettle(from: .longPressMenu, to: .aiChat))
        XCTAssertFalse(MapHomePresentation.needsSettle(from: .aiChat, to: .longPressMenu))
        XCTAssertFalse(MapHomePresentation.needsSettle(from: .aiChat, to: .aiChat))
    }

    func testSheetToSheetWaitsForDismissal() {
        XCTAssertTrue(MapHomePresentation.needsSettle(from: .recordingOptions, to: .playbackVideo))
        XCTAssertTrue(MapHomePresentation.needsSettle(from: .calendar, to: .aiChat))
        XCTAssertTrue(MapHomePresentation.needsSettle(from: .locationAlwaysPrompt, to: .travelHome))
    }
}
