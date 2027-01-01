import Foundation
import os
import TaptionAssistantKit
import TaptionLedgerCore
import TaptionPlanCore
import TaptionRouteEngine
import TaptionPlanStore

/// 기록 질문을 기기 안에서 푼다(RQY1123A01, 브리지 20261123-1822).
/// 기간 제한 없이 전체 기록을 보고(확정한 하루 요약·다녀온 곳·일정·캘린더·메모·가계부·여행), AI에는 숫자와 최대 10건만 넘긴다.
/// 하루 지표(시간·걸음·거리·수면)는 `sealed_days`(하루 하나의 집계 행)에서 바로 비교한다. 원본 센서 기록을 다시 훑지 않는다.
enum AssistantRecordQueryEngine {
    struct Sources: Sendable {
        var sealedDays: [TaptionSealedDay] = []
        var stepMaxima: [Date: Int] = [:]
        var actuals: [ActualRecord] = []
        var travel: [TravelSegment] = []
        var stays: [PlaceStay] = []
        var plans: [PlanRecord] = []
        var calendarEvents: [CalendarRecord] = []
        var memos: [ActionMemo] = []
        var ledger: [LedgerEntry] = []
        var trips: [TravelTrip] = []
        var ledgerTrips: [LedgerTrip] = []
        /// 방문 자리 칸(`StayRegionIndex.cellKey`) → 행정구역 이름(RGN1206A01). 앱에 든 경계 자료로 기기 안에서 찾는다.
        var regions: [String: String] = [:]
        /// 확정한 하루의 이동 경로가 지난 행정구역(RGN1208A01). 머문 곳 기록이 없거나 좌표가 빠진 날도 찾는다.
        var routeDays: [StayRegionIndex.RouteDay] = []
    }

    typealias Query = AssistantRecordQuery
    typealias Result = AssistantRecordResult

    // 기간 한정과 미래 계획은 명령 해석기에 남긴다. 표현식은 매 질문마다 컴파일하지 않는다.
    private static let visitPatterns: [NSRegularExpression] = {
        let subject = #"^(?:(?:나|내가|나는|저|제가|저는)\s+)?"#
        let place = #"([가-힣A-Za-z]{2,24}?)(?:에는|에|엔|으로|(?<!산책)로)?\s*"#
        let past = #"(?:갔다\s*왔|갔|다녀\s*왔|방문했|가\s*봤)(?:었)?"#
        let ending = #"(?:어|지|니|나요|냐|냐고|어요|죠|더라|더라고|는지\s*(?:알려|보여)\s*줘)?$"#
        let dateRequest = #"(?:갔던|갔다\s*온|다녀\s*온|방문한|방문했던)\s*(?:날짜|날)(?:이|은)?\s*(?:알려\s*줘|보여\s*줘|언제(?:야|지|였어)?)$"#
        return [
            subject + place + #"언제\s*"# + past + ending,
            subject + #"언제\s+"# + place + past + ending,
            subject + place + dateRequest
        ].compactMap { try? NSRegularExpression(pattern: $0) }
    }()

