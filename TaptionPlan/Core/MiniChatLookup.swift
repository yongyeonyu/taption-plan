import Foundation
import TaptionAssistantKit

/// 기본 미니 채팅 전용. 한 번의 조회가 끝난 뒤에만 다음 질문에 조건을 넘긴다.
struct MiniChatLookup: Sendable {
    typealias Engine = AssistantRecordQueryEngine
    var query: AssistantRecordQuery
    var threshold: Double?
    var inclusive = false
    var compareYesterday = false

    static func parse(_ text: String, previous: AssistantRecordQuery? = nil, now: Date, calendar: Calendar) -> Self? {
        if var query = previous {
            var s = Engine.LocalQuestion.compact(text)
            // 후속 질문은 명시적으로 이어지는 말일 때만 이전 조건을 상속한다.
            let followup = ["그럼", "그러면", "이번", "저번", "지난", "목록"].contains(where: s.hasPrefix)
            if followup {
                for prefix in ["그러면", "그럼"] where s.hasPrefix(prefix) { s.removeFirst(prefix.count); break }
                if let period = MiniRecordQuestion.takePeriod(&s),
                   s.isEmpty || ["도알려줘", "알려줘", "어때", "보여줘"].contains(s) {
                    query.from = nil
                    query.to = nil
                    query.relative = period
                    return Self(query: query)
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
                    return Self(query: query)
                }
            }
        }
        if let ledger = MiniLedgerQuestion.parse(text) {
            return Self(query: ledger.query, threshold: ledger.threshold, inclusive: ledger.inclusive, compareYesterday: ledger.compareYesterday)
        }
        guard let query = MiniRecordQuestion.parse(text, now: now, calendar: calendar) else { return nil }
        return Self(query: query)
    }

    @concurrent func search(_ sources: Engine.Sources, now: Date, calendar: Calendar) async -> (AssistantRecordResult, Double?) {
        let result = Engine.run(query, sources: sources, now: now, calendar: calendar)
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
        let sentence = Engine.sentence(result, query: query, language: language, calendar: calendar, now: now)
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
