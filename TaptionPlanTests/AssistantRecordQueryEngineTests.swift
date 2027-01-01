import XCTest
import TaptionAssistantKit
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
import TaptionRouteEngine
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

    func testTripShareAndRefundMatchDailySearchAndSummary() async throws {
        typealias Engine = AssistantRecordQueryEngine
        let date = at(11, 22)
        let trip = LedgerTrip(id: "sample", name: "가상 여행", start: date, end: date, members: ["동행"])
        let paid = LedgerEntry(occurredAt: date, amount: 300_000, amountKRW: 300_000, title: "가상 숙박", tripID: trip.id)
        var refund = LedgerEntry(occurredAt: at(11, 22, 14), amount: 20_000, amountKRW: 20_000, kind: .income,
                                 title: "가상 환불", tripID: trip.id)
        refund.refundOf = paid.id
        let daily = LedgerEntry(occurredAt: date, amount: 10_000, amountKRW: 10_000, title: "가상 일상")
        let data = Engine.Sources(ledger: [paid, refund, daily], ledgerTrips: [trip])
        let high = await Engine.localResult(.minimum(200_000), dates: [], sources: data, now: now, calendar: calendar)
        XCTAssertTrue(high.items.isEmpty)
        let boundary = await Engine.localResult(.minimum(150_000), dates: [], sources: data, now: now, calendar: calendar)
        XCTAssertEqual(boundary.items.first?.amountKRW, 150_000)
        let summary = try XCTUnwrap(Engine.summary(sealed(11, 22, steps: 1), titles: [:], ledger: data.ledger,
                                                  ledgerTrips: data.ledgerTrips, calendar: calendar))
        XCTAssertEqual(summary.expenseKRW, 150_000)
        XCTAssertNil(summary.incomeKRW)
        for aggregation in [AssistantRecordQuery.Aggregation.sum, .max, .min] {
            XCTAssertEqual(Engine.run(.init(kind: .ledger, aggregation: aggregation), sources: data, now: now, calendar: calendar).value, 150_000)
        }
        let receipt = Engine.run(.init(kind: .ledger, amount: 300_000), sources: data, now: now, calendar: calendar)
        XCTAssertEqual(receipt.items.first?.amountKRW, 300_000)
    }

    func testFollowUpRefundUsesOriginalSplitOutsideVisitDay() async {
        typealias Engine = AssistantRecordQueryEngine
        let trip = LedgerTrip(id: "sample", name: "가상 여행", start: at(11, 21), end: at(11, 23), members: ["동행"])
        let paid = LedgerEntry(occurredAt: at(11, 21), amount: 300_000, amountKRW: 300_000, title: "가상 결제", tripID: trip.id)
        var refund = LedgerEntry(occurredAt: at(11, 22), amount: 20_000, amountKRW: 20_000, kind: .income,
                                 title: "가상 환불", tripID: trip.id)
        refund.refundOf = paid.id
        let daily = LedgerEntry(occurredAt: at(11, 22), amount: 50_000, amountKRW: 50_000, title: "가상 식사")
        let data = Engine.Sources(ledger: [refund, daily, paid], ledgerTrips: [trip])
        let result = await Engine.localResult(.related(place: nil, kind: .spending), dates: ["2026-11-22"],
                                              sources: data, now: now, calendar: calendar)
        XCTAssertEqual(result.total, 2)
        XCTAssertEqual(result.value, 40_000)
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

    func testSpendingDaysKeepsAllFilteredSignedComponents() {
        let trip = LedgerTrip(id: "spending-trip", name: "가상 여행", start: at(11, 1), end: at(11, 30), members: ["동행"])
        let paid = LedgerEntry(occurredAt: at(11, 20, 9), amount: 30_000, amountKRW: 30_000,
                               category: .food, title: "가짜 환불 대상", tripID: trip.id)
        var refund = LedgerEntry(occurredAt: at(11, 20, 18), amount: 10_000, amountKRW: 10_000,
                                 kind: .income, category: .food, title: "가짜 환불", tripID: trip.id)
        refund.refundOf = paid.id
        var data = AssistantRecordQueryEngine.Sources(ledgerTrips: [trip])
        data.ledger = [paid, refund]
        data.ledger += (0..<12).map { index in
            LedgerEntry(occurredAt: at(11, 19, 8 + index % 10, index), amount: 1_000 + Double(index),
                        category: .food, title: "가짜 항목 \(index)")
        }
        data.ledger.append(LedgerEntry(occurredAt: at(11, 19, 19), amount: 99_000,
                                      category: .food, title: "가짜 취소", canceledAt: now))

        let rows = AssistantRecordQueryEngine.spendingDays(
            .init(kind: .ledger, aggregation: .sum, relative: .thisMonth, keyword: "가짜"),
            sources: data, now: now, calendar: calendar)

        XCTAssertEqual(rows.count, 14, "10건 제한 없이 취소 항목만 제외")
        XCTAssertEqual(rows.first?.title, "가짜 환불")
        XCTAssertEqual(try XCTUnwrap(rows.first?.amount), -5_000, accuracy: 0.001, "여행 환불은 내 몫을 음수로 보존")
        XCTAssertFalse(rows.contains { $0.title == "가짜 취소" })
        XCTAssertEqual(rows.filter { $0.title.hasPrefix("가짜 항목") }.count, 12)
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
        let sentence = AssistantRecordQueryEngine.sentence(found.result, query: found.query, language: .korean, calendar: calendar, now: now)
        XCTAssertTrue(sentence.contains("10월 3일"), sentence)
        XCTAssertTrue(sentence.contains("7,000원"), sentence)

        let most = run(.init(kind: .activity, metric: .steps, aggregation: .max))
        XCTAssertEqual(AssistantRecordQueryEngine.sentence(most, query: .init(kind: .activity, metric: .steps, aggregation: .max), language: .korean, calendar: calendar, now: now),
                       "가장 많았던 날은 10월 3일이에요(18,234걸음).")
        let none = run(.init(kind: .memos, keyword: "없는말"))
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(AssistantRecordQueryEngine.sentence(none, query: .init(kind: .memos, keyword: "없는말"), language: .korean, calendar: calendar, now: now),
                       "기록에서 「없는말」을 찾지 못했어요.")
    }

    /// RGN1206A01: 장소 이름에 지역이 없어도 그 자리의 행정구역(시·구·동)으로 찾고, 언제 갔는지 날짜로 답한다. 좌표·이름은 모두 가짜다.
    func testVisitsAreFoundByRegionNameWithDates() {
        func stay(_ name: String, _ year: Int, _ month: Int, _ day: Int, latitude: Double) -> PlaceStay {
            let start = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 14))!
            return PlaceStay(placeKey: name, displayName: name, span: TimeSpan(start: start, end: start.addingTimeInterval(3_600)), confidence: .high,
                             point: GeoPoint(latitude: latitude, longitude: 2, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10))
        }
        var regional = AssistantRecordQueryEngine.Sources()
        regional.stays = [stay("가짜 카페", 2026, 11, 7, latitude: 1), stay("가짜 식당", 2026, 11, 7, latitude: 1), stay("", 2025, 8, 15, latitude: 1),
                          stay("가짜 회사", 2026, 11, 20, latitude: 5)]
        let near = GeoPoint(latitude: 1, longitude: 2, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10)
        let far = GeoPoint(latitude: 5, longitude: 2, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10)
        regional.regions = [StayRegionIndex.cellKey(near): StayRegionIndex.regionText(["가짜나라", "가짜남도", nil, "가짜시", "가짜시", "가짜구", "가짜동"]),
                            StayRegionIndex.cellKey(far): StayRegionIndex.regionText(["가짜나라", "다른도", "다른시"])]
        let find = { (word: String) in AssistantRecordQueryEngine.run(.init(kind: .activity, keyword: word), sources: regional, now: self.now, calendar: self.calendar) }

        let city = find("가짜시")
        XCTAssertEqual(city.items.map(\.date), ["2026-11-07", "2025-08-15"], "같은 날은 한 줄, 최근 날부터")
        XCTAssertEqual(city.items.first?.title, "가짜 카페")
        XCTAssertEqual(city.items.first?.place, "가짜시", "주소 전체가 아니라 검색어가 닿은 부분만")
        XCTAssertEqual(city.items.last?.title, "가짜시", "이름 없는 머무름은 지역 이름으로")
        XCTAssertEqual(find("가짜구").total, 2)
        XCTAssertEqual(find("가짜동").total, 2)
        XCTAssertEqual(find("가짜남").total, 2, "「도」를 빼고 불러도")
        XCTAssertEqual(find("가짜시 식당").items.map(\.title), ["가짜 식당"], "지역과 가게 이름을 섞어도")
        XCTAssertEqual(find("다른시").items.map(\.title), ["가짜 회사"])
        XCTAssertTrue(find("없는곳").isEmpty)

        let sentence = AssistantRecordQueryEngine.sentence(city, query: .init(kind: .activity, keyword: "가짜시"), language: .korean, calendar: calendar, now: now)
        XCTAssertTrue(sentence.contains("11월 7일 14:00 가짜 카페"), sentence)
        XCTAssertTrue(sentence.contains("2025년 8월 15일"), "올해가 아니면 해도 밝힌다: " + sentence)
    }

    func testRegionTextCarriesCommonNames() {
        XCTAssertEqual(StayRegionIndex.regionText(["가짜나라", nil, "", "가짜시", "가짜시", " 가짜동 "]), "가짜나라|가짜시|가짜동")
        XCTAssertEqual(StayRegionIndex.label(["fake"], in: "Fake Land|Other City"), "Fake Land")
        XCTAssertNil(StayRegionIndex.label(["없는"], in: "가짜나라|가짜시"))
        XCTAssertEqual(StayRegionIndex.regionText(.init(province: "가짜남도", city: "가짜시", district: "가짜구", town: "가짜1동")), "가짜남도|가남|가짜시|가짜구|가짜1동|가짜동")
        XCTAssertEqual(StayRegionIndex.plainTown("가짜제2동"), "가짜동")
        XCTAssertNil(StayRegionIndex.plainTown("가짜동"))
        XCTAssertNil(StayRegionIndex.shortProvince("가짜도"))
    }

    /// 앱에 든 경계 자료로 칸의 지역을 찾는다. 좌표는 개인 자료가 아닌 반올림한 격자점이고, 국외 칸은 빠진다.
    func testRegionsComeFromTheBundledBoundariesOnDevice() {
        func stay(latitude: Double, longitude: Double) -> PlaceStay {
            PlaceStay(placeKey: "가짜", displayName: "가짜 가게", span: TimeSpan(start: at(11, 1, 9), end: at(11, 1, 10)), confidence: .high,
                      point: GeoPoint(latitude: latitude, longitude: longitude, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10))
        }
        let inside = stay(latitude: 36.8, longitude: 127.15), abroad = stay(latitude: 35.0, longitude: 139.0)
        let regions = StayRegionIndex.regions(for: [inside, inside, abroad])
        XCTAssertEqual(regions.count, 1)
        XCTAssertEqual(regions[StayRegionIndex.cellKey(inside.point!)], "충청남도|충남|천안시|동남구|중앙동")
        var sources = AssistantRecordQueryEngine.Sources()
        sources.stays = [inside, abroad]
        sources.regions = regions
        for word in ["천안", "충남", "동남구", "중앙동"] {
            XCTAssertEqual(AssistantRecordQueryEngine.run(.init(kind: .activity, keyword: word), sources: sources, now: now, calendar: calendar).items.map(\.date), ["2026-11-01"], word)
        }
    }

    /// RGN1208A01: 머문 곳 기록이 없거나 좌표가 빠진 날도 그날 이동 경로가 지난 지역으로 찾는다. 좌표는 반올림한 격자점이다.
    func testDaysAreFoundByTheSealedRouteWhenNoStayHasThePlace() {
        func point(_ latitude: Double, _ longitude: Double) -> GeoPoint {
            GeoPoint(latitude: latitude, longitude: longitude, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10)
        }
        var through = sealed(10, 3, steps: 1), home = sealed(11, 1, steps: 1), abroad = sealed(11, 2, steps: 1)
        through.polyline = TaptionSealedPolyline.encode(points: [point(37.5, 127.0), point(36.8, 127.15), point(36.8, 127.1502)], toleranceMeters: 0)
        home.polyline = TaptionSealedPolyline.encode(points: [point(37.5, 127.0)], toleranceMeters: 0)
        abroad.polyline = TaptionSealedPolyline.encode(points: [point(35.0, 139.0)], toleranceMeters: 0)
        let routes = StayRegionIndex.routeDays(for: [through, home, abroad, sealed(11, 22, steps: 1)])
        XCTAssertEqual(routes.map(\.dayStart), [through.dayStart, home.dayStart], "국외·경로 없는 날은 빠진다")
        XCTAssertEqual(routes.first?.regions, ["서울특별시|서초구|반포4동|반포동", "충청남도|충남|천안시|동남구|중앙동"])
        XCTAssertEqual(StayRegionIndex.routeDays(for: [through]), [routes[0]], "다시 물어도 같은 답(기억해 둔 값)")

        var sources = AssistantRecordQueryEngine.Sources()
        var unplaced = stay("가짜 휴게소", 10, 3, 9)
        unplaced.point = nil
        sources.stays = [unplaced, stay("가짜 서울 가게", 11, 1, 10)]
        sources.routeDays = routes
        let result = AssistantRecordQueryEngine.run(.init(kind: .activity, keyword: "천안"), sources: sources, now: now, calendar: calendar)
        XCTAssertEqual(result.items.map(\.date), ["2026-10-03"])
        XCTAssertEqual(result.items.first?.title, "천안시")
        XCTAssertNil(result.items.first?.time, "경로로 찾은 날은 시각을 모른다")
        XCTAssertEqual(result.note, "includes_route_only_days")
        let seoul = AssistantRecordQueryEngine.run(.init(kind: .activity, keyword: "서울"), sources: sources, now: now, calendar: calendar)
        XCTAssertEqual(seoul.items.map(\.title), ["가짜 서울 가게", "서울특별시"], "머문 곳으로 찾은 날은 그 이름과 시각 그대로")
        XCTAssertEqual(seoul.items.first?.time, "10:00")
        XCTAssertEqual(AssistantRecordQueryEngine.sentence(result, query: .init(kind: .activity, keyword: "천안"), language: .korean, calendar: calendar, now: now),
                       "「천안」 기록 1건 — 10월 3일 천안시 (이동 경로).")
    }

    func testVisitQuestionAndRepeatedQuestion() {
        for text in ["나 가람에 언제 갔어", "나 가람에 언제 갔냐고", "가람 언제 갔었지?", "내가 가람에 언제 다녀왔어?"] {
            XCTAssertEqual(AssistantRecordQueryEngine.visitKeyword(text), "가람")
        }
        for text in ["여기 언제 갔어", "다음주 가람에 언제 가", "나 가람에서 얼마 썼어", "지난달 가람에 언제 갔어"] {
            XCTAssertNil(AssistantRecordQueryEngine.visitKeyword(text))
        }
        XCTAssertNil(StayRegionIndex.label(["나구"], in: "가나구"))
        XCTAssertEqual(StayRegionIndex.label(["나구"], in: "나구광역시"), "나구광역시")
    }

    func testBuildingOnlyStayAppearsInMapAndMiniChatAcrossThreeDays() throws {
        let name = "가람 시험관"
        var sources = AssistantRecordQueryEngine.Sources()
        sources.stays = [PlaceStay(placeKey: "fixture", displayName: "", buildingName: name,
            span: TimeSpan(start: at(12, 11, 18), end: at(12, 14, 0)), confidence: .high, point: nil)]
        let keyword = try XCTUnwrap(AssistantRecordQueryEngine.visitKeyword("나 가람에 언제 갔냐고"))
        let result = AssistantRecordQueryEngine.run(.init(kind: .activity, keyword: keyword),
            sources: sources, now: at(12, 17), calendar: calendar)
        XCTAssertEqual(result.items.map(\.date), ["2026-12-13", "2026-12-12", "2026-12-11"])
        XCTAssertEqual(result.items.map(\.title), [name, name, name])
        let query = AssistantRecordQuery(kind: .activity, keyword: keyword)
        func reply(_ records: AssistantRecordQueryEngine.Sources) -> String {
            let found = AssistantRecordQueryEngine.run(query, sources: records, now: at(12, 17), calendar: calendar)
            return AssistantRecordQueryEngine.sentence(found, query: query, language: .korean, calendar: calendar,
                                                       now: at(12, 17), summarizeVisit: true)
        }
        XCTAssertEqual(reply(sources), "12월 11일부터 12월 13일까지 3일간 「가람」 방문 기록이 있어요.")
        var mixed = sources
        mixed.routeDays = [.init(dayStart: at(12, 14, 0), regions: ["가람시"])]
        XCTAssertTrue(reply(mixed).contains("이동 경로"))
        var separate = sources
        separate.stays.append(PlaceStay(placeKey: "other", displayName: name,
            span: TimeSpan(start: at(12, 15, 12), end: at(12, 15, 13)), confidence: .high, point: nil))
        XCTAssertFalse(reply(separate).contains("4일간"))
        let section = MapHomeRecordSearch.search(keyword, plans: [], stays: sources.stays,
            memos: [], ledger: [], language: .korean, limit: 10).first
        XCTAssertEqual(section?.hits.map(\.title), [name])
    }

    func testOvernightStayCountsEachDayButNotMidnightDeparture() {
        var data = AssistantRecordQueryEngine.Sources()
        data.stays = [PlaceStay(placeKey: "sample", displayName: "가람 숙소",
            span: TimeSpan(start: at(12, 11, 18), end: at(12, 14, 0)), confidence: .high, point: nil)]
        data.routeDays = [.init(dayStart: at(12, 13, 0), regions: ["가람시"])]
        var query = AssistantRecordQuery(kind: .activity, keyword: "가람")
        let result = AssistantRecordQueryEngine.run(query, sources: data, now: at(12, 17), calendar: calendar)
        XCTAssertEqual(result.items.map(\.date), ["2026-12-13", "2026-12-12", "2026-12-11"])
        XCTAssertNil(result.note)
        query.from = "2026-12-12"
        query.to = "2026-12-12"
        XCTAssertEqual(AssistantRecordQueryEngine.run(query, sources: data, now: at(12, 17), calendar: calendar).items.map(\.date), ["2026-12-12"])
    }

    func testCancelledVisitSearchDoesNotReportEmptyHistory() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TaptionStoreV2(url: folder.appendingPathComponent("store.sqlite"))
        let clock = calendar
        let end = now
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await StayRegionIndex.historicalHits(store: store, covered: [], keyword: "가람", now: end, calendar: clock)
        }
        do {
            _ = try await task.value
            XCTFail("취소를 빈 검색 결과로 반환함")
        } catch is CancellationError {}
    }

    func testVisitSearchAvoidsRepeatReadsAcrossTiers() {
        typealias Engine = AssistantRecordQueryEngine
        var data = Engine.Sources()
        data.stays = [stay("가람", 12, 11, 8)]
        data.routeDays = [.init(dayStart: at(12, 12, 0), regions: ["가람시"]),
                          .init(dayStart: at(12, 14, 0), regions: ["다른시"])]
        let found = Engine.run(.init(kind: .activity, keyword: "가람"), sources: data, now: at(12, 15), calendar: calendar)
        let covered = Engine.minuteSearchCoverage(found: found, routes: data.routeDays, calendar: calendar)
        XCTAssertEqual(covered, [at(12, 11, 0), at(12, 12, 0), at(12, 14, 0)])
        let missing = Engine.missingVisitDays(around: at(12, 13), found: found, now: at(12, 14), calendar: calendar,
                                               minuteHits: [at(12, 13, 0)])
        XCTAssertEqual(missing, [at(12, 14, 0)])
    }

    func testVisitFallbackChecksMissingDaysOnly() {
        var data = AssistantRecordQueryEngine.Sources()
        data.routeDays = [.init(dayStart: at(12, 13, 0), regions: ["가람시"])]
        let found = AssistantRecordQueryEngine.run(.init(kind: .activity, keyword: "가람"), sources: data,
                                                     now: at(12, 14), calendar: calendar)
        let missing = AssistantRecordQueryEngine.missingVisitDays(around: at(12, 13), found: found,
                                                                   now: at(12, 14), calendar: calendar)
        XCTAssertEqual(missing, [at(12, 11, 0), at(12, 12, 0), at(12, 14, 0)])
    }

    func testSelectedVisitIsVisibleEvenAfterTenNewerVisits() {
        typealias Engine = AssistantRecordQueryEngine
        var data = Engine.Sources()
        let days = [11, 12, 13] + Array(15...26)
        data.routeDays = days.map { .init(dayStart: at(12, $0, 0), regions: ["가람시"]) }
        let result = Engine.run(.init(kind: .activity, keyword: "가람"), sources: data,
                                now: at(12, 27), calendar: calendar, limit: Int.max)
        let cards = Engine.visitCards(result, anchor: at(12, 13), calendar: calendar)
        XCTAssertEqual(cards.items.prefix(3).map(\.date), ["2026-12-13", "2026-12-12", "2026-12-11"])
        XCTAssertEqual(cards.total, 15)
        XCTAssertEqual(Set(cards.items.map(\.date)).count, 10)
        XCTAssertEqual(Engine.visitCards(result, anchor: at(12, 14), calendar: calendar).items.first?.date, "2026-12-26")
        XCTAssertEqual(Engine.visitCards(result, anchor: at(12, 15), calendar: calendar).items.first?.date, "2026-12-15")
        XCTAssertEqual(Engine.missingVisitDays(around: at(12, 13), found: result, now: at(12, 27), calendar: calendar),
                       [at(12, 14, 0)])
    }

    func testOnlyTheRelevantConsecutiveVisitIsUsed() {
        let dates: Set<String> = ["2026-10-01", "2026-12-11", "2026-12-12", "2026-12-13"]
        XCTAssertEqual(AssistantRecordQueryEngine.visitPeriod(dates, anchor: at(12, 12), calendar: calendar).count, 3)
        XCTAssertEqual(AssistantRecordQueryEngine.visitPeriod(dates, anchor: at(10, 1), calendar: calendar), ["2026-10-01"])
        XCTAssertEqual(AssistantRecordQueryEngine.visitPeriod(dates, anchor: at(12, 17), calendar: calendar).count, 3)
        XCTAssertEqual(AssistantRecordQueryEngine.LocalQuestion.parse("1.5만원 이상 쓴 날"), .minimum(15000))
    }

    func testKoreanRecordQuestions() {
        typealias Engine = AssistantRecordQueryEngine
        var matched = 0, total = 0
        func check(_ ok: Bool) {
            total += 1
            if ok { matched += 1 }
        }
        let visits = ["나 @에 언제 갔어", "@ 언제 갔냐고?", "@에는 언제 다녀왔지", "내가 @으로 언제 갔었지?", "@ 방문한 날 알려줘", "언제 @에 갔어?", "나 @ 갔던 날이 언제야?", "@에 언제 가봤지?", "@에 언제 갔었나요", "@ 언제 방문했어?", "@ 다녀온 날짜 알려줘", "저는 @에 언제 갔죠",
                      "나 언제 @에 갔냐고?", "@엔 언제 갔다 왔어", "내가 @에 언제 갔는지 알려줘",
                      "@에 언제 다녀 왔었지", "언제 @으로 가 봤어요", "@ 갔다 온 날 알려 줘"]
        for place in ["가람", "누리", "별하", "다솜", "미리내"] {
            for pattern in visits {
                check(Engine.visitKeyword(pattern.replacingOccurrences(of: "@", with: place)) == place)
            }
        }
        for amount in [1, 5, 10, 15, 20] {
            for pattern in ["@만원 이상 쓴 날", "하루 @만 원 이상 지출한 날은 언제지", "@만원 이상 사용한 날이 언제야?", "하루에 @만원 이상 지출한 날짜 알려줘", "@만원 이상 결제한 날 언제였어?", "일일 @만원 이상 썼던 날"] {
                check(Engine.LocalQuestion.parse(pattern.replacingOccurrences(of: "@", with: String(amount))) == .minimum(Double(amount * 10_000)))
            }
        }
        for prefix in ["그날", "그때", "거기서"] {
            let examples: [(String, Engine.LocalQuestion.Related)] = [
                ("커피 어디서 샀지?", .coffee), ("어디서 커피 샀어", .coffee), ("커피 마신 곳 알려줘", .coffee),
                ("메모 보여줘", .memo), ("작성한 메모 찾아줘", .memo), ("얼마 썼지", .spending),
                ("지출 내역 보여줘", .spending), ("뭐 먹었지", .food), ("점심 어디서 먹었어?", .food), ("총 얼마 썼어?", .spending)
            ]
            for (text, kind) in examples { check(Engine.LocalQuestion.parse(prefix + " " + text) == .related(place: nil, kind: kind)) }
        }
        for text in ["거기 언제 갔어", "어디 언제 갔어", "내일 가람에 가자", "다음주 가람 일정", "지난달 가람에 언제 갔어", "가람에 언제 갈까", "커피 마실까", "20만원 미만 쓴 날 삭제해", "0만원 이상 쓴 날", "5만원 이상 번 날",
                     "지난번 언제 갔다 왔어", "어제 언제 갔는지 알려줘", "그날 언제 갔더라", "다음 주 가람에 언제 갈까",
                     "지난달 가람엔 언제 갔다 왔어"] {
            check(Engine.visitKeyword(text) == nil && Engine.LocalQuestion.parse(text) == nil)
        }
        print("QUESTION_BENCH", matched, total)
        XCTAssertEqual(total, 165)
        XCTAssertEqual(matched, total)
    }

    func testIndexedVisitSearchLatency() {
        var data = AssistantRecordQueryEngine.Sources()
        for n in 0..<365 {
            var day = sealed(11, 1, steps: 0)
            day.dayStart = calendar.date(byAdding: .day, value: -n, to: now)!
            day.routeRegionsV1 = n % 10 == 0 ? ["가람시"] : ["다른시"]
            data.sealedDays.append(day)
        }
        var durations: [Double] = []
        for _ in 0..<30 {
            let start = ProcessInfo.processInfo.systemUptime
            data.routeDays = StayRegionIndex.routeDays(for: data.sealedDays)
            let found = AssistantRecordQueryEngine.run(.init(kind: .activity, keyword: "가람"), sources: data, now: now, calendar: calendar)
            durations.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            XCTAssertEqual(found.total, 37)
        }
        durations.sort()
        print("VISIT_BENCH 365 p50_ms", durations[14], "p95_ms", durations[28])
    }

    func testSpendingThresholdAndFollowUp() async {
        typealias Engine = AssistantRecordQueryEngine
        XCTAssertEqual(Engine.LocalQuestion.parse("20만원 이상 쓴 날이 언제지?"), .minimum(200000))
        XCTAssertEqual(Engine.LocalQuestion.parse("가람에서 커피 어디서 샀지?"), .related(place: "가람", kind: .coffee))
        XCTAssertEqual(Engine.LocalQuestion.parse("그때 어디서 커피샀지?"), .related(place: nil, kind: .coffee))
        let daily = await Engine.localResult(.minimum(38000), dates: [], sources: sources, now: now, calendar: calendar)
        XCTAssertEqual(daily.items.map(\.date), ["2026-11-05"])
        XCTAssertEqual(daily.items.first?.amountKRW, 38000)
        let coffee = await Engine.localResult(.related(place: nil, kind: .coffee), dates: ["2026-11-02"], sources: sources, now: now, calendar: calendar)
        XCTAssertEqual(coffee.items.map(\.place), ["가짜 카페"])
        let memo = await Engine.localResult(.related(place: nil, kind: .memo), dates: ["2026-09-01"], sources: sources, now: now, calendar: calendar)
        XCTAssertEqual(memo.total, 1)
    }

    @MainActor func testVisitContextReopensAndClears() throws {
        typealias Engine = AssistantRecordQueryEngine
        XCTAssertEqual(Engine.visitKeyword("가람광역시에 언제 갔어?"), "가람")
        let context = Engine.VisitContext(keyword: "가람", dates: ["2026-11-01", "2026-11-02", "2026-11-05"],
                                          anchor: at(11, 2), calendar: calendar)
        XCTAssertEqual(context.index, 1)
        XCTAssertEqual(context.dates, ["2026-11-01", "2026-11-02"])
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        MapHomeAIMiniChatStore.saveLines([.init(role: .assistant, text: "방문", visit: context)], defaults)
        XCTAssertEqual(MapHomeAIMiniChatStore.lines(defaults).last?.visit, context)
        MapHomeAIMiniChatStore.saveLines([], defaults)
        XCTAssertTrue(MapHomeAIMiniChatStore.lines(defaults).isEmpty)
    }

    func testVisitFollowUpScopesCoffeeAndPreservesDecimalAmount() async throws {
        typealias Engine = AssistantRecordQueryEngine
        let context = Engine.VisitContext(keyword: "가람", dates: ["2026-11-01", "2026-11-02", "2026-11-03"],
                                          anchor: at(11, 3), calendar: calendar)
        func request(_ text: String, selected: Int = 3) -> Engine.VisitFollowUp {
            .init(text, context: context, selected: at(11, selected), calendar: calendar)
        }
        let coffee = request("그때 어디에서 커피 샀지?")
        XCTAssertFalse(coffee.duringStay)
        XCTAssertTrue(request("거기서 커피 샀어?").duringStay)
        XCTAssertTrue(request("가람에서 커피 샀지?").duringStay)
        XCTAssertEqual(request("그날은 커피 어디서 샀어?").dates, ["2026-11-03"])
        XCTAssertEqual(request("그날 얼마 썼지?", selected: 6).dates, [])
        XCTAssertEqual(request("11월 2일엔 커피 어디서 샀어?").dates, ["2026-11-02"])
        XCTAssertEqual(request("2일에는 얼마 썼어?").question, .related(place: nil, kind: .spending))
        XCTAssertEqual(request("5일에는 얼마 썼어?").dates, [])
        XCTAssertEqual(request("2.5만원 이상 쓴 날이 언제지?").question, .minimum(25000))
        let q = try XCTUnwrap(coffee.question)
        let result = await Engine.localResult(q, dates: coffee.dates ?? context.dates,
            sources: sources, now: now, calendar: calendar)
        XCTAssertEqual(result.items.map(\.date), ["2026-11-02"])
        XCTAssertEqual(result.items.map(\.place), ["가짜 카페"])
    }

    @MainActor func testMiniChatVisitCardsReopenAndFindCoffeeWithoutServer() async throws {
        typealias Engine = AssistantRecordQueryEngine
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let archive = try SensorReadingArchive(fileURL: folder.appendingPathComponent("readings.jsonl"))
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty),
            sensorService: AppleSensorDataService(archive: archive), cloudSyncService: nil,
            registersHealthBackgroundHandler: false)
        let anchor = at(11, 3)
        model.selectedDate = anchor
        model.snapshot.places = [stay("가람", 10, 3, 9)] + (1...3).map { stay("가람", 11, $0, 8) }
        let keyword = try XCTUnwrap(Engine.visitKeyword("나 가람에 언제 갔냐고"))
        let (found, partial) = await model.localVisitMatches(keyword, anchor: anchor, now: anchor, calendar: calendar)
        XCTAssertFalse(partial)
        let cards = Engine.visitCards(found, anchor: anchor, calendar: calendar)
        XCTAssertEqual(Set(cards.items.map(\.date)), ["2026-10-03", "2026-11-01", "2026-11-02", "2026-11-03"])
        let context = Engine.VisitContext(keyword: keyword, dates: Set(found.items.map(\.date)),
                                          anchor: anchor, calendar: calendar)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        defer { MapHomeAIMiniChatStore.saveLines([], defaults) }
        MapHomeAIMiniChatStore.saveLines([.init(role: .assistant, text: "방문", visit: context)], defaults)
        let restored = try XCTUnwrap(MapHomeAIMiniChatStore.lines(defaults).last?.visit)
        XCTAssertEqual(restored.dates, ["2026-11-01", "2026-11-02", "2026-11-03"])
        var data = sources
        data.stays = model.snapshot.places
        data.ledger.append(LedgerEntry(occurredAt: at(10, 3, 9), amount: 4000, category: .cafe, title: "이전 방문 커피"))
        for (text, expected) in [("그때 어디서 커피 샀지?", 1), ("그날 커피 어디서 샀어?", 0),
                                 ("2일에는 커피 어디서 샀지?", 1), ("거기서 커피 샀어?", 1)] {
            let follow = Engine.VisitFollowUp(text, context: restored, selected: anchor, calendar: calendar)
            let result = await Engine.localResult(try XCTUnwrap(follow.question), dates: follow.dates ?? restored.dates,
                sources: data, now: anchor, calendar: calendar, stayKeyword: follow.duringStay ? restored.keyword : nil)
            XCTAssertEqual(result.total, expected, text)
            if expected == 1 { XCTAssertEqual(result.items.first?.place, "가짜 카페") }
        }
    }

    func testVisitDayFocusSurvivesReloadAndResetsOnPeriodChange() throws {
        typealias Engine = AssistantRecordQueryEngine
        let selected = at(11, 3)
        var context = Engine.VisitContext(keyword: "가람", dates: ["2026-11-01", "2026-11-02", "2026-11-03", "2026-10-15"],
                                          anchor: selected, calendar: calendar)
        func ask(_ text: String) -> Engine.VisitFollowUp {
            .init(text, context: context, selected: selected, calendar: calendar)
        }
        let day = ask("2일엔 얼마 썼어?")
        context.remember(day, selected: selected, calendar: calendar)
        context = try JSONDecoder().decode(Engine.VisitContext.self, from: JSONEncoder().encode(context))
        XCTAssertEqual(context.periodReply(to: "그때가 언제였지?"), "가람 · 2026-11-01 ~ 2026-11-03")
        XCTAssertNil(context.periodReply(to: "그때 얼마 썼어?"))
        let meal = ask("그날은 점심 어디에서 먹었지?")
        XCTAssertEqual(meal.question, .related(place: nil, kind: .food))
        XCTAssertEqual(meal.dates, ["2026-11-02"])
        XCTAssertEqual(context.singleDay(selected: at(11, 1), calendar: calendar), "2026-11-01")
        let coffee = ask("거기에서 커피 샀지?")
        XCTAssertTrue(coffee.duringStay)
        XCTAssertEqual(coffee.question, .related(place: nil, kind: .coffee))
        let period = ask("그때 얼마 썼어?")
        context.remember(period, selected: selected, calendar: calendar)
        XCTAssertEqual(ask("그날 메모 보여줘").dates, ["2026-11-03"])
        context.remember(day, selected: selected, calendar: calendar)
        context.index = 1
        XCTAssertEqual(context.periodReply(to: "그때가 언제야"), "가람 · 2026-10-15")
        XCTAssertEqual(ask("그날 메모 보여줘").dates, ["2026-10-15"])
        context.index = 0
        XCTAssertEqual(ask("그날 메모 보여줘").dates, ["2026-11-03"])
    }

    func testVisitMemoScopeDoesNotIncludeOtherStops() async throws {
        typealias Engine = AssistantRecordQueryEngine
        let context = Engine.VisitContext(keyword: "가람", dates: ["2026-11-05"], anchor: now, calendar: calendar)
        var data = Engine.Sources()
        data.stays = [stay("가람", 11, 5, 9), stay("다른곳", 11, 5, 10)]
        data.memos = [10, 9, 8].map { ActionMemo(occurredAt: at(11, 5, $0), kind: .idea, text: "메모 \($0)") }
        for text in ["거기에서 작성한 메모 찾아줘", "가람에서 메모 보여줘", "그때 메모 보여줘"] {
            let request = Engine.VisitFollowUp(text, context: context, selected: now, calendar: calendar)
            let question = try XCTUnwrap(request.question)
            let result = await Engine.localResult(question, dates: context.dates, sources: data, now: now,
                                                  calendar: calendar, stayKeyword: request.duringStay ? context.keyword : nil)
            XCTAssertEqual(result.items.map(\.title), text.hasPrefix("그때") ? ["메모 10", "메모 9", "메모 8"] : ["메모 9"])
        }
        data.stays = []
        let missing = await Engine.localResult(.related(place: nil, kind: .memo), dates: context.dates,
                                               sources: data, now: now, calendar: calendar, stayKeyword: context.keyword)
        XCTAssertTrue(missing.isEmpty)
    }

    func testOnlyPaymentsInsideStay() async {
        typealias Engine = AssistantRecordQueryEngine
        var data = sources
        data.stays = [stay("가람", 11, 5, 9), stay("가람", 11, 5, 9),
                      PlaceStay(placeKey: "가람", displayName: "가람",
                                span: TimeSpan(start: at(11, 4, 23), end: at(11, 5, 8)), confidence: .high)]
        data.ledger.append(LedgerEntry(occurredAt: at(11, 5, 7), amount: 500, category: .food, title: "가상 아침"))
        let result = await Engine.localResult(.related(place: nil, kind: .spending), dates: ["2026-11-05"],
            sources: data, now: now, calendar: calendar, stayKeyword: "가람")
        XCTAssertEqual(result.total, 2)
        XCTAssertEqual(Engine.LocalQuestion.parse("그때 뭐 먹었지?"), .related(place: nil, kind: .food))
    }

    func testSemanticSampleRetainsHistory() async {
        var data = AssistantRecordQueryEngine.Sources()
        data.memos = (0..<3100).map { ActionMemo(occurredAt: now.addingTimeInterval(-86400 * Double($0)), kind: .idea, text: "가상 메모") }
        let all = await PersonalSemanticIndex.candidates(data, calendar: calendar)
        let sample = PersonalSemanticIndex.sample(all)
        XCTAssertEqual(all.count, 3100)
        XCTAssertEqual(Set(sample.map { $0.document.docId }).count, 3000)
        XCTAssertEqual(sample.prefix(2400).map { $0.document.day }, all.prefix(2400).map { $0.document.day })
        XCTAssertTrue(sample.contains { $0.document.day < all[2999].document.day })
    }

    func testStoredRegionsAndSemanticDocuments() async throws {
        var day = sealed(11, 11, steps: 1)
        day.routeRegionsV1 = ["가람시"]
        let decoded = try JSONDecoder().decode(TaptionSealedDay.self, from: JSONEncoder().encode(day))
        XCTAssertEqual(StayRegionIndex.routeDays(for: [decoded]).first?.regions, ["가람시"])
        var data = AssistantRecordQueryEngine.Sources()
        data.stays = [stay("가상 카페", 11, 2, 8)]
        data.memos = [ActionMemo(occurredAt: now, kind: .idea, text: "차단 123456789")]
        let docs = await PersonalSemanticIndex.candidates(data, calendar: calendar)
        XCTAssertEqual(docs.map { $0.document.text }, ["가상 카페"])
        XCTAssertEqual(docs.first?.document.docId.count, 51)
        let hits = MapHomeRecordSearch.search("카페", plans: [], stays: data.stays, memos: [], ledger: [], language: .korean)
        XCTAssertNotNil(MapHomeRecordSearch.sameNameVisit(["가상카페"], sections: hits))
        XCTAssertNil(MapHomeRecordSearch.sameNameVisit(["다른카페"], sections: hits))
    }

    func testObjectParticleFollowsTheFinalConsonant() {
        XCTAssertEqual(AssistantRecordQueryEngine.objectParticle(after: "천안"), "을")
        XCTAssertEqual(AssistantRecordQueryEngine.objectParticle(after: "제주"), "를")
        XCTAssertEqual(AssistantRecordQueryEngine.objectParticle(after: "카페 3"), "을")
        XCTAssertEqual(AssistantRecordQueryEngine.objectParticle(after: "cafe"), "를")
        XCTAssertEqual(AssistantRecordQueryEngine.sentence(.init(kind: .activity, aggregation: .list, total: 0), query: .init(kind: .activity, keyword: "천안"),
                                                          language: .korean, calendar: calendar, now: now), "기록에서 「천안」을 찾지 못했어요.")
    }

    func testCopulaFollowsTheFinalConsonantForSumAndAverageSentences() {
        typealias Engine = AssistantRecordQueryEngine
        XCTAssertEqual(Engine.copula(after: "38,000원"), "이에요")
        XCTAssertEqual(Engine.copula(after: "18,234걸음"), "이에요")
        XCTAssertEqual(Engine.copula(after: "30분"), "이에요")
        XCTAssertEqual(Engine.copula(after: "1시간 30분"), "이에요")
        XCTAssertEqual(Engine.copula(after: "4일"), "이에요")
        XCTAssertEqual(Engine.copula(after: "12.5 km"), "예요")
        XCTAssertEqual(Engine.copula(after: "10"), "이에요")
        XCTAssertEqual(Engine.copula(after: "12"), "예요")
        XCTAssertEqual(Engine.copula(after: "cafe"), "예요")

        func sumSentence(_ value: Double, unit: String?, total: Int = 2, language: MapHomeLanguage = .korean) -> String {
            Engine.sentence(.init(kind: .ledger, aggregation: .sum, total: total, value: value, unit: unit),
                            query: .init(kind: .ledger, aggregation: .sum), language: language, calendar: calendar, now: now)
        }
        func avgSentence(_ value: Double, unit: String?, language: MapHomeLanguage = .korean) -> String {
            Engine.sentence(.init(kind: .activity, aggregation: .avg, total: 2, value: value, unit: unit),
                            query: .init(kind: .activity, aggregation: .avg), language: language, calendar: calendar, now: now)
        }

        XCTAssertEqual(sumSentence(38_000, unit: "KRW", total: 3), "합계 38,000원이에요(3건).")
        XCTAssertEqual(avgSentence(38_000, unit: "KRW"), "평균 38,000원이에요.")
        XCTAssertEqual(sumSentence(18_234, unit: "steps"), "합계 18,234걸음이에요(2건).")
        XCTAssertEqual(avgSentence(18_234, unit: "steps"), "평균 18,234걸음이에요.")
        XCTAssertEqual(sumSentence(30, unit: "minutes"), "합계 30분이에요(2건).")
        XCTAssertEqual(avgSentence(90, unit: "minutes"), "평균 1시간 30분이에요.")
        XCTAssertEqual(sumSentence(4, unit: "days"), "합계 4일이에요(2건).")
        XCTAssertEqual(avgSentence(4, unit: "days"), "평균 4일이에요.")
        XCTAssertEqual(sumSentence(12_500, unit: "meters"), "합계 12.5 km예요(2건).")
        XCTAssertEqual(avgSentence(12_500, unit: "meters"), "평균 12.5 km예요.")
        XCTAssertEqual(avgSentence(10, unit: nil), "평균 10이에요.")
        XCTAssertEqual(avgSentence(12, unit: nil), "평균 12예요.")

        XCTAssertEqual(sumSentence(38_000, unit: "KRW", total: 3, language: .english), "Total ₩38,000 (3 items).")
        XCTAssertEqual(avgSentence(38_000, unit: "KRW", language: .english), "Average ₩38,000.")
        XCTAssertEqual(sumSentence(12_500, unit: "meters", language: .english), "Total 12.5 km (2 items).")
        XCTAssertEqual(avgSentence(12_500, unit: "meters", language: .english), "Average 12.5 km.")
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

extension AssistantRecordQueryEngineTests {
    func testTodayAndLastWeekExpenseTotalsWithoutLanguageRouting() {
        var week = calendar
        week.firstWeekday = 2
        var data = AssistantRecordQueryEngine.Sources()
        data.ledger = [
            LedgerEntry(occurredAt: at(11, 15), amount: 100, category: .food, title: "기간 전"),
            LedgerEntry(occurredAt: at(11, 16, 0), amount: 7_000, category: .food, title: "첫날"),
            LedgerEntry(occurredAt: at(11, 22, 23, 59), amount: 3_000, category: .food, title: "마지막 날"),
            LedgerEntry(occurredAt: at(11, 23, 0), amount: 4_500, category: .cafe, title: "오늘"),
            LedgerEntry(occurredAt: at(11, 23), amount: 900, kind: .income, category: .other, title: "수입"),
            LedgerEntry(occurredAt: at(11, 23), amount: 800, category: .food, title: "취소", canceledAt: now)
        ]
        let today = AssistantRecordQueryEngine.run(.init(kind: .ledger, aggregation: .sum, relative: .today),
                                                   sources: data, now: now, calendar: week)
        let lastWeek = AssistantRecordQueryEngine.run(.init(kind: .ledger, aggregation: .sum, relative: .lastWeek),
                                                      sources: data, now: now, calendar: week)
        XCTAssertEqual(today.value, 4_500)
        XCTAssertEqual(today.total, 1)
        XCTAssertEqual(lastWeek.value, 10_000)
        XCTAssertEqual(lastWeek.total, 2)
    }
}

extension AssistantRecordQueryEngineTests {
    /// QRY1222A04: 금액·대상·비교·기간·질문 종결어의 조합을 실제 장부 경계와 함께 검증한다.
    func testKoreanExpenseDateQuestionCompositionalMatrixAndBoundaries() async throws {
        let endings = ["언제냐", "언제지", "언제였더라", "찾아봐", "있나"]
        let cases: [(String, ExpenseDateQuestion.Target, ExpenseDateQuestion.Comparison)] = [
            ("23000원 지출한 날이", .payment, .equal),
            ("23,000원짜리 결제를 한 날짜", .payment, .equal),
            ("하루 총지출이 정확히 23000원인 날짜", .day, .equal),
            ("23000원 이상 지출한 날", .day, .atLeast),
            ("23000원 이하 지출한 날", .day, .atMost),
            ("23000원 초과 지출한 날", .day, .over),
            ("23000원 미만 지출한 날", .day, .under),
            ("개별 23000원 결제한 날짜", .payment, .equal),
            ("건당 23000원 이상 결제한 날", .payment, .atLeast)
        ]
        for (stem, target, comparison) in cases {
            for ending in endings {
                let request = try XCTUnwrap(ExpenseDateQuestion.parse(stem + ending), stem + ending)
                XCTAssertEqual(request.amount, 23_000)
                XCTAssertEqual(request.target, target, stem + ending)
                XCTAssertEqual(request.comparison, comparison, stem + ending)
            }
        }
        XCTAssertEqual(ExpenseDateQuestion.parse("오늘 23000원 지출한 날이 언제냐")?.relative, .today)
        XCTAssertEqual(ExpenseDateQuestion.parse("지난주 하루 총지출 23000원 날짜")?.relative, .lastWeek)
        XCTAssertEqual(ExpenseDateQuestion.parse("어제 23,000원 결제한 날짜")?.relative, .yesterday)

        var data = AssistantRecordQueryEngine.Sources()
        data.ledger = [
            LedgerEntry(occurredAt: at(11, 20, 9), amount: 20_000, category: .food, title: "가짜 아침"),
            LedgerEntry(occurredAt: at(11, 20, 18), amount: 3_000, category: .cafe, title: "가짜 커피"),
            LedgerEntry(occurredAt: at(11, 21, 10), amount: 23_000, category: .food, title: "가짜 점심"),
            LedgerEntry(occurredAt: at(11, 22, 10), amount: 23_001, category: .food, title: "가짜 저녁"),
            LedgerEntry(occurredAt: at(11, 22, 11), amount: 22_999, category: .food, title: "취소 항목", canceledAt: now),
            LedgerEntry(occurredAt: at(11, 22, 12), amount: 23_000, kind: .income, category: .other, title: "가짜 환급")
        ]
        for amount in ["23000", "23,000", "2.3만", "2만3천", "이만 삼천"] {
            let question = try XCTUnwrap(ExpenseDateQuestion.parse(amount + "원 지출한 날이 언제냐"))
            XCTAssertEqual(question.amount, 23000)
            XCTAssertEqual(question.target, .payment)
        }
        for text in ["오늘 5만원 넘게 썼어?", "23000원 지출 기록해줘", "23000원 결제", "하루 0원 쓴 날", "23,00원 지출한 날", "2만원 3만원 쓴 날", "3만원 미만 쓴 날 삭제해"] {
            XCTAssertNil(ExpenseDateQuestion.parse(text), text)
        }
        let day = try XCTUnwrap(ExpenseDateQuestion.parse("하루 총지출이 정확히 23000원인 날짜"))
        let dayResult = await AssistantRecordQueryEngine.expenseDates(day, sources: data, now: now, calendar: calendar)
        XCTAssertEqual(dayResult.items.map(\.date), ["2026-11-21", "2026-11-20"])
        XCTAssertEqual(dayResult.items.map(\.amountKRW), [23_000, 23_000])

        let payment = try XCTUnwrap(ExpenseDateQuestion.parse("개별 23000원 결제한 날짜"))
        let paymentResult = await AssistantRecordQueryEngine.expenseDates(payment, sources: data, now: now, calendar: calendar)
        XCTAssertEqual(paymentResult.items.map(\.date), ["2026-11-21"])
        XCTAssertEqual(paymentResult.items.first?.time, "10:00")
        let over = try XCTUnwrap(ExpenseDateQuestion.parse("23000원 초과 지출한 날"))
        let overResult = await AssistantRecordQueryEngine.expenseDates(over, sources: data, now: now, calendar: calendar)
        XCTAssertEqual(overResult.items.map(\.date), ["2026-11-22"])
        XCTAssertTrue(paymentResult.items.allSatisfy { $0.title != "취소 항목" })
        data.ledger += [
            LedgerEntry(occurredAt: at(11, 21, 15), amount: 23_000, title: "같은 날 두 번째"),
            LedgerEntry(occurredAt: at(11, 19), amount: 22_999, title: "경계 아래"),
            LedgerEntry(occurredAt: at(11, 24), amount: 23_000, title: "미래")
        ]
        for (text, days) in [("23000원 지출한 날이 언제냐", [21]), ("23000원 이상 쓴 날", [22,21,20]),
                             ("23000원 초과 쓴 날", [22,21]), ("23000원 이하 쓴 날", [20,19]),
                             ("23000원 미만 쓴 날", [19]), ("하루 합계가 23000원인 날", [20]),
                             ("어제 23000원 초과 지출한 날", [22])] {
            let q = try XCTUnwrap(AssistantRecordQueryEngine.LocalQuestion.parse(text), text)
            let result = await AssistantRecordQueryEngine.localResult(q, dates: [], sources: data, now: now, calendar: calendar)
            XCTAssertEqual(result.items.map(\.date), days.map { "2026-11-\($0)" }, text)
            XCTAssertEqual(result.total, days.count, text)
        }
    }
}

extension AssistantRecordQueryEngineTests {
    /// QRY1222A02: 기간 표현과 질문 어순을 폭넓게 조합한다. 금액·기간을 실제 조건으로 읽었는지도 확인한다.
    func testKoreanRecordQuestionsHaveSemanticQueriesAcross500Utterances() throws {
        let ledgerPeriods: [(String, AssistantRecordQuery.Relative)] = [
            ("오늘", .today), ("어제", .yesterday), ("이번 주", .thisWeek), ("이번주", .thisWeek),
            ("지난주", .lastWeek), ("지난 주", .lastWeek), ("저번주", .lastWeek), ("저번 주", .lastWeek),
            ("이번 달", .thisMonth), ("이번달", .thisMonth), ("지난달", .lastMonth), ("지난 달", .lastMonth),
            ("최근 7일", .last7d), ("최근 일주일", .last7d), ("최근 30일", .last30d)
        ]
        let ledgerQuestions = [
            "총 얼마 썼어?", "지출 합계 알려줘", "쓴 돈이 얼마야?", "결제 내역 보여줘",
            "얼마나 지출했지?", "지출을 합산해 줘", "내 소비 금액 알려줘", "사용한 금액이 궁금해",
            "돈을 얼마나 썼는지 알려줘", "지출 총액 계산해 줘", "쓴 금액 합계가 얼마야?",
            "소비 내역 확인해 줘", "결제한 돈을 알려줘", "지출이 몇 건이야?", "얼마 결제했어?",
            "총 지출을 보여 줘", "내가 쓴 돈을 찾아줘", "지출 목록을 알려줘", "소비 합계 보여줘",
            "결제 금액을 합쳐 줘", "얼마나 소비했는지 알려줘", "쓴 내역을 확인해 줘", "지출 기록 있어?"
        ]
        var unique = Set<String>()
        for (period, relative) in ledgerPeriods {
            for question in ledgerQuestions {
                let text = period + " " + question
                XCTAssertTrue(unique.insert(text).inserted)
                let query = try XCTUnwrap(MiniLedgerQuestion.parse(text)?.query, text)
                XCTAssertEqual(query.kind, .ledger, text)
                XCTAssertEqual(query.relative, relative, text)
                let lists = ["내역", "목록", "찾아줘", "기록 있어"].contains(where: question.contains)
                XCTAssertEqual(query.aggregation, question.contains("몇 건") ? .count : lists ? .list : .sum, text)
                XCTAssertNil(query.amount, text)
            }
        }
        XCTAssertEqual(unique.count, 345)
        let groups: [(AssistantRecordQuery.Kind, AssistantRecordQuery.Metric?, [String])] = [
            (.activity, .steps, ["몇 걸음 걸었어?", "걸음 수 알려줘", "걸음 수 보여줘", "몇 걸음 걸었지?", "걸음 수 얼마야?"]),
            (.activity, .sleepMinutes, ["몇 시간 잤어?", "수면 시간 알려줘", "수면 시간 보여줘", "얼마나 잤어?", "잠을 얼마나 잤어?"]),
            (.schedule, nil, ["일정 뭐야?", "약속 알려줘", "일정 보여줘", "할 일 있어?", "스케줄 뭐 있어?"]),
            (.memos, nil, ["메모 찾아줘", "쓴 메모 보여줘", "작성한 메모 알려줘", "메모 목록 보여줘", "메모 있어?"])
        ]
        for (period, relative) in ledgerPeriods {
            for (kind, metric, questions) in groups {
                for question in questions {
                    let text = period + " " + question
                    XCTAssertTrue(unique.insert(text).inserted)
                    let lookup = try XCTUnwrap(MiniChatLookup.parse(text, now: now, calendar: calendar), text)
                    XCTAssertEqual(lookup.query.kind, kind, text)
                    XCTAssertEqual(lookup.query.metric, metric, text)
                    XCTAssertEqual(lookup.query.relative, relative, text)
                }
            }
        }
        XCTAssertEqual(unique.count, 645)
        for text in ["커피 4500원", "내일 3시 가짜 치과", "메모해 줘 우산 사기", "지출을 추가해 줘", "일정 만들어 줘",
                     "오늘 점심 9000원 썼어", "택시비 만 이천 원 결제했어", "오늘 얼마나 걸었어", "내일 3시 약속 알려줘"] {
            XCTAssertNil(MiniChatLookup.parse(text, now: now, calendar: calendar), text)
        }
    }
}

extension AssistantRecordQueryEngineTests {
    func testLedgerConversationAndAmountBoundaries() async throws {
        func parse(_ text: String, _ prior: AssistantRecordQuery? = nil) throws -> MiniChatLookup {
            try XCTUnwrap(MiniChatLookup.parse(text, previous: prior, now: now, calendar: calendar), text)
        }
        let today = try parse("나 오늘 얼마 썼어")
        let yesterday = try parse("그럼 어제는?", today.query)
        let coffee = try parse("커피만 보면?", yesterday.query)
        XCTAssertEqual(coffee.query.relative, .yesterday)
        let month = try parse("이번 달은?", coffee.query)
        XCTAssertEqual(month.query.keyword, "커피")
        XCTAssertEqual(month.query.relative, .thisMonth)
        let (result, _) = await month.search(sources, now: now, calendar: calendar)
        XCTAssertEqual(result.value, 7_000)
        XCTAssertEqual(try parse("식비만", today.query).query.categoryID, "food")
        XCTAssertEqual(try parse("내역 보기", month.query).query.aggregation, .list)
        XCTAssertEqual(try parse("오늘 커피 4,500원 결제했어?").query.amount, 4_500)
        XCTAssertTrue(try parse("오늘 수입 얼마야").query.income)
        XCTAssertEqual(try parse("이번 달 교통비 얼마야").query.categoryID, "transport")
        XCTAssertEqual(try parse("내일 약속 알려줘").query.from, "2026-11-24")
        XCTAssertNil(MiniChatLookup.parse("그럼 어제는?", now: now, calendar: calendar))
        XCTAssertTrue(MiniLedgerQuestion.needsClarification("택시 25000원 결제했어?"))
        XCTAssertFalse(MiniLedgerQuestion.needsClarification("택시 25000원 결제했어"))
        var data = AssistantRecordQueryEngine.Sources()
        data.ledger = [
            LedgerEntry(occurredAt: now, amount: 50_000, category: .food, title: "시험 식사"),
            LedgerEntry(occurredAt: at(11, 22), amount: 47_000, category: .food, title: "어제 식사")
        ]
        for (text, expected) in [("오늘 5만원 넘게 썼어?", "아니요"), ("오늘 5만원 이상 썼어?", "네"),
                                 ("오늘 어제보다 더 썼어?", "3,000")] {
            let lookup = try parse(text)
            let (total, prior) = await lookup.search(data, now: now, calendar: calendar)
            XCTAssertEqual(total.value, 50_000)
            let reply = lookup.answer(total, yesterday: prior, language: .korean, now: now, calendar: calendar)
            XCTAssertTrue(reply.contains(expected), reply)
        }
    }
}

extension AssistantRecordQueryEngineTests {
    func testMemoDatesBeforeDisplayLimit() async throws {
        var data = AssistantRecordQueryEngine.Sources()
        for day in 1...15 {
            data.ledger.append(LedgerEntry(occurredAt: at(11, day), amount: 23000, title: "가상 지출"))
        }
        data.memos = [1, 16].map { ActionMemo(occurredAt: at(11, $0), kind: .idea, text: "가상 메모") }
        let query = try XCTUnwrap(MiniChatLookup.parse("이번 달 하루에 23000원 쓴 날 메모 보여줘", now: now, calendar: calendar))
        let result = await query.search(data, now: now, calendar: calendar).0
        XCTAssertEqual(result.total, 1)
        XCTAssertEqual(result.items.first?.date, "2026-11-01")
        data.ledger = []
        let empty = await query.search(data, now: now, calendar: calendar).0
        XCTAssertTrue(empty.isEmpty)
    }

    func testLocalForecastUsesCompletedDaysOnly() async throws {
        var data = AssistantRecordQueryEngine.Sources()
        data.ledger = [
            LedgerEntry(occurredAt: at(11, 20), amount: 3000, category: .food, title: "가상 식사"),
            LedgerEntry(occurredAt: at(11, 22), amount: 9000, category: .transport, title: "가상 교통"),
            LedgerEntry(occurredAt: at(11, 23), amount: 5000, category: .food, title: "가상 점심")
        ]
        for (tail, total) in [("월말 예상액 알려줘","15,000"), ("다음 달 얼마나 쓸까","31,000"), ("일주일 예상액 알려줘","7,000")] {
            let query = try XCTUnwrap(MiniChatLookup.parse("최근 3일 식비 기준으로 " + tail, now: now, calendar: calendar))
            let (result, base) = await query.search(data, now: now, calendar: calendar)
            XCTAssertEqual(result.value, 1000)
            let line = query.answer(result, yesterday: base, language: .korean, now: now, calendar: calendar)
            XCTAssertTrue(line.hasSuffix(total), line)
        }
    }
}

extension AssistantRecordQueryEngineTests {
    func testEightLocalAnalysesAndSparseHistory() async throws {
        var data = AssistantRecordQueryEngine.Sources()
        data.ledger = [2, 9, 16].map { LedgerEntry(occurredAt: at(11, $0), amount: 1000, category: .food, title: "가상 반복") }
        data.ledger.append(LedgerEntry(occurredAt: at(11, 22), amount: 18000, category: .food, title: "가상 식사"))
        data.ledger.append(LedgerEntry(occurredAt: at(10, 30), amount: 3000, category: .food, title: "가상 식사"))
        data.ledger.append(LedgerEntry(occurredAt: now, amount: 90000, category: .food, title: "오늘 제외"))
        for (tail, expected) in [("지출 이상한 날 찾아줘","2,000원 초과 1일"), ("평소보다 많이 쓴 날은?","1,000원 초과 1일"),
                                 ("정기 결제 추려줘","가상 반복 1,000원 × 3"), ("가장 아낄 수 있는 항목은?","가상 식사 18,000원"),
                                 ("예산 추천해줘","18,900원"), ("얼마나 줄이면 좋을까","2,100원"),
                                 ("주말 소비 패턴 분석해줘","주말 6일 평균 3,000원"), ("지출 증가 이유 알려줘","가상 식사 +15,000원")] {
            let lookup = try XCTUnwrap(MiniChatLookup.parse("최근 21일 식비 기준으로 " + tail, now: now, calendar: calendar))
            let analysis = try XCTUnwrap(lookup.analysis)
            let line = await analysis.answer(data, now: now, calendar: calendar)
            XCTAssertTrue(line.contains(expected), line)
            let empty = await analysis.answer(.init(), now: now, calendar: calendar)
            XCTAssertTrue(empty.contains("지출 기록이 없어요"), empty)
        }
    }
}

extension AssistantRecordQueryEngineTests {
    private func activity(_ id: String, _ start: Date, _ end: Date?, behavior: String? = nil) -> ActualRecord {
        ActualRecord(planID: nil, title: "시험", categoryID: id, startedAt: start, endedAt: end, source: .manual, behavior: behavior)
    }

    private func lookup(_ text: String, after prior: MiniChatLookup? = nil, custom: [MapUserActivityCategory] = []) throws -> MiniChatLookup {
        try XCTUnwrap(MiniChatLookup.parse(text, previous: prior?.query, previousActivity: prior?.activity, previousDaily: prior?.daily,
                                         custom: custom, now: now, calendar: calendar), text)
    }

    func testYearEndIntervalUsesLocalMidnightAndPreservesFollowUp() async throws {
        let january = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        let anchor = try XCTUnwrap(calendar.date(byAdding: .day, value: 4, to: january))
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("sleep", at(12, 31, 23), january.addingTimeInterval(7200)),
            activity("sleep", january.addingTimeInterval(86400), january.addingTimeInterval(90000))
        ])
        for range in ["12월 31일부터 1월 1일까지", "2026년 12월 31일부터 01월 1일까지",
                      "12월 31일부터 2027년 1월 1일까지", "2026년 12월 31일부터 2027년 1월 1일까지"] {
            let q = try XCTUnwrap(MiniChatLookup.parse(range + " 몇 시간 잤어?", now: anchor, calendar: calendar), range)
            XCTAssertEqual(q.query.from, "2026-12-31")
            XCTAssertEqual(q.query.to, "2027-01-01")
            let answer = await q.search(data, now: anchor, calendar: calendar).0
            XCTAssertEqual(answer.value, 180)
            XCTAssertEqual(answer.items.map(\.date), ["2027-01-01", "2026-12-31"])
            let next = try XCTUnwrap(MiniChatLookup.parse("그럼 1월 1일은?", previous: q.query, previousActivity: q.activity,
                                                         now: anchor, calendar: calendar))
            let nextResult = await next.search(data, now: anchor, calendar: calendar).0
            XCTAssertEqual(nextResult.value, 120)
        }
        let onLastDay = try XCTUnwrap(MiniChatLookup.parse("12월 31일부터 1월 1일까지 몇 시간 잤어?",
                                                         now: at(12, 31, 23), calendar: calendar))
        XCTAssertEqual(onLastDay.query.from, "2026-12-31")
        XCTAssertEqual(onLastDay.query.to, "2027-01-01")
        for range in ["12월 32일부터 1월 1일까지", "12월 31일부터 30일까지", "2026년 12월 31일부터 2026년 1월 1일까지"] {
            XCTAssertNil(MiniChatLookup.parse(range + " 몇 시간 잤어?", now: anchor, calendar: calendar), range)
        }
    }

    func testYearEndPaymentMemoUsesSameCalendarAsQuestion() async throws {
        let anchor = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3)))
        var data = AssistantRecordQueryEngine.Sources()
        for day in [30, 31] {
            data.ledger.append(LedgerEntry(occurredAt: at(12, day), amount: 3000, title: "가상 지출"))
            data.memos.append(ActionMemo(occurredAt: at(12, day), kind: .idea, text: "가상 메모"))
        }
        let q = try XCTUnwrap(MiniChatLookup.parse("12월 31일부터 1월 1일까지 삼천 원 쓴 날 메모 보여줘",
                                                  now: anchor, calendar: calendar))
        XCTAssertEqual(q.query.from, "2026-12-31")
        XCTAssertEqual(q.query.to, "2027-01-01")
        let result = await q.search(data, now: anchor, calendar: calendar).0
        XCTAssertEqual(result.items.map(\.date), ["2026-12-31"])
    }

    func testLiveSleepAndExplicitDateFollowUpsDoNotCopyAnswers() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("sleep", at(11, 22, 1), at(11, 22, 4)),
            activity("sleep", at(11, 22, 23), at(11, 23, 6)),
            activity("sleep", at(11, 23, 5), at(11, 23, 7)),
            activity("sleep", at(11, 23, 19, 45), nil),
            activity("sleep", at(11, 23, 21), at(11, 23, 22))
        ])
        var previous: MiniChatLookup?
        for (question, minutes) in [("오늘 몇 시간 잤어", 435), ("그러면 어제 몇 시간 잤어", 240),
                                    ("그러면 오늘 몇 시간 잤어", 435), ("그럼 어제는?", 240), ("오늘은?", 435)] {
            let q = try lookup(question, after: previous)
            let (result, _) = await q.search(data, now: now, calendar: calendar)
            XCTAssertEqual(result.value, Double(minutes), question)
            XCTAssertEqual(result.items.first?.time, minutes == 435 ? "00:00–07:00, 19:45–20:00" : "01:00–04:00, 23:00–24:00")
            let line = q.answer(result, yesterday: nil, language: .korean, now: now, calendar: calendar)
            XCTAssertTrue(line.contains(minutes == 435 ? "7시간 15분" : "4시간"), line)
            XCTAssertFalse(line.contains("확정되지"))
            previous = q
        }
        XCTAssertNil(MiniChatLookup.parse("덕분에 버그를 발견했다", previous: previous?.query, previousActivity: previous?.activity, now: now, calendar: calendar))
        let empty = try lookup("오늘 몇 시간 잤어")
        let (result, _) = await empty.search(.init(sealedDays: [sealed(11, 22, steps: 0, sleep: 288)]), now: now, calendar: calendar)
        XCTAssertTrue(result.isEmpty)
        XCTAssertNil(result.value)
    }

    func testMealThresholdAndSessionVsDailyTotals() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("eating", at(11, 18, 12), at(11, 18, 14)),
            activity("eating", at(11, 19, 8), at(11, 19, 9)),
            activity("eating", at(11, 19, 17), at(11, 19, 18, 30)),
            activity("eating", at(11, 19, 18), at(11, 19, 18, 25)),
            activity("eating", at(11, 20, 10), at(11, 20, 12, 1)),
            activity("exercise", at(11, 20, 13), at(11, 20, 17))
        ])
        let cases: [(String,[String])] = [
            ("2시간 넘게 밥먹은 날이 언제야", ["20","19"]),
            ("두 시간 이상 식사한 날 알려줘", ["20","19","18"]),
            ("식사 시간이 2시간 미만인 날은?", []),
            ("한 번에 2시간 넘게 밥 먹은 날", ["20"]),
            ("2시간 30분 이상 식사한 날", ["19"]),
            ("120분 이하 밥을 먹은 날", ["18"]),
            ("11월 19일 식사 몇 시간 했어?", ["19"])
        ]
        for (question, expected) in cases {
            let q = try lookup(question)
            let (result, _) = await q.search(data, now: now, calendar: calendar)
            XCTAssertEqual(result.items.map(\.date), expected.map { "2026-11-" + $0 }, question)
            if expected.contains("19") { XCTAssertEqual(result.items.first { $0.date.hasSuffix("19") }?.value, 150) }
        }
    }

    func testFollowUpThresholdPreservesSingleMealUntilDailySumRequested() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("eating", at(11, 19, 8), at(11, 19, 10, 15)),
            activity("eating", at(11, 19, 18), at(11, 19, 19)),
            activity("eating", at(11, 20, 12), at(11, 20, 15))
        ])
        let first = try lookup("한 번에 2시간 넘게 밥 먹은 날")
        let refined = try lookup("그중 3시간 이상은?", after: first)
        let (sessions, _) = await refined.search(data, now: now, calendar: calendar)
        XCTAssertEqual(sessions.items.map(\.date), ["2026-11-20"])
        let daily = try lookup("그럼 하루 합계는?", after: refined)
        let (totals, _) = await daily.search(data, now: now, calendar: calendar)
        XCTAssertEqual(totals.items.map(\.date), ["2026-11-20", "2026-11-19"])
        XCTAssertEqual(totals.items.last?.value, 195)
    }

    func testActivityWindowAndRefinement() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("eating", at(11, 19, 11), at(11, 19, 14, 30)),
            activity("eating", at(11, 20, 12), at(11, 20, 16)),
            activity("eating", at(11, 21, 12), at(11, 21, 17)),
            activity("exercise", at(11, 19, 12), at(11, 19, 16))
        ])
        let first = try lookup("최근 7일 평일 오후에 2시간 넘게 밥 먹은 날이 언제야?")
        let (days, _) = await first.search(data, now: now, calendar: calendar)
        XCTAssertEqual(days.items.map(\.value), [240, 150])
        XCTAssertEqual(days.items.last?.time, "12:00–14:30")
        let second = try lookup("그중 3시간 이상은?", after: first)
        let (filtered, _) = await second.search(data, now: now, calendar: calendar)
        XCTAssertEqual(filtered.items.map(\.date), ["2026-11-20"])
        let third = try lookup("그럼 운동은?", after: second)
        let (exercise, _) = await third.search(data, now: now, calendar: calendar)
        XCTAssertEqual(exercise.items.map(\.date), ["2026-11-19"])
        let average = try lookup("11월 19일부터 20일까지 평균 식사 시간 알려줘")
        let (result, _) = await average.search(data, now: now, calendar: calendar)
        XCTAssertEqual(result.value, 225)
        XCTAssertNil(MiniChatLookup.parse("운동이랑 공부 각각 몇 시간 했어", now: now, calendar: calendar))
        XCTAssertTrue(MiniActivityQuestion.needsClarification("운동이랑 공부 각각 몇 시간 했어"))
        XCTAssertFalse(MiniActivityQuestion.needsClarification("운동 2시간 이상 한 날 메모 보여줘"))
    }

    func testRefiningOneWindowKeepsTheOtherAndTheThreshold() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("eating", at(11, 13, 8), at(11, 13, 11)),
            activity("eating", at(11, 19, 7), at(11, 19, 10)),
            activity("eating", at(11, 20, 7), at(11, 20, 9)),
            activity("eating", at(11, 21, 7), at(11, 21, 11)),
            activity("eating", at(11, 22, 13), at(11, 22, 16))
        ])
        let first = try lookup("최근 7일 중 평일 오후에 2시간 넘게 밥 먹은 날이 언제야?")
        let morning = try lookup("그럼 오전은?", after: first)
        let (weekdays, _) = await morning.search(data, now: now, calendar: calendar)
        XCTAssertEqual(weekdays.items.map(\.date), ["2026-11-19"])
        XCTAssertEqual(weekdays.value, 180)
        XCTAssertTrue(morning.answer(weekdays, yesterday: nil, language: .korean, now: now, calendar: calendar).contains("평일 오전"))
        let weekends = try lookup("그럼 주말은?", after: morning)
        let (weekend, _) = await weekends.search(data, now: now, calendar: calendar)
        XCTAssertEqual(weekend.items.map(\.date), ["2026-11-21"])
        XCTAssertEqual(weekend.value, 240)
        let explicit = try lookup("어제 몇 시간 밥 먹었어?", after: weekends)
        let (yesterday, _) = await explicit.search(data, now: now, calendar: calendar)
        XCTAssertEqual(yesterday.value, 180)
        XCTAssertNil(explicit.activity?.limit)
        XCTAssertNil(explicit.activity?.window.hours)
    }

    func testContinuousAtMidnightUsesStartDayButDailyTotalClips() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("sleep", at(11, 22, 22), at(11, 23, 4)),
            activity("sleep", at(11, 23, 3), at(11, 23, 6)),
            activity("sleep", at(11, 23, 19), nil)
        ])
        let first = try lookup("어제 한 번에 7시간 이상 잔 날이 언제야?")
        let (night, _) = await first.search(data, now: now, calendar: calendar)
        XCTAssertEqual(night.value, 480)
        XCTAssertEqual(night.items.first?.time, "22:00–2026-11-23 06:00")
        let today = try lookup("오늘 한 번에 5시간 이상 잔 날이 언제야?")
        let (other, _) = await today.search(data, now: now, calendar: calendar)
        XCTAssertTrue(other.isEmpty)
        let sum = try lookup("오늘 몇 시간 잤어?")
        let (daily, _) = await sum.search(data, now: now, calendar: calendar)
        XCTAssertEqual(daily.value, 420)
        let current = try lookup("오늘 한 번에 1시간 이상 잔 날이 언제야?")
        let (ongoing, _) = await current.search(data, now: now, calendar: calendar)
        XCTAssertEqual(ongoing.value, 60)
    }

    func testActivityDisplayMatchesTimelineWithoutRoundingDuration() async throws {
        let start = at(11, 22, 6).addingTimeInterval(15)
        let sleep = ActualRecord(planID: nil, title: "수면", categoryID: "sleep", startedAt: start,
                                 endedAt: start.addingTimeInterval(7200), source: .healthKit)
        let rail = MapHomeTimeRailSegmentEngine.segments(from: [sleep], on: start, asOf: now, calendar: calendar)
        let segment = try XCTUnwrap(rail.first { $0.categoryID == "sleep" })
        XCTAssertEqual(segment.startMinute, 360)
        XCTAssertEqual(segment.endMinute, 481)
        let data = AssistantRecordQueryEngine.Sources(actuals: [sleep])
        let query = try lookup("어제 몇 시간 잤어?")
        let (result, _) = await query.search(data, now: now, calendar: calendar)
        XCTAssertEqual(result.items.first?.time, "06:00–08:01")
        XCTAssertEqual(result.value, 120)
        let strict = try lookup("2시간 넘게 잔 날이 언제야?")
        let (excluded, _) = await strict.search(data, now: now, calendar: calendar)
        XCTAssertTrue(excluded.isEmpty)
        let late = activity("sleep", at(11, 22, 21), at(11, 23, 0).addingTimeInterval(-10))
        let (included, _) = await strict.search(.init(actuals: [late]), now: now, calendar: calendar)
        XCTAssertEqual(included.items.first?.time, "21:00–24:00")
        XCTAssertEqual(try XCTUnwrap(included.value) * 60, 10_790, accuracy: 0.001)
    }

    func testMealTimeWithInterveningQuestionWords() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("eating", at(11, 22, 8), at(11, 22, 9)),
            activity("eating", at(11, 22, 12, 10), at(11, 22, 13, 40))
        ])
        for text in ["어제 점심을 언제 먹었어?", "어제 점심 몇 시부터 몇 시까지 먹었어?", "어제 점심 몇 분 동안 먹었어?"] {
            let question = try lookup(text)
            let (result, _) = await question.search(data, now: now, calendar: calendar)
            XCTAssertEqual(result.value, 90, text)
            XCTAssertEqual(result.items.first?.time, "12:10–13:40", text)
        }
    }

    func testNaturalWordOrderAndBoundaries() async throws {
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("sleep", at(11, 22, 22), at(11, 23, 6)),
            activity("exercise", at(11, 23, 13), at(11, 23, 17)),
            activity("work", at(11, 22, 9), at(11, 22, 10), behavior: "meeting")
        ])
        for (question, minutes) in [
            ("나 오늘 몇 시간 정도 잤어?", 360), ("수면 시간 어제는 얼마야", 120),
            ("어제와 오늘 수면 시간 합계", 480), ("오늘 내가 오후 2시부터 4시까지 운동 얼마나 했어?", 120),
            ("어제 회의 몇 시부터 몇 시까지 했어?", 60), ("한 번에 7시간 이상 잔 날이 언제야?", 480)
        ] {
            let q = try lookup(question)
            let parsed = try XCTUnwrap(q.activity, question)
            let result = parsed.search(q.query, sources: data, now: now, calendar: calendar)
            XCTAssertEqual(result.value, Double(minutes), question)
        }
        XCTAssertEqual(LiveMovementIntent.parse("오늘 이동 시간 알려줘")?.metric, .time)
        let car = TravelSegment(mode: .car, span: TimeSpan(start: at(11, 23, 8), end: at(11, 23, 9)),
                                distanceMeters: 0, confidence: .high, evidence: [])
        let trip = try lookup("오늘 몇 분 운전했어?")
        let (travel, _) = await trip.search(.init(actuals: [activity("movement", at(11, 23, 8), at(11, 23, 9), behavior: "automotive")],
                                                 travel: [car]), now: now, calendar: calendar)
        XCTAssertEqual(travel.value, 60)
        let summary = try lookup("어제 몇 시간 잤어?")
        let (sealedOnly, _) = await summary.search(.init(sealedDays: [sealed(11, 22, steps: 0, sleep: 288)]), now: now, calendar: calendar)
        XCTAssertEqual(sealedOnly.value, 288)
        XCTAssertNil(sealedOnly.items.first?.time)
        let item = MapUserActivityCategory(id: UUID(), title: "저녁 연습", systemImage: "star", hex: "111111")
        let custom = try lookup("오늘 저녁 연습 몇 시간 했어?", custom: [item])
        XCTAssertEqual(custom.activity?.subject.category, "custom:" + item.id.uuidString)
        XCTAssertNil(custom.activity?.window.hours)
        for text in ["오늘 2시간 운동 일정 추가해줘", "내일 2시간 자고 깨워줘", "11월 31일 운동 몇 시간 했어?", "운동 30분 후 알람"] {
            XCTAssertNil(MiniChatLookup.parse(text, now: now, calendar: calendar), text)
        }
    }

    func testEveryCatalogActivityAndCustomCategories() async throws {
        for category in RecordClassificationCatalog.categories {
            let record = activity(category.id, at(11, 23, 12), at(11, 23, 13))
            let q = try lookup("오늘 \(category.title) 몇 시간 했어")
            let (result, _) = await q.search(.init(actuals: [record]), now: now, calendar: calendar)
            XCTAssertEqual(result.value, 60, category.title)
            for detail in category.details {
                let q = try lookup("어제 \(detail.title) 몇 시간 했어")
                let actual = activity(category.id, at(11, 22, 9), at(11, 22, 10, 30), behavior: detail.behavior)
                let (row, _) = await q.search(.init(actuals: [actual]), now: now, calendar: calendar)
                XCTAssertEqual(row.value, 90, detail.title)
            }
        }
        let item = MapUserActivityCategory(id: UUID(), title: "도자기 연습", systemImage: "star", hex: "111111")
        let q = try lookup("오늘 도자기 연습 언제 했어", custom: [item])
        let record = activity("custom:" + item.id.uuidString, at(11, 23, 10), at(11, 23, 11))
        let (row, _) = await q.search(.init(actuals: [record]), now: now, calendar: calendar)
        XCTAssertEqual(row.items.first?.time, "10:00–11:00")
    }
}

