import XCTest
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
@testable import TaptionPlan

/// AIG1122A01 Step 4: 상단 통합 검색의 「내 기록」 칸(기기 안, AI 없음)과 문장형 질문 가르기. 값은 모두 가짜다.
@MainActor
final class MapHomeRecordSearchTests: XCTestCase {
    func testRecordDayActionsRequireFinalPreparedSelection() {
        let day = Calendar.current.startOfDay(for: base)
        let other = day.addingTimeInterval(-1)
        func status(_ state: MapHomeRouteReadingsLoadState, _ snapshot: Date?,
                    preview: Bool = false, preparing: Bool = false) -> RecordDayFocus.RouteReadiness {
            RecordDayFocus.routeReadiness(day: day, state: state, completeDay: snapshot,
                                          isPreview: preview, preparing: preparing)
        }
        XCTAssertEqual(status(.failed(other), other), .waiting)
        XCTAssertEqual(status(.failed(day), day), .failed)
        XCTAssertEqual(status(.loading(day), day), .waiting)
        XCTAssertEqual(status(.loaded(other), day), .waiting)
        XCTAssertEqual(status(.loaded(day), other), .waiting)
        XCTAssertEqual(status(.loaded(day), nil), .waiting)
        XCTAssertEqual(status(.loaded(day), day, preview: true), .waiting)
        XCTAssertEqual(status(.loaded(day), day, preparing: true), .waiting)
        XCTAssertEqual(status(.loaded(day), day.addingTimeInterval(60)), .available)
    }

    private let base = Date(timeIntervalSince1970: 1_795_000_000)
    private func at(_ hours: Double) -> Date { base.addingTimeInterval(hours * 3_600) }

    func testKeywordFindsEverySectionWithoutTheModel() {
        let plans = [PlanRecord(title: "가짜 주차장 들르기", span: TimeSpan(start: at(1), end: at(2)), categoryID: "etc"),
                     PlanRecord(title: "회의", span: TimeSpan(start: at(3), end: at(4)), categoryID: "work")]
        let stays = [PlaceStay(placeKey: "p", displayName: "가짜 주차장", span: TimeSpan(start: at(-30), end: at(-29)), confidence: .high, isConfirmed: true),
                     PlaceStay(placeKey: "p", displayName: "가짜 주차장", span: TimeSpan(start: at(-5), end: at(-4)), confidence: .high, isConfirmed: true)]
        let memos = [ActionMemo(occurredAt: at(-2), kind: .idea, text: "가짜주차장 2층이 싸다")]
        let ledger = [LedgerEntry(occurredAt: at(-4), amount: 2_000, title: "가짜 주차장"),
                      LedgerEntry(occurredAt: at(-29), amount: 3_000, title: "가짜 주차장"),
                      LedgerEntry(occurredAt: at(-1), amount: 9_000, title: "점심")]
        let sections = MapHomeRecordSearch.search("가짜 주차장", plans: plans, stays: stays, memos: memos, ledger: ledger, language: .korean)
        XCTAssertEqual(sections.map(\.kind), [.schedule, .visit, .memo, .ledger])
        let visit = sections[1]
        XCTAssertEqual(visit.hits.count, 1, "같은 곳은 한 줄로 묶는다")
        XCTAssertTrue(visit.hits[0].detail.contains("2번"))
        XCTAssertEqual(visit.hits[0].date, at(-5))
        XCTAssertEqual(sections[3].totalKRW, 5_000)
        XCTAssertEqual(sections[3].hits.first?.date, at(-4), "최근 것이 먼저")
    }

    /// AIG1126A01 [11]: 캘린더 일정도 「내 일정」에 앱 일정과 섞여 최근 것부터. 취소된 일정은 뺀다.
    func testCalendarEventsJoinMySchedule() {
        let plans = [PlanRecord(title: "가짜 치과", span: TimeSpan(start: at(1), end: at(2)), categoryID: "etc")]
        let events = [CalendarRecord(id: "e1", calendarID: "c", title: "가짜 치과 예약", span: TimeSpan(start: at(5), end: at(6)), isAllDay: false, calendarTitle: "가짜 캘린더"),
                      CalendarRecord(id: "e2", calendarID: "c", title: "가짜 치과 취소", span: TimeSpan(start: at(7), end: at(8)), isAllDay: false, calendarTitle: "가짜 캘린더", isCancelled: true)]
        let sections = MapHomeRecordSearch.search("가짜 치과", plans: plans, stays: [], memos: [], ledger: [], calendarEvents: events, language: .korean)
        XCTAssertEqual(sections.map(\.kind), [.schedule])
        XCTAssertEqual(sections[0].hits.map(\.id), ["event:e1", "plan:\(plans[0].id)"])
        XCTAssertTrue(sections[0].hits[0].detail.contains("가짜 캘린더"))
        XCTAssertEqual(sections[0].count, 2)
    }

