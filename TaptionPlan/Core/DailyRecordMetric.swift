import Foundation
import TaptionAssistantKit
import TaptionPlanCore
import TaptionPlanStore

/// 원본 이동 구간은 자정에 나눠 일별 미터로, 만보기의 누적 표본은 일별 최댓값으로 비교한다.
struct DailyRecordMetric: Sendable {
    typealias Engine = AssistantRecordQueryEngine
    typealias Query = AssistantRecordQuery
    typealias Result = AssistantRecordResult
    let kind: MapHomeCalendarTimeKind
    var limit: Double?
    var comparison = ""

    static func parse(_ input: String, now: Date, calendar: Calendar) -> MiniChatLookup? {
        guard input.contains(#/거리|걸음|킬로|키로|미터|[kK]?[mM]|만보|[0-9천백]보/#) else { return nil }
        var s = input
        guard let period = MiniActivityQuestion.Period(&s, now: now, calendar: calendar) else { return nil }
        if let filler = s.prefixMatch(of: #/^(?:하루에|하루동안|하루합계|내가|내)(?=.{2,})/#) { s.removeFirst(filler.0.count) }
        var aggregation: Query.Aggregation = .sum
        var bound: Double?
        var comparison = ""
        var isStep = false
        if let m = s.firstMatch(of: #/([0-9,일이삼사오육칠팔구십백천만]+(?:\.[0-9]+)?)(걸음|보|[kK][mM]|킬로미터|키로미터|킬로|키로|미터|[mM])(이상|이하|미만|초과|넘게|넘은|보다많이|보다적게)/#) {
            isStep = m.2 == "걸음" || m.2 == "보"
            let scale: Double = ["m", "미터", "보", "걸음"].contains(m.2.lowercased()) ? 1 : 1_000
            let number = m.1.contains(".") && !isStep ? Double(m.1) : SpokenRecordQuestion.integer(m.1).map(Double.init)
            guard let number, number > 0, number.isFinite, number < 1e10 else { return nil }
            bound = number * scale
            comparison = String(m.3)
            s.removeSubrange(m.range)
            aggregation = .list
        }
        if let end = s.firstMatch(of: #/(?:좀)?(?:알려줘|보여줘|찾아줘|확인해줘|조회해줘|확인해봐|얼마(?:야|지|였어|인가요|예요|였지|인지알려줘)?|몇이야|몇이었어|뭐야|언제(?:야|지|였어|인가요)?|어떻게돼)$/#) {
            s.removeSubrange(end.range)
        }
        if bound != nil {
            guard let date = s.firstMatch(of: #/(?:날짜|날)(?:들)?(?:이|은|을|는|만)?$/#) else { return nil }
            s.removeSubrange(date.range)
        } else if let part = s.firstMatch(of: #/하루평균|일평균|평균|최대인날|최소인날|가장긴날|가장짧은날|가장많은날|가장적은날|일별|날짜별|총합|합계|합산|총/#) {
            switch part.0 {
            case "하루평균", "일평균", "평균": aggregation = .avg
            case "최대인날", "가장긴날", "가장많은날": aggregation = .max
            case "최소인날", "가장짧은날", "가장적은날": aggregation = .min
            case "일별", "날짜별": aggregation = .list
            default: break
            }
            s.removeSubrange(part.range)
        }
        if bound == nil, let suffix = s.firstMatch(of: #/(?:은|는|가|이|를|을)$/#) { s.removeSubrange(suffix.range) }
        let kind: MapHomeCalendarTimeKind
        switch s {
        case "걸음", "걸음수", "몇걸음걸었어", "몇걸음걸었지", "몇걸음걸었나요", "몇걸음이야", "몇보걸었어", "내걸음수":
            kind = .steps
        case "걷기거리", "도보거리", "걸은거리", "걸어서이동한거리", "걷기이동거리": kind = .walkDistance
        case "운전거리", "자동차이동거리", "자동차로이동한거리", "차량이동거리", "주행거리", "운전한거리": kind = .carDistance
        case "대중교통거리", "대중교통이동거리", "대중교통으로이동한거리": kind = .transitDistance
        case "이동거리", "이동한거리", "이동거리가얼마나돼", "이동한거리가얼마나돼", "이동거리얼마나돼": kind = .distance
        case "거리" where input.contains("총거리"): kind = .distance
        case "걸은" where bound != nil, "걸었던" where bound != nil: kind = isStep ? .steps : .walkDistance
        case "이동한" where bound != nil, "이동했던" where bound != nil: kind = .distance
        case "운전한" where bound != nil: kind = .carDistance
        case "" where bound != nil && isStep: kind = .steps
        default:
            guard s.wholeMatch(of: #/(?:이동거리가?|이동한거리가?)?몇(?:킬로미터|키로미터|킬로|키로|미터|[kK][mM])(?:나)?(?:이동했어|이동했지|이동했나요|걸었어|운전했어|야|였어)/#) != nil else { return nil }
            kind = s.hasSuffix("걸었어") ? .walkDistance : s.hasSuffix("운전했어") ? .carDistance : .distance
        }
        guard bound == nil || isStep == (kind == .steps) else { return nil }
        let metric: Query.Metric = kind == .steps ? .steps : kind == .carDistance ? .driveDistance : .distance
        let relative: Query.Relative? = period.from == nil ? period.relative ?? (bound == nil ? .today : .all) : nil
        let query = Query(kind: .activity, metric: metric, aggregation: aggregation, from: period.from, to: period.to, relative: relative)
        return MiniChatLookup(query: query, daily: Self(kind: kind, limit: bound, comparison: comparison))
    }

    private func matches(_ n: Double) -> Bool {
        guard n.isFinite, n > 0 else { return false }
        guard let limit else { return true }
        switch comparison {
        case "이상": return n >= limit
        case "이하": return n <= limit
        case "미만", "보다적게": return n < limit
        default: return n > limit
        }
    }

    private func includes(_ segment: TravelSegment) -> Bool {
        switch kind {
        case .walkDistance: return segment.mode == .walking || segment.mode == .running
        case .carDistance: return segment.mode == .car || segment.mode == .taxi
        case .transitDistance: return segment.mode == .train || segment.mode == .bus || segment.mode == .subway
        default: return kind == .distance
        }
    }

    func search(_ query: Query, sources: Engine.Sources, now: Date, calendar: Calendar) -> Result {
        let span = Engine.range(query, now: now, calendar: calendar)
        let lower = span.start ?? .distantPast
        let end = min(span.end ?? now, now)
        let today = calendar.startOfDay(for: now)
        var totals: [Date: Double] = [:]
        if kind == .steps {
            for (day, count) in sources.stepMaxima where day >= lower && day < end {
                totals[day] = Double(count)
            }
        } else {
            for segment in sources.travel where segment.span.end > lower && segment.span.start < end && includes(segment) {
                var cursor = max(lower, segment.span.start)
                let stop = min(end, segment.span.end)
                while cursor < stop, let day = calendar.dateInterval(of: .day, for: cursor) {
                    let cut = min(stop, day.end)
                    let meters = MapHomeCalendarTimeTotalsPolicy.distanceMeters(of: segment, in: TimeSpan(start: cursor, end: cut))
                    if meters > 0 { totals[day.start, default: 0] += meters }
                    cursor = cut
                }
            }
        }
        for d in sources.sealedDays where d.dayStart >= lower && d.dayStart < end {
            let day = calendar.startOfDay(for: d.dayStart)
            if day == today, totals[day] != nil { continue }
            let value = kind == .steps ? Double(d.stepCount) : kind == .distance ? d.calendarDistanceMeters : d.metrics[kind.rawValue]
            if let value, value > 0 { totals[day] = value }
        }
        let days = totals.filter { matches($0.value) }.sorted { $0.key > $1.key }
        var rows = Array(days.prefix(Result.maxItems))
        let value: Double?
        switch query.aggregation {
        case .max, .min:
            rows = days.min { query.aggregation == .max ? $0.value > $1.value : $0.value < $1.value }.map { [$0] } ?? []
            value = rows.first?.value
        case .avg: value = days.isEmpty ? nil : days.reduce(0) { $0 + $1.value } / Double(days.count)
        default: value = days.isEmpty ? nil : days.reduce(0) { $0 + $1.value }
        }
        let items = rows.map { Result.Item(date: Engine.dayText($0.key, calendar), title: kind.title(.korean), value: $0.value) }
        return Result(kind: .activity, aggregation: query.aggregation, total: days.count, value: value,
                      unit: kind == .steps ? "steps" : "meters", items: items,
                      note: days.first?.key == today ? "as_of_now" : nil)
    }

    func answer(_ result: Result, prefix: String, language: MapHomeLanguage) -> String {
        let name = kind.title(language)
        func format(_ n: Double) -> String {
            if kind == .steps { return n.rounded().formatted() + language.text("걸음", " steps") }
            if n < 1_000 { return n.formatted(.number.precision(.fractionLength(0...1))) + " m" }
            return (n / 1_000).formatted(.number.precision(.fractionLength(0...3))) + " km"
        }
        guard let value = result.value else {
            return prefix + name + language.text(" · 조건에 맞는 기록이 없어요.", " · No matching records.")
        }
        let asOf = result.note == "as_of_now" ? language.text("지금까지 ", "So far ") : ""
        if result.aggregation == .list {
            let dates = result.items.prefix(3).map { "\($0.date) · \(format($0.value ?? 0))" }.joined(separator: "\n")
            return prefix + name + language.text(" · \(result.total)일", " · \(result.total) days") + "\n" + dates
        }
        let qualifier: String
        switch result.aggregation {
        case .avg: qualifier = language.text("기록일 평균 ", "Daily average ")
        case .max: qualifier = language.text("최대 ", "Maximum ") + (result.items.first?.date ?? "") + " · "
        case .min: qualifier = language.text("최소 ", "Minimum ") + (result.items.first?.date ?? "") + " · "
        default: qualifier = asOf
        }
        return prefix + qualifier + name + " " + format(value)
    }
}
