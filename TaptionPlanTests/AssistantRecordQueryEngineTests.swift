import XCTest
import TaptionAssistantKit
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
@testable import TaptionPlan

/// RQY1123A01(브리지 20261123-1822): 기록 질문은 기기에서 전체 기간을 찾고 숫자·최대 10건만 AI에 넘긴다. 값은 모두 가짜다.
final class AssistantRecordQueryEngineTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    private func at(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    private var now: Date { at(11, 23, 20) }

    private func sealed(_ month: Int, _ day: Int, steps: Int, sleep: Int = 0, movement: Int = 0, car: Double = 0) -> TaptionSealedDay {
        TaptionSealedDay(dayStart: calendar.startOfDay(for: at(month, day)), sealedAt: at(month, day, 23), sourceFingerprint: nil,
                         categorySeconds: ["sleep": sleep * 60, "movement": movement * 60, "meal": 3_600],
                         metrics: [MapHomeCalendarTimeKind.carDistance.rawValue: car],
                         stepCount: steps, distanceMeters: 0, workSeconds: 0, readingCount: 0, firstReadingAt: nil, lastReadingAt: nil,
                         polyline: [], weather: TaptionSealedWeather(observedAt: at(month, day, 9), symbolName: "cloud.rain", condition: "비", temperatureCelsius: 7, placeName: "가짜 동네"),
                         memoCount: 0, actualCount: 0, travelCount: 0, placeCount: 0)
    }

    private func stay(_ name: String, _ month: Int, _ day: Int, _ hour: Int) -> PlaceStay {
        PlaceStay(placeKey: name, displayName: name, span: TimeSpan(start: at(month, day, hour), end: at(month, day, hour + 1)), confidence: .high,
                  point: GeoPoint(latitude: 1, longitude: 2, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10))
    }

    private var sources: AssistantRecordQueryEngine.Sources {
        var sources = AssistantRecordQueryEngine.Sources()
        sources.sealedDays = [sealed(10, 3, steps: 18_234, sleep: 300, movement: 30, car: 52_000), sealed(11, 1, steps: 4_000, sleep: 480, movement: 120, car: 8_000),
                              sealed(11, 22, steps: 9_000, sleep: 420, movement: 60)]
        sources.stays = [stay("가짜 천안 휴게소", 10, 3, 9), stay("가짜 천안 휴게소", 10, 3, 15), stay("가짜 천안 역", 11, 1, 10), stay("가짜 회사", 11, 22, 9)]
        sources.ledger = [
            LedgerEntry(occurredAt: at(10, 3, 10), amount: 7_000, category: .food, title: "가짜 호두과자", place: "가짜 천안 가게"),
            LedgerEntry(occurredAt: at(11, 2, 8), amount: 7_000, category: .cafe, title: "가짜 커피", place: "가짜 카페"),
            LedgerEntry(occurredAt: at(11, 5, 9), amount: 30_000, category: .health, title: "가짜 병원"),
            LedgerEntry(occurredAt: at(11, 5, 10), amount: 8_000, category: .health, title: "가짜 약국"),
            LedgerEntry(occurredAt: at(11, 6, 10), amount: 50_000, category: .health, title: "취소한 병원", canceledAt: at(11, 6, 11)),
            LedgerEntry(occurredAt: at(11, 22, 10), amount: 2_000, kind: .income, category: .other, title: "가짜 환급"),
        ]
        sources.memos = [ActionMemo(occurredAt: at(9, 1), kind: .nextAction, text: String(repeating: "가", count: 100) + " 우산 가게 전화 " + String(repeating: "나", count: 100))]
        sources.plans = [PlanRecord(title: "가짜 치과", span: TimeSpan(start: at(11, 25, 15), end: at(11, 25, 16)), categoryID: "hospital")]
        sources.calendarEvents = [CalendarRecord(id: "e1", calendarID: "c", title: "가짜 회의", span: TimeSpan(start: at(11, 24, 10), end: at(11, 24, 11)),
                                                 isAllDay: false, calendarTitle: "구글", calendarColorHex: nil, sourceTitle: nil)]
        sources.trips = [TravelTrip(id: "t1", title: "가짜 도쿄 여행", startDay: "2026-12-05", endDay: "2026-12-08")]
        return sources
    }

    private func run(_ query: AssistantRecordQuery) -> AssistantRecordResult {
        AssistantRecordQueryEngine.run(query, sources: sources, now: now, calendar: calendar)
    }

    func testVisitsAreGroupedByDayNewestFirstOverAllTime() {
        let result = run(.init(kind: .activity, keyword: "천안"))
        XCTAssertEqual(result.total, 2, "같은 날 두 번은 한 줄")
        XCTAssertEqual(result.items.map(\.date), ["2026-11-01", "2026-10-03"])
        XCTAssertEqual(result.items.last?.time, "09:00", "그날 처음 간 시각")
    }

    func testSealedDayMaxMinAvgAndToday() {
        let most = run(.init(kind: .activity, metric: .steps, aggregation: .max))
        XCTAssertEqual(most.items.first?.date, "2026-10-03")
        XCTAssertEqual(most.value, 18_234)
        XCTAssertEqual(most.note, "today_not_sealed", "오늘은 아직 확정 전이라 빠졌다고 알린다")
        let least = run(.init(kind: .activity, metric: .sleepMinutes, aggregation: .min))
        XCTAssertEqual(least.items.first?.date, "2026-10-03")
        XCTAssertEqual(least.value, 300)
        let avg = run(.init(kind: .activity, metric: .sleepMinutes, aggregation: .avg, relative: .thisMonth))
        XCTAssertEqual(avg.value, 450, "이번 달 확정한 날(11/1·11/22) 평균")
        let drive = run(.init(kind: .activity, metric: .driveDistance, aggregation: .max))
        XCTAssertEqual(drive.items.first?.date, "2026-10-03")
    }

    func testLedgerSumAmountMatchAndCanceledEntries() {
        let health = run(.init(kind: .ledger, aggregation: .sum, relative: .thisMonth, categoryID: "health"))
        XCTAssertEqual(health.value, 38_000, "취소한 지출은 뺀다")
        XCTAssertEqual(health.total, 2)
        let coffee = run(.init(kind: .ledger, keyword: "커피", amount: 7_000))
        XCTAssertEqual(coffee.items.map(\.place), ["가짜 카페"])
        let byAmount = run(.init(kind: .ledger, amount: 7_000))
        XCTAssertEqual(byAmount.total, 2)
        let biggest = run(.init(kind: .ledger, aggregation: .max))
        XCTAssertEqual(biggest.items.first?.date, "2026-11-05")
        XCTAssertEqual(biggest.value, 38_000)
        XCTAssertEqual(run(.init(kind: .ledger, aggregation: .sum, income: true)).value, 2_000)
    }

    func testMemoSnippetSurroundsTheKeyword() throws {
        let result = run(.init(kind: .memos, keyword: "우산"))
        let title = try XCTUnwrap(result.items.first?.title)
        XCTAssertTrue(title.contains("우산"))
        XCTAssertLessThanOrEqual(title.count, 81)
    }

    func testScheduleMergesAppPlansAndCalendarsAscendingAhead() {
        let result = run(.init(kind: .schedule, relative: .next7d))
        XCTAssertEqual(result.items.map(\.title), ["가짜 회의", "가짜 치과"])
        XCTAssertEqual(result.items.first?.place, "구글", "어느 캘린더인지 밝힌다")
    }

    func testTripDDay() {
        let result = run(.init(kind: .trips, aggregation: .dday))
        XCTAssertEqual(result.value, 12)
        XCTAssertEqual(result.items.first?.title, "가짜 도쿄 여행")
        XCTAssertEqual(result.items.first?.value, 4, "4일 여행")
    }

    func testKeywordFallbackAndLocalSentences() {
        let found = AssistantRecordQueryEngine.keyword("호두과자", sources: sources, now: now, calendar: calendar)
        XCTAssertEqual(found.query.kind, .ledger)
        XCTAssertEqual(found.result.total, 1)
        let sentence = AssistantRecordQueryEngine.sentence(found.result, query: found.query, language: .korean, calendar: calendar)
        XCTAssertTrue(sentence.contains("10월 3일"), sentence)
        XCTAssertTrue(sentence.contains("7,000원"), sentence)

        let most = run(.init(kind: .activity, metric: .steps, aggregation: .max))
        XCTAssertEqual(AssistantRecordQueryEngine.sentence(most, query: .init(kind: .activity, metric: .steps, aggregation: .max), language: .korean, calendar: calendar),
                       "가장 많았던 날은 10월 3일이에요(18,234걸음).")
        let none = run(.init(kind: .memos, keyword: "없는말"))
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(AssistantRecordQueryEngine.sentence(none, query: .init(kind: .memos, keyword: "없는말"), language: .korean, calendar: calendar),
                       "기록에서 「없는말」를 찾지 못했어요.")
    }

    func testResultIsCappedAtTenItemsWithTheFullCount() {
        var many = sources
        many.ledger = (1...25).map { LedgerEntry(occurredAt: at(11, 1, 0, $0), amount: 1_000, title: "가짜 간식") }
        let result = AssistantRecordQueryEngine.run(.init(kind: .ledger, keyword: "간식"), sources: many, now: now, calendar: calendar)
        XCTAssertEqual(result.total, 25)
        XCTAssertEqual(result.items.count, 10)
        XCTAssertEqual(result.value, 25_000)
    }

    func testYesterdaySummaryFromTheSealedDayAndLedger() throws {
        let summary = try XCTUnwrap(AssistantRecordQueryEngine.summary(sealed(11, 22, steps: 9_000, sleep: 420, movement: 60), titles: ["meal": "식사", "movement": "이동"],
                                                                       ledger: sources.ledger, calendar: calendar))
        XCTAssertEqual(summary.steps, 9_000)
        XCTAssertEqual(summary.sleepMinutes, 420)
        XCTAssertEqual(summary.incomeKRW, 2_000)
        XCTAssertNil(summary.expenseKRW)
        XCTAssertEqual(summary.categories.map(\.title), ["식사", "이동"])
        XCTAssertNil(AssistantRecordQueryEngine.summary(nil, titles: [:], ledger: [], calendar: calendar))
    }

    /// 서버에 싣는 결과·요약에는 좌표·주소 칸이 없다.
    func testRecordResultBodyHasNoCoordinates() throws {
        var context = AssistantCommandGateway.Context(base: .init(today: "2026-11-23", timeZone: "+09:00", language: "ko"), tz: "Asia/Seoul")
        context.recordResult = run(.init(kind: .activity, keyword: "천안"))
        context.yesterdaySummary = AssistantDaySummary(steps: 9_000)
        let body = try XCTUnwrap(AssistantCommandGateway.body(reqID: AssistantCommandGateway.newRequestID(), text: "천안 언제 갔지", turns: [], context: context,
                                                              followUp: AssistantCommandGateway.newRequestID()))
        let text = try XCTUnwrap(String(data: body, encoding: .utf8))
        XCTAssertTrue(text.contains("\"recordResult\""))
        XCTAssertTrue(text.contains("\"followUp\""))
        XCTAssertTrue(text.contains("\"yesterdaySummary\""))
        for word in ["latitude", "longitude", "\"lat\"", "\"lng\""] { XCTAssertFalse(text.contains(word), word) }
    }
}
