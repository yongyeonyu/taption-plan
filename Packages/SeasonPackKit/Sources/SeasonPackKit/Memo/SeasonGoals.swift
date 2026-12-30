import Foundation

/// 팩 배포 일정과 별개로, 목표의 연도와 쓰기 기한은 달력 날짜로 고정한다.
struct SeasonGoalPeriod: Equatable, Sendable {
    enum Access { case write, revise, locked }

    let year: Int
    let writing: DateInterval
    let seollal: DateInterval?

    init(at date: Date, windows: SeasonPackWindows, packs: [SeasonPack]) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = windows.calendar.timeZone
        let year = calendar.component(.year, from: date) + (calendar.component(.month, from: date) == 12 ? 1 : 0)
        self.year = year
        func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day))!
        }
        writing = DateInterval(start: day(year - 1, 12, 31), end: day(year, 1, 4))
        // 한국천문연구원 월력요항. 2027년은 설날 대체공휴일인 9일까지다.
        // 다음 해부터는 해당 연도를 지정한 설날 팩의 연휴만 인정한다.
        if year == 2027 {
            seollal = DateInterval(start: day(year, 2, 6), end: day(year, 2, 10))
        } else {
            seollal = packs.first { $0.id == "seollal" }?.manifest.event.windows
                .filter { $0.year == year }
                .compactMap { windows.interval(of: $0, startYear: year) }
                .first { $0.start >= day(year, 1, 20) && $0.end <= day(year, 3, 1) && $0.duration <= 7 * 86400 }
        }
    }

    func access(at now: Date, saved: SeasonGoals?) -> Access {
        guard saved?.revised != true, saved == nil || saved?.year == year else { return .locked }
        if writing.start <= now, now < writing.end { return .write }
        if let seollal, seollal.start <= now, now < seollal.end, saved != nil { return .revise }
        return .locked
    }
}

struct SeasonGoals: Codable, Sendable, Equatable {
    static let count = 5
    static let limit = 80
    let year: Int
    let lines: [String]
    let revised: Bool

    static func normalized(_ lines: [String]) -> [String] {
        lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
