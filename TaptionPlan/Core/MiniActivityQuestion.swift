import Foundation
import TaptionAssistantKit
import TaptionDayEngine
import TaptionPlanCore
import TaptionPlanStore

/// 기본 채팅의 시간 조건은 기기에서만 해석한다. 장부의 금액이나 외부 AI의 질의 형식과 섞지 않는다.
struct MiniActivityQuestion: Sendable {
    typealias Engine = AssistantRecordQueryEngine
    typealias Query = AssistantRecordQuery
    typealias Result = AssistantRecordResult

    struct Subject: Sendable {
        let title: String
        let category: String?
        let behavior: String?

        init(_ title: String, category: String? = nil, behavior: String? = nil) {
            self.title = title
            self.category = category
            self.behavior = behavior
        }
    }

    struct Limit: Sendable {
        let seconds: Int
        let comparison: String

        func matches(_ duration: TimeInterval) -> Bool {
            let boundary = Double(seconds)
            switch comparison {
            case "이상": return duration >= boundary
            case "이하", "이내": return duration <= boundary
            case "미만", "안되게", "보다짧게", "보다짧은", "미만으로": return duration < boundary
            default: return duration > boundary
            }
        }
    }

    let subject: Subject
    var limit: Limit?
    var continuous = false

    private static let subjects: [String: Subject] = {
        var values: [String: Subject] = [:]
        for category in RecordClassificationCatalog.categories {
            for detail in category.details {
                values[Engine.LocalQuestion.compact(detail.title)] = Subject(detail.title, behavior: detail.behavior)
            }
        }
        for category in RecordClassificationCatalog.categories {
            values[category.title] = Subject(category.title, category: category.id)
        }
        values["택시"] = Subject("택시", behavior: "taxi")
        return values
    }()

    private static let aliases = [
        "잠": "수면", "잠자기": "수면", "잤": "수면", "잔": "수면", "잤던": "수면", "자고있": "수면", "잤는": "수면", "잤었": "수면", "잔거": "수면",
        "이동했": "이동", "이동한": "이동", "활동중이동": "이동",
        "식사했": "식사", "밥먹": "식사", "밥먹었": "식사", "밥먹은": "식사", "밥": "식사",
        "일": "업무", "근무": "업무", "공부": "수업", "학업": "수업", "운전": "자동차", "차량": "자동차",
        "걸었": "걷기", "걸은": "걷기", "걸었을": "걷기", "걸어다닌": "걷기", "산책": "걷기",
        "달렸": "달리기", "달린": "달리기", "뛰었": "달리기", "뛴": "달리기", "러닝": "달리기",
        "책읽은": "독서", "책읽었": "독서", "쉰": "휴식", "쉬었": "휴식", "커피": "커피·티타임",
        "영화": "공연/영화관람", "영상": "영상보기", "친구만난": "친구만남", "집안일": "집안일"
    ]

    /// 날짜와 시각은 별개다. 예를 들어 '지난주 평일 오후'는 날짜마다 오후 구간만 잘라 낸다.
    struct Window: Sendable {
        var weekdays: Set<Int>?
        var hours: Range<Int>?
        private var weekdayLabel = ""
        private var hourLabel = ""
        var label: String { [weekdayLabel, hourLabel].filter { !$0.isEmpty }.joined(separator: " ") }
        var restricted: Bool { weekdays != nil || hours != nil }

        mutating func inheritMissingFilters(from prior: Self) {
            if weekdays == nil { weekdays = prior.weekdays; weekdayLabel = prior.weekdayLabel }
            if hours == nil { hours = prior.hours; hourLabel = prior.hourLabel }
        }

