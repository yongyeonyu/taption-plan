import Foundation
import TaptionAssistantKit
import TaptionLedgerCore

/// 기기 장부로만 답할 수 있는 짧은 한국어 지출 조회를 정규화한다.
struct MiniLedgerQuestion {
    var query: AssistantRecordQuery
    var threshold: Double? = nil
    var compareYesterday: Bool = false

    static func parse(_ text: String) -> Self? {
        let s = text.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{3000}", with: "")
        guard !s.isEmpty else { return nil }
        let normalized = s.replacingOccurrences(of: "얼마나", with: "얼마")
        let inquiry = ["얼마", "합계", "총지출", "지출", "쓴돈", "쓴금액", "결제했어", "썼어", "넘게", "이상", "보다더"].contains { normalized.contains($0) }
        guard inquiry, !isWrite(normalized) else { return nil }

        let relative: AssistantRecordQuery.Relative?
        if normalized.contains("최근7일") { relative = .last7d }
        else if normalized.contains("지난주") || normalized.contains("저번주") { relative = .lastWeek }
        else if normalized.contains("이번주") { relative = .thisWeek }
        else if normalized.contains("지난달") { relative = .lastMonth }
        else if normalized.contains("이번달") { relative = .thisMonth }
        else if normalized.contains("어제") { relative = .yesterday }
        else { relative = .today }

        let income = normalized.contains("수입") || normalized.contains("번돈")
        let keyword = categoryKeyword(normalized)
        let amount = exactAmount(in: normalized)
        let threshold = thresholdAmount(in: normalized)
        let compare = normalized.contains("어제보다") || normalized.contains("어제와비교")
        let aggregation: AssistantRecordQuery.Aggregation = amount == nil && threshold == nil ? .sum : (amount == nil ? .sum : .list)
        let query = AssistantRecordQuery(kind: .ledger, aggregation: aggregation, relative: relative,
                                         keyword: keyword, amount: amount, income: income)
        return Self(query: query, threshold: threshold, compareYesterday: compare)
    }

    private static func isWrite(_ s: String) -> Bool {
        if s.hasPrefix("메모") || s.contains("추가해") || s.contains("기록해") { return true }
        return s.contains("샀어") && !s.contains("얼마") && !s.contains("지출")
    }

    private static func categoryKeyword(_ s: String) -> String? {
        for (word, value) in [("밥값", "식비"), ("식비", "식비"), ("교통비", "교통비"), ("커피", "커피")] where s.contains(word) { return value }
        return nil
    }

    private static func exactAmount(in s: String) -> Double? {
        guard s.contains("결제했어") || s.contains("썼어") else { return nil }
        return amount(in: s)
    }

    private static func thresholdAmount(in s: String) -> Double? {
        guard s.contains("넘게") || s.contains("이상") || s.contains("초과") else { return nil }
        return amount(in: s)
    }

    private static func amount(in s: String) -> Double? {
        let pattern = #"([0-9]+(?:\.[0-9]+)?)(만|천|원)?"#
        guard let match = s.range(of: pattern, options: .regularExpression),
              let number = Double(s[match].filter { $0.isNumber || $0 == "." }) else { return nil }
        if s[match].contains("만") { return number * 10_000 }
        if s[match].contains("천") { return number * 1_000 }
        return number
    }
}
