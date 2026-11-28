import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 일정 제목 → 상세활동(CAL1103A01). 사용자가 고른 값 > 단어 규칙 순서다.
public enum CalendarTitleClassification: Sendable {
    public enum Origin: Equatable, Sendable { case user, rule }

    public struct Verdict: Equatable, Sendable {
        public var detailID: String?
        public var origin: Origin

        public init(
            detailID: String? = nil,
            origin: Origin
        ) {
            self.detailID = detailID
            self.origin = origin
        }
    }

    public struct Resolved: Sendable {
        public var detail: RecordClassificationDetail
        public var categoryID: String
        public var evidence: String

        public init(
            detail: RecordClassificationDetail,
            categoryID: String,
            evidence: String
        ) {
            self.detail = detail
            self.categoryID = categoryID
            self.evidence = evidence
        }
    }

    private static let evidencePrefix = "일정 제목 "

    public static func key(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 일정으로 고를 수 있는 상세활동. 이동·수면·미확인과 경로·휴식·걷기는 일정 제목으로 정하지 않는다.
    public static var selectableCategories: [RecordClassificationCategory] {
        RecordClassificationCatalog.categories.compactMap { category in
            guard !["movement", "unconfirmed"].contains(category.id) else { return nil }
            var value = category
            value.details = category.details.filter { detail in
                detail.automaticOnly != true && detail.behavior != "walking" && !detail.id.hasSuffix(".route")
                    && (detail.behavior != "stationary" || detail.id.hasSuffix(".rest"))
            }
            return value.details.isEmpty ? nil : value
        }
    }

    public static var selectableDetailIDs: [String] { selectableCategories.flatMap { $0.details.map(\.id) } }

    private static let rules: [(detailID: String, korean: [String], english: Set<String>)] = [
        ("work.meeting", ["회의", "미팅", "면담", "스탠드업"], ["meeting", "standup", "sync", "1:1"]),
        ("health.hospital", ["병원", "진료", "치과", "검진", "한의원", "피부과", "내과"], ["hospital", "clinic", "dentist"]),
        ("health.salon", ["미용실", "헤어", "커트", "네일"], ["salon", "haircut"]),
        ("study.academy", ["학원"], ["academy"]),
        ("study.academy", ["수업", "강의", "세미나"], ["class", "lecture", "seminar"]),
        ("eating.coffee", ["커피", "티타임", "카페"], ["coffee", "cafe"]),
        ("eating.meal", ["점심", "저녁", "아침", "식사", "회식", "브런치"], ["lunch", "dinner", "breakfast", "brunch"]),
        ("housework.groceries", ["장보기", "마트"], ["groceries"]),
        ("housework.laundry", ["빨래"], ["laundry"]),
        ("housework.cooking", ["요리"], ["cooking"]),
        ("housework.dishes", ["설거지"], ["dishes"]),
        ("housework.chores", ["청소", "집안일"], ["chores"]),
        ("health.meditation", ["명상"], ["meditation"]),
        ("hobby.reading", ["독서"], ["reading"]),
        ("activity.date", ["데이트"], ["date"]),
        ("activity.family", ["가족", "부모님", "엄마", "아빠"], ["family"]),
        ("activity.friends", ["친구", "모임"], ["friends"]),
        ("activity.phoneCall", ["통화", "전화"], ["call"]),
        // 공연·영화(ICN1119A06). 앞의 규칙(친구·가족·데이트)에 걸리지 않은 제목만 온다.
        ("activity.performanceMovie",
         ["공연", "내한공연", "콘서트", "뮤지컬", "연극", "오페라", "클래식", "리사이틀", "영화", "시사회", "아트센터", "예술의전당", "세종문화회관", "cgv", "메가박스", "롯데시네마"],
         ["concert", "show", "musical", "opera", "theater", "theatre", "movie", "cinema", "film", "recital"])
    ]

    public static func ruleDetailID(for title: String) -> String? {
        let text = key(title)
        let tokens = Set(text.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "-" }).map(String.init))
        return rules.first { rule in
            rule.korean.contains(where: text.contains) || !rule.english.isDisjoint(with: tokens)
        }?.detailID
    }

    public static func verdict(for title: String, stored: [String: CalendarTitleDetail]) -> Verdict? {
        if let value = stored[key(title)] { return Verdict(detailID: value.detailID, origin: .user) }
        // 서버 규칙(AIX1114A01 P3): 사용자가 기기에서 정한 것 다음, 앱의 낱말 표보다 먼저.
        if let learned = RuleEngine.calendarTitle(title, rules: AssistantRuleSnapshot.rules) { return Verdict(detailID: learned.detailID, origin: .user) }
        return ruleDetailID(for: title).map { Verdict(detailID: $0, origin: .rule) }
    }

    /// 사용자가 "분류 안 함"으로 정한 일정은 회의 판정의 근거로도 쓰지 않는다.
    public static func counted(_ events: [CalendarRecord], stored: [String: CalendarTitleDetail]) -> [CalendarRecord] {
        guard !stored.isEmpty else { return events }
        return events.filter {
            stored[key($0.title)].map { $0.detailID != nil } ?? true
        }
    }

    /// 그 장소에서 믿어도 되는 상세활동. 자동 판정은 등록 장소의 성격과 어긋나면 쓰지 않고
    /// 사용자가 고른 값만 장소보다 앞선다. 집에서 "병원" 일정이면 실제로 가지 않은 것이다.
    public static func detail(
        for title: String,
        stored: [String: CalendarTitleDetail],
        at place: FrequentPlaceKind?
    ) -> Resolved? {
        guard let verdict = verdict(for: title, stored: stored), let id = verdict.detailID,
              let categoryID = id.split(separator: ".").first.map(String.init),
              let detail = RecordClassificationCatalog.categories.first(where: { $0.id == categoryID })?
                .details.first(where: { $0.id == id }),
              verdict.origin == .user || fits(id, categoryID: categoryID, at: place) else { return nil }
        let origin = switch verdict.origin {
        case .user: "직접 정함"
        case .rule: "단어 규칙"
        }
        return Resolved(detail: detail, categoryID: categoryID, evidence: "\(evidencePrefix)'\(title)' · \(origin)")
    }

    /// 일정 제목이 든 근거. 일정은 기기 밖으로 내보내지 않으므로 iCloud 스냅샷과 구글 연결 해제 때 지운다.
    public static func withoutCalendarTitleEvidence(_ evidence: [String]) -> [String] {
        evidence.filter { item in !titleEvidencePrefixes.contains { item.hasPrefix($0) } }
    }

    /// 체류 판정이 남기는 일정 제목 근거도 같이 뺀다(GOO1106A01).
    public static let titleEvidencePrefixes = [evidencePrefix, "식사 일정 '", "캘린더 일정 '", "일정 '"]

    private static let awayFromHomeDetails: Set<String> = [
        "health.hospital", "health.salon", "study.academy", "housework.groceries", "activity.friends", "activity.date", "activity.performanceMovie"
    ]

    private static func fits(_ id: String, categoryID: String, at place: FrequentPlaceKind?) -> Bool {
        switch place {
        case nil, .custom: true
        case .home: !awayFromHomeDetails.contains(id)
        case .company: categoryID == "work"
        case .school, .academy: categoryID == "study"
        case .exercise: false
        case .restaurant: categoryID == "eating"
        case .hobby: categoryID == "hobby"
        }
    }

    /// 일정이 생기거나 지워지거나 제목 분류를 고치면 잠긴 자동 분류도 따라간다. 사용자가 고친 기록은 그대로다.
    public static func freshWins(previous: ActualRecord, candidate: ActualRecord) -> Bool {
        previous.source == .location && candidate.source == .location
            && !previous.manuallyCorrected && !ActualRecord.userOwned(previous)
            && (isCalendarDerived(previous) || isCalendarDerived(candidate))
    }

    public static func isCalendarDerived(_ actual: ActualRecord) -> Bool {
        actual.evidence.contains(where: isCalendarEvidence)
    }

    public static func isCalendarEvidence(_ text: String) -> Bool {
        text.hasPrefix(evidencePrefix) || text.hasPrefix("캘린더 일정 ")
    }
}
