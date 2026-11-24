import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore

/// 상단 통합 검색의 「내 기록」 부분(AIG1122A01 Step 4, 설계서 8절).
/// 단어를 치면 일정·다녀온 곳·메모·가계부를 기기 안에서만 찾는다. 모델을 부르지 않으므로 무료·무제한이고 쿼터를 쓰지 않는다.
/// 문장형 질문(「지난달 주차비 얼마 썼지?」)은 `looksLikeQuestion`으로 알아보고, 화면이 [✨ AI에게 물어보기]를 앞에 둔다.
enum MapHomeRecordSearch {
    enum Kind: String, CaseIterable, Sendable { case schedule, visit, memo, ledger }

    struct Hit: Identifiable, Equatable, Sendable {
        var id: String
        var kind: Kind
        var title: String
        var detail: String
        var date: Date
    }

    struct Section: Equatable, Sendable {
        var kind: Kind
        var hits: [Hit]
        /// 찾은 지출 전부의 합(원). 가계부 칸에서만.
        var totalKRW: Double?
        /// 줄이기 전 찾은 수.
        var count: Int
    }

    static let perSection = 3
    static let minimumQuery = 1

    /// 검색 목록 높이에 들어갈 줄 수: 칸마다 제목 1줄 + 결과, 「여행 팩·도시」 칸(결과가 있을 때만), [AI에게 물어보기] 줄.
    static func rowCount(sections: [Section], tripHits: Int, showsAskAI: Bool) -> Int {
        sections.reduce(0) { $0 + $1.hits.count + 1 } + (tripHits > 0 ? tripHits + 1 : 0) + (showsAskAI ? 1 : 0)
    }

    /// 검색어를 공백으로 나눈 조각이 모두 들어 있으면 맞는다(띄어쓰기·대소문자 무시).
    static func tokens(_ query: String) -> [String] {
        query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init).filter { !$0.isEmpty }
    }

    static func matches(_ tokens: [String], _ fields: [String?]) -> Bool {
        guard !tokens.isEmpty else { return false }
        let hay = fields.compactMap { $0?.lowercased().replacingOccurrences(of: " ", with: "") }.joined(separator: "\u{1F}")
        return tokens.allSatisfy { hay.contains($0) }
    }

    static func search(
        _ query: String,
        plans: [PlanRecord],
        stays: [PlaceStay],
        memos: [ActionMemo],
        ledger: [LedgerEntry],
        language: MapHomeLanguage,
        limit: Int = perSection
    ) -> [Section] {
        let keys = tokens(query)
        guard keys.joined().count >= minimumQuery else { return [] }
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(language.locale)
        let moment = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(language.locale)
        var sections: [Section] = []

        let plansFound = plans.filter { $0.status != .skipped && matches(keys, [$0.title, $0.place?.name, $0.subCategoryName, $0.middleCategoryName]) }
            .sorted { $0.span.start > $1.span.start }
        if !plansFound.isEmpty {
            sections.append(Section(kind: .schedule, hits: plansFound.prefix(limit).map {
                Hit(id: "plan:\($0.id)", kind: .schedule, title: $0.title, detail: [$0.span.start.formatted(moment), $0.place?.name].compactMap { $0 }.joined(separator: " · "), date: $0.span.start)
            }, count: plansFound.count))
        }

        // 다녀온 곳은 같은 이름을 한 줄로 묶고 마지막으로 간 날을 보인다.
        var latest: [String: (stay: PlaceStay, visits: Int)] = [:]
        for stay in stays where !stay.displayName.isEmpty && matches(keys, [stay.displayName, stay.buildingName]) {
            let key = stay.displayName
            if let found = latest[key] {
                latest[key] = (found.stay.span.start >= stay.span.start ? found.stay : stay, found.visits + 1)
            } else {
                latest[key] = (stay, 1)
            }
        }
        let visits = latest.values.sorted { $0.stay.span.start > $1.stay.span.start }
        if !visits.isEmpty {
            sections.append(Section(kind: .visit, hits: visits.prefix(limit).map { item in
                let times = language.text("\(item.visits)번", "\(item.visits)×")
                return Hit(id: "stay:\(item.stay.id)", kind: .visit, title: item.stay.displayName, detail: item.stay.span.start.formatted(day) + " · " + times, date: item.stay.span.start)
            }, count: visits.count))
        }

        let memosFound = memos.filter { matches(keys, [$0.text]) }.sorted { $0.occurredAt > $1.occurredAt }
        if !memosFound.isEmpty {
            sections.append(Section(kind: .memo, hits: memosFound.prefix(limit).map {
                Hit(id: "memo:\($0.id)", kind: .memo, title: String($0.text.prefix(60)).replacingOccurrences(of: "\n", with: " "), detail: $0.occurredAt.formatted(day), date: $0.occurredAt)
            }, count: memosFound.count))
        }

        let ledgerFound = ledger.filter { $0.canceledAt == nil && matches(keys, [$0.title, $0.place, $0.note]) }.sorted { $0.occurredAt > $1.occurredAt }
        if !ledgerFound.isEmpty {
            let spent = ledgerFound.filter { $0.kind == .expense }
            let total = spent.reduce(0.0) { $0 + ($1.amountKRW ?? ($1.currency == "KRW" ? $1.amount : 0)) }
            sections.append(Section(kind: .ledger, hits: ledgerFound.prefix(limit).map {
                let amount = $0.amount.formatted(.number.precision(.fractionLength(0...2))) + " " + $0.currency
                return Hit(id: "ledger:\($0.id)", kind: .ledger, title: $0.title, detail: [amount, $0.occurredAt.formatted(day)].joined(separator: " · "), date: $0.occurredAt)
            }, totalKRW: spent.isEmpty ? nil : total, count: ledgerFound.count))
        }
        return sections
    }

    static let questionWords = [
        "얼마", "언제", "어디", "뭐였", "무엇", "몇 ", "몇번", "몇 번", "지난", "어제", "그저께", "합계", "총", "썼지", "갔지", "했지", "알려", "찾아",
        "how much", "how many", "when ", "where ", "what ", "which ", "last ", "total",
    ]

    /// 문장형 질문인지(집계·조건·추론). 맞으면 [✨ AI에게 물어보기]를 맨 앞에 둔다. 단어 검색은 그대로 무료로 돈다.
    static func looksLikeQuestion(_ query: String) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.count >= 4 else { return false }
        if text.hasSuffix("?") || text.hasSuffix("？") { return true }
        if questionWords.contains(where: { text.contains($0) }) { return true }
        return tokens(text).count >= 4
    }
}