extension AssistantRecordQueryEngineTests {
    func testDayDistanceAndTravelFollowUpMatchSealedCalendar() async throws {
        var digest = sealed(11, 22, steps: 0, movement: 73)
        let key = MapHomeCalendarTimeKind.distance.rawValue
        digest.distanceMeters = 9_000
        digest.metrics[key] = 4_500
        let query = try lookup("어제 이동거리 얼마야?")
        let duration = try lookup("그럼 시간은?", after: query)
        let leg = TravelSegment(mode: .car, span: TimeSpan(start: at(11, 22, 10), end: at(11, 22, 11)),
                                distanceMeters: 800, confidence: .high, evidence: [])
        for meters in [4_500.0, 9_000.0] {
            let data = AssistantRecordQueryEngine.Sources(sealedDays: [digest], travel: [leg])
            let totals = MapHomeCalendarTimeTotalsPolicy.totals(
                actuals: [], travel: [leg], stays: [], placeKinds: [:], month: now, asOf: now,
                calendar: calendar, sealed: [digest.dayStart: digest])
            XCTAssertEqual(totals[digest.dayStart]?[key], meters)
            let answer = await query.search(data, now: now, calendar: calendar).0
            XCTAssertEqual(answer.value, meters)
            let metric = AssistantRecordQueryEngine.run(.init(kind: .activity, metric: .distance, aggregation: .sum),
                                                        sources: data, now: now, calendar: calendar)
            XCTAssertEqual(metric.value, meters)
            let time = await duration.search(data, now: now, calendar: calendar).0
            XCTAssertEqual(time.value, 73)
            XCTAssertNil(time.items.first?.time)
            let text = duration.answer(time, yesterday: nil, language: .korean, now: now, calendar: calendar)
            XCTAssertTrue(text.contains("이동시간"))
            XCTAssertTrue(text.contains("하루 합계 기준"))
            digest.metrics[key] = nil
        }
    }

