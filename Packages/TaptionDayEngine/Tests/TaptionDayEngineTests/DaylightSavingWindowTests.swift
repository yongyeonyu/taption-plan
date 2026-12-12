import XCTest
import TaptionPlanCore
@testable import TaptionDayEngine

/// 서머타임 바뀌는 날에도 식사 시간대·밤 수면 창이 벽시계 시각에 맞는지 본다. (DBG1212A02)
final class DaylightSavingWindowTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func wallClock(_ date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        return String(format: "%02d-%02d %02d:%02d", parts.month!, parts.day!, parts.hour!, parts.minute!)
    }

    private func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testMealSpansKeepWallClockAcrossDaylightSavingDays() {
        for (month, day) in [(3, 8), (11, 1), (6, 15)] {
            let date = noon(2026, month, day)
            let spans = UnobservedStayEngine.mealSpans(of: TimeSpan(start: date, end: date), calendar: calendar)
            let tag = String(format: "%02d-%02d", month, day)
            XCTAssertEqual(spans.map { wallClock($0.start) }, ["\(tag) 11:00", "\(tag) 17:30"])
            XCTAssertEqual(spans.map { wallClock($0.end) }, ["\(tag) 14:30", "\(tag) 20:30"])
        }
    }

    func testOvernightSpanKeepsEveningAndNoonAcrossDaylightSavingDays() {
        let cases: [(Int, Int, String, String)] = [
            (3, 8, "03-07 18:00", "03-08 12:00"),
            (11, 1, "10-31 18:00", "11-01 12:00"),
            (6, 15, "06-14 18:00", "06-15 12:00")
        ]
        for (month, day, start, end) in cases {
            let span = SleepAnalysisEngine.overnightSpan(containing: noon(2026, month, day), calendar: calendar)
            XCTAssertEqual(wallClock(span.start), start)
            XCTAssertEqual(wallClock(span.end), end)
        }
    }

    func testNormalDayMatchesMidnightPlusHours() {
        let date = noon(2026, 6, 15)
        let dayStart = calendar.startOfDay(for: date)
        let span = SleepAnalysisEngine.overnightSpan(containing: date, calendar: calendar)
        XCTAssertEqual(span.start, dayStart.addingTimeInterval(-6 * 3_600))
        XCTAssertEqual(span.end, dayStart.addingTimeInterval(12 * 3_600))
        let meals = UnobservedStayEngine.mealSpans(of: TimeSpan(start: date, end: date), calendar: calendar)
        XCTAssertEqual(meals.map(\.start), [dayStart.addingTimeInterval(11 * 3_600), dayStart.addingTimeInterval(17.5 * 3_600)])
        XCTAssertEqual(meals.map(\.end), [dayStart.addingTimeInterval(14.5 * 3_600), dayStart.addingTimeInterval(20.5 * 3_600)])
    }
}
