import XCTest
@testable import TaptionPlan
import TaptionPlanStore
import TaptionRouteEngine

/// 숙박 예약 → 숙소 칸·여행 기간(STAY1120A01, 브리지 20261120-1820 H-5).
@MainActor
final class StayIngestTests: XCTestCase {
    private let confirmed = "[야놀자] 제주 바다 호텔 예약이 확정되었습니다.\n체크인 12/20(토) 15:00\n체크아웃 12/23(화) 11:00 (3박)"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.autoTripKey)
    }

    func testParsesNameCityAndPeriod() throws {
        let stay = try XCTUnwrap(StayParser.parse(confirmed))
        XCTAssertEqual(stay.name, "제주 바다 호텔")
        XCTAssertEqual(stay.city, "제주")
        XCTAssertEqual(stay.channel, "야놀자")
        XCTAssertEqual(stay.checkIn, FlightAlertDate(month: 12, day: 20))
        XCTAssertEqual(stay.checkOut, FlightAlertDate(month: 12, day: 23))
        XCTAssertEqual(stay.checkInTime, FlightAlertTime(hour: 15, minute: 0))
        XCTAssertEqual(stay.status, "booked")
        let range = try XCTUnwrap(StayParser.parse("[여기어때] 부산 해운대 리조트 숙박 예약 완료 12/24 ~ 12/26"))
        XCTAssertEqual(range.checkOut, FlightAlertDate(month: 12, day: 26))
        XCTAssertEqual(range.city, "부산")
        // 숙박 문구가 없는 가게 결제·온라인 체크인·항공 묶음은 숙소로 읽지 않는다.
        XCTAssertNil(StayParser.parse("[Web발신] 가나카드 신라호텔 승인 300,000원 11/29 10:03"))
        XCTAssertNil(StayParser.parse("[대한항공] 온라인 체크인 안내 KE1201 12/20"))
        XCTAssertNil(StayParser.parse("[트립닷컴] KE1201 12/20 김포-제주 + 제주 바다 호텔 체크인 12/20"))
    }

    func testMarketingNoticeDoesNotBecomeAStayOrPrepCard() async {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        for marker in ["(광고)", "[광고]", "（광고）", "［광고］"] {
            let text = marker + " " + confirmed
            XCTAssertNil(StayParser.parse(text))
            XCTAssertFalse(FlightIngest.looksLikeFlightAlert(text))
            let result = await model.ingestFlightAlert(text, source: .intent)
            XCTAssertEqual(result, .unreadable)
        }
        XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).isEmpty)
    }

    func testBookingMakesOneTripAndOneStayAndCancelOnlyChangesTheStatus() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let reply = await model.ingestFlightAlert(confirmed, source: .intent)
        XCTAssertEqual(reply, .stayAttached(created: true, cancelled: false))
        let trip = try XCTUnwrap(model.snapshot.settings.travelTrips?.first)
        XCTAssertEqual(trip.title, "제주 3박 4일")
        XCTAssertTrue(trip.startDay.hasSuffix("-12-20"))
        XCTAssertTrue(trip.endDay.hasSuffix("-12-23"))
        XCTAssertEqual(trip.nameIsAutomatic, true)
        let stays = (model.snapshot.settings.travelTripItems ?? []).filter { $0.stay != nil }
        XCTAssertEqual(stays.count, 1)
        let item = try XCTUnwrap(stays.first)
        XCTAssertEqual(item.kind, "lodging")
        XCTAssertEqual(item.title, "제주 바다 호텔")
        XCTAssertEqual(item.stay?.nights, 3)
        XCTAssertEqual(item.status, "booked")
        XCTAssertGreaterThan(item.end.timeIntervalSince(item.start), 2.5 * 86_400, "one bar from check-in to check-out")
        // 같은 예약이 알림톡으로 또 와도 한 칸(H-5 ③).
        _ = await model.ingestFlightAlert("[야놀자] 알림톡 제주 바다 호텔 체크인 12/20 체크아웃 12/23 예약 확정", source: .intent)
        XCTAssertEqual((model.snapshot.settings.travelTripItems ?? []).filter { $0.stay != nil }.count, 1)
        XCTAssertEqual(model.snapshot.settings.travelTrips?.count, 1)
        // 취소는 상태만(H-5 ④): 날짜·칸은 그대로.
        let cancel = await model.ingestFlightAlert("[야놀자] 제주 바다 호텔 예약이 취소되었습니다. 체크인 12/20 체크아웃 12/23", source: .intent)
        XCTAssertEqual(cancel, .stayAttached(created: false, cancelled: true))
        let after = try XCTUnwrap((model.snapshot.settings.travelTripItems ?? []).first { $0.stay != nil })
        XCTAssertEqual(after.stay?.status, "cancelled")
        XCTAssertEqual(after.start, item.start)
        XCTAssertNil(after.status)
        // 계획표·코스는 지우지 않고 「취소됨」으로 흐리게 보인다(STY1129A05).
        XCTAssertTrue(TravelPlanTableModel.isCancelled(after))
        XCTAssertFalse(TravelPlanTableModel.isCancelled(item))
    }

    func testStayAfterADayTripFlightStretchesTheAutomaticTrip() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let flight = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "대한항공")
        _ = await FlightFareLinker.handle(flight, text: "[Web발신] 가나카드 대한항공 승인 89,000원 KE1201 12/20 김포-제주", model: model)
        XCTAssertEqual(model.snapshot.settings.travelTrips?.first?.title, "제주 당일")
        _ = await model.ingestFlightAlert(confirmed, source: .intent)
        let trips = try XCTUnwrap(model.snapshot.settings.travelTrips)
        XCTAssertEqual(trips.count, 1, "the stay joins the flight's trip (I-3 ③)")
        XCTAssertTrue(trips[0].endDay.hasSuffix("-12-23"))
        XCTAssertEqual(trips[0].title, "제주 3박 4일")
    }

    func testStayPaymentMakesTheStayWithItsFare() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let text = "[야놀자] 결제 완료 360,000원 부산 해운대 리조트 숙박 12/24 ~ 12/26"
        let entry = LedgerEntry(occurredAt: .now, amount: 360_000, currency: "KRW", title: "야놀자")
        let linked = await model.linkStayPayment(entry, text: text)
        XCTAssertTrue(linked)
        let stay = try XCTUnwrap((model.snapshot.settings.travelTripItems ?? []).first { $0.stay != nil }?.stay)
        XCTAssertEqual(stay.fareAmount, 360_000)
        XCTAssertEqual(stay.fareExpenseID, entry.id.uuidString)
        XCTAssertEqual(stay.nights, 2)
        XCTAssertEqual(model.snapshot.settings.travelTrips?.first?.title, "부산 2박 3일")
    }

    /// 코스 보기의 숙소 칸은 그날 몫(「15:00 – 00:00 · 9시간」) 대신 묵는 기간 전체를 보인다(STY1129A03).
    func testCourseShowsWholeStayRange() {
        let stay = TravelStayFields(stayName: "제주 바다 호텔", checkIn: "2026-12-20", checkOut: "2026-12-23", nights: 3)
        XCTAssertEqual(TravelCourse.stayText(stay, language: .korean), "12/20 – 12/23 · 3박")
        XCTAssertEqual(TravelCourse.stayText(stay, language: .english), "12/20 – 12/23 · 3 nights")
        let one = TravelStayFields(stayName: "호텔", checkIn: "2026-12-31", checkOut: "2027-01-01", nights: 1)
        XCTAssertEqual(TravelCourse.stayText(one, language: .english), "12/31 – 1/1 · 1 night")
        XCTAssertNil(TravelCourse.stayText(nil, language: .korean))
        // 보는 날에 따라(STY1130A01): 체크인 날은 전체, 가운데 날은 「n박째」, 체크아웃 날은 「체크아웃」.
        XCTAssertEqual(TravelCourse.stayText(stay, day: "2026-12-20", language: .korean), "12/20 – 12/23 · 3박")
        XCTAssertEqual(TravelCourse.stayText(stay, day: "2026-12-21", language: .korean), "12/20 – 12/23 · 3박 중 2박째")
        XCTAssertEqual(TravelCourse.stayText(stay, day: "2026-12-22", language: .english), "12/20 – 12/23 · 3 nights, night 3")
        XCTAssertEqual(TravelCourse.stayText(stay, day: "2026-12-23", language: .korean), "12/20 – 12/23 · 체크아웃")
        XCTAssertNil(TravelCourse.stayText(TravelStayFields(stayName: "x", checkIn: "bad", checkOut: "2026-12-23", nights: 3), language: .korean))
    }
}