    func testSpokenRecordSearchUsesActualIntervalsAndIndependentMetrics() async throws {
        let span = TimeSpan(start: at(11, 22, 23, 30), end: at(11, 23, 0, 30))
        let data = AssistantRecordQueryEngine.Sources(actuals: [
            activity("movement", at(11, 23, 0, 10), at(11, 23, 0, 40)),
            activity("sleep", at(11, 22, 1), at(11, 22, 6)),
            activity("sleep", at(11, 23, 1), at(11, 23, 7, 15))
        ], travel: [
            TravelSegment(mode: .car, span: span, distanceMeters: 6000, confidence: .high, evidence: []),
            TravelSegment(mode: .walking, span: TimeSpan(start: at(11, 23, 10), end: at(11, 23, 10, 20)),
                          distanceMeters: 1200, confidence: .high, evidence: []),
            TravelSegment(mode: .car, span: TimeSpan(start: at(11, 23, 21), end: at(11, 23, 22)),
                          distanceMeters: 500, confidence: .high, evidence: [])
        ])
        var prior: MiniChatLookup?
        for (text, value, unit) in [
            ("어제 몇 시간 잤어?", 300, "minutes"), ("오늘 몇 시간 잤어?", 375, "minutes"),
            ("혹시 내가 오늘 몇 시간 잤는지 알려줘", 375, "minutes"),
            ("오늘 이동거리 얼마야?", 4200, "meters"), ("그럼 시간은?", 60, "minutes"),
            ("그럼 어제는?", 30, "minutes"), ("거리는?", 3000, "meters"),
            ("오늘 이동시간 얼마야?", 60, "minutes"), ("이동거리는 오늘 얼마야", 4200, "meters"), ("오늘 이동 거리 알려줘", 4200, "meters"),
            ("오늘 몇 킬로 이동했어?", 4200, "meters"), ("오늘 몇 키로 걸었어?", 1200, "meters"),
            ("오늘 자동차 이동 거리 알려줘", 3000, "meters"), ("오늘 이동 시간 알려줘", 60, "minutes")
        ] {
            let search = try lookup(text, after: prior)
            let (result, _) = await search.search(data, now: now, calendar: calendar)
            XCTAssertEqual(result.value, Double(value), text)
            XCTAssertEqual(result.unit, unit, text)
            prior = search
        }
    }

