import Foundation
import TaptionAssistantKit
import TaptionLedgerCore

/// 금액이 있다는 이유만으로 결제 확인 질문을 새 지출로 처리하지 않는다.
struct MiniLedgerQuestion: Sendable {
    var query: AssistantRecordQuery
    var threshold: Double?
    var inclusive = false
    var compareYesterday = false

    /// 지원하지 않는 조건이 붙은 금액 질문은 등록이나 자동 전송으로 넘기지 않는다.
    static func needsClarification(_ text: String) -> Bool {
        let s = AssistantRecordQueryEngine.LocalQuestion.compact(text)
        if s.contains("원"), ["언제", "날짜", "쓴날", "결제한날", "지출한날", "찾아봐", "있나"].contains(where: s.contains) { return true }
        guard ["지출", "결제", "썼", "쓴돈", "수입", "원넘", "원이상"].contains(where: s.contains),
              !["기록해", "저장해", "추가해", "등록해"].contains(where: s.contains) else { return false }
        return text.contains("?") || text.contains("？") ||
            ["얼마", "합계", "내역", "총액", "넘게", "보다더", "몇건"].contains(where: s.contains)
    }

    static func parse(_ text: String) -> Self? {
        let questionMark = text.contains("?") || text.contains("？")
        var s = AssistantRecordQueryEngine.LocalQuestion.compact(text)
        guard !s.isEmpty, s.count <= 100 else { return nil }
        if s.hasPrefix("내가") { s.removeFirst(2) }
        else if s.hasPrefix("나") { s.removeFirst() }
        if s.hasPrefix("오늘어제보다") || s.hasPrefix("어제보다") || s == "어제와비교" {
            guard ["오늘어제보다더썼어", "어제보다더썼어", "어제와비교"].contains(s) else { return nil }
            return Self(query: .init(kind: .ledger, aggregation: .sum, relative: .today), compareYesterday: true)
        }
        let relative = MiniRecordQuestion.takePeriod(&s)
        if let m = s.wholeMatch(of: #/^(커피|카페|점심|택시비)?([0-9]+(?:,[0-9]{3})*(?:\.[0-9]+)?)(만|천)?원(넘게|초과|이상)?(?:을|이나)?(?:결제했어|썼어|결제했지|썼지|결제했나요|썼나요)$/#),
           let number = Double(m.2.replacingOccurrences(of: ",", with: "")) {
            let amount = number * (m.3 == "만" ? 10_000 : m.3 == "천" ? 1_000 : 1)
            guard amount > 0, amount < 1e10 else { return nil }
            let keyword = m.1.map(String.init)
            if let comparison = m.4 {
                return Self(query: .init(kind: .ledger, aggregation: .sum, relative: relative ?? .today, keyword: keyword),
                            threshold: amount, inclusive: comparison == "이상")
            }
            guard questionMark || s.hasSuffix("나요") || s.hasSuffix("지") else { return nil }
            return Self(query: .init(kind: .ledger, relative: relative ?? .today, keyword: keyword, amount: amount))
        }
        guard !["저장", "추가", "기록해", "등록", "짜줘", "메모", "수정", "삭제"].contains(where: s.contains),
              !s.contains(where: \.isNumber) else { return nil }
        // 알 수 없는 기간·가게·항목을 지운 채 장부 전체 합계를 답하지 않는다.
        let starts = ["내가쓴", "내소비", "쓴", "지출", "총", "소비", "돈", "결제", "수입", "번돈", "사용한금액",
                      "얼마", "밥값", "식비", "교통비", "커피"]
        guard starts.contains(where: s.hasPrefix) else { return nil }
        let income = s.contains("수입") || s.contains("번돈")
        let category: LedgerCategory? = s.contains("식비") || s.contains("밥값") ? .food :
            s.contains("교통비") ? .transport : nil
        let keyword = s.contains("커피") ? "커피" : nil
        let financial = ["지출", "쓴돈", "쓴금액", "쓴내역", "결제", "소비", "사용한금액", "썼", "돈을", "쓴거"].contains(where: s.contains)
        guard financial || income || category != nil || keyword != nil else { return nil }
        guard ["얼마", "합계", "총액", "합산", "합쳐", "내역", "목록", "몇건", "알려", "궁금", "보여", "찾아", "기록있", "총지출"].contains(where: s.contains)
        else { return nil }
        guard !["내일", "작년", "다음", "지난", "저번", "그날", "그때", "어디", "언제", "에서", "보다"].contains(where: s.contains) else { return nil }
        let list = ["내역", "목록", "찾아", "기록있"].contains(where: s.contains)
        let aggregation: AssistantRecordQuery.Aggregation = s.contains("몇건") ? .count : list ? .list : .sum
        return Self(query: .init(kind: .ledger, aggregation: aggregation, relative: relative ?? .today,
                                 keyword: keyword, categoryID: category?.rawValue, income: income))
    }
}