    func testAllTokensMustMatchAndCanceledEntriesAreLeftOut() {
        var canceled = LedgerEntry(occurredAt: at(0), amount: 1_000, title: "가짜 카페")
        canceled.canceledAt = at(1)
        let ledger = [canceled, LedgerEntry(occurredAt: at(0), amount: 4_500, title: "가짜 카페 라떼")]
        let sections = MapHomeRecordSearch.search("카페 라떼", plans: [], stays: [], memos: [], ledger: ledger, language: .korean)
        XCTAssertEqual(sections.first?.hits.count, 1)
        XCTAssertTrue(MapHomeRecordSearch.search("  ", plans: [], stays: [], memos: [], ledger: ledger, language: .korean).isEmpty)
    }

    func testQuestionsAreToldApartFromKeywords() {
        XCTAssertTrue(MapHomeRecordSearch.looksLikeQuestion("지난달 주차비 얼마 썼지?"))
        XCTAssertTrue(MapHomeRecordSearch.looksLikeQuestion("지난주 토요일에 간 카페 이름이 뭐였지"))
        XCTAssertTrue(MapHomeRecordSearch.looksLikeQuestion("how much did I spend on parking"))
        XCTAssertFalse(MapHomeRecordSearch.looksLikeQuestion("부평 주차장"))
        XCTAssertFalse(MapHomeRecordSearch.looksLikeQuestion("카페"))
    }

    func testMovesStayTimeAndMemoTags() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let home = PlaceStay(placeKey: "h", displayName: "가짜집", span: TimeSpan(start: start.addingTimeInterval(-7_200), end: start.addingTimeInterval(-600)), confidence: .high)
        let office = PlaceStay(placeKey: "o", displayName: "가짜회사", span: TimeSpan(start: start.addingTimeInterval(1_800), end: start.addingTimeInterval(1_800 + 4_800)), confidence: .high)
        let bus = TravelSegment(fromPlaceID: home.id, toPlaceID: office.id, mode: .bus, span: TimeSpan(start: start, end: start.addingTimeInterval(1_500)),
                                distanceMeters: 7_300, confidence: .high, evidence: [])
        let walk = TravelSegment(mode: .walking, span: TimeSpan(start: start.addingTimeInterval(-600), end: start), distanceMeters: 50, confidence: .high, evidence: [])
        let moves = MapHomeRecordSearch.search("버스", plans: [], stays: [home, office], memos: [], ledger: [], travel: [bus, walk], language: .korean)
        let move = moves.first { $0.kind == .move }?.hits.first
        XCTAssertEqual(move?.title, "버스 · 가짜집 → 가짜회사")
        XCTAssertTrue(move?.detail.contains("25분") == true)
        XCTAssertTrue(move?.detail.contains("7.3km") == true)
        XCTAssertEqual(MapHomeRecordSearch.search("가짜회사", plans: [], stays: [home, office], memos: [], ledger: [], travel: [bus], language: .korean).map(\.kind), [.visit, .move])

        let visit = MapHomeRecordSearch.search("가짜회사", plans: [], stays: [office], memos: [], ledger: [], language: .korean).first?.hits.first
        XCTAssertTrue(visit?.detail.contains("1시간 20분") == true)