    func testSpokenComparisonsAndCounterBoundaries() async throws {
        let data = AssistantRecordQueryEngine.Sources(stepMaxima: [at(11, 23, 0): 10_000, at(11, 22, 0): 10_001],
            actuals: [activity("eating", at(11, 22, 9), at(11, 22, 11, 30)), activity("eating", at(11, 23, 9), at(11, 23, 11, 31))],
            travel: [TravelSegment(mode: .car, span: TimeSpan(start: at(11, 23, 9), end: at(11, 23, 11)),
                                   distanceMeters: 5500, confidence: .high, evidence: [])])
        for (text, dates) in [
            ("두 시간 반 넘게 밥 먹은 날이 언제야", [23]), ("두 시간 삼십 분 이상 식사한 날", [23,22]),
            ("최근 이틀 동안 식사한 날", [23,22]), ("식사 2시간 30분 초과한 날", [23]),
            ("오 킬로미터 이상 이동한 날이 언제야?", [23]), ("5.5km 초과 이동한 날", []),
            ("만 보 이상 걸은 날", [23,22]), ("최근 일주일 만 걸음 초과 걸은 날", [22])
        ] {
            let search = try lookup(text)
            let (result, _) = await search.search(data, now: now, calendar: calendar)
            XCTAssertEqual(result.items.map(\.date), dates.map { "2026-11-\($0)" }, text)
        }
        XCTAssertEqual(try lookup("열두 시간 이상 잔 날").activity?.limit?.seconds, 43200)
        XCTAssertEqual(try lookup("스물한 분 이상 걸은 날").activity?.limit?.seconds, 1260)
        XCTAssertTrue(SpokenRecordQuestion.needsMetricChoice("오늘 얼마나 걸었어?"))
        XCTAssertTrue(SpokenRecordQuestion.needsMetricChoice("오늘 이동 거리와 이동 시간 알려줘"))
        XCTAssertFalse(SpokenRecordQuestion.needsMetricChoice("운동 일정 등록해 줘"))
        for question in ["오늘 2km 운동 등록해줘", "오늘 걸음 수 삭제", "어제 이동 거리랑 시간 얼마야", "오 킬로 이상 잔 날",
                         "오늘 3,0원 쓴 날", "내일 열두 시간 뒤에 알려줘", "어제 몇 시간 잤어 운동은?", "오늘 시간은?"] {
            XCTAssertNil(MiniChatLookup.parse(question, now: now, calendar: calendar), question)
        }
    }

