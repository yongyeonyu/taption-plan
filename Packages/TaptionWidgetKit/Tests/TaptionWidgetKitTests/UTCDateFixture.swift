import Foundation

/// 앱 시험(`TaptionPlanTests/FeatureEngineTestFixtures.swift`)과 같은 UTC 달력·날짜 도우미. 옮긴 시험이 쓴다(PKG1212A02, 위젯 패키지는 TDB1212A02).
protocol UTCDateFixture {}

extension UTCDateFixture {
    var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        return calendar
    }

    func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}
