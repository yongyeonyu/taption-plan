import Foundation
import XCTest
import TaptionMapHomeKit

/// 앱에서 쓰던 시간표의 기하·시간 좌표 계산을 패키지 입구에서 고정한다(PKG1212A01 B2).
final class TimeSidebarMathTests: XCTestCase {
    private typealias Math = MapHomeTimeSidebarMath

    func testZoomAndWindowRespectDayBounds() {
        XCTAssertEqual(Math.zoomDurations, [1_440, 720, 360, 180, 60])
        XCTAssertEqual(Math.duration(afterZoomStep: 1, from: 720), 360)
        XCTAssertEqual(Math.duration(afterZoomStep: 1, from: 60), 60)
        XCTAssertEqual(Math.duration(afterZoomStep: -1, from: 1_440), 1_440)
        XCTAssertEqual(Math.visibleWindow(centerMinute: 30, durationMinutes: 60), 0...60)
        XCTAssertEqual(Math.visibleWindow(centerMinute: 720, durationMinutes: 60), 690...750)
        XCTAssertEqual(Math.visibleWindow(centerMinute: 1_430, durationMinutes: 60), 1_380...1_440)
        XCTAssertEqual(Math.maximumVisibleStart(durationMinutes: 60), 1_380)
        XCTAssertEqual(Math.startMinuteRevealingSelection(selectedMinute: 732, visibleStartMinute: 700, durationMinutes: 60), 700)
        XCTAssertEqual(Math.startMinuteRevealingSelection(selectedMinute: 840, visibleStartMinute: 700, durationMinutes: 60), 810)
    }

    func testTimeMappingClampsToWindowAndCurrentMinute() {
        let start = 690
        let duration = 60
        let height: CGFloat = 300
        let inset = Math.verticalInset
        XCTAssertEqual(Math.minuteByLocation(y: inset - 10, trackHeight: height, verticalInset: inset, maxMinute: 1_439,
                                             visibleStartMinute: start, visibleDurationMinutes: duration), start)
        XCTAssertEqual(Math.minuteByFixedPlayhead(trackHeight: height, verticalInset: inset, maxMinute: 1_439,
                                                  visibleStartMinute: start, visibleDurationMinutes: duration), 720)
        XCTAssertEqual(Math.minuteByLocation(y: inset + height, trackHeight: height, verticalInset: inset, maxMinute: 735,
                                             visibleStartMinute: start, visibleDurationMinutes: duration), 735)
        XCTAssertEqual(Math.minuteByDragging(baseMinute: 720, translation: 50, trackHeight: height, maxMinute: 1_439,
                                             visibleStartMinute: start, visibleDurationMinutes: duration), 730)
        XCTAssertEqual(Math.minuteByDragging(baseMinute: 720, translation: -500, trackHeight: height, maxMinute: 1_439,
                                             visibleStartMinute: start, visibleDurationMinutes: duration), 690)
        XCTAssertEqual(Math.minuteByDragging(baseMinute: 720, translation: 500, trackHeight: height, maxMinute: 735,
                                             visibleStartMinute: start, visibleDurationMinutes: duration), 735)
    }

    func testSelectedCardKeepsTwoHourSpanAndClipsAtEdges() {
        let height: CGFloat = 1_000
        let trackHeight = height - 2 * Math.verticalInset
        let day = Math.selectedTimeCardFrame(availableHeight: height, selectedMinute: 720,
                                             visibleStartMinute: 0, visibleDurationMinutes: 1_440)
        XCTAssertEqual(day.height, trackHeight / 12, accuracy: 0.1)
        XCTAssertEqual(day.midY, 500, accuracy: 0.1)
        let midnight = Math.selectedTimeCardFrame(availableHeight: height, selectedMinute: 0,
                                                  visibleStartMinute: 0, visibleDurationMinutes: 1_440)
        XCTAssertEqual(midnight.height, trackHeight / 24, accuracy: 0.1)
        let zoomed = Math.selectedTimeCardFrame(availableHeight: height, selectedMinute: 600,
                                                visibleStartMinute: 570, visibleDurationMinutes: 60)
        XCTAssertEqual(zoomed.height, trackHeight, accuracy: 0.1)
        XCTAssertEqual(Math.segmentCenterPosition(start: 120, end: 180, window: 120...180), 0.5)
        XCTAssertEqual(Math.spanFraction(start: 150, end: 180, window: 120...180), 0.5)
    }

    func testRulerAdaptsToAvailableSpace() {
        XCTAssertEqual(Math.visibleMinuteMarks(window: 120...180), Array(120...180))
        XCTAssertEqual(Math.visibleHours(window: 780...900), [13, 14, 15])
        XCTAssertEqual(Math.visibleHourLabels(window: 780...900, durationMinutes: 120, trackHeight: 192), [13, 14, 15])
        XCTAssertEqual(Math.minuteRulerStep(durationMinutes: 15, trackHeight: 600), 1)
        XCTAssertEqual(Math.minuteRulerStep(durationMinutes: 60, trackHeight: 600), 5)
        XCTAssertEqual(Math.minuteRulerStep(durationMinutes: 180, trackHeight: 400), 15)
        XCTAssertEqual(Math.minuteRulerStep(durationMinutes: 180, trackHeight: 192), 30)
        XCTAssertEqual(Math.minuteRulerStep(durationMinutes: 60, trackHeight: 600, minimumStep: 10), 10)
    }

    func testScheduleBadgesAvoidReviewMarkerAndEachOther() {
        let columns = Math.scheduleBadgeColumns(
            badges: [(id: "far", y: 300), (id: "event", y: 105), (id: "memo", y: 100)], reviewMarkerYs: [110]
        )
        XCTAssertEqual(columns, ["memo": 1, "event": 2, "far": 0])
        XCTAssertEqual(Math.scheduleBadgeBaseX(hasWeatherChips: true), 28)
        XCTAssertLessThanOrEqual(Math.scheduleBadgeBaseX(hasWeatherChips: false) + Math.scheduleBadgeRadius,
                                 Math.handleLaneWidth - Math.scheduleBadgeRailGap)
    }

    func testTodayAndArchivedDateHaveDifferentSelectionBounds() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 16, hour: 10, minute: 18)))
        let past = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: now))
        XCTAssertEqual(Math.maximumSelectableMinute(for: now, now: now, calendar: calendar), 618)
        XCTAssertEqual(Math.maximumSelectableMinute(for: past, now: now, calendar: calendar), 1_439)
        XCTAssertEqual(Math.defaultTimelineMinute(for: now, now: now, calendar: calendar), 618)
        XCTAssertEqual(Math.defaultTimelineMinute(for: past, now: now, calendar: calendar), 1_440)
    }
}