        static func take(_ text: inout String) -> Self {
            var window = Self()
            let names = ["일요일", "월요일", "화요일", "수요일", "목요일", "금요일", "토요일"]
            for word in ["주말", "평일"] + names where text.contains(word) {
                if word == "주말" { window.weekdays = [1, 7] }
                else if word == "평일" { window.weekdays = [2, 3, 4, 5, 6] }
                else if let index = names.firstIndex(of: word) { window.weekdays = [index + 1] }
                window.weekdayLabel = word
                remove(word, from: &text)
                break
            }
            if let clock = text.firstMatch(of: #/(오전|오후)?(\d{1,2})시부터(오전|오후)?(\d{1,2})시까지/#) {
                func hour(_ raw: Substring, _ meridiem: Substring?) -> Int? {
                    guard let n = Int(raw), n <= 24 else { return nil }
                    guard let meridiem else { return n }
                    guard (1...12).contains(n) else { return nil }
                    return n % 12 + (meridiem == "오후" ? 12 : 0)
                }
                guard let start = hour(clock.2, clock.1), let end = hour(clock.4, clock.3 ?? clock.1), start < end else { return window }
                window.hours = start..<end
                window.hourLabel = "\(start)–\(end)시"
                text.removeSubrange(clock.range)
                return window
            }
            let parts = [("오전", 0..<12), ("오후", 12..<24), ("새벽", 0..<6), ("아침", 6..<10),
                         ("점심", 11..<15), ("저녁", 17..<22), ("밤", 21..<24)]
            for (word, hours) in parts where text.contains(word) {
                window.hours = hours
                window.hourLabel = "\(word) \(hours.lowerBound)–\(hours.upperBound)시"
                remove(word, from: &text)
                break
            }
            return window
        }

        private static func remove(_ word: String, from text: inout String) {
            for suffix in ["에만", "에는", "마다", "만", "에", "은", "는", ""] {
                guard let range = text.range(of: word + suffix) else { continue }
                text.removeSubrange(range)
                return
            }
        }