        let memo = ActionMemo(occurredAt: start, kind: .idea, text: "가짜 라떼 맛집 #카페, #단골 #카페")
        let found = MapHomeRecordSearch.search("#카페", plans: [], stays: [], memos: [memo], ledger: [], language: .korean)
        XCTAssertEqual(found.first?.hits.first?.detail.hasSuffix("#카페 #단골"), true)
        XCTAssertEqual(MapHomeRecordSearch.hashtags("# #가짜 #가짜."), ["#가짜"])
        XCTAssertNil(MapHomeRecordSearch.duration(20, language: .korean))
        XCTAssertEqual(MapHomeRecordSearch.duration(3_600, language: .english), "1 h")
    }

    /// AIG1126A01 [6]: 활동 [+ 메모]의 시각은 그날 0시 + 분, 1440분은 23:59로 묶는다.
    func testActivityMemoInstantStaysOnTheDay() {
        var seoul = Calendar(identifier: .gregorian)
        seoul.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let day = seoul.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15))!
        let start = seoul.startOfDay(for: day)
        XCTAssertEqual(MapHomeView.activityMemoInstant(day: day, minute: 510, calendar: seoul), start.addingTimeInterval(510 * 60))
        XCTAssertEqual(MapHomeView.activityMemoInstant(day: day, minute: 1_440, calendar: seoul), start.addingTimeInterval(1_439 * 60))
        XCTAssertEqual(MapHomeView.activityMemoInstant(day: day, minute: -5, calendar: seoul), start)
    }

    /// PRF1202A01: 이름마다 한 번만 견주는 찾기가, 기록마다 견주던 옛 방식과 같은 이름·횟수를 낸다.
    func testRepeatedNamesFindTheSamePlacesAsComparingEveryRecord() async {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let stays = (0..<5_000).map { (index: Int) -> PlaceStay in
            let number: Int = index % 37
            let name: String = index % 41 == 0 ? "" : "가짜 장소 \(number)"
            let building: String? = index % 3 == 0 ? "가짜 빌딩 \(index % 11)" : nil
            let begin: Date = start.addingTimeInterval(Double(index) * 3_600)
            let latitude: Double = 10 + Double(number) / 100
            let point: GeoPoint? = index % 5 == 0 ? nil : GeoPoint(latitude: latitude, longitude: 20, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
            return PlaceStay(placeKey: "p\(number)", displayName: name, buildingName: building,
                             span: TimeSpan(start: begin, end: begin.addingTimeInterval(1_800)), confidence: .high, point: point)
        }
        for query in ["가짜 장소 7", "빌딩", "빌딩 3", "없는말", "장소"] {
            let keys = MapHomeRecordSearch.tokens(query)
            var counts: [String: Int] = [:]
            for stay in stays where MapHomeRecordSearch.matches(keys, [stay.displayName, stay.buildingName]) {
                let title = stay.displayName.isEmpty ? (stay.buildingName ?? "") : stay.displayName
                if !title.isEmpty { counts[title, default: 0] += 1 }
            }
            let section = MapHomeRecordSearch.search(query, plans: [], stays: stays, memos: [], ledger: [], language: .korean, limit: 100).first
            XCTAssertEqual(section?.count ?? 0, counts.count, query)
            for hit in section?.hits ?? [] { XCTAssertTrue(hit.detail.hasSuffix("· \(counts[hit.title] ?? 0)번"), hit.detail) }

            let key = query.replacingOccurrences(of: " ", with: "").lowercased()
            var expected: [String] = []
            for stay in stays where stay.point != nil {
                let names: [String] = [stay.buildingName, stay.displayName].compactMap { $0 }
                let name = names.first { (text: String) -> Bool in text.replacingOccurrences(of: " ", with: "").lowercased().contains(key) }
                if let name, !expected.contains(name) { expected.append(name) }
            }
            let places = MapHomeSearchPolicy.localMatches(query, places: [], visited: stays, language: .korean)
                .filter { $0.subtitle == "다녀온 곳" }.map(\.title)
            XCTAssertEqual(places, Array(expected.prefix(MapHomeSearchPolicy.localLimit)), query)

            let input = MapHomeLocalSearch.Input(query: query, plans: [], stays: stays, memos: [], ledger: [], calendarEvents: [], travel: [],
                                                 frequentPlaces: [], origin: nil, language: .korean)
            let output = await MapHomeLocalSearch.findInBackground(input)
            XCTAssertEqual(output?.sections, MapHomeRecordSearch.search(query, plans: [], stays: stays, memos: [], ledger: [], language: .korean))
        }
    }

    /// PRF1202A01: 다음 글자를 쳐서 취소된 찾기의 늦은 답은 쓰지 않는다.
    func testCancelledSearchGivesNoResult() async {
        let input = MapHomeLocalSearch.Input(query: "가짜", plans: [], stays: [], memos: [], ledger: [], calendarEvents: [], travel: [],
                                             frequentPlaces: [], origin: nil, language: .korean)
        let task = Task { () -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            return await MapHomeLocalSearch.findInBackground(input) == nil
        }
        let gaveNothing = await task.value
        XCTAssertTrue(gaveNothing)
    }
}
