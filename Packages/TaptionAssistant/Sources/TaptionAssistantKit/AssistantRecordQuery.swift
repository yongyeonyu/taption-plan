import Foundation

// RQY1123A01(브리지 20261123-1822 「기록 질문 기본 AI 통합」): 기록 질문은 AI가 조건(`RecordQuery`)만 만들고
// 기기가 찾아 숫자·날짜·장소 이름·제목만 `RecordResult`로 다시 보낸다. 원본 기록·좌표·주소는 서버로 가지 않는다.

/// AI가 만든 기록 찾기 조건. 서버 `search.record`와 같은 칸.
public struct AssistantRecordQuery: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case activity, ledger, memos, schedule, trips, weather }
    public enum Metric: String, CaseIterable, Sendable {
        /// 대분류 시간(categoryId로 고른다. 없으면 이동).
        case minutes, steps, distance, sleepMinutes, driveDistance, amount, count
    }
    public enum Aggregation: String, CaseIterable, Sendable { case list, sum, max, min, avg, count, dday }
    public enum Relative: String, CaseIterable, Sendable {
        case today, yesterday, thisWeek = "this_week", lastWeek = "last_week", thisMonth = "this_month", lastMonth = "last_month"
        case last7d = "last_7d", last30d = "last_30d", next7d = "next_7d", next30d = "next_30d", thisYear = "this_year", all
    }

    public var kind: Kind
    public var metric: Metric?
    public var aggregation: Aggregation
    /// `YYYY-MM-DD`. 없으면 `relative`, 그것도 없으면 전체 기간.
    public var from: String?
    public var to: String?
    public var relative: Relative?
    public var keyword: String?
    public var categoryID: String?
    /// 금액이 정확히 같은 지출(원).
    public var amount: Double?
    public var income: Bool

    public init(kind: Kind, metric: Metric? = nil, aggregation: Aggregation = .list, from: String? = nil, to: String? = nil,
                relative: Relative? = nil, keyword: String? = nil, categoryID: String? = nil, amount: Double? = nil, income: Bool = false) {
        self.kind = kind
        self.metric = metric
        self.aggregation = aggregation
        self.from = from
        self.to = to
        self.relative = relative
        self.keyword = keyword
        self.categoryID = categoryID
        self.amount = amount
        self.income = income
    }

    /// 서버 답의 `search.record` 칸. 모양이 틀리면 nil(그때는 `search.query` 낱말로만 찾는다).
    public static func parse(_ object: [String: Any]?, query: String) -> Self? {
        guard let object, let kind = (object["kind"] as? String).flatMap(Kind.init(rawValue:)) else { return nil }
        let day = { (key: String) -> String? in
            guard let text = object[key] as? String, text.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
            return text
        }
        let keyword = (object["keyword"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount = (object["amount"] as? NSNumber)?.doubleValue
        return Self(
            kind: kind,
            metric: (object["metric"] as? String).flatMap(Metric.init(rawValue:)),
            aggregation: (object["aggregation"] as? String).flatMap(Aggregation.init(rawValue:)) ?? .list,
            from: day("from"), to: day("to"),
            relative: (object["relative"] as? String).flatMap(Relative.init(rawValue:)),
            keyword: keyword.flatMap { $0.isEmpty ? nil : String($0.prefix(40)) },
            categoryID: (object["categoryId"] as? String).flatMap { $0.range(of: #"^[A-Za-z0-9_.-]{1,60}$"#, options: .regularExpression) != nil ? $0 : nil },
            amount: amount.flatMap { $0.isFinite && $0 > 0 && $0 < 1e10 ? $0 : nil },
            income: object["income"] as? Bool == true
        )
    }
}

/// 기기가 찾은 결과. AI에 싣는 것은 최대 `maxItems`건 + 집계 숫자뿐이다.
public struct AssistantRecordResult: Equatable, Sendable {
    public static let maxItems = 10

    public struct Item: Equatable, Sendable {
        /// `YYYY-MM-DD`
        public var date: String
        /// `HH:mm`
        public var time: String?
        public var title: String
        /// 장소 이름(주소·좌표 아님).
        public var place: String?
        public var amountKRW: Double?
        /// 지표 값(분·걸음·m·일).
        public var value: Double?
        public init(date: String, time: String? = nil, title: String, place: String? = nil, amountKRW: Double? = nil, value: Double? = nil) {
            self.date = date
            self.time = time
            self.title = title
            self.place = place
            self.amountKRW = amountKRW
            self.value = value
        }
    }

    public var kind: AssistantRecordQuery.Kind
    public var aggregation: AssistantRecordQuery.Aggregation
    /// 찾은 범위(`YYYY-MM-DD`). 전체 기간이면 기록이 있는 첫날·마지막 날.
    public var from: String?
    public var to: String?
    /// 줄이기 전 찾은 수.
    public var total: Int
    /// 합계·평균·최댓값·D-day 같은 답 숫자.
    public var value: Double?
    /// minutes·steps·meters·KRW·days
    public var unit: String?
    public var items: [Item]
    /// 예: `today_not_sealed`(오늘은 아직 하루 요약이 없어 빠짐).
    public var note: String?

    public init(kind: AssistantRecordQuery.Kind, aggregation: AssistantRecordQuery.Aggregation, from: String? = nil, to: String? = nil,
                total: Int, value: Double? = nil, unit: String? = nil, items: [Item] = [], note: String? = nil) {
        self.kind = kind
        self.aggregation = aggregation
        self.from = from
        self.to = to
        self.total = total
        self.value = value
        self.unit = unit
        self.items = Array(items.prefix(Self.maxItems))
        self.note = note
    }

    public var isEmpty: Bool { total == 0 && value == nil }
}

/// 오늘·어제 요약(브리지 20261123-1810). 숫자와 대분류 이름만.
public struct AssistantDaySummary: Equatable, Sendable {
    public struct Category: Equatable, Sendable {
        public var id: String
        public var title: String
        public var minutes: Int
        public init(id: String, title: String, minutes: Int) {
            self.id = id
            self.title = title
            self.minutes = minutes
        }
    }
    public var steps: Int?
    public var incomeKRW: Int?
    public var expenseKRW: Int?
    public var sleepMinutes: Int?
    public var categories: [Category]
    public init(steps: Int? = nil, incomeKRW: Int? = nil, expenseKRW: Int? = nil, sleepMinutes: Int? = nil, categories: [Category] = []) {
        self.steps = steps
        self.incomeKRW = incomeKRW
        self.expenseKRW = expenseKRW
        self.sleepMinutes = sleepMinutes
        self.categories = categories
    }

    public var isEmpty: Bool { steps == nil && incomeKRW == nil && expenseKRW == nil && sleepMinutes == nil && categories.isEmpty }
}

extension AssistantCommandGateway {
    static func summaryObject(_ summary: AssistantDaySummary) -> [String: Any]? {
        guard !summary.isEmpty else { return nil }
        var out: [String: Any] = [:]
        func whole(_ value: Int?) -> Int? { value.flatMap { $0 >= 0 && $0 < 1_000_000_000 ? $0 : nil } }
        out["steps"] = whole(summary.steps)
        out["incomeKRW"] = whole(summary.incomeKRW)
        out["expenseKRW"] = whole(summary.expenseKRW)
        out["sleepMinutes"] = whole(summary.sleepMinutes).flatMap { $0 <= 1_440 ? $0 : nil }
        let categories: [[String: Any]] = summary.categories.prefix(12).compactMap { category in
            guard let title = clean(category.title, 30), category.minutes > 0, category.minutes <= 1_440,
                  category.id.range(of: #"^[A-Za-z0-9_.-]{1,60}$"#, options: .regularExpression) != nil else { return nil }
            return ["id": category.id, "title": title, "minutes": category.minutes]
        }
        if !categories.isEmpty { out["categories"] = categories }
        return out.isEmpty ? nil : out
    }

    static func recordResultObject(_ result: AssistantRecordResult) -> [String: Any] {
        var out: [String: Any] = ["kind": result.kind.rawValue, "aggregation": result.aggregation.rawValue, "total": max(0, result.total)]
        let day = #"^\d{4}-\d{2}-\d{2}$"#
        if let from = result.from, from.range(of: day, options: .regularExpression) != nil { out["from"] = from }
        if let to = result.to, to.range(of: day, options: .regularExpression) != nil { out["to"] = to }
        if let value = result.value, value.isFinite { out["value"] = (value * 10).rounded() / 10 }
        if let unit = result.unit { out["unit"] = unit }
        if let note = clean(result.note, 60) { out["note"] = note }
        out["items"] = result.items.prefix(AssistantRecordResult.maxItems).compactMap { item -> [String: Any]? in
            guard item.date.range(of: day, options: .regularExpression) != nil, let title = clean(item.title, 80) else { return nil }
            var row: [String: Any] = ["date": item.date, "title": title]
            if let time = item.time, isTime(time) { row["time"] = time }
            if let place = clean(item.place, 60) { row["place"] = place }
            if let amount = item.amountKRW, amount.isFinite { row["amountKRW"] = amount.rounded() }
            if let value = item.value, value.isFinite { row["value"] = (value * 10).rounded() / 10 }
            return row
        }
        return out
    }
}