    func testSpokenMoneyDayCategoryAndRecordKinds() async throws {
        let data = AssistantRecordQueryEngine.Sources(ledger: [
            LedgerEntry(occurredAt: at(11, 21), amount: 3000, category: .food, title: "시험 한 건"),
            LedgerEntry(occurredAt: at(11, 22), amount: 1000, category: .food, title: "시험 분할"),
            LedgerEntry(occurredAt: at(11, 22, 14), amount: 2000, category: .food, title: "시험 분할"),
            LedgerEntry(occurredAt: at(11, 23), amount: 3000, category: .transport, title: "시험 이동")
        ])
        for (text, dates) in [
            ("삼천원을 쓴 날이 언제야?", [23,21]), ("내가 삼천 원을 언제 썼어", [23,21]),
            ("식비로 삼천원 쓴 날 알려줘", [21]), ("어제 식비 하루 합계 삼천원인 날", [22]),
            ("하루에 식비 삼천원 이상 쓴 날", [22,21]), ("2026년 11월 21일부터 22일까지 삼천 원 쓴 날", [21])
        ] {
            let q = try XCTUnwrap(AssistantRecordQueryEngine.LocalQuestion.parse(text), text)
            let result = await AssistantRecordQueryEngine.localResult(q, dates: [], sources: data, now: now, calendar: calendar)
            XCTAssertEqual(result.items.map(\.date), dates.map { "2026-11-\($0)" }, text)
        }
        XCTAssertEqual(try lookup("오늘 삼천원 썼어?").query.amount, 3000)
        XCTAssertEqual(ExpenseDateQuestion.parse("카페에서 삼천 원을 쓴 날")?.categoryID, LedgerCategory.cafe.rawValue)
        XCTAssertEqual(try lookup("이번 달 선물비 합계 알려줘").query.categoryID, LedgerCategory.gift.rawValue)
        XCTAssertNil(MiniLedgerQuestion.parse("삼천원 썼어"))
        XCTAssertEqual(try lookup("이틀 전 이동 거리 알려줘").query.from, "2026-11-21")
        XCTAssertEqual(try lookup("삼 일 전 몇 시간 잤어").query.from, "2026-11-20")
        XCTAssertEqual(try lookup("최근 이틀 일정 뭐야").query.from, "2026-11-22")
        XCTAssertNil(MiniLedgerQuestion.parse("커피 시간 합계 알려줘"))
        XCTAssertEqual(try lookup("어제 메모 몇 개 썼어").query.aggregation, .count)
        XCTAssertEqual(try lookup("이번 주 일정이 몇 건이야").query.kind, .schedule)
        XCTAssertEqual(try lookup("그저께 회의 관련 메모 찾아줘").query.keyword, "회의")
        XCTAssertEqual(try lookup("지난주 날씨 어땠어").query.kind, .weather)
    }

