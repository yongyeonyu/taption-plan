import Foundation
import TaptionAssistantKit

/// 금액 조건으로 지출 날짜를 찾는 후속 질문.
struct ExpenseDateQuestion: Equatable, Sendable {
    enum Target: Sendable { case payment, day }
    enum Comparison: Sendable { case equal, atLeast, atMost, over, under }

    var amount: Double
    var target: Target
    var comparison: Comparison
    var relative: AssistantRecordQuery.Relative?

    static func parse(_ text: String) -> Self? {
        var s = AssistantRecordQueryEngine.LocalQuestion.compact(text)
        guard !s.isEmpty, s.count <= 120 else { return nil }
        let dateRequest = ["언제", "날짜", "날", "찾아봐", "찾아줘", "있나", "있어", "있었", "몇일"].contains { s.contains($0) }
        guard dateRequest else { return nil }

        let relative = MiniRecordQuestion.takePeriod(&s)
        let explicitPayment = ["개별", "건당", "한건", "한번", "결제"].contains { s.contains($0) } &&
            !s.contains("하루총") && !s.contains("일총")
        let dayTotal = s.contains("하루총") || s.contains("일총") || s.contains("하루에") && s.contains("총지출")
        let target: Target = explicitPayment && !dayTotal ? .payment : .day
        let comparison: Comparison
        if s.contains("이상") { comparison = .atLeast }
        else if s.contains("이하") { comparison = .atMost }
        else if s.contains("초과") || s.contains("넘게") || s.contains("보다더") { comparison = .over }
        else if s.contains("미만") || s.contains("보다적게") { comparison = .under }
        else { comparison = .equal }
        guard let amount = amountValue(in: s), amount > 0, amount < 1e10 else { return nil }
        return Self(amount: amount, target: target, comparison: comparison, relative: relative)
    }

    private static func amountValue(in text: String) -> Double? {
        if let match = text.firstMatch(of: /([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]+)?)(만|천)?원/) {
            let base = Double(String(match.1).replacingOccurrences(of: ",", with: "")) ?? 0
            let suffix = String(match.2 ?? "")
            return base * (suffix == "만" ? 10_000 : suffix == "천" ? 1_000 : 1)
        }
        let words = text.replacingOccurrences(of: " ", with: "")
        let units: [Character: Double] = ["만": 10_000, "천": 1_000, "백": 100, "십": 10]
        var total = 0.0
        var small = 0.0
        var found = false
        for ch in words {
            if let digit = ["영": 0, "일": 1, "이": 2, "삼": 3, "사": 4, "오": 5, "육": 6, "칠": 7, "팔": 8, "구": 9][ch] {
                small = small * 10 + Double(digit); found = true
            } else if let unit = units[ch], found || small > 0 {
                total += (small == 0 ? 1 : small) * unit; small = 0; found = true
            }
        }
        return found ? total + small : nil
    }
}
