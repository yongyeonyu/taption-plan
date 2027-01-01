import Foundation
import TaptionAssistantKit
import TaptionPlanStore

/// 기본 미니 채팅 전용. 한 번의 조회가 끝난 뒤에만 다음 질문에 조건을 넘긴다.
struct MiniChatLookup: Sendable {
    typealias Engine = AssistantRecordQueryEngine
    var query: AssistantRecordQuery
    var activity: MiniActivityQuestion?
    var daily: DailyRecordMetric?
    var threshold: Double?
    var inclusive = false
    var compareYesterday = false

    enum Review: String { case edit, delete }
    var review: Review?
    var memoDates: ExpenseDateQuestion?
    struct Forecast: Sendable {
        enum Horizon: String { case tomorrow, week, month, nextMonth, monthEnd }
        let horizon: Horizon
        let days: Int
    }
    var analysis: MiniSpendingAnalysis?
    var forecast: Forecast?
    var canContinue: Bool { analysis == nil && forecast == nil && review == nil && memoDates == nil && threshold == nil && !compareYesterday }

    static func parse(_ text: String, previous: AssistantRecordQuery? = nil, previousActivity: MiniActivityQuestion? = nil,
                      previousDaily: DailyRecordMetric? = nil,
                      custom: [MapUserActivityCategory] = [], now: Date, calendar: Calendar) -> Self? {
        var s = Engine.LocalQuestion.compact(text)
        guard s.count <= 150 else { return nil }
        if let match = s.wholeMatch(of: #/^([가-힣a-zA-Z]{1,25})([0-9]+(?:,[0-9]{3})*)원(?:결제|지출)(?:기록)?(삭제|수정|지워|바꿔)(?:해줘|줘)?$/#),
           let amount = Double(match.2.replacingOccurrences(of: ",", with: "")), amount > 0, amount < 1e10 {
            return Self(query: .init(kind: .ledger, relative: .all, keyword: String(match.1), amount: amount),
                        review: ["삭제", "지워"].contains(String(match.3)) ? .delete : .edit)
        }
        for suffix in ["메모보여줘", "메모알려줘", "메모찾아줘", "메모조회해줘"] where s.contains("원") && s.hasSuffix(suffix) {
            guard let dates = ExpenseDateQuestion.parse(String(s.dropLast(suffix.count)) + "알려줘",
                                                       now: now, calendar: calendar) else { return nil }
            return Self(query: .init(kind: .memos, from: dates.from, to: dates.to, relative: dates.relative), memoDates: dates)
        }
        if let m = s.wholeMatch(of: #/^최근([1-9][0-9]?)일([가-힣]{1,8})기준으로(월말|다음달|내일|일주일|다음주|한달)(예상액알려줘|예상지출은|얼마나쓸까)$/#),
           let days = Int(m.1), days <= 90,
           let start = calendar.date(byAdding: .day, value: -days, to: now),
           let end = calendar.date(byAdding: .day, value: -1, to: now),
           m.2 == "커피" || MiniLedgerQuestion.categoryNames.contains(where: { $0.0 == m.2 }),
           var query = MiniLedgerQuestion.parse(String(m.2) + "합계")?.query,
           !query.income, query.categoryID != nil || query.keyword != nil {
            let horizon: Forecast.Horizon
            switch m.3 {
            case "내일": horizon = .tomorrow
            case "일주일", "다음주": horizon = .week
            case "한달": horizon = .month
            case "다음달": horizon = .nextMonth
            default: horizon = .monthEnd
            }
            query.relative = nil
            query.aggregation = .avg
            query.from = Engine.dayText(start, calendar)
            query.to = Engine.dayText(end, calendar)
            return Self(query: query, forecast: Forecast(horizon: horizon, days: days))
        }
        if let analysis = MiniSpendingAnalysis.parse(s, now: now, calendar: calendar) {
            return Self(query: analysis.query, analysis: analysis)
        }
        s = SpokenRecordQuestion.normalize(s)
        if var query = previous {
            var rest = s
            if let period = MiniActivityQuestion.Period(&rest, now: now, calendar: calendar), period.specified,
               rest.isEmpty || ["도", "도알려줘", "도보여줘", "알려줘", "어때", "보여줘"].contains(rest) {
                query.from = period.from
                query.to = period.to
                query.relative = period.relative
                return Self(query: query, activity: previousActivity, daily: previousDaily)
            }
            if previousDaily?.kind == .distance, previousDaily?.limit == nil, ["시간은", "이동시간은", "시간은얼마야"].contains(s) {
                query.metric = .minutes
                query.aggregation = .sum
                return Self(query: query, activity: .init(subject: .init("이동", category: "movement")))
            }
            if previousActivity?.subject.category == "movement", ["거리는", "이동거리는", "거리는얼마야"].contains(s),
               previousActivity?.window.restricted == false, previousActivity?.limit == nil {
                query.metric = .distance
                query.aggregation = .sum
                return Self(query: query, daily: .init(kind: .distance))
            }
            if query.kind == .ledger && ["커피만", "커피만보면", "식비만", "교통비만"].contains(s), !query.income {
                query.keyword = s.hasPrefix("커피") ? "커피" : nil
                query.categoryID = query.keyword == nil ? (s == "식비만" ? "food" : "transport") : nil
                query.amount = nil
                query.aggregation = .sum
                return Self(query: query)
            }
            if ["내역보기", "내역보여줘", "목록보여줘"].contains(s) {
                query.aggregation = .list
                return Self(query: query, activity: previousActivity, daily: previousDaily)
            }
        }
        if let daily = DailyRecordMetric.parse(s, now: now, calendar: calendar) { return daily }
        if let query = SpokenRecordQuestion.records(s, now: now, calendar: calendar) { return Self(query: query) }
        let punctuation = text.contains("?") || text.contains("？") ? "?" : ""
        if let ledger = MiniLedgerQuestion.parse(s + punctuation) {
            return Self(query: ledger.query, threshold: ledger.threshold, inclusive: ledger.inclusive, compareYesterday: ledger.compareYesterday)
        }
        if let lookup = MiniActivityQuestion.parse(s, prior: previousActivity, previous: previous, custom: custom,
                                                   now: now, calendar: calendar) { return lookup }
        guard let query = MiniRecordQuestion.parse(s, now: now, calendar: calendar) else { return nil }
        if query.kind == .activity {
            switch query.metric {
            case .steps: return Self(query: query, daily: .init(kind: .steps))
            case .distance: return Self(query: query, daily: .init(kind: .distance))
            case .driveDistance: return Self(query: query, daily: .init(kind: .carDistance))
            case .minutes: return Self(query: query, activity: .init(subject: .init("이동", category: "movement")))
            case .sleepMinutes: return Self(query: query, activity: .init(subject: .init("수면", category: "sleep")))
            default: break
            }
        }
        return Self(query: query)
    }

    @concurrent func search(_ sources: Engine.Sources, now: Date, calendar: Calendar) async -> (AssistantRecordResult, Double?) {
        if let daily { return (daily.search(query, sources: sources, now: now, calendar: calendar), nil) }
        if let activity { return (activity.search(query, sources: sources, now: now, calendar: calendar), nil) }
        if let memoDates {
            return await (Engine.expenseDates(memoDates, sources: sources, now: now, calendar: calendar, matchingMemos: true), nil)
        }
        let result = Engine.run(query, sources: sources, now: now, calendar: calendar)
        if forecast?.horizon == .monthEnd {
            var current = query
            current.from = nil
            current.to = Engine.dayText(now, calendar)
            current.aggregation = .sum
            if let start = calendar.dateInterval(of: .month, for: now)?.start {
                current.from = Engine.dayText(start, calendar)
                var recorded = sources
                recorded.ledger = sources.ledger.filter { $0.occurredAt <= now }
                return (result, Engine.run(current, sources: recorded, now: now, calendar: calendar).value ?? 0)
            }
        }
        guard compareYesterday else { return (result, nil) }
        var prior = query
        prior.relative = .yesterday
        return (result, Engine.run(prior, sources: sources, now: now, calendar: calendar).value)
    }

    func answer(_ result: AssistantRecordResult, yesterday: Double?, language: MapHomeLanguage, now: Date, calendar: Calendar) -> String {
        let range = Engine.range(query, now: now, calendar: calendar)
        var prefix = ""
        if let start = range.start, let end = range.end {
            let first = Engine.dayText(start, calendar)
            let last = Engine.dayText(end.addingTimeInterval(-1), calendar)
            prefix = (first == last ? first : first + " ~ " + last) + " · "
        }
        if let daily { return daily.answer(result, prefix: prefix, language: language) }
        if let activity { return activity.answer(result, prefix: prefix, language: language) }
        let sentence = Engine.sentence(result, query: query, language: language, calendar: calendar, now: now)
        if let forecast, let average = result.value, average.isFinite,
           let month = calendar.dateInterval(of: .month, for: now) {
            let count: Int
            switch forecast.horizon {
            case .tomorrow: count = 1
            case .week: count = 7
            case .month: count = 30
            case .nextMonth:
                guard let days = calendar.range(of: .day, in: .month, for: month.end) else { return prefix + sentence }
                count = days.count
            case .monthEnd:
                guard yesterday != nil else { return prefix + sentence }
                count = max(0, (calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: month.end).day ?? 1) - 1)
            }
            let base = yesterday ?? 0
            let estimate = base + average * Double(count)
            let formula = (yesterday == nil ? "" : "₩" + base.rounded().formatted() + " + ")
                + "₩" + average.formatted(.number.precision(.fractionLength(0...2))) + " × " + language.text("\(count)일", "\(count) days")
            return prefix + language.text("예상 지출", "Planned spend") + " · " + formula + " ≈ ₩" + estimate.rounded().formatted()
        }
        if let review {
            let action = review == .edit ? language.text("수정", "Edit") : language.text("삭제", "Delete")
            return action + " · " + language.text("확인 필요", "Needs review") + " · " + sentence
        }
        if result.note == "today_not_sealed" {
            return prefix + language.text("오늘 기록은 아직 확정되지 않았어요.", "Today's records aren't final yet.") + (result.isEmpty ? "" : " " + sentence)
        }
        if compareYesterday {
            guard let current = result.value, let yesterday else {
                return prefix + language.text("두 날짜 모두 지출 기록이 있어야 비교할 수 있어요.", "Both days need expense records for comparison.")
            }
            let difference = Int(abs(current - yesterday).rounded()).formatted()
            if current == yesterday { return prefix + sentence + " " + language.text("어제와 같아요.", "Same as yesterday.") }
            return prefix + sentence + " " + (current > yesterday
                ? language.text("어제보다 \(difference)원 더 썼어요.", "₩\(difference) more than yesterday.")
                : language.text("어제보다 \(difference)원 덜 썼어요.", "₩\(difference) less than yesterday."))
        }
        if let threshold, let value = result.value {
            let yes = inclusive ? value >= threshold : value > threshold
            return prefix + (yes ? language.text("네, ", "Yes, ") : language.text("아니요, ", "No, ")) + sentence
        }
        return prefix + sentence
    }
}

extension MiniChatLookup {
    /// 요약 테이블은 날짜 정수 양끝을 포함하고, 센서 시각은 다음 자정을 포함하지 않는다.
    func storedSources(_ store: TaptionStoreV2, now: Date, calendar: Calendar) async throws -> Engine.Sources {
        let range = Engine.range(query, now: now, calendar: calendar)
        let end = min(range.end ?? now, now)
        guard range.start.map({ $0 < end }) ?? true else { return .init() }
        func day(_ date: Date) -> Int { TaptionReadingRowCodec.dayNumber(for: date, calendar: calendar) }
        var result = Engine.Sources()
        if activity?.continuous != true, activity?.window.hours == nil,
           activity == nil || activity?.subject.category != nil {
            result.sealedDays = try await store.sealedDays(from: range.start.map(day), through: day(end.addingTimeInterval(-0.001)))
        }
        if daily?.kind == .steps {
            var start = range.start
            if start == nil { start = try await store.firstStepTimestamp(before: end) }
            if let start {
                result.stepMaxima = try await store.calendarStepMaxima(from: start, to: end, calendar: calendar)
            }
        }
        return result
    }
}
