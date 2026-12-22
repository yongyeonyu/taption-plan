import Foundation
import TaptionAssistantKit

/// 하루 이동 질의의 기간과 지표를 보존한다. 일반 하루 요약으로 낮추지 않는다.
struct LiveMovementIntent: Equatable {
    enum Metric: Equatable { case distance, time }
    enum Period: Equatable { case today, yesterday }

    let metric: Metric
    let period: Period

    var isYesterday: Bool { period == .yesterday }

    static func parse(_ text: String) -> Self? {
        let compact = text
            .filter { !$0.isWhitespace }
            .trimmingCharacters(in: CharacterSet(charactersIn: "?!.？"))
            .lowercased()
        let period: Period
        let body: String
        if compact.hasPrefix("오늘") || compact.hasPrefix("today") {
            period = .today
            body = compact.hasPrefix("오늘") ? String(compact.dropFirst(2)) : String(compact.dropFirst(5))
        } else if compact.hasPrefix("어제") || compact.hasPrefix("yesterday") {
            period = .yesterday
            body = compact.hasPrefix("어제") ? String(compact.dropFirst(2)) : String(compact.dropFirst(9))
        } else {
            return nil
        }
        guard !body.contains("보다"), !body.contains("비교"), !body.contains("늘었"), !body.contains("줄었") else { return nil }
        let query = body
            .replacingOccurrences(of: "알려줘", with: "")
            .replacingOccurrences(of: "보여줘", with: "")
            .replacingOccurrences(of: "확인해줘", with: "")
        guard query != body || body.contains("이동") else { return nil }
        if query.contains("이동거리") || query.contains("걸은거리") || query.contains("몇km") || query.contains("몇킬로") || query.contains("몇키로") || query.contains("howfar") || query.contains("distance") {
            return query.contains("이동시간") || query.contains("걸은시간") ? nil : Self(metric: .distance, period: period)
        }
        if query.contains("이동시간") || query.contains("걸은시간") || query.contains("얼마나걸었") || query.contains("몇시간걸었") || query.contains("howlong") {
            return Self(metric: .time, period: period)
        }
        return nil
    }
}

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
        for ending in ["좀알려줘", "좀보여줘", "알려줄래", "보여줄래", "확인해봐", "확인해줘", "조회해줘", "찾아줘"] where s.hasSuffix(ending) {
            s = String(s.dropLast(ending.count)) + "알려줘"
            break
        }
        if s.wholeMatch(of: #/^(?:내)?(?:일정|약속|할일|할것|스케줄|스케쥴)(?:이|은|는|을|를|목록|리스트)?(?:뭐야|뭐지|뭐있어|뭐가있어|있어|있니|알려줘|보여줘|확인해줘|몇개야|조회해줘|목록보여줘)$/#) != nil {
            return .init(kind: .schedule, from: day, to: day, relative: day == nil ? relative ?? .today : nil)
        }
        guard day == nil else { return nil }
        if s.wholeMatch(of: #/^(?:쓴|작성한|저장한|내)?(?:메모|메모들|노트)(?:를|목록|기록|리스트)?(?:보여줘|알려줘|찾아줘|있어|뭐야|뭐있어|조회해줘|목록보여줘)$/#) != nil {
            return .init(kind: .memos, relative: relative ?? .today)
        }
        if s.wholeMatch(of: #/^(?:여행(?:목록|기록|계획목록|일정목록|리스트|들)|다녀온여행)(?:보여줘|알려줘|뭐있어)$/#) != nil {
            return .init(kind: .trips, relative: relative ?? .all)
        }
        if AssistantRequestRoute.asksDayMovement(text), ["이동거리알려줘", "이동시간알려줘", "이동거리보여줘", "이동시간보여줘"].contains(s) { return nil }
        let aggregation: AssistantRecordQuery.Aggregation
        if s.contains("평균") { aggregation = .avg }
        else if s.contains("최대") || s.contains("가장긴") { aggregation = .max }
        else if s.contains("최소") || s.contains("가장짧은") { aggregation = .min }
        else { aggregation = .sum }
        for ending in ["알려줘", "보여줘", "뭐야", "얼마야", "몇이야", "이몇분이야", "몇분이야"] where s.hasSuffix(ending) {
            s.removeLast(ending.count)
            break
        }
        for suffix in ["하루평균", "평균", "최대인날", "최소인날", "가장긴날", "가장짧은날", "합계", "총합", "합산"] where s.hasSuffix(suffix) {
            s.removeLast(suffix.count)
            break
        }
        let metric: AssistantRecordQuery.Metric
        switch s {
        case "몇걸음걸었어", "몇걸음걸었지", "몇걸음이야", "걸음수", "총걸음수": metric = .steps
        case "몇시간잤어", "얼마나잤어", "몇시간잤지", "수면시간", "잠을얼마나잤어": metric = .sleepMinutes
        case "자동차이동거리", "운전거리", "주행거리", "차량이동거리": metric = .driveDistance
        case "이동거리", "총거리": metric = .distance
        case "이동시간", "활동중이동시간": metric = .minutes
        default: return nil
        }
        return .init(kind: .activity, metric: metric, aggregation: aggregation, relative: relative ?? .today)
    }
}
