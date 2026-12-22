import Foundation
import TaptionAssistantKit

/// 한국어 장부 질문. 오늘은 아직 끝나지 않았으므로 비교 기간에서 제외한다.
struct MiniSpendingAnalysis: Sendable {
    typealias Engine = AssistantRecordQueryEngine
    enum Intent: String, Sendable {
        case savings, unusual, aboveAverage, recurring, largest, budget, weekend, growth
    }
    let intent: Intent
    let days: Int
    let query: AssistantRecordQuery
    let subject: String

    static func parse(_ text: String, now: Date, calendar: Calendar) -> Self? {
        guard let m = text.wholeMatch(of: #/^최근([1-9][0-9]?)일([가-힣]{1,8}?)(?:기준으로|에서|은|는)?(얼마나줄이면좋을까|절약가능금액|지출이상한날찾아줘|이상지출찾아줘|평소보다많이쓴날은?|정기결제추려줘|정기결제찾아줘|가장아낄수있는항목은?|예산추천해줘|주말소비패턴분석해줘|지출증가이유알려줘|왜늘었어)$/#),
              let days = Int(m.1), days <= 90,
              let start = calendar.date(byAdding: .day, value: -days, to: now),
              let end = calendar.date(byAdding: .day, value: -1, to: now) else { return nil }
        let subject = String(m.2)
        let category = MiniLedgerQuestion.categoryNames.first { $0.0 == subject }?.1.rawValue
        guard category != nil || ["커피", "지출", "소비"].contains(subject) else { return nil }
        let intent: Intent
        switch m.3 {
        case "얼마나줄이면좋을까", "절약가능금액": intent = .savings
        case "지출이상한날찾아줘", "이상지출찾아줘": intent = .unusual
        case "평소보다많이쓴날", "평소보다많이쓴날은": intent = .aboveAverage
        case "정기결제추려줘", "정기결제찾아줘": intent = .recurring
        case "가장아낄수있는항목", "가장아낄수있는항목은": intent = .largest
        case "예산추천해줘": intent = .budget
        case "주말소비패턴분석해줘": intent = .weekend
        case "지출증가이유알려줘", "왜늘었어": intent = .growth
        default: return nil
        }
        let query = AssistantRecordQuery(kind: .ledger, aggregation: .sum, from: Engine.dayText(start, calendar),
            to: Engine.dayText(end, calendar), keyword: subject == "커피" ? subject : nil, categoryID: category)
        return Self(intent: intent, days: days, query: query, subject: subject)
    }

    @concurrent func answer(_ sources: Engine.Sources, now: Date, calendar: Calendar) async -> String {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -days, to: today),
              let prior = calendar.date(byAdding: .day, value: -days, to: start) else { return "기간을 확인해 주세요." }
        var range = query
        if intent == .growth { range.from = Engine.dayText(prior, calendar) }
        let rows = Engine.spendingDays(range, sources: sources, now: now, calendar: calendar)
        let current = rows.filter { $0.date >= start && $0.date < today }
        let prefix = "\(query.from ?? "") ~ \(query.to ?? "") · \(subject) · "
        guard !current.isEmpty else { return prefix + "해당 지출 기록이 없어요." }
        func money(_ n: Double) -> String { n.rounded().formatted() + "원" }
        func label(_ title: String) -> String { title.isEmpty ? "미분류" : String(title.prefix(32)) }
        let byDay = Dictionary(grouping: current) { calendar.startOfDay(for: $0.date) }
            .mapValues { $0.reduce(0.0) { $0 + $1.amount } }
        let totals = Dictionary(grouping: current, by: \.title).mapValues { $0.reduce(0.0) { $0 + $1.amount } }
        let total = byDay.values.reduce(0, +)
        guard total.isFinite, total > 0 else { return prefix + "환불을 제외한 순지출이 양수가 아니어서 추정하지 않았어요." }
        let mean = total / Double(days)
        let partial = " 기록이 없는 날은 0원으로 계산했어요."
        switch intent {
        case .savings:
            return prefix + "같은 기간 지출 \(money(total))의 5%를 줄이면 \(money(total * 0.05)), 10%면 \(money(total * 0.1)) 절약하는 예시예요."
        case .budget:
            return prefix + "하루 평균 \(money(mean)) 기준으로 다음 \(days)일 예산은 \(money(total)), 10% 절약 목표라면 \(money(total * 0.9))이에요." + partial
        case .largest:
            guard let best = totals.sorted(by: { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }).first else { return prefix }
            return prefix + "최대 지출 항목은 \(label(best.key)) \(money(best.value))이에요. 선택 지출이라면 10% 줄일 때 \(money(best.value * 0.1))을 아낄 수 있어요."
        case .aboveAverage, .unusual:
            guard byDay.count >= 2 else { return prefix + "비교할 지출일이 2일 이상 필요해요." }
            let limit = intent == .unusual ? 2 * mean : mean
            let matches = byDay.filter { $0.value > limit }.sorted { $0.key > $1.key }
            let list = matches.prefix(10).map { Engine.dayText($0.key, calendar) + " " + money($0.value) }.joined(separator: ", ")
            let criterion = intent == .unusual ? "하루 평균의 2배를 넘는 후보" : "하루 평균을 넘는 날"
            return prefix + "\(criterion) · \(money(limit)) 초과 \(matches.count)일" + (list.isEmpty ? "" : " · " + list) + partial
        case .weekend:
            let dates = (0..<days).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
            let weekends = dates.filter(calendar.isDateInWeekend)
            let weekdayCount = dates.count - weekends.count
            guard !weekends.isEmpty, weekdayCount > 0 else { return prefix + "주말과 평일을 모두 포함한 기간이 필요해요." }
            let sum = weekends.reduce(0.0) { $0 + (byDay[$1] ?? 0) }
            return prefix + "주말 \(weekends.count)일 평균 \(money(sum / Double(weekends.count))), 평일 \(weekdayCount)일 평균 \(money((total - sum) / Double(weekdayCount)))." + partial
        case .growth:
            let before = rows.filter { $0.date < start }
            guard !before.isEmpty else { return prefix + "직전 \(days)일의 지출 기록이 없어 비교할 수 없어요." }
            let old = before.reduce(0.0) { $0 + $1.amount }
            guard total > old else { return prefix + "직전 \(days)일 \(money(old))에서 \(money(total))으로 증가하지 않았어요." }
            var changes = totals
            for row in before { changes[row.title, default: 0] -= row.amount }
            let items = changes.filter { $0.value > 0 }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            let list = items.prefix(3).map { label($0.key) + " +" + money($0.value) }.joined(separator: ", ")
            return prefix + "직전 \(days)일보다 \(money(total - old)) 증가했어요. 증가액이 큰 항목은 \(list). 구매 이유는 기록만으로 알 수 없어요."
        case .recurring:
            let groups = Dictionary(grouping: current.filter { $0.amount > 0 && !$0.title.isEmpty }, by: \.title)
            var candidates = [String]()
            for (name, group) in groups {
                for (amount, entries) in Dictionary(grouping: group, by: { $0.amount.rounded() }) {
                    let dates = Set(entries.map { calendar.startOfDay(for: $0.date) }).sorted()
                    guard dates.count >= 3 else { continue }
                    let gaps = zip(dates, dates.dropFirst()).compactMap { calendar.dateComponents([.day], from: $0, to: $1).day }
                    if gaps.allSatisfy({ (6...8).contains($0) }) || gaps.allSatisfy({ (27...32).contains($0) }) {
                        candidates.append(label(name) + " " + money(amount) + " × " + String(dates.count))
                    }
                }
            }
            return prefix + (candidates.isEmpty ? "같은 이름·금액으로 주간 또는 월간 간격이 3회 결제에서 확인된 후보가 없어요. 최대 90일로 살펴보세요." : "정기 결제 후보 · " + candidates.sorted().prefix(10).joined(separator: ", "))
        }
    }
}