    func testRangeLookupFromSQLiteAndLatency() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        let store = try TaptionStoreV2(url: file, calendar: calendar)
        try await store.upsertSealedDays((1...22).map { sealed(11, $0, steps: $0 * 1000, sleep: $0 * 10) })
        _ = try await store.upsertReadings([
            SensorReading(timestamp: at(11, 22, 23), stepCount: 9000),
            SensorReading(timestamp: at(11, 23, 10), stepCount: 300),
            SensorReading(timestamp: at(11, 23, 12), stepCount: 500),
            SensorReading(timestamp: at(11, 23, 21), stepCount: 600)
        ])
        let today = try lookup("오늘 몇 걸음 걸었어?")
        let live = try await today.storedSources(store, now: now, calendar: calendar)
        XCTAssertTrue(live.sealedDays.isEmpty)
        XCTAssertEqual(live.stepMaxima, [at(11, 23, 0): 500])
        let all = try lookup("만 걸음 이상 걸은 날")
        let history = try await all.storedSources(store, now: now, calendar: calendar)
        let (result, _) = await all.search(history, now: now, calendar: calendar)
        XCTAssertEqual(result.total, 13)
        XCTAssertEqual(result.items.first?.date, "2026-11-22")
        var samples: [Double] = []
        for _ in 0..<50 {
            let start = Date.timeIntervalSinceReferenceDate
            let q = try lookup("어제 몇 시간 잤어?")
            let data = try await q.storedSources(store, now: now, calendar: calendar)
            let (found, _) = await q.search(data, now: now, calendar: calendar)
            let line = q.answer(found, yesterday: nil, language: .korean, now: now, calendar: calendar)
            samples.append((Date.timeIntervalSinceReferenceDate - start) * 1000)
            XCTAssertEqual(data.sealedDays.count, 1)
            XCTAssertEqual(found.value, 220)
            XCTAssertTrue(line.contains("3시간 40분"))
        }
        samples.sort()
        print("NLU1230A01 합성 SQLite 50회 중앙값 \(samples[25]) ms, P95 \(samples[47]) ms")
    }
}
