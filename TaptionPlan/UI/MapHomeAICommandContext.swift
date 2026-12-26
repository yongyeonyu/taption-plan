import SwiftUI
import TaptionPlanCore

/// 미니 채팅에 보낼 문맥. 장소는 이름만, 시각은 현지 HH:mm(대표 결정 2026-11-22). 좌표 칸이 없다.
enum MapHomeAICommandContext {
    static let hereWindow: TimeInterval = 15 * 60
    /// 이보다 짧은 이동은 싣지 않는다(브리지 20261123-1805: 오늘 전체 중 큰 덩어리만).
    static let shortMove: TimeInterval = 5 * 60

    /// 하루 활동(장소 이름 공유 수준에서 만든 것)에서 오늘 0시부터 지금까지의 큰 덩어리(최대 30개)·오늘 일정·최근 메모를 뽑는다.
    /// 예전에는 최근 3시간만 보내 「오늘 어디 갔지?」에 오전 기록이 빠졌다(RQY1123A01).
    @MainActor
    static func make(day: AssistantActivityDay?, base: AssistantConverse.Context, timeZone: TimeZone, now: Date) -> AssistantCommandGateway.Context {
        var context = AssistantCommandGateway.Context(base: base, tz: timeZone.identifier)
        guard let day else { return context }
        let parse = { (text: String) in AssistantActivityBuilder.Stamp.instantParser.date(from: text) }
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = timeZone
        let hhmm = { (date: Date) -> String in
            let parts = clock.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        }
        let since = clock.startOfDay(for: now)
        var recent: [(Date, TimeInterval, AssistantCommandGateway.Recent)] = []
        for visit in day.visits ?? [] {
            guard let start = parse(visit.start), let end = parse(visit.end), end >= since, start <= now else { continue }
            recent.append((start, min(end, now).timeIntervalSince(max(start, since)), .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "visit", placeName: visit.place)))
            if now.timeIntervalSince(end) <= hereWindow { context.placeName = visit.place }
        }
        for move in day.moves ?? [] {
            guard let start = parse(move.start), let end = parse(move.end), end >= since, start <= now,
                  end.timeIntervalSince(start) >= shortMove else { continue }
            recent.append((start, min(end, now).timeIntervalSince(max(start, since)), .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "move", mode: move.mode, placeName: move.to)))
        }
        for record in day.records {
            guard let start = parse(record.start), let end = parse(record.end), end >= since, start <= now else { continue }
            recent.append((start, min(end, now).timeIntervalSince(max(start, since)), .init(start: hhmm(max(start, since)), end: hhmm(min(end, now)), kind: "activity", title: record.category.title)))
        }
        context.recent = trimmed(recent, limit: AssistantCommandGateway.maxRecent)
        context.schedule = day.plans.prefix(10).map { .init(start: $0.start, end: $0.end, title: $0.title) }
        context.memos = day.memos.suffix(5).map { .init(time: $0.time, text: $0.text) }
        context.todaySummary = summary(day)
        return context
    }

    /// 상한을 넘으면 오래된 것(오전)이 아니라 짧은 덩어리부터 뺀다. 하루 전체가 남고 시간순으로 보낸다.
    static func trimmed(_ items: [(Date, TimeInterval, AssistantCommandGateway.Recent)], limit: Int) -> [AssistantCommandGateway.Recent] {
        let kept = items.count > limit
            ? Array(items.enumerated().sorted { $0.element.1 == $1.element.1 ? $0.offset > $1.offset : $0.element.1 > $1.element.1 }.prefix(limit).map(\.element))
            : items
        return kept.sorted { $0.0 < $1.0 }.map(\.2)
    }

    /// 오늘 요약(브리지 20261123-1810): 대분류 시간·걸음·수면·수입·지출. 숫자와 대분류 이름만.
    static func summary(_ day: AssistantActivityDay) -> AssistantDaySummary? {
        let expenses = day.expenses ?? []
        let sum = { (kind: String) -> Int? in
            let rows = expenses.filter { $0.kind == kind }.compactMap { $0.amountKRW ?? ($0.currency == "KRW" ? $0.amount : nil) }
            return rows.isEmpty ? nil : Int(rows.reduce(0, +).rounded())
        }
        let sleep = (day.sleep ?? []).map(\.minutes).reduce(0, +)
        let summary = AssistantDaySummary(
            steps: day.summary.steps,
            incomeKRW: sum("income"),
            expenseKRW: sum("expense"),
            sleepMinutes: sleep > 0 ? sleep : nil,
            categories: day.summary.categories.filter { $0.minutes > 0 }.sorted { $0.minutes > $1.minutes }
                .map { .init(id: $0.id, title: $0.title, minutes: $0.minutes) }
        )
        return summary.isEmpty ? nil : summary
    }

    /// 앱이 이미 가진 오늘 날씨(시간 막대에 그리는 것)를 AI용 요약으로. 좌표·장소 이름은 넣지 않는다.
    /// 지금 값은 지금 이전의 마지막 값(없으면 가장 가까운 값), 최저·최고는 오늘 값 전체, 강수확률은 지금부터 오늘 끝까지의 최댓값,
    /// 시간별은 지금 이후 시각마다 하나씩 6칸까지.
    static func weather(_ contexts: [WeatherContext], timeZone: TimeZone, now: Date) -> AssistantCommandGateway.Weather? {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = timeZone
        let today = contexts.filter { clock.isDate($0.observedAt, inSameDayAs: now) && $0.temperatureCelsius.isFinite }
            .sorted { $0.observedAt < $1.observedAt }
        guard !today.isEmpty else { return nil }
        let hhmm = { (date: Date) -> String in
            let parts = clock.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        }
        let current = today.last { $0.observedAt <= now } ?? today.min { abs($0.observedAt.timeIntervalSince(now)) < abs($1.observedAt.timeIntervalSince(now)) }
        let temps = today.map(\.temperatureCelsius)
        let ahead = today.filter { $0.observedAt >= now.addingTimeInterval(-1_800) }
        let chances = (ahead.isEmpty ? [current].compactMap { $0 } : ahead).compactMap(\.precipitationChance)
        var seenHours = Set<Int>()
        var hours: [AssistantCommandGateway.Weather.Hour] = []
        for item in ahead where item.observedAt > now {
            let hour = clock.component(.hour, from: item.observedAt)
            guard seenHours.insert(hour).inserted else { continue }
            hours.append(.init(time: hhmm(item.observedAt), tempC: item.temperatureCelsius, condition: item.condition, precipChance: item.precipitationChance))
            if hours.count == 6 { break }
        }
        return AssistantCommandGateway.Weather(
            tempC: current?.temperatureCelsius, condition: current?.condition, minC: temps.min(), maxC: temps.max(),
            precipChance: chances.max(), observedAt: current.map { hhmm($0.observedAt) }, hourlySummary: hours
        )
    }

    /// 연결 AI 작업 큐용 문맥(글자 사전). 서버 큐 문맥은 2,000자까지라 칸마다 짧게 줄인다. 좌표는 없다.
    static func taskContext(_ context: AssistantCommandGateway.Context) -> [String: String] {
        var out: [String: String] = ["today": context.base.today, "timeZone": context.tz]
        if let place = context.placeName { out["placeName"] = String(place.prefix(60)) }
        let join = { (rows: [String], max: Int) in String(rows.joined(separator: "; ").prefix(max)) }
        let recent = context.recent.map { [$0.start + ($0.end.map { "-" + $0 } ?? ""), $0.kind, $0.mode, $0.placeName, $0.title].compactMap { $0 }.joined(separator: " ") }
        if !recent.isEmpty { out["recent"] = join(recent, 400) }
        let schedule = context.schedule.map { "\($0.start) \($0.title)" }
        if !schedule.isEmpty { out["schedule"] = join(schedule, 400) }
        let memos = context.memos.map { [$0.time, String($0.text.prefix(80))].compactMap { $0 }.joined(separator: " ") }
        if !memos.isEmpty { out["memos"] = join(memos, 300) }
        if let weather = context.weather {
            let degrees = { (value: Double?) in value.map { String(format: "%.0f°C", $0) } }
            var parts: [String] = []
            if let now = degrees(weather.tempC) { parts.append("now " + now + (weather.condition.map { " " + $0 } ?? "")) }
            if let low = degrees(weather.minC), let high = degrees(weather.maxC) { parts.append("today \(low)~\(high)") }
            if let chance = weather.precipChance { parts.append("rain \(Int((chance * 100).rounded()))%") }
            let hours = weather.hourlySummary.map { [$0.time, degrees($0.tempC), $0.condition, $0.precipChance.map { "\(Int(($0 * 100).rounded()))%" }].compactMap { $0 }.joined(separator: " ") }
            if !hours.isEmpty { parts.append("hourly " + hours.joined(separator: ", ")) }
            if !parts.isEmpty { out["weather"] = join(parts, 400) }
        }
        return out
    }

    /// 받아쓰기 힌트: 오늘 장소 이름·분류 이름·일정 제목.
    /// 받아쓰기가 자주 틀리는 앱 고유어(AIG1126A01 [20]).
    static let appWords = ["가계부", "메모", "일정", "여행 가안", "화랑이", "춘향이", "윤복이", "BOKKI", "복희"]

    /// 받아쓰기 힌트(최대 100개): 앱 고유어 → 분류 → 오늘 기록 → 자주 가는 곳 20 → 자주 쓰는 가게 50 순서.
    static func hints(day: AssistantActivityDay?, categories: [String], places: [String] = [], merchants: [String] = []) -> [String] {
        var words = appWords + categories
        if let day {
            words += (day.visits ?? []).map(\.place)
            words += day.plans.map(\.title)
            words += (day.moves ?? []).compactMap(\.to)
        }
        words += frequent(places, limit: 20) + frequent(merchants, limit: 50)
        return MapHomeDictation.hints(words)
    }

    /// 자주 나온 이름부터(같으면 가나다). 빈 이름·숫자가 네 자리 넘게 든 이름(번호·주소 꼴)은 뺀다.
    static func frequent(_ names: [String], limit: Int) -> [String] {
        var counts: [String: Int] = [:]
        for name in names {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.range(of: #"\d{4,}"#, options: .regularExpression) == nil else { continue }
            counts[trimmed, default: 0] += 1
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(limit).map(\.key)
    }

    /// 지금 앱이 가진 장소·가계부에서 힌트를 만든다(최근 가계부 2,000건).
    @MainActor
    static func hints(day: AssistantActivityDay?, categories: [String], model: AppModel) -> [String] {
        hints(day: day, categories: categories, places: model.snapshot.places.map(\.displayName),
              merchants: LedgerBook.shared.entries.suffix(2_000).map(\.title))
    }
}

extension MapHomeAIMiniChat {
    /// 짧은 요약 숫자: 어제는 확정한 하루, 오늘은 열 때 만든 하루(공유를 꺼 두었으면 기기 안에서만 다시 만든다).
    func onDeviceSummary(yesterday: Bool) async -> AssistantDaySummary? {
        let now = Date.now
        if yesterday {
            guard let date = Calendar.current.date(byAdding: .day, value: -1, to: now) else { return nil }
            let titles = Dictionary(model.snapshot.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            return AssistantRecordQueryEngine.summary(model.sealedDay(for: date), titles: titles, ledger: LedgerBook.shared.entries, ledgerTrips: LedgerBook.shared.trips, calendar: .current)
        }
        if let day { return MapHomeAICommandContext.summary(day) }
        guard let input = await model.assistantActivityInput(for: now, now: now, calendar: .current),
              let built = AssistantActivityBuilder.make(input, level: .summary) else { return nil }
        return MapHomeAICommandContext.summary(built)
    }

    /// 서버가 막은 요청(체험 종료·한도·예산)을 사유 코드별로 센다(5-3). 숫자만 남는다.
    func countServerBlock(_ failure: AssistantCommandGateway.Failure, text: String) {
        guard MapHomeAIOnDevice.blocksServer(failure) else { return }
        DeviceUsageReport.recordAIRoute(.serverBlocked, reason: AssistantRequestRoute.reason(for: text))
    }

    /// 서버에 싣는 문맥: 오늘 전체 기록·오늘/어제 요약·날씨. 좌표는 없다.
    func commandContext(base: AssistantConverse.Context, consent: AssistantAIConsent) -> AssistantCommandGateway.Context {
        let now = Date.now
        var context = MapHomeAICommandContext.make(day: day, base: base, timeZone: .current, now: now)
        context.learningConsent = consent.learning
        context.weather = MapHomeAICommandContext.weather(model.snapshot.weather, timeZone: .current, now: now)
        if day != nil, let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) {
            let titles = Dictionary(model.snapshot.categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            context.yesterdaySummary = AssistantRecordQueryEngine.summary(model.sealedDay(for: yesterday), titles: titles,
                                                                          ledger: LedgerBook.shared.entries, ledgerTrips: LedgerBook.shared.trips, calendar: .current)
        }
        return context
    }
}
