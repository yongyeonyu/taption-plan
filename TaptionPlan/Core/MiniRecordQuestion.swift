import Foundation
import TaptionAssistantKit

enum MiniRecordQuestion {
    static func takePeriod(_ text: inout String) -> AssistantRecordQuery.Relative? {
        let periods: [(String, AssistantRecordQuery.Relative)] = [
            ("오늘", .today), ("어제", .yesterday), ("이번주", .thisWeek), ("지난주", .lastWeek),
            ("저번주", .lastWeek), ("이번달", .thisMonth), ("지난달", .lastMonth), ("저번달", .lastMonth),
            ("최근7일", .last7d), ("최근일주일", .last7d), ("최근30일", .last30d), ("올해", .thisYear)
        ]
        guard let (word, period) = periods.first(where: { text.hasPrefix($0.0) }) else { return nil }
        text.removeFirst(word.count)
        for suffix in ["동안", "에는", "에", "엔", "은", "는"] where text.hasPrefix(suffix) {
            text.removeFirst(suffix.count)
            break
        }
        return period
    }

    static func parse(_ text: String, now: Date, calendar: Calendar) -> AssistantRecordQuery? {
        var s = AssistantRecordQueryEngine.LocalQuestion.compact(text)
        if s.hasPrefix("내가") { s.removeFirst(2) }
        let relative = takePeriod(&s)
        var day: String?
        if relative == nil, s.hasPrefix("내일") || s.hasPrefix("모레") {
            let offset = s.hasPrefix("내일") ? 1 : 2
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { return nil }
            day = AssistantRecordQueryEngine.dayText(date, calendar)
            s.removeFirst(2)
            if s.hasPrefix("에") { s.removeFirst() }
        }
        if s.wholeMatch(of: #/^(?:내)?(?:일정|약속|할일|할것|스케줄|스케쥴)(?:이|은|는|을|를|목록|리스트)?(?:뭐야|뭐지|뭐있어|뭐가있어|있어|있니|알려줘|보여줘|확인해줘|몇개야|조회해줘|목록보여줘)$/#) != nil {
            return .init(kind: .schedule, from: day, to: day, relative: day == nil ? relative ?? .today : nil)
        }
        guard day == nil else { return nil }
        if s.wholeMatch(of: #/^(?:쓴|작성한|저장한|내)?(?:메모|메모들|노트)(?:를|목록|기록|리스트)?(?:보여줘|알려줘|찾아줘|있어|뭐야|뭐있어|조회해줘|목록보여줘)$/#) != nil {
            return .init(kind: .memos, relative: relative ?? .today)
        }
        if ["여행목록보여줘", "여행목록알려줘", "여행기록보여줘", "여행리스트보여줘", "여행들보여줘", "다녀온여행보여줘", "여행목록알려줘", "여행뭐했어"].contains(s) {
            return .init(kind: .trips, relative: relative ?? .all)
        }
        let metricText = s.replacingOccurrences(of: "평균값", with: "").replacingOccurrences(of: "평균", with: "")
            .replacingOccurrences(of: "최대", with: "").replacingOccurrences(of: "최소", with: "")
            .replacingOccurrences(of: "가장많이", with: "").replacingOccurrences(of: "가장적게", with: "")
        let metric: AssistantRecordQuery.Metric
        if metricText.wholeMatch(of: #/^(?:몇걸음(?:걸었어|걸었지|이야)?|걸음수|걸음|총걸음수)(?:알려줘|보여줘|얼마야|몇이야|합계|합산)?$/#) != nil {
            metric = .steps
        } else if metricText.wholeMatch(of: #/^(?:몇시간잤어|얼마나잤어|몇시간잤지|수면시간|수면|잠)(?:이몇분이야|알려줘|보여줘|얼마야|몇이야|합계)?$/#) != nil {
            metric = .sleepMinutes
        } else if metricText.wholeMatch(of: #/^(?:차|자동차|운전|차량)(?:로)?(?:몇킬로|몇키로|주행거리|이동거리|얼마나갔어|얼마나달렸어)(?:알려줘|보여줘|얼마야|몇이야)?$/#) != nil {
            metric = .driveDistance
        } else if metricText.wholeMatch(of: #/^(?:몇킬로|몇키로|이동거리|걸은거리|총거리|거리)(?:알려줘|보여줘|얼마야|몇이야|합계)?$/#) != nil {
            metric = .distance
        } else if metricText.wholeMatch(of: #/^(?:얼마나|총)?(?:움직였어|움직였지|이동했어|이동했지|활동했어|활동시간|움직인시간|이동시간)(?:알려줘|보여줘|얼마야|몇분이야|합계)?$/#) != nil {
            metric = .minutes
        } else { return nil }
        let aggregation: AssistantRecordQuery.Aggregation
        if s.contains("평균") || s.contains("평균값") { aggregation = .avg }
        else if s.contains("최대") || s.contains("가장많") || s.contains("제일많") { aggregation = .max }
        else if s.contains("최소") || s.contains("가장적") || s.contains("제일적") { aggregation = .min }
        else { aggregation = .sum }
        return .init(kind: .activity, metric: metric, aggregation: aggregation, relative: relative ?? .today)
    }
}