        func clip(_ span: TimeSpan, day: DateInterval, calendar: Calendar) -> TimeSpan? {
            if let weekdays, !weekdays.contains(calendar.component(.weekday, from: day.start)) { return nil }
            guard let hours else { return span }
            func boundary(_ hour: Int) -> Date? {
                if hour == 24 { return day.end }
                return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start)
            }
            guard let start = boundary(hours.lowerBound), let end = boundary(hours.upperBound) else { return nil }
            return span.intersection(with: TimeSpan(start: start, end: end))
        }
    }
    var window = Window()

    struct Period {
        var relative: Query.Relative?
        var from: String?
        var to: String?
        var specified: Bool { relative != nil || from != nil }

        init?(_ text: inout String, now: Date, calendar: Calendar) {
            if let pair = text.prefixMatch(of: #/^(?:어제(?:와|랑|부터)오늘|오늘(?:과|이랑)어제)(?:까지|는|의)?/#) {
                guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return nil }
                from = Engine.dayText(yesterday, calendar)
                to = Engine.dayText(now, calendar)
                text.removeFirst(pair.0.count)
                return
            }
            if let recent = text.prefixMatch(of: #/^(?:최근|지난)([1-9][0-9]{0,2})(일|주)(?:동안|간|에는|에|은|는)?/#) {
                let count = (Int(recent.1) ?? 0) * (recent.2 == "주" ? 7 : 1)
                guard let start = calendar.date(byAdding: .day, value: 1-count, to: now) else { return nil }
                if count == 7 { relative = .last7d }
                else if count == 30 { relative = .last30d }
                else { from = Engine.dayText(start, calendar); to = Engine.dayText(now, calendar) }
                text.removeFirst(recent.0.count)
                return
            }
            relative = MiniRecordQuestion.takePeriod(&text)
            if relative != nil { return }
            if let ago = text.prefixMatch(of: #/^([1-9][0-9]{0,2}|[일이삼사오육칠팔구십백]{1,5})일전/#),
               let count = SpokenRecordQuestion.integer(ago.1), count <= 999 {
                guard let date = calendar.date(byAdding: .day, value: -count, to: now) else { return nil }
                from = Engine.dayText(date, calendar)
                to = from
                text.removeFirst(ago.0.count)
            } else if text.hasPrefix("그제") || text.hasPrefix("그저께") {
                text.removeFirst(text.hasPrefix("그제") ? 2 : 3)
                guard let date = calendar.date(byAdding: .day, value: -2, to: now) else { return nil }
                from = Engine.dayText(date, calendar)
                to = from
            } else if let date = text.prefixMatch(of: #/^(?:(\d{4})년)?(\d{1,2})월(\d{1,2})일(?:부터(?:(?:(\d{4})년)?(\d{1,2})월)?(\d{1,2})일까지)?/#) {
                func key(_ year: Int, _ month: Substring, _ day: Substring) -> String? {
                    guard (1...9999).contains(year) else { return nil }
                    let key = String(format: "%04d-%02d-%02d", year, Int(month) ?? 0, Int(day) ?? 0)
                    guard let d = Engine.VisitContext.date(key, calendar), Engine.dayText(d, calendar) == key else { return nil }
                    return key
                }
                // 연도가 없는 12월~1월 질문은 가장 최근 시작한 연말을 기준으로 한다.
                let crossesNewYear = date.2 == "12" && date.5.flatMap({ Int($0) }) == 1
                let startYear = date.1.flatMap { Int($0) }
                let endYear = date.4.flatMap { Int($0) }
                let offset = crossesNewYear ? 1 : 0
                var year = startYear ?? endYear.map { $0 - offset } ?? calendar.component(.year, from: now)
                if crossesNewYear, startYear == nil, endYear == nil,
                   let start = key(year, date.2, date.3), start > Engine.dayText(now, calendar) {
                    year -= 1
                }
                guard let first = key(year, date.2, date.3),
                      let last = key(endYear ?? (year + offset), date.5 ?? date.2, date.6 ?? date.3),
                      last >= first else { return nil }
                from = first
                to = last
                text.removeFirst(date.0.count)
            }
            if from != nil, let first = text.first, "에은는".contains(first) { text.removeFirst() }
        }
    }

    private static func resolve(_ input: String, custom: MapUserActivityCategory?) -> Subject? {
        var s = input.replacingOccurrences(of: "밥을먹", with: "밥먹")
        for phrase in ["잠을잤", "잠잤", "잠을잔", "잠잔"] where s == phrase { s = "잠" }
        func known(_ name: String) -> Subject? {
            if name == "◇", let item = custom {
                return Subject(item.title, category: "custom:" + item.id.uuidString)
            }
            return subjects[aliases[name] ?? name]
        }
        if let match = known(s) { return match }
        if let ending = s.firstMatch(of: #/(?:했는지|했었|했던|했|한|하는|탔|탄|썼|보낸|갔|했을때|했던적|했나|했을까|하고있었|했었나|했었는지|먹은|먹었)$/#) {
            s.removeSubrange(ending.range)
        }
        if let match = known(s) { return match }
        if let particle = s.firstMatch(of: #/(?:으로|이|가|을|를|은|는|만|도|에|한|인)$/#) {
            s.removeSubrange(particle.range)
        }
        return known(s)
    }

    private static let questionWords = [
        "하루합계", "하루에", "하루동안", "한번에", "한끼에", "연속으로", "연속", "하루평균", "평균",
        "가장오래", "제일오래", "가장긴", "가장짧은", "최대인", "최소인", "몇시부터몇시까지",
        "몇시간동안", "몇시간이나", "몇시간정도", "몇시간", "몇시에", "몇시", "몇분동안", "몇분이나", "몇분", "얼마동안", "얼마나",
        "어느날", "언제부터언제까지", "언제", "시간대", "시각", "시간을", "시간이", "시간", "총합", "합계", "총", "동안"
    ]

    /// 명령·장소 질문은 원래 처리 경로로 보내고, 해석하지 못한 활동 시간 질문만 다시 묻는다.
    static func needsClarification(_ text: String) -> Bool {
        let s = Engine.LocalQuestion.compact(text)
        guard s.count <= 150,
              !["일정", "등록", "예약", "알람", "타이머", "메모", "기록해", "추가", "삭제", "저장", "수정",
                "지출", "결제", "거리", "어디", "에서", "걸려", "걸릴", "뒤에", "후에"].contains(where: s.contains)
        else { return false }
        return s.contains(#/(?:몇시간|몇분동안|(?:시간|분)(?:이상|이하|넘게|초과|미만))/#)
            && s.contains(#/(?:했|한날|먹|잤|잔날|걸었|달렸|보냈|했는지|언제|시간이야)/#)
    }

    static func parse(_ text: String, prior: Self?, previous: Query?, custom: [MapUserActivityCategory],
                      now: Date, calendar: Calendar) -> MiniChatLookup? {
        var s = text
        guard !s.isEmpty, !s.contains("결제"), !s.contains("지출"), !s.contains("기록해"), !s.contains("추가해"), !s.contains("등록해"),
              !s.contains("삭제"), !s.contains("예약"), !s.contains("알람") else { return nil }
        guard prior != nil || s.contains(#/(?:시간|시각|몇시|분|얼마|언제|날)/#) else { return nil }
        // 사용자 분류의 일부인 ‘저녁’이나 ‘시간’을 검색 조건으로 잘라내지 않는다.
        let named = custom.filter {
            let name = Engine.LocalQuestion.compact($0.title)
            return !name.isEmpty && s.contains(name)
        }.max { $0.title.count < $1.title.count }
        if let named { s = s.replacingOccurrences(of: Engine.LocalQuestion.compact(named.title), with: "◇") }
        if let prefix = s.prefixMatch(of: #/^(?:내가|나는|제가|저는|그중에서|그중|나(?=오늘|어제|이번|지난|최근))/#) {
            s.removeFirst(prefix.0.count)
        }
        if let date = s.firstMatch(of: #/(?:오늘|어제|이번주|지난주|지난달|이번달)(?:은|는|에는|에)?/#),
           date.range.lowerBound != s.startIndex, !s.hasPrefix("오늘"), !s.hasPrefix("어제") {
            let front = String(date.0)
            s.removeSubrange(date.range)
            s = front + s
        }
        guard var period = Period(&s, now: now, calendar: calendar) else { return nil }
        if period.specified {
            for suffix in ["중에서", "중에", "중"] where s.hasPrefix(suffix) {
                s.removeFirst(suffix.count)
                break
            }
        }
        if s.hasPrefix("내가") { s.removeFirst(2) }
        var window = Window.take(&s)
        let limit = SpokenRecordQuestion.takeDuration(&s)
        let continuous = ["한번에", "한끼에", "연속"].contains(where: s.contains)
        let daily = ["하루합계", "하루에", "하루동안", "총합", "합계"].contains(where: s.contains)
        let when = s.contains(#/몇시(?!간)/#) || ["언제", "어느날", "날짜", "시간대", "시각"].contains(where: s.contains)
        let duration = ["몇시간", "몇분", "얼마나", "시간", "얼마동안"].contains(where: s.contains)
        let days = when || s.contains("날") || limit != nil
        guard days || duration || prior != nil else { return nil }
        if s == "얼마나걸었어" { return nil }
        let aggregation: Query.Aggregation
        if s.contains("평균") { aggregation = .avg }
        else if s.contains("가장긴") || s.contains("가장오래") || s.contains("제일오래") || s.contains("최대") { aggregation = .max }
        else if s.contains("가장짧은") || s.contains("최소") { aggregation = .min }
        else { aggregation = days ? .list : .sum }

        // 기간과 조건을 먼저 분리하고 남은 말이 한 활동과 정확히 일치할 때만 조회한다.
        for word in questionWords where s.contains(word) { s = s.replacingOccurrences(of: word, with: "") }
        if let end = s.firstMatch(of: #/(?:알려주세요|보여주세요|알려줄래|보여줄래|좀알려줘|좀보여줘|알려줘|보여줘|찾아줘|확인해줘|조회해줘|확인해봐|있었어|있어|뭐야|얼마야|얼마지|얼마였어|얼마인가요|얼마예요|이었어|이야|였어|인가요|인지|는지|나요|어요|야|지|니|어|냐|더라|줘)$/#) {
            s.removeSubrange(end.range)
        }
        if let ending = s.firstMatch(of: #/(?:날짜|날)(?:들)?(?:은|이|을|에|도|만)?(?:며칠|몇일)?$/#) { s.removeSubrange(ending.range) }
        if limit != nil, s.hasSuffix("인") { s.removeLast() }
        if s.hasSuffix("잤는지") { s.removeLast(2) }
        if s.hasSuffix("했는지") { s.removeLast(3) }
        // ‘점심을 언제 먹었어’에서 시간대와 질문어를 걷어낸 뒤 남은 동사만 식사로 읽는다.
        if window.hours != nil, s.wholeMatch(of: #/[을를]?먹(?:은|었)/#) != nil { s = "식사" }
        let subject: Subject
        let follows = s.isEmpty || ["은", "는", "만", "했", "한"].contains(s)
        if follows, let prior, days || duration || window.restricted || period.specified || continuous || daily {
            subject = prior.subject
        } else if let known = resolve(s, custom: named) {
            guard days || duration || text.hasSuffix("은") || text.hasSuffix("는") else { return nil }
            subject = known
        } else { return nil }

        let inherits = prior != nil && (follows || (!days && !duration))
        if inherits, !period.specified, let previous {
            period.relative = previous.relative
            period.from = previous.from
            period.to = previous.to
            if let prior { window.inheritMissingFilters(from: prior.window) }
        }
        let sleep = subject.category == "sleep"
        let category = sleep || subject.category == "movement" ? nil : subject.category
        let preserve = inherits && !when && !duration && limit == nil
        let query = Query(kind: .activity, metric: sleep ? .sleepMinutes : .minutes,
                          aggregation: preserve ? previous?.aggregation ?? aggregation : aggregation,
                          from: period.from, to: period.to,
                          relative: period.from == nil ? period.relative ?? (days || window.weekdays != nil ? .all : .today) : nil,
                          keyword: subject.behavior, categoryID: category)
        let keepSession = !daily && (preserve || (inherits && limit != nil)) && prior?.continuous == true
        let activity = Self(subject: subject, limit: preserve ? prior?.limit : limit,
                            continuous: continuous || keepSession, window: window)
        return MiniChatLookup(query: query, activity: activity)
    }
}

extension MiniActivityQuestion {
    private static let aliasBehaviors: Set<String> = ["homeRest", "cafe", "waiting", "call", "mealPlace", "showering", "housework", "gymFacility"]

    private func matches(_ record: ActualRecord) -> Bool {
        if let behavior = subject.behavior {
            if record.behavior == behavior { return true }
            if let raw = record.behavior, Self.aliasBehaviors.contains(raw) {
                return RecordClassificationCatalog.detailTitle(categoryID: record.categoryID, behavior: raw) == subject.title
            }
            return record.behavior == nil && record.title == subject.title
        }
        guard let category = subject.category else { return false }
        if category.hasPrefix("custom:") { return record.categoryID == category }
        return RecordAnalysisCategoryPolicy.categoryID(for: record) == category
    }

    /// 반열린 구간을 합친 뒤 현지 자정에서 나눈다. 한 번에 한 활동은 시작일에 귀속한다.
    private func intervals(_ sources: Engine.Sources, start: Date?, end: Date, now: Date, calendar: Calendar) -> [Date: [TimeSpan]] {
        // 시작일을 묻는 연속 활동은 날짜 경계에서 먼저 자르면 전날 밤의 뒷부분이 별도 활동으로 바뀐다.
        let byStartDay = continuous && window.hours == nil
        let cutoff = byStartDay ? now : end
        var spans: [TimeSpan] = []
        func append(_ span: TimeSpan) {
            if let start, span.end < start { return }
            let a = byStartDay ? span.start : max(start ?? span.start, span.start)
            let b = min(span.end, cutoff)
            if a < b { spans.append(TimeSpan(start: a, end: b)) }
        }
        for record in sources.actuals where record.startedAt < cutoff && (record.endedAt ?? now) >= (start ?? .distantPast) {
            if matches(record) { append(record.span(asOf: now)) }
        }
        for segment in sources.travel where subject.category == "movement" || subject.behavior != nil {
            let mode = segment.mode == .car ? "automotive" : segment.mode.rawValue
            if subject.category == "movement" || subject.behavior == mode { append(segment.span) }
        }
        spans.sort { $0.start < $1.start }
        var groups: [Date: [TimeSpan]] = [:]
        var index = 0
        while index < spans.count {
            var span = spans[index]
            index += 1
            while index < spans.count && spans[index].start <= span.end {
                span.end = max(span.end, spans[index].end)
                index += 1
            }
            if span.start >= end { break }
            if let start, span.start < start { continue }
            while span.start < span.end, let day = calendar.dateInterval(of: .day, for: span.start) {
                let stop = byStartDay ? span.end : min(span.end, day.end)
                let part = TimeSpan(start: span.start, end: stop)
                if let clipped = window.clip(part, day: day, calendar: calendar),
                   !continuous || limit?.matches(clipped.duration) != false {
                    groups[day.start, default: []].append(clipped)
                }
                span.start = stop
            }
        }
        return groups
    }

    func search(_ query: Query, sources: Engine.Sources, now: Date, calendar: Calendar) -> Result {
        let range = Engine.range(query, now: now, calendar: calendar)
        let end = min(range.end ?? now, now)
        let today = calendar.startOfDay(for: now)
        let groups = intervals(sources, start: range.start, end: end, now: now, calendar: calendar)
        var totals = groups.mapValues { spans in
            continuous ? spans.map(\.duration).max() ?? 0 : spans.reduce(0) { $0 + $1.duration }
        }
        // 확정한 날은 하루 화면과 같은 대분류 합계를 사용한다. 시각과 상세 분류는 원본 구간에서만 읽는다.
        if !continuous, window.hours == nil, let id = subject.category {
            for sealed in sources.sealedDays where sealed.dayStart >= (range.start ?? .distantPast) && sealed.dayStart < end {
                let day = calendar.startOfDay(for: sealed.dayStart)
                if let weekdays = window.weekdays, !weekdays.contains(calendar.component(.weekday, from: day)) { continue }
                if day == today, totals[day] != nil { continue }
                if let seconds = sealed.categorySeconds[id], seconds > 0 {
                    totals[day] = Double(seconds)
                }
            }
        }
        let days = totals.filter { limit?.matches($0.value) ?? true }.sorted { $0.key > $1.key }
        let value: Double?
        var rows = Array(days.prefix(Result.maxItems))
        switch query.aggregation {
        case .max, .min:
            let longest = query.aggregation == .max
            rows = days.min { longest ? $0.value > $1.value : $0.value < $1.value }.map { [$0] } ?? []
            value = rows.first?.value
        case .avg: value = days.isEmpty ? nil : days.reduce(0) { $0 + $1.value } / Double(days.count)
        default: value = days.isEmpty ? nil : days.reduce(0) { $0 + $1.value }
        }
        let items = rows.map { day, seconds in
            var spans = groups[day] ?? []
            if continuous { spans = spans.first { $0.duration == seconds }.map { [$0] } ?? [] }
            else if abs(spans.reduce(0) { $0 + $1.duration } - seconds) >= 1 { spans = [] }
            let dayEnd = calendar.dateInterval(of: .day, for: day)?.end
            let times = spans.prefix(6).map { span in
                let start = Engine.timeText(span.start, calendar)
                // 시간표와 같이 종료 분을 올려 표시한다. 합계와 조건 판정에는 원본 초를 쓴다.
                var end = span.end
                if let minute = calendar.dateInterval(of: .minute, for: end), minute.start < end {
                    end = min(minute.end, now)
                }
                let stop: String
                if end == dayEnd { stop = "24:00" }
                else if calendar.isDate(end, inSameDayAs: day) { stop = Engine.timeText(end, calendar) }
                else { stop = Engine.dayText(end, calendar) + " " + Engine.timeText(end, calendar) }
                return start + "–" + stop
            }
            let clock = times.joined(separator: ", ") + (spans.count > times.count ? " …" : "")
            return Result.Item(date: Engine.dayText(day, calendar), time: clock.isEmpty ? nil : clock,
                               title: subject.title, value: seconds / 60)
        }
        return Result(kind: .activity, aggregation: query.aggregation, from: days.last.map { Engine.dayText($0.key, calendar) },
                      to: days.first.map { Engine.dayText($0.key, calendar) }, total: days.count, value: value.map { $0 / 60 },
                      unit: "minutes", items: items, note: totals[today] != nil && days.first?.key == today ? "as_of_now" : nil)
    }

    func answer(_ result: Result, prefix: String, language: MapHomeLanguage) -> String {
        let name = subject.category == "movement" && subject.behavior == nil
            ? language.text("이동시간", "Travel time") : subject.title
        func duration(_ minutes: Double) -> String {
            let seconds = Int((minutes * 60).rounded())
            let hours = seconds / 3600, mins = seconds / 60 % 60, secs = seconds % 60
            var parts: [String] = []
            if hours > 0 { parts.append(language.text("\(hours)시간", "\(hours)h")) }
            if mins > 0 { parts.append(language.text("\(mins)분", "\(mins)m")) }
            if secs > 0 || parts.isEmpty { parts.append(language.text("\(secs)초", "\(secs)s")) }
            return parts.joined(separator: " ")
        }
        let scope = continuous ? language.text("한 번에", "Continuous") : language.text("하루 합계", "Daily total")
        let filter = limit.map { scope + " " + duration(Double($0.seconds) / 60) + " " + $0.comparison + " · " } ?? ""
        let context = window.label.isEmpty ? "" : window.label + " · "
        let intro = prefix + context + name + " · " + filter
        guard let value = result.value, !result.items.isEmpty else {
            return intro + language.text("조건에 맞는 기록을 찾지 못했어요.", "No matching records found.")
        }
        let progress = result.note == "as_of_now" ? language.text("오늘은 현재까지", "Today so far") : ""
        let summary = result.total == 1 ? progress : language.text("\(result.total)일", "\(result.total) days")
        var lines = [summary.isEmpty ? String(intro.dropLast(3)) : intro + summary]
        if result.total > 1 {
            if result.aggregation == .avg { lines.append(language.text("기록일 평균 ", "Recorded-day average ") + duration(value)) }
            if result.aggregation == .sum { lines.append(language.text("합계 ", "Total ") + duration(value)) }
            if result.aggregation == .max { lines.append(language.text("가장 긴 날", "Longest day")) }
            if result.aggregation == .min { lines.append(language.text("가장 짧은 날", "Shortest day")) }
            if !progress.isEmpty { lines.append(progress) }
        }
        for item in result.items {
            let date = prefix.hasPrefix(item.date + " · ") ? "" : item.date + " · "
            let clock = item.time ?? language.text("하루 합계 기준", "Daily total")
            let label = continuous ? language.text("최장 ", "Longest ") : ""
            lines.append(date + label + duration(item.value ?? 0) + " · " + clock)
        }
        if result.total > result.items.count, result.aggregation != .max, result.aggregation != .min {
            lines.append(language.text("최근 \(result.items.count)일만 표시했어요.", "Showing the latest \(result.items.count) days."))
        }
        return lines.joined(separator: "\n")
    }
}
