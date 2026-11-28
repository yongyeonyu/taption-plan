import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
import TaptionDayEngine
import TaptionRules
import TaptionAssistantProtocol
import TaptionWatchSync

extension LedgerEntry {
    /// 가계부 순서: 최신이 위. 같은 시각이면 나중에 만든 것, 그래도 같으면 id로 정해 읽을 때마다 같은 순서다(HOF1118A01).
    public static func newestFirst(_ a: LedgerEntry, _ b: LedgerEntry) -> Bool {
        if a.occurredAt != b.occurredAt { return a.occurredAt > b.occurredAt }
        if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }
}

/// 분류의 화면 이름과 글에서 짐작하기. 값 타입은 `TaptionLedgerCore`에 있다.
extension LedgerCategory {
    public func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .food: language.text("식비", "Food")
        case .cafe: language.text("카페·간식", "Cafe")
        case .transport: language.text("교통", "Transport")
        case .shopping: language.text("쇼핑", "Shopping")
        case .living: language.text("생활", "Living")
        case .health: language.text("의료·건강", "Health")
        case .culture: language.text("문화·여가", "Leisure")
        case .travel: language.text("여행", "Travel")
        case .lodging: language.text("숙소", "Lodging")
        case .education: language.text("교육", "Education")
        case .gift: language.text("선물·경조사", "Gifts")
        case .salary: language.text("급여", "Salary")
        case .other: language.text("기타", "Other")
        }
    }

    /// 글에서 분류를 짐작한다(결제 문자·영수증·AI). 모르면 기타.
    public static func guess(_ text: String) -> LedgerCategory {
        // 서버 규칙이 먼저다(AIX1114A01 P3): 사용자가 정한 것, 그다음 AI가 배운 것, 그다음 아래 표.
        if let learned = RuleEngine.merchantCategory(merchant: text, text: text, rules: AssistantRuleSnapshot.rules),
           let category = LedgerCategory(rawValue: learned.category) { return category }
        let lower = text.lowercased() + " "
        let table: [(LedgerCategory, [String])] = [
            (.culture, ["cgv", "메가박스", "롯데시네마", "영화", "넷플릭스", "공연", "netflix"]),
            (.shopping, ["메가마트"]),
            (.food, ["전기구이"]),
            (.cafe, ["카페", "커피", "스타벅스", "투썸", "이디야", "메가커피", "메가mgc", "빽다방", "베이커리", "파리바게뜨", "cafe", "coffee", "starbucks"]),
            (.transport, ["택시", "카카오t", "버스", "지하철", "코레일", "ktx", "srt", "주유", "티머니", "교통", "taxi", "uber"]),
            (.food, ["식당", "치킨", "피자", "배달의민족", "배민", "요기요", "쿠팡이츠", "국밥", "김밥", "맥도날드", "버거", "restaurant"]),
            (.shopping, ["쿠팡", "11번가", "지마켓", "무신사", "올리브영", "다이소", "백화점", "마트", "이마트", "홈플러스", "amazon"]),
            (.living, ["편의점", "gs25", "cu ", "씨유", "세븐일레븐", "관리비", "통신", "전기", "가스", "수도"]),
            // 「○○통증의학과」처럼 병원·의원이 안 붙은 진료과 이름도 의료·건강이다(HLT1114A01, 대표 신고).
            (.health, ["병원", "약국", "의원", "치과", "의학과", "외과", "내과", "피부과", "이비인후과", "소아과", "산부인과", "비뇨기과", "한의", "클리닉", "메디컬", "검진", "pharmacy", "hospital", "clinic"]),
            (.lodging, ["호텔", "모텔", "에어비앤비", "숙소", "hotel", "airbnb"]),
            (.travel, ["항공", "공항", "면세", "airline"]),
        ]
        return table.first { _, words in words.contains { lower.contains($0) } }?.0 ?? .other
    }
}
