import Foundation
import TaptionAssistantKit
import TaptionLedgerCore

/// 금액은 원화, 기간은 기기 달력 기준이다. 기간 생략 시 전체 장부를 찾는다.
struct ExpenseDateQuestion: Equatable, Sendable {
    enum Target: Sendable { case payment, day }
    enum Comparison: Sendable { case equal, atLeast, atMost, over, under }

    var amount: Double
    var target: Target
    var comparison: Comparison
    var relative: AssistantRecordQuery.Relative?

    var categoryID: String?
    var from: String?
    var to: String?

    static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> Self? {
        var s = AssistantRecordQueryEngine.LocalQuestion.compact(text)
        guard s.count <= 120, s.contains("원") else { return nil }
        s = SpokenRecordQuestion.normalize(s)
        func take(_ words: [String]) -> String? {
            guard let prefix = words.first(where: s.hasPrefix) else { return nil }
            s.removeFirst(prefix.count)
            return prefix
        }
        _ = take(["나는", "내가", "나", "제가", "저는"])
        guard let period = MiniActivityQuestion.Period(&s, now: now, calendar: calendar) else { return nil }
        _ = take(["내가", "제가"])
        func takeCategory() -> String? {
            guard let pair = MiniLedgerQuestion.categoryNames.first(where: { s.hasPrefix($0.0) }) else { return nil }
            s.removeFirst(pair.0.count)
            _ = take(["으로", "로", "에서", "에", "만"])
            return pair.1.rawValue
        }
        let category = takeCategory()
        let individual = take(["개별결제금액", "개별결제", "개별", "건당", "한건에", "한번에", "결제한건"]) != nil
        let daily = take(["하루에", "하루", "일일", "일별"]) != nil
        let categoryID = category ?? takeCategory()
        let total = take(["총지출액", "총지출", "지출합계", "합계", "총액", "총"]) != nil
        guard !individual || (!daily && !total) else { return nil }
        if individual || total || daily, s.hasPrefix("이"),
           s.dropFirst().first?.isNumber == true || s.hasPrefix("이이") || s.hasPrefix("이정확히") || s.hasPrefix("이딱") {
            s.removeFirst()
        }
        if total { _ = take(["가", "는", "은"]) }
        let exact = take(["정확히", "딱"]) != nil
        guard let won = s.firstIndex(of: "원"), let amount = LedgerSpokenExpense.wonValue(String(s[..<won])) else { return nil }
        s.removeSubrange(...won)
        let priced = take(["짜리"]) != nil
        let comparison: Comparison
        switch take(["이상", "이하", "초과", "미만", "넘게", "보다더", "보다적게"]) {
        case "이상": comparison = .atLeast
        case "이하": comparison = .atMost
        case "초과", "넘게", "보다더": comparison = .over
        case "미만", "보다적게": comparison = .under
        default: comparison = .equal
        }
        guard !exact || comparison == .equal else { return nil }
        _ = take(["을", "를", "인", "이었던", "이던"])
        let trailingDay = take(["하루합계", "하루총지출", "하루", "일일"]) != nil
        let whenFirst = take(["언제"]) != nil
        let action = take(["지출을한", "지출했던", "지출한", "결제를한", "결제했던", "결제한", "결제내역", "사용했던", "사용한", "썼던", "썼는지", "썼나요", "썼어", "썼지", "결제했어", "결제했지", "지출했어", "쓴", "결제", "지출"])
        let dateWord = take(["날짜", "날", "일자"]) != nil
        if dateWord { _ = take(["에는", "이", "은", "을", "를", "가", "는", "좀"]) }
        _ = take(["좀"])
        let ask = s.wholeMatch(of: #/^(?:언제(?:냐고|냐|지|야|였더라|더라|였지|였어|인가요|예요|인지(?:알려줘|찾아줘)?)?|찾아봐|찾아줘|알려줘|보여줘|있나|있니|있어|있었나|있나요)$/#) != nil
        let inverted = whenFirst && action != nil && (s.isEmpty || s == "알려줘" || s == "찾아줘")
        guard inverted || (dateWord && s.isEmpty) || (ask && (dateWord || action != nil || daily || total || individual || priced)) else { return nil }
        let isDay = daily || total || trailingDay
        guard !(isDay && (individual || priced)) else { return nil }
        let target: Target = isDay || (!individual && !priced && comparison != .equal) ? .day : .payment
        return Self(amount: amount, target: target, comparison: comparison, relative: period.relative,
                    categoryID: categoryID, from: period.from, to: period.to)
    }
}