    static func visitKeyword(_ text: String) -> String? {
        let phrase = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "?!.？")))
        guard phrase.count <= 80, let match = visitPatterns.lazy.compactMap({
            $0.firstMatch(in: phrase, range: NSRange(phrase.startIndex..., in: phrase))
        }).first, let range = Range(match.range(at: 1), in: phrase) else { return nil }
        var word = String(phrase[range])
        for suffix in ["특별자치도", "특별자치시", "광역시", "특별시", "시"] where word.hasSuffix(suffix) && word.count >= suffix.count + 2 {
            word.removeLast(suffix.count)
            break
        }
        return ["거기", "여기", "어디", "그때", "우리", "내가", "나는", "지난달", "지난주", "어제", "오늘", "내일", "그날", "지난번", "저번", "이번주", "이번달"].contains(word) ? nil : word
    }

    static func minuteSearchCoverage(found: Result, routes: [StayRegionIndex.RouteDay], calendar: Calendar) -> Set<Date> {
        var covered = Set(routes.map { calendar.startOfDay(for: $0.dayStart) })
        for item in found.items where item.time != nil {
            if let date = VisitContext.date(item.date, calendar) { covered.insert(calendar.startOfDay(for: date)) }
        }
        return covered
    }

    static func missingVisitDays(around anchor: Date, found: Result, now: Date, calendar: Calendar,
                                 minuteHits: Set<Date> = []) -> [Date] {
        let known = Set(found.items.map(\.date))
        return (-2...2).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: anchor)),
                  day <= now, !minuteHits.contains(day), !known.contains(dayText(day, calendar)) else { return nil }
            return day
        }
    }

    static func visitCards(_ found: Result, anchor: Date, calendar: Calendar) -> Result {
        let selected = dayText(anchor, calendar)
        guard let center = found.items.firstIndex(where: { $0.date == selected }) else {
            return listing(found, found.items, Result.maxItems)
        }
        let period = visitPeriod(Set(found.items.map(\.date)), anchor: anchor, calendar: calendar)
        let close = found.items.indices.filter { period.contains(found.items[$0].date) }
            .sorted { (abs($0 - center), $0) < (abs($1 - center), $1) }
        let rest = found.items.filter { !period.contains($0.date) }
        return listing(found, close.map { found.items[$0] } + rest, Result.maxItems)
    }

    /// 후속 질문의 ‘그때’는 선택한 날이 포함된 연속 구간, 없으면 가장 최근 구간이다.
    static func visitPeriod(_ dates: Set<String>, anchor: Date, calendar: Calendar) -> Set<String> {
        let selected = dayText(anchor, calendar)
        guard let key = dates.contains(selected) ? selected : dates.max() else { return [] }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let center = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return [] }
        var period: Set<String> = [key]
        for step in [-1, 1] {
            var cursor = center
            while let next = calendar.date(byAdding: .day, value: step, to: cursor) {
                let day = dayText(next, calendar)
                guard dates.contains(day), period.insert(day).inserted else { break }
                cursor = next
            }
        }
        return period
    }

    struct VisitContext: Codable, Equatable, Sendable {
        var keyword: String
        var periods: [[String]]
        var index: Int {
            didSet { focus = nil }
        }
        private struct Focus: Codable, Equatable, Sendable {
            let day: String
            let selection: String
        }
        private var focus: Focus?

        func periodReply(to text: String) -> String? {
            guard ["그때가언제였지", "그때가언제야", "그때언제였어", "그때가언제였어", "그때가언제였나요"]
                .contains(LocalQuestion.compact(text)),
                  periods.indices.contains(index),
                  let start = periods[index].last, let end = periods[index].first else { return nil }
            return keyword + " · " + (start == end ? start : start + " ~ " + end)
        }

        func singleDay(selected: Date, calendar: Calendar) -> String? {
            let selection = dayText(selected, calendar)
            let days = dates
            if let focus, focus.selection == selection, days.contains(focus.day) { return focus.day }
            return days.count == 1 ? days.first : (days.contains(selection) ? selection : nil)
        }

        mutating func remember(_ request: VisitFollowUp, selected: Date, calendar: Calendar) {
            guard case .related(nil, _) = request.question else { return }
            guard let scope = request.dates else { focus = nil; return }
            guard scope.count == 1, let day = scope.first, dates.contains(day) else { return }
            focus = Focus(day: day, selection: dayText(selected, calendar))
        }

        var dates: Set<String> { periods.indices.contains(index) ? Set(periods[index]) : [] }

        init(keyword: String, dates: Set<String>, anchor: Date, calendar: Calendar) {
            self.keyword = keyword
            periods = []
            index = 0
            var previous: String?
            for key in dates.sorted(by: >) {
                guard let date = Self.date(key, calendar) else { continue }
                if previous != key { periods.append([]) }
                periods[periods.count - 1].append(key)
                if key == dayText(anchor, calendar) { index = periods.count - 1 }
                previous = calendar.date(byAdding: .day, value: -1, to: date).map { dayText($0, calendar) }
            }
        }

        static func date(_ key: String, _ calendar: Calendar) -> Date? {
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
    }

    struct VisitFollowUp {
        let question: LocalQuestion?
        let dates: Set<String>?
        let duringStay: Bool

        init(_ text: String, context: VisitContext?, selected: Date, calendar: Calendar) {
            let compact = LocalQuestion.compact(text)
            var query = compact
            var scope: Set<String>?
            if let context {
                if let m = compact.prefixMatch(of: #/^(?:([0-9]{1,2})월)?([0-9]{1,2})일(?:에는|엔|에|은|날)?/#) {
                    let month = m.1.flatMap { Int($0) }
                    let day = Int(m.2)
                    let matches = context.dates.filter { key in
                        guard let date = VisitContext.date(key, calendar) else { return false }
                        return calendar.component(.day, from: date) == day &&
                            (month == nil || calendar.component(.month, from: date) == month)
                    }
                    scope = matches.count == 1 ? matches : []
                    query = "그날" + compact[m.range.upperBound...]
                } else if compact.hasPrefix("그날") {
                    scope = context.singleDay(selected: selected, calendar: calendar).map { Set([$0]) } ?? []
                }
            }
            question = LocalQuestion.parse(query)
            dates = scope
            if case .related(let place, _) = question {
                duringStay = place != nil || compact.hasPrefix("거기서")
            } else { duringStay = false }
        }
    }

    enum LocalQuestion: Equatable, Sendable {
        case minimum(Double)
        case expenseDates(ExpenseDateQuestion)
        case related(place: String?, kind: Related)
        enum Related: Sendable { case coffee, spending, memo, food }

        static func compact(_ text: String) -> String {
            let value = text.filter { !$0.isWhitespace }.trimmingCharacters(in: CharacterSet(charactersIn: "?!.？"))
            return value.hasPrefix("거기에서") ? "거기서" + value.dropFirst(4) : value
        }

        static func parse(_ text: String) -> Self? {
            let t = compact(text).replacingOccurrences(of: "어디에서", with: "어디서")
            if let request = ExpenseDateQuestion.parse(text) {
                if request.target == .day, request.comparison == .atLeast, request.relative == nil,
                   request.from == nil, request.categoryID == nil {
                    return .minimum(request.amount)
                }
                return .expenseDates(request)
            }
            if t.wholeMatch(of: #/^(그때|그날|거기서)(?:에는|엔|에|은|는)?(?:뭐|아침|점심|저녁)(?:어디서)?먹었(?:지|어|나요)$/#) != nil { return .related(place: nil, kind: .food) }
            guard let m = t.wholeMatch(of: #/^(그때|그날|거기서|[가-힣A-Za-z]{2,16}에서)(?:에는|엔|에|은|는)?(?:어디서|작성한|총)?(커피|카페|메모|지출|결제|얼마|쓴돈)(?:를|는|한|내역|가게|어디서|어디|얼마|했어|했지|샀지|샀어|먹었지|마셨지|마신곳|썼어|썼지|보여줘|알려줘|찾아줘|있어|뭐였지|야)*$/#) else { return nil }
            let place = m.1.hasSuffix("에서") ? String(m.1.dropLast(2)) : nil
            return .related(place: place, kind: m.2 == "메모" ? .memo : ["커피","카페"].contains(String(m.2)) ? .coffee : .spending)
        }
    }

    private static func duringStays<Row>(_ rows: [Row], matching keyword: String?, sources: Sources,
                                         time: (Row) -> Date) -> [Row] {
        guard let stayKeyword = keyword, !rows.isEmpty else { return rows }
        let entries = rows.sorted { time($0) < time($1) }
        let first = time(entries[0])
        let last = time(entries[entries.count - 1])
        let candidates = sources.stays.filter { $0.span.start <= last && $0.span.end > first }
        let keys = MapHomeRecordSearch.tokens(stayKeyword)
        let regions = StayRegionIndex.regions(for: candidates)
        let stays = candidates.filter { stay in
            let region = stay.point.flatMap { regions[StayRegionIndex.cellKey($0)] }
            return MapHomeRecordSearch.matches(keys, [stay.displayName, stay.buildingName]) ||
                region.flatMap { StayRegionIndex.label(keys, in: $0) } != nil
        }.sorted { $0.span.start < $1.span.start }
        var next = 0
        var end = Date.distantPast
        return entries.filter { entry in
            let instant = time(entry)
            while next < stays.count, stays[next].span.start <= instant {
                end = max(end, stays[next].span.end)
                next += 1
            }
            return instant < end
        }
    }

    @concurrent static func localResult(_ question: LocalQuestion, dates: Set<String>, sources: Sources,
                                         now: Date, calendar: Calendar, stayKeyword: String? = nil) async -> Result {
        var data = sources
        switch question {
        case .minimum(let minimum):
            return await expenseDates(.init(amount: minimum, target: .day, comparison: .atLeast),
                                      sources: sources, now: now, calendar: calendar)
        case .expenseDates(let request):
            return await expenseDates(request, sources: sources, now: now, calendar: calendar)
        case .related(_, let kind):
            if kind == .memo {
                let memos = data.memos.filter { $0.occurredAt <= now && dates.contains(dayText($0.occurredAt, calendar)) }
                data.memos = duringStays(memos, matching: stayKeyword, sources: sources) { $0.occurredAt }
                return run(.init(kind: .memos), sources: data, now: now, calendar: calendar)
            }
            data.ledger = data.ledger.filter { entry in
                guard entry.occurredAt <= now, kind != .food || entry.category == .food,
                      dates.contains(dayText(entry.occurredAt, calendar)) else { return false }
                return kind != .coffee || entry.category == .cafe ||
                    ["커피", "카페", "coffee"].contains { entry.title.lowercased().contains($0) }
            }
            data.ledger = duringStays(data.ledger, matching: stayKeyword, sources: sources) { $0.occurredAt }
            return run(.init(kind: .ledger, aggregation: kind == .spending ? .sum : .list), sources: sources,
                       now: now, calendar: calendar, ledgerCandidates: data.ledger)
        }
    }

    /// 금액 조건에 맞는 결제일을 찾는다. 결제는 개별 원화 금액, 하루는 내 몫의 합계를 비교한다.
    @concurrent static func expenseDates(_ request: ExpenseDateQuestion, sources: Sources, now: Date,
                                         calendar: Calendar, matchingMemos: Bool = false) async -> Result {
        func notes(_ dates: Set<String>) -> Result {
            var data = Sources()
            data.memos = sources.memos.filter { $0.occurredAt <= now && dates.contains(dayText($0.occurredAt, calendar)) }
            return run(.init(kind: .memos), sources: data, now: now, calendar: calendar)
        }
        let span = range(Query(kind: .ledger, from: request.from, to: request.to, relative: request.relative), now: now, calendar: calendar)
        let entries = sources.ledger.filter { entry in
            entry.canceledAt == nil && entry.transfer == nil &&
                entry.occurredAt <= now && contains(span, entry.occurredAt) &&
                (request.categoryID == nil || request.categoryID == entry.category.rawValue)
        }
        let shares = request.target == .day && entries.contains(where: { $0.tripID != nil })
            ? personalShares(sources.ledgerTrips, sources.ledger) : [:]
        func matches(_ value: Double) -> Bool {
            guard value.isFinite else { return false }
            let value = value.rounded()
            switch request.comparison {
            case .equal: return value == request.amount
            case .atLeast: return value >= request.amount
            case .atMost: return value <= request.amount
            case .over: return value > request.amount
            case .under: return value < request.amount
            }
        }
        switch request.target {
        case .payment:
            var latest: [String: LedgerEntry] = [:]
            for entry in entries where entry.kind == .expense {
                guard let amount = krw(entry), matches(amount) else { continue }
                let day = dayText(entry.occurredAt, calendar)
                if let prior = latest[day], prior.occurredAt >= entry.occurredAt { continue }
                latest[day] = entry
            }
            if matchingMemos { return notes(Set(latest.keys)) }
            let found = latest.keys.sorted(by: >).prefix(Result.maxItems).compactMap { day -> Result.Item? in
                guard let entry = latest[day] else { return nil }
                return Result.Item(date: day, time: timeText(entry.occurredAt, calendar),
                                   title: entry.title, place: entry.place, amountKRW: krw(entry))
            }
            return Result(kind: .ledger, aggregation: .list, total: latest.count, unit: "KRW", items: found)
        case .day:
            var totals: [String: Double] = [:]
            for entry in entries {
                guard let amount = personalAmount(entry, kind: .expense, shares: shares) else { continue }
                let day = dayText(entry.occurredAt, calendar)
                totals[day, default: 0] += amount
            }
            let found = totals.filter { $0.value > 0 && matches($0.value) }.map {
                Result.Item(date: $0.key, title: "하루 지출", amountKRW: max(0, $0.value))
            }.sorted { $0.date > $1.date }
            if matchingMemos { return notes(Set(found.map(\.date))) }
            return listing(Result(kind: .ledger, aggregation: .list, total: found.count, unit: "KRW"), found, Result.maxItems)
        }
    }

    // MARK: 기간

    /// [시작, 끝) 범위. nil이면 그쪽 끝이 열려 있다(전체 기간).
    static func range(_ query: Query, now: Date, calendar: Calendar) -> (start: Date?, end: Date?) {
        let parse = { (text: String?) -> Date? in
            guard let text else { return nil }
            let parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }
        if query.from != nil || query.to != nil {
            let start = parse(query.from)
            let end = parse(query.to).flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }
            return (start, end)
        }
        let today = calendar.startOfDay(for: now)
        let day = { (offset: Int) in calendar.date(byAdding: .day, value: offset, to: today)! }
        switch query.relative {
        case .today: return (today, day(1))
        case .yesterday: return (day(-1), today)
        case .thisWeek:
            let week = calendar.dateInterval(of: .weekOfYear, for: now)
            return (week?.start, week?.end)
        case .lastWeek:
            let week = calendar.dateInterval(of: .weekOfYear, for: day(-7))
            return (week?.start, week?.end)
        case .thisMonth:
            let month = calendar.dateInterval(of: .month, for: now)
            return (month?.start, month?.end)
        case .lastMonth:
            let start = calendar.dateInterval(of: .month, for: now)?.start
            let month = start.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }.flatMap { calendar.dateInterval(of: .month, for: $0) }
            return (month?.start, month?.end)
        case .thisYear:
            let year = calendar.dateInterval(of: .year, for: now)
            return (year?.start, year?.end)
        case .last7d: return (day(-6), day(1))
        case .last30d: return (day(-29), day(1))
        case .next7d: return (today, day(8))
        case .next30d: return (today, day(31))
        case .all, nil: return (nil, nil)
        }
    }

    private static func contains(_ range: (start: Date?, end: Date?), _ date: Date) -> Bool {
        (range.start.map { date >= $0 } ?? true) && (range.end.map { date < $0 } ?? true)
    }

    static func dayText(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func timeText(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    // MARK: 찾기

    /// `limit`은 결과 줄 수. AI에 싣는 것은 늘 `Result.maxItems`(10)이고, 더 큰 값은 서버 의미 검색의 후보 고르기(VYG1124A01)만 쓴다.
    static func run(_ query: Query, sources: Sources, now: Date, calendar: Calendar, limit: Int = Result.maxItems,
                    ledgerCandidates: [LedgerEntry]? = nil) -> Result {
        let span = range(query, now: now, calendar: calendar)
        let keys = MapHomeRecordSearch.tokens(query.keyword ?? "")
        var result: Result
        switch query.kind {
        case .activity:
            result = isDayMetric(query)
                ? dayMetric(query, span: span, sources: sources, now: now, calendar: calendar)
                : visits(query, keys: keys, span: span, sources: sources, now: now, calendar: calendar, limit: limit)
        case .ledger: result = ledger(query, candidates: ledgerCandidates ?? sources.ledger, keys: keys, span: span, sources: sources, now: now, calendar: calendar, limit: limit)
        case .memos: result = memos(query, keys: keys, span: span, sources: sources, calendar: calendar, limit: limit)
        case .schedule: result = schedule(query, keys: keys, span: span, sources: sources, now: now, calendar: calendar, limit: limit)
        case .trips: result = trips(query, keys: keys, span: span, sources: sources, now: now, calendar: calendar, limit: limit)
        case .weather: result = weather(query, keys: keys, span: span, sources: sources, calendar: calendar, limit: limit)
        }
        if result.from == nil, let start = span.start { result.from = dayText(start, calendar) }
        if result.to == nil, let end = span.end { result.to = dayText(end.addingTimeInterval(-1), calendar) }
        return result
    }

    /// 조건 없이 낱말만 왔을 때(옛 서버): 다녀온 곳 → 일정 → 가계부 → 메모 순으로 처음 찾은 것.
    static func keyword(_ text: String, sources: Sources, now: Date, calendar: Calendar, limit: Int = Result.maxItems) -> (query: Query, result: Result) {
        let kinds: [Query.Kind] = [.activity, .schedule, .ledger, .memos]
        var first: (Query, Result)?
        for kind in kinds {
            let query = Query(kind: kind, keyword: text)
            let result = run(query, sources: sources, now: now, calendar: calendar, limit: limit)
            if first == nil { first = (query, result) }
            if !result.isEmpty { return (query, result) }
        }
        return first!
    }

    /// 낱말 없이 하루 지표(시간·걸음·거리·수면)를 묻는 질문. 날마다 한 값이라 의미 순서를 매기지 않는다.
    static func isDayMetric(_ query: Query) -> Bool {
        query.kind == .activity && query.metric != nil && MapHomeRecordSearch.tokens(query.keyword ?? "").isEmpty
    }

    /// `Result`는 10건으로 줄여 만들어지므로, 후보를 더 받을 때는 줄 목록을 다시 채운다.
    private static func listing(_ result: Result, _ items: [Result.Item], _ limit: Int) -> Result {
        var result = result
        result.items = Array(items.prefix(limit))
        return result
    }

    /// 다녀온 곳: 같은 날은 한 줄(그날 처음 간 시각), 최근 날부터. 이름이 맞는 일정 장소도 함께 본다.
    /// 장소 이름에 없으면 그 자리의 행정구역(시·도, 시·군, 구, 동)으로도 찾는다(RGN1206A01). 「천안」 → 천안시에 머문 날.
    private static func visits(_ query: Query, keys: [String], span: (start: Date?, end: Date?), sources: Sources, now: Date, calendar: Calendar, limit: Int) -> Result {
        var byDay: [String: (date: Date, title: String, place: String?, timed: Bool)] = [:]
        func add(_ date: Date, _ title: String, _ place: String? = nil) {
            let day = dayText(date, calendar)
            if let found = byDay[day], found.date <= date { return }
            byDay[day] = (date, title, place, true)
        }
        // 칸마다 한 번만: 그 칸의 행정구역 이름과, 검색어가 닿은 부분(없으면 nil).
        struct VisitName: Hashable { let name: String; let building: String? }
        var names: [VisitName: Bool] = [:]
        func nameMatches(_ stay: PlaceStay) -> Bool {
            let name = VisitName(name: stay.displayName, building: stay.buildingName)
            if let found = names[name] { return found }
            let found = MapHomeRecordSearch.matches(keys, [name.name, name.building])
            names[name] = found
            return found
        }
        var cells: [String: (region: String, label: String)?] = [:]
        func region(_ stay: PlaceStay) -> (region: String, label: String)? {
            guard !sources.regions.isEmpty, let point = stay.point else { return nil }
            let cell = StayRegionIndex.cellKey(point)
            if let known = cells[cell] { return known }
            let found: (String, String)? = sources.regions[cell].flatMap { text in
                if keys.count == 1 && !MapHomeRecordSearch.matches(keys, [text]) { return nil }
                return StayRegionIndex.label(keys, in: text).map { (text, $0) }
            }
            cells.updateValue(found, forKey: cell)
            return found
        }
        for stay in sources.stays {
            let start = max(stay.span.start, span.start ?? stay.span.start)
            guard start <= now, start < stay.span.end || start == stay.span.start, contains(span, start) else { continue }
            let title: String
            let place: String?
            let visitTitle = MapHomeRecordSearch.visitTitle(stay)
            if !visitTitle.isEmpty, nameMatches(stay) {
                title = visitTitle
                place = nil
            } else if let hit = region(stay), MapHomeRecordSearch.matches(keys, [stay.displayName, stay.buildingName, hit.region]) {
                title = visitTitle.isEmpty ? hit.label : visitTitle
                place = hit.label
            } else { continue }
            add(start, title, place)
            // 체류 종료 시각은 구간에 포함하지 않는다.
            var cursor = calendar.startOfDay(for: start)
            while let next = calendar.date(byAdding: .day, value: 1, to: cursor),
                  next < stay.span.end, next <= now, contains(span, next) {
                add(next, title, place)
                cursor = next
            }
        }
        for plan in sources.plans where plan.status != .skipped && plan.span.start <= now && contains(span, plan.span.start)
            && MapHomeRecordSearch.matches(keys, [plan.place?.name]) {
            add(plan.span.start, plan.place?.name ?? plan.title)
        }
        // 머문 곳으로 못 찾은 날은 그날 이동 경로가 그 지역을 지났는지 본다(시각은 모른다). 지나가기만 한 날도 들어간다.
        var routeOnly = false
        var labels: [String: String] = [:]
        var misses = Set<String>()
        func routeLabel(_ regions: [String]) -> String? {
            for region in regions where !misses.contains(region) {
                if let label = labels[region] { return label }
                if MapHomeRecordSearch.matches(keys, [region]), let label = StayRegionIndex.label(keys, in: region) {
                    labels[region] = label
                    return label
                }
                misses.insert(region)
            }
            return nil
        }
        for route in sources.routeDays where contains(span, route.dayStart) {
            guard let label = routeLabel(route.regions) else { continue }
            let day = dayText(route.dayStart, calendar)
            guard byDay[day] == nil else { continue }
            byDay[day] = (route.dayStart, label, label, false)
            routeOnly = true
        }
        let days = byDay.sorted { $0.value.date > $1.value.date }
        let items = days.map { Result.Item(date: $0.key, time: $0.value.timed ? timeText($0.value.date, calendar) : nil, title: $0.value.title, place: $0.value.place) }
        let aggregation: Query.Aggregation = query.aggregation == .count ? .count : .list
        return listing(Result(kind: .activity, aggregation: aggregation, from: days.last?.key, to: days.first?.key, total: days.count,
                              value: aggregation == .count ? Double(days.count) : nil, unit: aggregation == .count ? "days" : nil, items: items,
                              note: routeOnly ? "includes_route_only_days" : nil), items, limit)
    }

    /// 하루 지표(대분류 시간·걸음·거리·운전 거리·수면): 확정한 하루 요약에서 날마다 한 값.
    private static func dayMetric(_ query: Query, span: (start: Date?, end: Date?), sources: Sources, now: Date, calendar: Calendar) -> Result {
        let metric = query.metric ?? .minutes
        let unit: String
        let value: (TaptionSealedDay) -> Double
        switch metric {
        case .steps: unit = "steps"; value = { Double($0.stepCount) }
        case .distance: unit = "meters"; value = { $0.calendarDistanceMeters }
        case .driveDistance: unit = "meters"; value = { $0.metrics[MapHomeCalendarTimeKind.carDistance.rawValue] ?? 0 }
        case .sleepMinutes: unit = "minutes"; value = { Double($0.categorySeconds["sleep"] ?? 0) / 60 }
        case .minutes, .amount, .count:
            unit = "minutes"
            let id = query.categoryID ?? "movement"
            value = { Double($0.categorySeconds[id] ?? 0) / 60 }
        }
        // 0은 기록이 없던 날로 본다(가장 적게 잔 날이 「기록 없는 날」이 되지 않게).
        let days = sources.sealedDays.filter { contains(span, $0.dayStart) }.map { ($0.dayStart, value($0)) }.filter { $0.1 > 0 }
        let today = calendar.startOfDay(for: now)
        let todayMissing = contains(span, today) && !sources.sealedDays.contains { calendar.isDate($0.dayStart, inSameDayAs: today) }
        let note = todayMissing ? "today_not_sealed" : nil
        let row = { (day: (Date, Double)) in Result.Item(date: dayText(day.0, calendar), title: metric.rawValue, value: day.1) }
        let first = days.map(\.0).min().map { dayText($0, calendar) }, last = days.map(\.0).max().map { dayText($0, calendar) }
        switch query.aggregation {
        case .max, .min:
            let pick = query.aggregation == .max ? days.max { $0.1 < $1.1 } : days.min { $0.1 < $1.1 }
            return Result(kind: .activity, aggregation: query.aggregation, from: first, to: last, total: days.count, value: pick?.1, unit: unit,
                          items: pick.map { [row($0)] } ?? [], note: note)
        case .sum:
            return Result(kind: .activity, aggregation: .sum, from: first, to: last, total: days.count, value: days.isEmpty ? nil : days.reduce(0) { $0 + $1.1 },
                          unit: unit, note: note)
        case .avg:
            return Result(kind: .activity, aggregation: .avg, from: first, to: last, total: days.count,
                          value: days.isEmpty ? nil : days.reduce(0) { $0 + $1.1 } / Double(days.count), unit: unit, note: note)
        case .count:
            return Result(kind: .activity, aggregation: .count, from: first, to: last, total: days.count, value: Double(days.count), unit: "days", note: note)
        case .list, .dday:
            let recent = days.sorted { $0.0 > $1.0 }
            return Result(kind: .activity, aggregation: .list, from: first, to: last, total: recent.count, unit: unit, items: recent.map(row), note: note)
        }
    }

    /// 확정한 하루 한 행과 그날 가계부로 만든 요약(어제 요약, 브리지 20261123-1810). 수면은 대분류 `sleep` 시간.
    // 여행 환불은 다른 날의 원거래와 연결될 수 있어 기간으로 거르기 전에 나눈다.
    private static func personalShares(_ trips: [LedgerTrip], _ entries: [LedgerEntry]) -> [UUID: Double] {
        trips.isEmpty ? [:] : LedgerTripRollups.shares(trips: trips, entries: entries)
    }

    private static func personalAmount(_ entry: LedgerEntry, kind: LedgerEntry.Kind, shares: [UUID: Double]) -> Double? {
        guard entry.canceledAt == nil, entry.transfer == nil else { return nil }
        if let share = shares[entry.id] {
            return kind == .expense && share != 0 ? share : nil
        }
        return entry.kind == kind ? krw(entry) : nil
    }

    static func summary(_ sealed: TaptionSealedDay?, titles: [String: String], ledger: [LedgerEntry],
                        ledgerTrips: [LedgerTrip] = [], calendar: Calendar) -> AssistantDaySummary? {
        guard let sealed, let interval = calendar.dateInterval(of: .day, for: sealed.dayStart) else { return nil }
        let entries = ledger.filter { $0.occurredAt >= interval.start && $0.occurredAt < interval.end }
        let shares = entries.contains { $0.tripID != nil } ? personalShares(ledgerTrips, ledger) : [:]
        let sum = { (kind: LedgerEntry.Kind) -> Int? in
            let rows = entries.compactMap { personalAmount($0, kind: kind, shares: shares) }
            return rows.isEmpty ? nil : Int(max(0, rows.reduce(0, +)).rounded())
        }
        let sleep = (sealed.categorySeconds["sleep"] ?? 0) / 60
        let categories = sealed.categorySeconds.filter { $0.value >= 60 && $0.key != "sleep" }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { AssistantDaySummary.Category(id: $0.key, title: titles[$0.key] ?? $0.key, minutes: $0.value / 60) }
        let summary = AssistantDaySummary(steps: sealed.stepCount > 0 ? sealed.stepCount : nil, incomeKRW: sum(.income), expenseKRW: sum(.expense),
                                          sleepMinutes: sleep > 0 ? sleep : nil, categories: categories)
        return summary.isEmpty ? nil : summary
    }

    static func krw(_ entry: LedgerEntry) -> Double? {
        entry.amountKRW ?? (entry.currency == "KRW" ? entry.amount : nil)
    }

    /// 지출 합계와 같은 조건으로, 잘리지 않은 순지출 구성 요소를 반환한다.
    /// 날짜는 하루로 자르지 않고 거래의 실제 시각을 보존하며 여행 환불은 음수다.
    static func spendingDays(_ query: Query, sources: Sources, now: Date, calendar: Calendar) -> [(date: Date, amount: Double, title: String)] {
        let span = range(query, now: now, calendar: calendar)
        let keys = MapHomeRecordSearch.tokens(query.keyword ?? "")
        let shares = sources.ledger.contains { $0.tripID != nil }
            ? personalShares(sources.ledgerTrips, sources.ledger) : [:]
        return sources.ledger.compactMap { entry in
            guard entry.canceledAt == nil, entry.transfer == nil,
                  contains(span, entry.occurredAt), entry.occurredAt <= now,
                  let amount = personalAmount(entry, kind: query.income ? .income : .expense, shares: shares),
                  amount.isFinite,
                  (keys.isEmpty || MapHomeRecordSearch.matches(keys, [entry.title, entry.place, entry.note])),
                  (query.categoryID.map { $0 == entry.category.rawValue } ?? true),
                  (query.amount.map { value in krw(entry).map { abs($0 - value) < 0.5 } ?? (abs(entry.amount - value) < 0.005) } ?? true)
            else { return nil }
            return (date: entry.occurredAt, amount: amount, title: entry.title)
        }.sorted { $0.date > $1.date }
    }

    private static func ledger(_ query: Query, candidates: [LedgerEntry], keys: [String], span: (start: Date?, end: Date?), sources: Sources, now: Date, calendar: Calendar, limit: Int) -> Result {
        let kind: LedgerEntry.Kind = query.income ? .income : .expense
        // 개별 결제 조회는 영수증 원액을, 금액 집계는 가계부에 잡힌 내 몫을 쓴다.
        let aggregate = [.sum, .avg, .max, .min].contains(query.aggregation)
        // 다른 날 결제한 원거래의 분담 비율로 환불액을 나눈다.
        let shares = aggregate && candidates.contains { $0.tripID != nil }
            ? personalShares(sources.ledgerTrips, sources.ledger) : [:]
        func amountKRW(_ entry: LedgerEntry) -> Double? {
            aggregate ? personalAmount(entry, kind: kind, shares: shares) : krw(entry)
        }
        let found = candidates.filter { entry in
            guard entry.canceledAt == nil, entry.transfer == nil, contains(span, entry.occurredAt) else { return false }
            if aggregate {
                guard amountKRW(entry) != nil else { return false }
            } else if entry.kind != kind { return false }
            return (keys.isEmpty || MapHomeRecordSearch.matches(keys, [entry.title, entry.place, entry.note]))
                && (query.categoryID.map { $0 == entry.category.rawValue } ?? true)
                && (query.amount.map { amount in krw(entry).map { abs($0 - amount) < 0.5 } ?? (abs(entry.amount - amount) < 0.005) } ?? true)
        }.sorted { $0.occurredAt > $1.occurredAt }
        let rawTotal = found.compactMap(amountKRW).reduce(0, +)
        let total = aggregate ? max(0, rawTotal) : rawTotal
        let first = found.last.map { dayText($0.occurredAt, calendar) }, last = found.first.map { dayText($0.occurredAt, calendar) }
        let row = { (entry: LedgerEntry) in
            Result.Item(date: dayText(entry.occurredAt, calendar), time: timeText(entry.occurredAt, calendar), title: entry.title, place: entry.place, amountKRW: amountKRW(entry))
        }
        switch query.aggregation {
        case .sum:
            let items = found.map(row)
            return listing(Result(kind: .ledger, aggregation: .sum, from: first, to: last, total: found.count, value: found.isEmpty ? nil : total, unit: "KRW", items: items), items, limit)
        case .count:
            return Result(kind: .ledger, aggregation: .count, from: first, to: last, total: found.count, value: Double(found.count), unit: "count")
        case .max, .min:
            // 가장 많이·적게 쓴 날: 날마다 합한 뒤 비교.
            var byDay: [String: Double] = [:]
            for entry in found { byDay[dayText(entry.occurredAt, calendar), default: 0] += amountKRW(entry) ?? 0 }
            byDay = byDay.mapValues { max(0, $0) }
            let pick = query.aggregation == .max ? byDay.max { $0.value < $1.value } : byDay.min { $0.value < $1.value }
            return Result(kind: .ledger, aggregation: query.aggregation, from: first, to: last, total: byDay.count, value: pick?.value, unit: "KRW",
                          items: pick.map { day in [Result.Item(date: day.key, title: "day_total", amountKRW: day.value)] } ?? [])
        case .avg:
            // 하루 평균: 기간 첫날부터 (기간 끝과 오늘 중 이른 날)까지의 날 수로 나눈다.
            guard let earliest = span.start ?? found.last?.occurredAt else {
                return Result(kind: .ledger, aggregation: .avg, total: 0, unit: "KRW")
            }
            let endDay = min(span.end ?? calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!,
                             calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!)
            let dayCount = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: earliest), to: endDay).day ?? 1)
            return Result(kind: .ledger, aggregation: .avg, from: dayText(earliest, calendar), to: last, total: found.count,
                          value: found.isEmpty ? nil : total / Double(dayCount), unit: "KRW")
        case .list, .dday:
            let items = found.map(row)
            return listing(Result(kind: .ledger, aggregation: .list, from: first, to: last, total: found.count, value: found.isEmpty ? nil : total, unit: "KRW", items: items), items, limit)
        }
    }

    /// 메모: 본문 전체에서 찾고, 보내는 것은 찾은 말 둘레 80자만.
    private static func memos(_ query: Query, keys: [String], span: (start: Date?, end: Date?), sources: Sources, calendar: Calendar, limit: Int) -> Result {
        let found = sources.memos.filter { contains(span, $0.occurredAt) && (keys.isEmpty || MapHomeRecordSearch.matches(keys, [$0.text])) }
            .sorted { $0.occurredAt > $1.occurredAt }
        let items = found.map { Result.Item(date: dayText($0.occurredAt, calendar), time: timeText($0.occurredAt, calendar), title: snippet($0.text, around: keys.first)) }
        return listing(Result(kind: .memos, aggregation: query.aggregation == .count ? .count : .list, total: found.count,
                              value: query.aggregation == .count ? Double(found.count) : nil, items: items), items, limit)
    }

    static func snippet(_ text: String, around key: String?, length: Int = 80) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard flat.count > length, let key, let hit = flat.lowercased().range(of: key) else { return String(flat.prefix(length)) }
        let offset = flat.lowercased().distance(from: flat.lowercased().startIndex, to: hit.lowerBound)
        let start = max(0, min(offset - length / 3, flat.count - length))
        let from = flat.index(flat.startIndex, offsetBy: start)
        return (start > 0 ? "…" : "") + String(flat[from...].prefix(length))
    }

    /// 일정: 앱 계획 + 읽어 온 캘린더(구글·애플). 앞으로의 범위면 이른 것부터, 아니면 최근 것부터.
    private static func schedule(_ query: Query, keys: [String], span: (start: Date?, end: Date?), sources: Sources, now: Date, calendar: Calendar, limit: Int) -> Result {
        var rows: [(date: Date, item: Result.Item)] = []
        for plan in sources.plans where plan.status != .skipped && contains(span, plan.span.start)
            && (keys.isEmpty || MapHomeRecordSearch.matches(keys, [plan.title, plan.place?.name])) {
            rows.append((plan.span.start, Result.Item(date: dayText(plan.span.start, calendar), time: timeText(plan.span.start, calendar), title: plan.title, place: plan.place?.name)))
        }
        for event in sources.calendarEvents where event.isCancelled != true && contains(span, event.span.start)
            && (keys.isEmpty || MapHomeRecordSearch.matches(keys, [event.title])) {
            // 같은 일정이 앱 계획으로도 들어와 있으면 한 번만.
            guard !rows.contains(where: { $0.item.title == event.title && abs($0.date.timeIntervalSince(event.span.start)) < 60 }) else { continue }
            rows.append((event.span.start, Result.Item(date: dayText(event.span.start, calendar), time: event.isAllDay ? nil : timeText(event.span.start, calendar),
                                                       title: event.title, place: event.calendarTitle.isEmpty ? nil : event.calendarTitle)))
        }
        let ahead = span.start.map { $0 >= calendar.startOfDay(for: now) } ?? false
        rows.sort { ahead ? $0.date < $1.date : $0.date > $1.date }
        return listing(Result(kind: .schedule, aggregation: query.aggregation == .count ? .count : .list, total: rows.count,
                              value: query.aggregation == .count ? Double(rows.count) : nil, items: rows.map(\.item)), rows.map(\.item), limit)
    }

    private static func trips(_ query: Query, keys: [String], span: (start: Date?, end: Date?), sources: Sources, now: Date, calendar: Calendar, limit: Int) -> Result {
        let parse = { (text: String) -> Date? in
            let parts = text.split(separator: "-").compactMap { Int($0) }
            return parts.count == 3 ? calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) : nil
        }
        var rows: [(start: Date, end: Date, title: String, place: String?)] = []
        for trip in sources.trips {
            guard let start = parse(trip.startDay) else { continue }
            rows.append((start, parse(trip.endDay) ?? start, trip.title, trip.regionName ?? trip.countryCode))
        }
        for trip in sources.ledgerTrips where !rows.contains(where: { $0.title == trip.name }) {
            rows.append((calendar.startOfDay(for: trip.start), calendar.startOfDay(for: trip.end), trip.name, nil))
        }
        rows = rows.filter { (keys.isEmpty || MapHomeRecordSearch.matches(keys, [$0.title, $0.place])) && contains(span, $0.start) }
        let today = calendar.startOfDay(for: now)
        let item = { (row: (start: Date, end: Date, title: String, place: String?)) in
            Result.Item(date: dayText(row.start, calendar), title: row.title, place: row.place,
                        value: Double(max(0, calendar.dateComponents([.day], from: row.start, to: row.end).day ?? 0) + 1))
        }
        if query.aggregation == .dday {
            guard let next = rows.filter({ $0.end >= today }).min(by: { $0.start < $1.start }) else {
                return Result(kind: .trips, aggregation: .dday, total: 0, unit: "days")
            }
            let left = calendar.dateComponents([.day], from: today, to: next.start).day ?? 0
            return Result(kind: .trips, aggregation: .dday, total: 1, value: Double(max(0, left)), unit: "days", items: [item(next)],
                          note: left < 0 ? "in_progress" : nil)
        }
        let sorted = rows.sorted { $0.start > $1.start }
        return listing(Result(kind: .trips, aggregation: .list, total: sorted.count, items: sorted.map(item)), sorted.map(item), limit)
    }

    /// 지난 날씨: 확정한 하루에 남긴 날씨 한 줄(하루 한 번 관측)에서 낱말로 찾는다.
    private static func weather(_ query: Query, keys: [String], span: (start: Date?, end: Date?), sources: Sources, calendar: Calendar, limit: Int) -> Result {
        let days = sources.sealedDays.filter { day in
            guard let weather = day.weather, contains(span, day.dayStart) else { return false }
            return keys.isEmpty || MapHomeRecordSearch.matches(keys, [weather.condition, weather.symbolName])
        }.sorted { $0.dayStart > $1.dayStart }
        let items = days.map { day in
            Result.Item(date: dayText(day.dayStart, calendar), title: day.weather?.condition ?? "", place: day.weather?.placeName, value: day.weather?.temperatureCelsius)
        }
        return listing(Result(kind: .weather, aggregation: .list, total: days.count, unit: "celsius", items: items, note: "one_reading_per_day"), items, limit)
    }

    // MARK: 기기 안 답(서버를 못 쓸 때·0건일 때)

    static func sentence(_ result: Result, query: Query, language: MapHomeLanguage, calendar: Calendar, now: Date = .now, summarizeVisit: Bool = false) -> String {
        let word = query.keyword.map { language.text("「\($0)」", "\"\($0)\"") }
        guard !result.isEmpty else {
            let particle = objectParticle(after: query.keyword ?? "")
            return word.map { language.text("기록에서 \($0)\(particle) 찾지 못했어요.", "Couldn't find \($0) in your records.") }
                ?? language.text("기록에서 찾지 못했어요.", "Couldn't find it in your records.")
        }
        let thisYear = calendar.component(.year, from: now)
        let day = { (text: String) -> String in
            let parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return text }
            // 올해가 아니면 해도 밝힌다(「언제 갔었지」의 답).
            guard parts[0] == thisYear else { return language.text("\(parts[0])년 \(parts[1])월 \(parts[2])일", "\(parts[1])/\(parts[2])/\(parts[0])") }
            return language.text("\(parts[1])월 \(parts[2])일", "\(parts[1])/\(parts[2])")
        }
        let amount = { (value: Double) in language.text("\(Int(value.rounded()).formatted())원", "₩\(Int(value.rounded()).formatted())") }
        let measure = { (value: Double, unit: String?) -> String in
            switch unit {
            case "minutes":
                let minutes = Int(value.rounded())
                return minutes >= 60 ? language.text("\(minutes / 60)시간 \(minutes % 60)분", "\(minutes / 60)h \(minutes % 60)m") : language.text("\(minutes)분", "\(minutes) min")
            case "steps": return language.text("\(Int(value.rounded()).formatted())걸음", "\(Int(value.rounded()).formatted()) steps")
            case "meters": return String(format: "%.1f km", value / 1000)
            case "KRW": return amount(value)
            case "days": return language.text("\(Int(value))일", "\(Int(value)) days")
            default: return Int(value.rounded()).formatted()
            }
        }
        switch result.aggregation {
        case .max, .min:
            guard let item = result.items.first, let value = result.value else { break }
            let most = result.aggregation == .max ? language.text("가장 많았던", "The highest") : language.text("가장 적었던", "The lowest")
            return language.text("\(most) 날은 \(day(item.date))이에요(\(measure(value, result.unit))).", "\(most) day was \(day(item.date)) (\(measure(value, result.unit))).")
        case .sum:
            guard let value = result.value else { break }
            let text = measure(value, result.unit)
            let ending = copula(after: text)
            return language.text("합계 \(text)\(ending)(\(result.total)건).", "Total \(text) (\(result.total) items).")
        case .avg:
            guard let value = result.value else { break }
            let text = measure(value, result.unit)
            let ending = copula(after: text)
            return language.text("평균 \(text)\(ending).", "Average \(text).")
        case .count:
            return language.text("\(result.total)건이에요.", "\(result.total) found.")
        case .dday:
            guard let item = result.items.first, let value = result.value else { break }
            return language.text("\(item.title)까지 \(Int(value))일 남았어요(\(day(item.date))).", "\(Int(value)) days to \(item.title) (\(day(item.date))).")
        case .list:
            break
        }
        if summarizeVisit, let word, result.kind == .activity, result.note == nil,
           result.total > 1, result.items.count == result.total {
            let dates = Set(result.items.map(\.date))
            if dates.count == result.total, let first = dates.min(), let last = dates.max(),
               let start = VisitContext.date(first, calendar),
               visitPeriod(dates, anchor: start, calendar: calendar) == dates {
                return language.text("\(day(first))부터 \(day(last))까지 \(result.total)일간 \(word) 방문 기록이 있어요.",
                                     "I found visits to \(word) on \(result.total) consecutive days, from \(day(first)) to \(day(last)).")
            }
        }
        let shown = result.items.prefix(3).map { item -> String in
            var parts = [day(item.date)]
            if let time = item.time { parts.append(time) }
            var line = parts.joined(separator: " ") + " " + item.title
            if result.note == "includes_route_only_days", item.time == nil {
                line += language.text(" (이동 경로)", " (route only)")
            }
            if result.kind == .ledger, let place = item.place, !place.isEmpty, place != item.title { line += " · " + place }
            if let won = item.amountKRW { line += " " + amount(won) }
            return line
        }
        let head = (word.map { language.text("\($0) 기록", "Records for \($0)") } ?? language.text("찾은 기록", "Found")) + language.text(" \(result.total)건", ": \(result.total)")
        return head + (shown.isEmpty ? "" : " — " + shown.joined(separator: ", ")) + language.text(".", ".")
    }

    /// 낱말 뒤 목적격 조사(을/를): 받침이 있으면 「을」. 숫자는 읽는 소리로, 그 밖(영문 등)은 「를」.
    static func objectParticle(after word: String) -> String {
        hasFinalConsonant(after: word) ? "을" : "를"
    }

    /// 낱말·단위 뒤 서술격 조사(이에요/예요): 받침이 있으면 「이에요」. 숫자는 읽는 소리로, 「km」 등 영문은 「예요」.
    static func copula(after text: String) -> String {
        hasFinalConsonant(after: text) ? "이에요" : "예요"
    }

    private static func hasFinalConsonant(after text: String) -> Bool {
        if text.trimmingCharacters(in: CharacterSet.alphanumerics.inverted).lowercased().hasSuffix("km") { return false }
        guard let last = text.unicodeScalars.last(where: { CharacterSet.alphanumerics.contains($0) }) else { return false }
        switch last.value {
        case 0xAC00...0xD7A3: return (last.value - 0xAC00) % 28 != 0
        case 0x30...0x39: return "013678".unicodeScalars.contains(last)
        default: return false
        }
    }
}

