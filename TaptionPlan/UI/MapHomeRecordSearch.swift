import CoreLocation
import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore

/// 상단 통합 검색의 「내 기록」 부분(AIG1122A01 Step 4, 설계서 8절).
/// 단어를 치면 일정·다녀온 곳·메모·가계부를 기기 안에서만 찾는다. 모델을 부르지 않으므로 무료·무제한이고 쿼터를 쓰지 않는다.
/// 문장형 질문(「지난달 주차비 얼마 썼지?」)은 `looksLikeQuestion`으로 알아보고, 화면이 [✨ AI에게 물어보기]를 앞에 둔다.
enum MapHomeRecordSearch {
    enum Kind: String, CaseIterable, Sendable { case schedule, visit, move, memo, ledger }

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

    static func sameNameVisit(_ names: [String?], sections: [Section]) -> Hit? {
        let normalized = Set(names.compactMap { $0 }.map { tokens($0).joined() }.filter { $0.count >= 2 })
        return sections.first { $0.kind == .visit }?.hits.first { normalized.contains(tokens($0.title).joined()) }
    }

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

    private struct StayName: Hashable { var display: String; var building: String?; var cell: String? }

    static func visitTitle(_ stay: PlaceStay) -> String {
        if !stay.displayName.isEmpty { return stay.displayName }
        return stay.buildingName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func search(
        _ query: String,
        plans: [PlanRecord],
        stays: [PlaceStay],
        memos: [ActionMemo],
        ledger: [LedgerEntry],
        calendarEvents: [CalendarRecord] = [],
        travel: [TravelSegment] = [],
        regions: [String: String] = [:],
        language: MapHomeLanguage,
        limit: Int = perSection
    ) -> [Section] {
        let keys = tokens(query)
        guard keys.joined().count >= minimumQuery else { return [] }
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted).locale(language.locale)
        let moment = Date.FormatStyle(date: .abbreviated, time: .shortened).locale(language.locale)
        var sections: [Section] = []

        // 「내 일정」: 앱 일정과 캘린더 일정(AIG1126A01 [11])을 함께 최근 것부터. 캘린더 일정은 캘린더 이름을 붙인다.
        let planHits = plans.filter { $0.status != .skipped && matches(keys, [$0.title, $0.place?.name, $0.subCategoryName, $0.middleCategoryName]) }.map {
            Hit(id: "plan:\($0.id)", kind: .schedule, title: $0.title, detail: [$0.span.start.formatted(moment), $0.place?.name].compactMap { $0 }.joined(separator: " · "), date: $0.span.start)
        }
        let eventHits = calendarEvents.filter { !$0.title.isEmpty && $0.isCancelled != true && matches(keys, [$0.title, $0.calendarTitle]) }.map {
            Hit(id: "event:\($0.id)", kind: .schedule, title: $0.title,
                detail: [$0.isAllDay ? $0.span.start.formatted(day) : $0.span.start.formatted(moment), $0.calendarTitle].filter { !$0.isEmpty }.joined(separator: " · "),
                date: $0.span.start)
        }
        let scheduleFound = (planHits + eventHits).sorted { $0.date > $1.date }
        if !scheduleFound.isEmpty {
            sections.append(Section(kind: .schedule, hits: Array(scheduleFound.prefix(limit)), count: scheduleFound.count))
        }

        // 다녀온 곳은 같은 이름을 한 줄로 묶고 마지막으로 간 날을 보인다.
        var latest: [String: (stay: PlaceStay, visits: Int)] = [:]
        // 같은 이름이 수만 번 되풀이되므로 맞는지는 이름마다 한 번만 본다(PRF1202A01).
        var nameMatches: [StayName: Bool] = [:]
        for (index, stay) in stays.enumerated() {
            if index & 1_023 == 0, Task.isCancelled { return [] }
            let key = visitTitle(stay)
            guard !key.isEmpty else { continue }
            // 이름에 없으면 그 자리의 행정구역(시·구·동)으로도 찾는다(RGN1206A01). 「천안」 → 천안시에서 머문 곳들.
            let cell = regions.isEmpty ? nil : stay.point.map(StayRegionIndex.cellKey)
            let name = StayName(display: stay.displayName, building: stay.buildingName, cell: cell)
            let isMatch: Bool
            if let known = nameMatches[name] { isMatch = known } else {
                isMatch = matches(keys, [name.display, name.building, cell.flatMap { regions[$0] }])
                nameMatches[name] = isMatch
            }
            guard isMatch else { continue }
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
                // 마지막으로 머문 시간도 보인다(AIG1126A01 [12]).
                let stayed = duration(item.stay.span.duration, language: language)
                return Hit(id: "stay:\(item.stay.id)", kind: .visit, title: visitTitle(item.stay),
                           detail: [item.stay.span.start.formatted(day), stayed, times].compactMap { $0 }.joined(separator: " · "), date: item.stay.span.start)
            }, count: visits.count))
        }

        // 「내 이동」: 이동 수단 이름(「버스」·「bus」)이나 도착·출발 장소 이름으로 찾는다(AIG1126A01 [12]).
        let moveStayIDs = Set(travel.flatMap { [$0.fromPlaceID, $0.toPlaceID].compactMap { $0 } })
        let stayByID = moveStayIDs.isEmpty ? [:] : Dictionary(
            stays.lazy.filter { moveStayIDs.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if Task.isCancelled { return [] }
        let movesFound = travel.compactMap { segment -> (TravelSegment, String, String?, String?)? in
            let mode = MapHomeMovementEditOption.localizedTitle(for: segment.mode, language: language)
            let from = segment.fromPlaceID.flatMap { stayByID[$0]?.displayName }.flatMap { $0.isEmpty ? nil : $0 }
            let to = segment.toPlaceID.flatMap { stayByID[$0]?.displayName }.flatMap { $0.isEmpty ? nil : $0 }
            let english = MapHomeMovementEditOption.localizedTitle(for: segment.mode, language: .english)
            guard matches(keys, [mode, english, segment.mode.rawValue, from, to, segment.subwayRoute?.lineNames.joined(separator: " ")]) else { return nil }
            return (segment, mode, from, to)
        }.sorted { $0.0.span.start > $1.0.span.start }
        if !movesFound.isEmpty {
            sections.append(Section(kind: .move, hits: movesFound.prefix(limit).map { segment, mode, from, to in
                let path = [from, to].compactMap { $0 }.joined(separator: " → ")
                let km = segment.distanceMeters >= 100 ? (segment.distanceMeters / 1_000).formatted(.number.precision(.fractionLength(1))) + "km" : nil
                return Hit(id: "move:\(segment.id)", kind: .move, title: path.isEmpty ? mode : mode + " · " + path,
                           detail: [segment.span.start.formatted(moment), duration(segment.span.duration, language: language), km].compactMap { $0 }.joined(separator: " · "),
                           date: segment.span.start)
            }, count: movesFound.count))
        }

        // 메모는 글과 태그(#카페)로 찾고, 태그가 있으면 날짜 옆에 보인다(AIG1126A01 [12]).
        let memosFound = memos.filter { matches(keys, [$0.text]) }.sorted { $0.occurredAt > $1.occurredAt }
        if !memosFound.isEmpty {
            sections.append(Section(kind: .memo, hits: memosFound.prefix(limit).map {
                let tags = hashtags($0.text).prefix(3).joined(separator: " ")
                return Hit(id: "memo:\($0.id)", kind: .memo, title: String($0.text.prefix(60)).replacingOccurrences(of: "\n", with: " "),
                           detail: [$0.occurredAt.formatted(day), tags.isEmpty ? nil : tags].compactMap { $0 }.joined(separator: " · "), date: $0.occurredAt)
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

    /// 「1시간 20분」·「35분」. 1분이 안 되거나 모르면 nil.
    static func duration(_ seconds: TimeInterval, language: MapHomeLanguage) -> String? {
        let minutes = Int((seconds / 60).rounded())
        guard minutes >= 1 else { return nil }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return language.text("\(rest)분", "\(rest) min") }
        if rest == 0 { return language.text("\(hours)시간", "\(hours) h") }
        return language.text("\(hours)시간 \(rest)분", "\(hours) h \(rest) min")
    }

    /// 메모 글 속 「#태그」(앞뒤 문장부호 뺌, 같은 태그는 한 번).
    static func hashtags(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0.isWhitespace }).compactMap { word -> String? in
            guard word.hasPrefix("#") else { return nil }
            let tag = word.trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "#_")))
            guard tag.count >= 2, seen.insert(tag).inserted else { return nil }
            return tag
        }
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

/// 글자를 칠 때 앱 안 자료(내 기록·등록 장소·다녀온 곳·지하철역)를 메인 스레드 밖에서 한 번만 찾는다(PRF1202A01).
enum MapHomeLocalSearch {
    /// 이 값이 바뀌면 다시 찾는다. 검색어가 비면 찾지 않는다.
    struct Key: Equatable {
        var query = ""
        var snapshotRevision: UInt64 = 0
        var ledgerRevision = 0
        var language = MapHomeLanguage.korean
        /// 약 11m 단위. 제자리 GPS 흔들림으로 다시 찾지 않는다.
        var latitude: Int?
        var longitude: Int?

        static func grid(_ degrees: Double) -> Int { Int((degrees * 10_000).rounded()) }
    }

    struct Input: Sendable {
        var query: String
        var plans: [PlanRecord]
        var stays: [PlaceStay]
        var memos: [ActionMemo]
        var ledger: [LedgerEntry]
        var calendarEvents: [CalendarRecord]
        var travel: [TravelSegment]
        var frequentPlaces: [FrequentPlace]
        var origin: CLLocationCoordinate2D?
        var language: MapHomeLanguage
    }

    struct Output: Sendable {
        var sections: [MapHomeRecordSearch.Section] = []
        var places: [MapHomeSearchResult] = []
    }

    static func find(_ input: Input) -> Output {
        Output(
            sections: MapHomeRecordSearch.search(
                input.query, plans: input.plans, stays: input.stays, memos: input.memos, ledger: input.ledger,
                calendarEvents: input.calendarEvents, travel: input.travel,
                regions: StayRegionIndex.regions(for: input.stays), language: input.language
            ),
            places: MapHomeSearchPolicy.localMatches(
                input.query, places: input.frequentPlaces, visited: input.stays, origin: input.origin, language: input.language
            )
        )
    }

    /// 취소되면 nil. 다음 글자를 치면 앞의 찾기는 곧 멈춘다.
    @concurrent static func findInBackground(_ input: Input) async -> Output? {
        let output = find(input)
        return Task.isCancelled ? nil : output
    }
}