// MARK: - 지역 이름으로 찾기(RGN1206A01)

/// 다녀온 자리의 행정구역 이름(시·도, 시·군, 구, 동). 앱에 든 국내 경계 자료(`KoreaRegions`)로 기기 안에서만 찾는다.
/// 좌표는 어디로도 보내지 않는다(대표 결정 2026-12-08 「행정구역 자료를 앱에 넣기」). 국외는 아직 찾지 못한다.
enum StayRegionIndex {
    /// 지도 출처 화면에 싣는 경계 자료 출처. 화면은 엔진을 바로 부르지 않고 여기를 거친다(경계 검사).
    static let attribution = KoreaRegions.attribution
    private static let separator: Character = "|"
    /// 칸 → 이름. 한 번 찾은 칸은 앱이 켜져 있는 동안 다시 계산하지 않는다(국외는 빈 글).
    private static let cache = OSAllocatedUnfairLock(initialState: [String: String]())

    /// 약 200 m 칸. 같은 가게를 수만 번 다녀도 한 번만 찾는다.
    static func cellKey(_ point: GeoPoint) -> String {
        "\(Int((point.latitude * 500).rounded())),\(Int((point.longitude * 500).rounded()))"
    }

    /// 행정구역 이름 가운데 검색어가 닿은 부분만(「천안」 → 「천안시」). 없으면 nil.
    static func label(_ keys: [String], in region: String) -> String? {
        let parts = region.split(separator: separator).map(String.init).filter { part in
            let flat = part.lowercased().replacingOccurrences(of: " ", with: "")
            // 두 글자 도시명이 다른 도시의 긴 구 이름 끝에 겹칠 수 있다.
            return keys.contains { key in
                if key.count == 2, key.hasSuffix("구"), flat.count > 2, flat.hasSuffix(key) { return false }
                return flat.contains(key)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// 큰 곳부터 작은 곳 순서로, 같은 이름은 한 번만.
    static func regionText(_ parts: [String?]) -> String {
        var seen: [String] = []
        for part in parts {
            guard let part = part?.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: String(separator), with: " "), !part.isEmpty,
                  !seen.contains(part) else { continue }
            seen.append(part)
        }
        return seen.joined(separator: String(separator))
    }

    /// 흔히 부르는 이름도 함께 둔다: 「충청남도」 → 「충남」, 「불당1동」 → 「불당동」.
    static func regionText(_ place: KoreaRegions.Place) -> String {
        regionText([place.province, shortProvince(place.province), place.city, place.district, place.town, plainTown(place.town)])
    }

    static func shortProvince(_ name: String) -> String? {
        let letters = Array(name)
        guard letters.count == 4, name.hasSuffix("남도") || name.hasSuffix("북도") else { return nil }
        return String([letters[0], letters[2]])
    }

    /// 행정동 이름에서 번호를 뗀 이름(「역삼1동」·「신림제2동」 → 「역삼동」·「신림동」).
    static func plainTown(_ name: String) -> String? {
        let plain = name.replacingOccurrences(of: "제?[0-9]+([·.,][0-9]+)*(?=가?[동읍면리]$)", with: "", options: .regularExpression)
        return plain == name ? nil : plain
    }

    /// 다녀온 자리들의 칸 → 행정구역 이름. 국외 칸은 빠진다.
    static func regions(for stays: [PlaceStay], lookup: KoreaRegions? = .shared) -> [String: String] {
        guard let lookup else { return [:] }
        var points: [String: GeoPoint] = [:]
        for stay in stays {
            guard let point = stay.point else { continue }
            let cell = cellKey(point)
            if points[cell] == nil { points[cell] = point }
        }
        let known = cache.withLock { $0 }
        var result: [String: String] = [:], fresh: [String: String] = [:]
        for (cell, point) in points {
            var text = known[cell]
            if text == nil {
                text = lookup.place(latitude: point.latitude, longitude: point.longitude).map(regionText) ?? ""
                fresh[cell] = text
            }
            if let text, !text.isEmpty { result[cell] = text }
        }
        if !fresh.isEmpty {
            let added = fresh
            cache.withLock { $0.merge(added) { _, new in new } }
        }
        return result
    }

    // MARK: 하루 경로(RGN1208A01)

    /// 확정한 하루 하나의 이동 경로가 지난 행정구역들. 머문 곳 기록과 달리 모든 확정한 날에 있다.
    struct RouteDay: Equatable, Sendable {
        var dayStart: Date
        var regions: [String]
    }

    private struct RouteKey: Hashable { var dayStart: Date; var sealedAt: Date }
    private static let routeCache = OSAllocatedUnfairLock(initialState: (days: [RouteKey: [String]](), cells: [Int64: String]()))
    /// 경로 칸 크기(1e-7도 단위, 약 200 m).
    private static let routeCell: Int32 = 20_000

    /// 하루 경로(`TaptionSealedDay.polyline`)의 점을 약 200 m 칸으로 묶어 칸마다 한 번만 찾는다. 지역이 없는 날(국외·경로 없음)은 빠진다.
    static func routeDays(for days: [TaptionSealedDay], lookup: KoreaRegions? = .shared) -> [RouteDay] {
        guard let lookup else { return [] }
        let known = routeCache.withLock { $0 }
        var cells = known.cells, fresh: [RouteKey: [String]] = [:], result: [RouteDay] = []
        for day in days {
            if let indexed = day.routeRegionsV1 {
                if !indexed.isEmpty { result.append(RouteDay(dayStart: day.dayStart, regions: indexed)) }
                continue
            }
            let key = RouteKey(dayStart: day.dayStart, sealedAt: day.sealedAt)
            var regions = known.days[key]
            if regions == nil {
                var found: [String] = [], seen = Set<Int64>()
                var latitude: Int32 = 0, longitude: Int32 = 0, last = Int64.min, index = 0
                let line = day.polyline
                while index + 1 < line.count {
                    latitude = index == 0 ? line[0] : latitude &+ line[index]
                    longitude = index == 0 ? line[1] : longitude &+ line[index + 1]
                    index += 2
                    let cell = Int64(latitude / routeCell) << 32 | Int64(UInt32(bitPattern: longitude / routeCell))
                    guard cell != last else { continue }
                    last = cell
                    guard seen.insert(cell).inserted else { continue }
                    var text = cells[cell]
                    if text == nil {
                        text = lookup.place(latitude: Double(latitude) / TaptionSealedPolyline.scale, longitude: Double(longitude) / TaptionSealedPolyline.scale)
                            .map(regionText) ?? ""
                        cells[cell] = text
                    }
                    if let text, !text.isEmpty, !found.contains(text) { found.append(text) }
                }
                fresh[key] = found
                regions = found
            }
            if let regions, !regions.isEmpty { result.append(RouteDay(dayStart: day.dayStart, regions: regions)) }
        }
        if !fresh.isEmpty {
            let added = fresh, table = cells
            routeCache.withLock { cache in
                cache.days.merge(added) { _, new in new }
                cache.cells = table
            }
        }
        return result
    }

    @concurrent static func indexedRegions(_ day: TaptionSealedDay) async -> [String]? {
        guard KoreaRegions.shared != nil else { return nil }
        return routeDays(for: [day]).first?.regions ?? []
    }

    private struct RegionMatcher {
        let keys: [String]
        private var results: [String: Bool] = [:]

        init(_ keyword: String) { keys = MapHomeRecordSearch.tokens(keyword) }

        mutating func matches(_ region: String) -> Bool {
            if let result = results[region] { return result }
            let result = MapHomeRecordSearch.matches(keys, [region]) && StayRegionIndex.label(keys, in: region) != nil
            results[region] = result
            return result
        }
    }

    /// 요약에서 찾지 못한 날만 보완한다. 원본 위치는 기기 밖으로 보내지 않는다.
    @concurrent static func historicalHits(store: TaptionStoreV2, covered: Set<Date>, keyword: String,
                                            now: Date, calendar: Calendar) async throws -> [RouteDay] {
        try Task.checkCancellation()
        guard let lookup = KoreaRegions.shared else { return [] }
        var matcher = RegionMatcher(keyword)
        var cursor = Date.distantPast
        var hits: [RouteDay] = []
        while cursor <= now {
            try Task.checkCancellation()
            guard let first = try await store.nextReadingDate(from: cursor, through: now) else { break }
            try Task.checkCancellation()
            let day = calendar.startOfDay(for: first)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > cursor else { break }
            cursor = next
            // 연속된 확정일은 SQLite를 하루씩 다시 호출하지 않고 한꺼번에 건너뛴다.
            while covered.contains(cursor), let after = calendar.date(byAdding: .day, value: 1, to: cursor), after > cursor {
                try Task.checkCancellation()
                cursor = after
            }
            if covered.contains(day) { continue }
            let points = try await store.minuteLocations(from: day, before: min(next, now))
            var visited = Set<SIMD2<Double>>()
            for point in points {
                try Task.checkCancellation()
                let key = SIMD2(point.latitude, point.longitude)
                guard visited.insert(key).inserted, let place = lookup.place(latitude: point.latitude, longitude: point.longitude) else { continue }
                let text = regionText(place)
                if matcher.matches(text) {
                    hits.append(.init(dayStart: day, regions: [text]))
                    break
                }
            }
        }
        return hits
    }

    #if BENCH
    /// 시험에서만 모든 위치를 격자 생략 없이 대조한다. 위치와 행정구역 이름은 출력하지 않는다.
    @concurrent static func auditVisit(_ readings: [SensorReading], keyword: String) async
        -> (hasLocation: Bool, resolved: Bool, matched: Bool) {
        var seen = Set<SIMD2<Double>>()
        var resolved = false
        for reading in readings {
            guard let point = reading.point, seen.insert(SIMD2(point.latitude, point.longitude)).inserted,
                  let place = KoreaRegions.shared?.place(latitude: point.latitude, longitude: point.longitude) else { continue }
            resolved = true
            if regionText(place).localizedCaseInsensitiveContains(keyword) { return (true, true, true) }
        }
        return (!seen.isEmpty, resolved, false)
    }
    #endif

    @concurrent static func routeHit(_ readings: [SensorReading], day: Date, keyword: String, calendar: Calendar) async -> RouteDay? {
        guard !Task.isCancelled, let lookup = KoreaRegions.shared,
              let interval = calendar.dateInterval(of: .day, for: day) else { return nil }
        var matcher = RegionMatcher(keyword)
        var seen = Set<SIMD2<Double>>()
        for reading in readings {
            if Task.isCancelled { return nil }
            guard reading.timestamp >= interval.start, reading.timestamp < interval.end,
                  let point = reading.point, seen.insert(SIMD2(point.latitude, point.longitude)).inserted,
                  let place = lookup.place(latitude: point.latitude, longitude: point.longitude) else { continue }
            let text = regionText(place)
            if matcher.matches(text) { return RouteDay(dayStart: day, regions: [text]) }
        }
        return nil
    }

    /// 처음 한 번은 날 수만큼 걸리므로 화면 밖에서 돈다.
    @concurrent static func routeDaysInBackground(for days: [TaptionSealedDay]) async -> [RouteDay] {
        routeDays(for: days)
    }
}

extension AssistantRecordQueryEngine {
    @concurrent static func visitResult(_ query: Query, sources: Sources, now: Date, calendar: Calendar) async -> Result {
        run(query, sources: sources, now: now, calendar: calendar, limit: Int.max)
    }

    /// 기록 질문 찾기를 화면 밖에서 돈다(PRF1209A02). 머문 곳 수만 건과 확정한 날 전부를 훑으므로
    /// 본 스레드에서 돌면 기록이 쌓일수록 답을 기다리는 동안 화면이 멈춘다. 지역 찾기표도 여기서 채운다.
    @concurrent static func searchInBackground(
        record: Query?, text: String, sources: Sources, now: Date, calendar: Calendar, limit: Int = Result.maxItems
    ) async -> (query: Query, found: Result, sources: Sources) {
        var sources = sources
        // 방문으로 다시 찾을 수 있는 여행·일정 질문은 기존 대체 검색을 유지한다.
        if let record, (record.kind != .activity || isDayMetric(record)),
           record.kind != .schedule, record.kind != .trips {
            return (record, run(record, sources: sources, now: now, calendar: calendar, limit: limit), sources)
        }
        // RGN1206A01: 다녀온 곳은 그 자리의 행정구역(시·구·동)으로도 찾는다. 앱에 든 경계 자료로 기기 안에서만 본다.
        sources.regions = StayRegionIndex.regions(for: sources.stays)
        // RGN1208A01: 머문 곳 기록이 없거나 좌표가 빠진 날은 그날 이동 경로가 지난 지역으로 찾는다.
        sources.routeDays = StayRegionIndex.routeDays(for: sources.sealedDays)
        guard let record else {
            let (query, found) = keyword(text, sources: sources, now: now, calendar: calendar, limit: limit)
            return (query, found, sources)
        }
        let found = run(record, sources: sources, now: now, calendar: calendar, limit: limit)
        // AI가 「언제 갔지」를 여행·일정 질문으로 보냈는데 없으면 다녀온 곳에서도 찾는다.
        if found.isEmpty, record.kind == .trips || record.kind == .schedule, record.aggregation == .list, !(record.keyword ?? "").isEmpty {
            var visit = record
            visit.kind = .activity
            visit.metric = nil
            let again = run(visit, sources: sources, now: now, calendar: calendar, limit: limit)
            if !again.isEmpty { return (visit, again, sources) }
        }
        return (record, found, sources)
    }
}
