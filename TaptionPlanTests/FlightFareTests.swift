import XCTest
@testable import TaptionPlan
import TaptionPlanStore
import TaptionRouteEngine

/// FLT1120A01 C: 항공권 결제 판정·카드 매칭·취소 처리. 편명·금액은 전부 익명이다.
final class FlightFareTests: XCTestCase {
    @MainActor
    func testAmbiguousFlightPaymentUsesOnlyStableSingleCandidate() async {
        let first = LedgerEntry(occurredAt: day, amount: 50000, currency: "KRW", title: "가람항공", source: .message)
        var other = LedgerEntry(occurredAt: day, amount: 50000, currency: "KRW", title: "GARAM AIR", source: .message)
        typealias Capture = PaymentTextCapture
        func check(_ expected: Capture.PaymentMatch, _ result: Bool?, _ entries: [LedgerEntry],
                   text: String = "KE1234 승인", changed: Bool = false) async {
            var book = entries
            let actual = await Capture.paymentMatch(other, text: text, canceled: false, entries: { book }) { _, _ in
                if changed { book = [] }
                return result
            }
            XCTAssertEqual(actual, expected)
        }
        await check(.merge(first), true, [first])
        await check(.separate, false, [first])
        await check(.review, nil, [first])
        await check(.review, true, [first], changed: true)
        await check(.review, true, [first, first])
        await check(.review, true, [first], text: "일반 결제")
        other.occurredAt = day.addingTimeInterval(90)
        await check(.review, true, [first])
        other.currency = "USD"
        await check(.separate, true, [first])
    }

    private let day = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func card(_ number: String, trip: String = "t1", item: String = "i1", hour: Double = 9) -> TravelTripItem {
        TravelTripItem(tripID: trip, itemID: item, kind: "flight", title: number, start: day.addingTimeInterval(hour * 3_600), end: day.addingTimeInterval((hour + 1) * 3_600),
                       startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil, flightNumber: number, originCode: "GMP", destinationCode: "CJU")
    }

    private func expense(_ id: String = "e1", number: String? = nil, airline: String? = nil, roundTrip: Bool = false, trip: String? = nil) -> FlightFare.Expense {
        FlightFare.Expense(id: id, amount: 89_000, currency: "KRW", tripID: trip, flightNumber: number, airlineCode: airline, isRoundTrip: roundTrip)
    }

    func testAirlinePaymentTextIsAFlightAndAttachesToTheCardWithThatFlightNumber() {
        let text = "[Web발신] 대한항공 KE1201 항공권 승인 89,000원 일시불 11/21 10:00"
        XCTAssertEqual(FlightFare.classify(text), .flight(airline: "KE"))
        XCTAssertEqual(FlightFare.flightNumber(in: text), "KE1201")
        let cards = [card("KE1201", item: "a"), card("KE1203", item: "b")]
        XCTAssertEqual(FlightFare.match(expense(number: "KE1201"), cards: cards), .attach(tripID: "t1", itemID: "a", roundTrip: false))
    }

    func testAirlineOnlyTextIsAmbiguousAndNeverAutoAttached() {
        XCTAssertEqual(FlightFare.classify("대한항공 89,000원 승인"), .ambiguous)
        XCTAssertEqual(FlightFare.classify("야놀자 89,000원 승인"), .ambiguous, "OTA 이름만으로 항공권이라 정하지 않는다")
        // 같은 항공사 카드가 둘이면 1:1로 정해지지 않아 후보만 보인다.
        let cards = [card("KE1201", item: "a"), card("KE1203", trip: "t2", item: "b")]
        if case .candidates(let ids) = FlightFare.match(expense(airline: "KE"), cards: cards) { XCTAssertEqual(ids.count, 2) } else { XCTFail("후보여야 한다") }
    }

    func testRoundTripPaymentGoesToOneCardOnly() {
        let cards = [card("KE1201", item: "out", hour: 9), card("KE1202", item: "back", hour: 20)]
        XCTAssertEqual(FlightFare.match(expense(airline: "KE", roundTrip: true), cards: cards), .attach(tripID: "t1", itemID: "out", roundTrip: true))
        var linked = cards
        linked[0].applyFare(amount: 89_000, currency: "KRW", source: "paymentText:roundTrip", expenseID: "e1")
        // 같은 지출은 같은 카드(잠금), 다른 지출은 이미 가격이 붙은 카드를 건너뛴다.
        XCTAssertEqual(FlightFare.match(expense("e1", airline: "KE", roundTrip: true), cards: linked), .attach(tripID: "t1", itemID: "out", roundTrip: true))
        XCTAssertEqual(FlightFare.match(expense("e2", airline: "KE"), cards: linked), .attach(tripID: "t1", itemID: "back", roundTrip: false))
        XCTAssertEqual(FlightFare.fareText(linked[0], language: .korean), "₩89,000 · 결제 문자 · 왕복 결제")
    }

    func testCancelPartialCancelAndInstallmentShowStatusInsteadOfAmount() {
        XCTAssertEqual(FlightFare.status(of: "대한항공 승인취소 89,000원"), .canceled)
        XCTAssertEqual(FlightFare.status(of: "대한항공 부분취소 30,000원"), .partialCancel)
        XCTAssertEqual(FlightFare.status(of: "대한항공 KE1201 3개월 할부 89,000원"), .installment)
        XCTAssertEqual(FlightFare.status(of: "대한항공 KE1201 승인 89,000원"), .normal)
        var item = card("KE1201")
        item.applyFare(amount: 89_000, currency: "KRW", source: "paymentText", expenseID: "e1")
        item.fareSource = "canceled"
        XCTAssertEqual(FlightFare.fareText(item, language: .korean), "취소됨")
    }

    func testHotelAndRentalPaymentsAreNotFlightsAndNeverAttach() {
        XCTAssertEqual(FlightFare.classify("야놀자 제주 호텔 체크인 11/21 89,000원 승인"), .notFlight)
        XCTAssertEqual(FlightFare.classify("롯데렌터카 89,000원 승인"), .notFlight)
        XCTAssertEqual(FlightFare.classify("스타벅스 4,500원 승인 KB1234"), .notFlight, "카드 번호 같은 글자·숫자는 편명이 아니다")
        XCTAssertEqual(FlightFare.match(expense(), cards: [card("KE1201")]), .none)
    }

    func testDeletingTheExpenseClearsTheFareButKeepsTheCard() {
        var item = card("KE1201")
        item.applyFare(amount: 89_000, currency: "USD", source: "paymentText", expenseID: "e1")
        XCTAssertEqual(FlightFare.fareText(item, language: .korean), "USD 89,000 · 결제 문자")
        item.clearFare()
        XCTAssertNil(item.fareAmount); XCTAssertNil(item.fareExpenseID); XCTAssertNil(item.fareSource); XCTAssertNil(item.fareCurrency)
        XCTAssertTrue(item.isFlight)
        XCTAssertEqual(item.flightNumber, "KE1201")
        XCTAssertNil(FlightFare.fareText(item, language: .korean))
    }

    func testFareFieldsStayOutOfTheStoredBytesWhenEmpty() throws {
        let data = try JSONEncoder().encode(card("KE1201"))
        let text = String(decoding: data, as: UTF8.self)
        for key in ["fareAmount", "fareCurrency", "fareSource", "fareExpenseID"] { XCTAssertFalse(text.contains(key), "예전 저장본 바이트가 그대로여야 한다: \(key)") }
        let decoded = try JSONDecoder().decode(TravelTripItem.self, from: data)
        XCTAssertNil(decoded.fareAmount)
    }
}

extension FlightFareTests {
    func testMarketingFlightOfferIsNotPayment() {
        for marker in ["(광고)", "[광고]", "（광고）", "［광고］"] {
            XCTAssertEqual(FlightFare.classify(marker + " KE1234 항공권 89,000원"), .notFlight)
        }
    }

    func testNightsWordOnlyCountsAfterANumberAndSurnameIsNotLodging() {
        XCTAssertEqual(FlightFare.classify("박OO 대한항공 KE1201 항공권 승인 89,000원"), .flight(airline: "KE"), "이름의 박은 숙박 단서가 아니다")
        XCTAssertEqual(FlightFare.classify("야놀자 2박 3일 제주 89,000원 승인"), .notFlight)
    }
}

/// ARCH1120A01 1단계: 카드 모델에 더한 출처·팩 참조·외부 링크 칸이 예전 저장본을 건드리지 않는다.
extension FlightFareTests {
    func testSourcePackRefAndExternalFieldsStayOutOfOldBytesAndRoundTrip() throws {
        let plain = card("KE1201")
        let oldText = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        for key in ["source", "packRef", "externalLink", "externalProvider"] { XCTAssertFalse(oldText.contains(key), key) }
        var item = card("KE1201")
        item.source = "pack"
        item.packRef = TravelPackRef(city: "fixture-city", packID: "fixture-city.v1", itemID: "r-001")
        item.externalLink = "https://example.test/book"
        item.externalProvider = "예시"
        let decoded = try JSONDecoder().decode(TravelTripItem.self, from: try JSONEncoder().encode(item))
        XCTAssertEqual(decoded.source, "pack")
        XCTAssertEqual(decoded.packRef, TravelPackRef(city: "fixture-city", packID: "fixture-city.v1", itemID: "r-001"))
        XCTAssertEqual(decoded.externalLink, "https://example.test/book")
    }

    func testExternalLinkMustBeHttps() {
        XCTAssertNil(TravelTripItem.cleanExternalLink("http://example.test"))
        XCTAssertNil(TravelTripItem.cleanExternalLink("javascript:alert(1)"))
        XCTAssertNil(TravelTripItem.cleanExternalLink("https://" + String(repeating: "a", count: 300)))
        XCTAssertEqual(TravelTripItem.cleanExternalLink(" https://example.test/x "), "https://example.test/x")
        let built = TravelTripItem(tripID: "t", itemID: "i", kind: "lodging", title: "x", start: .now, end: .now.addingTimeInterval(60),
                                   startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil, externalLink: "http://bad.test")
        XCTAssertNil(built.externalLink, "만들 때도 https가 아니면 버린다")
    }
}

/// REL1128A01: 소수 금액(외화)은 카드에서 반올림해 보이지 않는다.
@MainActor
final class FlightFareDecimalTests: XCTestCase {
    func testForeignFareKeepsItsDecimals() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let start = Date.now.addingTimeInterval(86_400)
        model.snapshot.settings.travelTripItems = [TravelTripItem(
            tripID: "t1", itemID: "a", kind: "flight", title: "KE1201", start: start, end: start.addingTimeInterval(3_600),
            startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil, flightNumber: "KE1201"
        )]
        let entry = LedgerEntry(occurredAt: .now, amount: 89.5, currency: "USD", title: "대한항공")
        let outcome = await FlightFareLinker.handle(entry, text: "대한항공 KE1201 항공권 승인 USD 89.50", model: model)
        XCTAssertEqual(outcome, .attached)
        let card = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first)
        XCTAssertEqual(FlightFare.fareText(card, language: .korean), "USD 89.5 · 결제 문자")
        XCTAssertEqual(card.fareAmount, 90, "예전 빌드가 읽는 정수 칸은 그대로 둔다")
    }
}

/// FLT1125A01: 항공권 결제 문자로 비행 카드 자동 추가(C-9-8 ①)·여행 자동 생성(I절)·되돌리기(C-9-6).
@MainActor
final class FlightAutoCardTests: XCTestCase {
    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.rejectedKey)
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.autoTripKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.rejectedKey)
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.autoTripKey)
        super.tearDown()
    }

    func testBoardingDateIsTheDateAfterTheFlightNumberNotTheApprovalDate() throws {
        let sms = "[Web발신] 가나카드 대한항공 승인 89,000원 일시불 11/29 10:03 KE1201 12/20 김포-제주"
        let boarding = try XCTUnwrap(FlightFare.boarding(in: sms))
        XCTAssertEqual(boarding.flight, "KE1201")
        XCTAssertEqual(boarding.date, FlightAlertDate(month: 12, day: 20))
        XCTAssertNil(boarding.time, "the approval time comes before the flight number")
        XCTAssertEqual(boarding.origin, "GMP")
        XCTAssertEqual(boarding.destination, "CJU")
        let notice = try XCTUnwrap(FlightFare.boarding(in: "[대한항공] 항공권 결제 KE 1201 2026-12-20 GMP 09:00 → CJU 89,000원"))
        XCTAssertEqual(notice.date, FlightAlertDate(year: 2026, month: 12, day: 20))
        XCTAssertEqual(notice.time, FlightAlertTime(hour: 9, minute: 0))
        // 편명 뒤에 날짜가 없으면 지출일로 대신하지 않는다.
        XCTAssertNil(FlightFare.boarding(in: "[Web발신] 대한항공 승인 89,000원 11/29 10:03 KE1201"))
        XCTAssertNil(FlightFare.boarding(in: "[Web발신] 대한항공 승인 89,000원 11/29 12/20 김포-제주"), "no flight number")
        XCTAssertNil(FlightFare.boarding(in: "대한항공 KE1201 12/20 결제 89,000원"), "no airport, no card")
    }

    func testBoardingFillsEmptyFieldsFromTheOtherTextOfTheSamePayment() throws {
        // 카드 문자에는 승인일만, 항공사 알림에 편명·탑승일·노선(C-9-2 ⑥: 한쪽에만 편명이 있어도 산다).
        let sms = "[Web발신] 가나카드 대한항공 승인 89,000원 일시불 11/29 10:03"
        let alert = "[대한항공] 예약 확정 KE1201 12/20 김포 → 제주"
        let merged = try XCTUnwrap(FlightFare.boarding(in: [sms, alert]))
        XCTAssertEqual(merged.flight, "KE1201")
        XCTAssertEqual(merged.date, FlightAlertDate(month: 12, day: 20), "not the approval date of the other text")
        XCTAssertEqual(merged.origin, "GMP")
        XCTAssertEqual(merged.destination, "CJU")
        XCTAssertNil(FlightFare.boarding(in: [sms]))
        // 편명·탑승일은 문자에, 노선은 알림에만.
        let route = try XCTUnwrap(FlightFare.boarding(in: ["가나카드 대한항공 승인 89,000원 KE1201 12/20", "[대한항공] 김포-제주 결제 완료"]))
        XCTAssertEqual(route.origin, "GMP")
        XCTAssertEqual(route.destination, "CJU")
        // 편명이 다른 글은 섞지 않는다.
        XCTAssertNil(FlightFare.boarding(in: ["대한항공 KE1201 결제", "대한항공 KE1203 12/20 김포-제주"]))
    }

    func testSamePaymentFromTextAndAlertIsOneExpenseAndOneCard() async throws {
        PaymentFlightTexts.reset()
        defer { PaymentFlightTexts.reset() }
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let sms = "[Web발신] 가나카드 대한항공 승인 89,000원 일시불 11/29 10:03"
        let alert = "[대한항공] 항공권 결제 89,000원 KE1201 12/20 김포 → 제주"
        let entry = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "대한항공", source: .message)
        PaymentFlightTexts.remember(sms, for: entry.id)
        let first = await FlightFareLinker.handle(entry, text: sms, model: model)
        XCTAssertEqual(first, .ignored, "no flight number in the card text alone")
        // 두 번째 글은 같은 결제로 보고 지출은 늘리지 않는다. 앱 쪽 판정도 먼저 넣은 지출을 찾는다.
        let second = LedgerEntry(occurredAt: .now.addingTimeInterval(40), amount: 89_000, currency: "KRW", title: "결제", source: .message)
        XCTAssertEqual(PaymentTextCapture.sameEntry(second, in: [entry])?.id, entry.id)
        let merged = await FlightFareLinker.merge(alert, into: entry, model: model)
        XCTAssertEqual(merged, .attached)
        let cards = (model.snapshot.settings.travelTripItems ?? []).filter(\.isFlight)
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards.first?.flightNumber, "KE1201")
        XCTAssertEqual(cards.first?.fareExpenseID, entry.id.uuidString)
        let card = try XCTUnwrap(cards.first)
        XCTAssertTrue(FlightAutoCard.isAutomatic(card), "the undo button stays")
        XCTAssertEqual(FlightFare.fareText(card, language: .korean), "₩89,000 · 자동 추가됨 · 문자+알림 합침")
        // 같은 알림이 또 와도 카드는 한 장이고 자동 표시도 그대로.
        _ = await FlightFareLinker.merge(alert, into: entry, model: model)
        let again = (model.snapshot.settings.travelTripItems ?? []).filter(\.isFlight)
        XCTAssertEqual(again.count, 1)
        XCTAssertTrue(again.first.map(FlightAutoCard.isAutomatic) ?? false)
    }

    func testPaymentWithoutFlightNumberBecomesADraftAndNothingIsScheduled() async throws {
        FlightAlertCenter.shared.draft = nil
        defer { FlightAlertCenter.shared.draft = nil }
        // 승인일(11/29 10:03)은 탑승일이 아니다. 편명이 없으니 카드는 만들지 않고 묻는다(C-9-10 ③).
        let text = "[제주항공] 항공권 결제 완료 89,000원 11/29 10:03 김포 → 제주 12/20 출발"
        let route = try XCTUnwrap(FlightFare.draftRoute(in: [text]))
        XCTAssertEqual(route.airline, "7C")
        XCTAssertEqual(route.origin, "GMP")
        XCTAssertEqual(route.destination, "CJU")
        XCTAssertEqual(route.date, FlightAlertDate(month: 12, day: 20))
        XCTAssertNil(FlightFare.draftRoute(in: ["[제주항공] 항공권 결제 7C101 12/20 김포-제주"]), "a flight number is level one")
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let entry = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "제주항공")
        let outcome = await FlightFareLinker.handle(entry, text: text, model: model)
        XCTAssertEqual(outcome, .draft)
        XCTAssertNil(model.snapshot.settings.travelTripItems, "nothing goes into the plan before the user answers")
        XCTAssertNil(model.snapshot.settings.travelTrips)
        let draft = try XCTUnwrap(FlightAlertCenter.shared.draft)
        XCTAssertEqual(draft.expenseID, entry.id.uuidString)
        XCTAssertTrue(draft.day?.hasSuffix("-12-20") ?? false)
        // 고르기를 누르면 그날 여행을 만들고, 고른 편에 결제를 붙인다.
        let resolved = await model.tripForFlightDraft(draft)
        let found = try XCTUnwrap(resolved)
        XCTAssertTrue(found.created)
        XCTAssertEqual(found.trip.startDay, draft.day)
        // 「넣지 않기」로 되돌린 결제는 다시 묻지 않는다.
        FlightAutoCard.reject(draft.expenseID)
        FlightAlertCenter.shared.draft = nil
        let again = await FlightFareLinker.handle(entry, text: text, model: model)
        XCTAssertEqual(again, .ignored)
        XCTAssertNil(FlightAlertCenter.shared.draft)
    }

    func testVagueAirlinePaymentStaysInTheLedgerOnly() async {
        FlightAlertCenter.shared.draft = nil
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        // 노선도 단서도 없는 카드 문자는 ③: 아무것도 만들지 않고 묻지도 않는다(C-9-10 ④).
        let entry = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "대한항공")
        let outcome = await FlightFareLinker.handle(entry, text: "[Web발신] 가나카드 대한항공 승인 89,000원 11/29 10:03", model: model)
        XCTAssertEqual(outcome, .ignored)
        XCTAssertNil(FlightAlertCenter.shared.draft)
        XCTAssertNil(model.snapshot.settings.travelTripItems)
    }

    func testReturnFlightExtendsTheAutomaticTripInsteadOfMakingAnother() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let out = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "대한항공")
        let outcome = await FlightFareLinker.handle(out, text: "[Web발신] 가나카드 대한항공 승인 89,000원 KE1201 12/20 김포-제주", model: model)
        XCTAssertEqual(outcome, .attached)
        XCTAssertEqual(model.snapshot.settings.travelTrips?.first?.title, "제주 당일")
        // 사흘 뒤 제주에서 돌아오는 편: 새 여행 대신 기간을 늘리고 자동 이름을 다시 센다(I-2-1·I-5 ②).
        let back = LedgerEntry(occurredAt: .now, amount: 92_000, currency: "KRW", title: "대한항공")
        let returned = await FlightFareLinker.handle(back, text: "[Web발신] 가나카드 대한항공 승인 92,000원 KE1206 12/23 제주-김포", model: model)
        XCTAssertEqual(returned, .attached)
        let trips = try XCTUnwrap(model.snapshot.settings.travelTrips)
        XCTAssertEqual(trips.count, 1)
        XCTAssertTrue(trips[0].endDay.hasSuffix("-12-23"))
        XCTAssertEqual(trips[0].title, "제주 3박 4일")
        XCTAssertEqual(trips[0].nameIsAutomatic, true)
        XCTAssertEqual((model.snapshot.settings.travelTripItems ?? []).filter { $0.isFlight && $0.tripID == trips[0].id }.count, 2)
    }

    func testRenamedAutomaticTripKeepsItsNameWhenExtended() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let out = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "대한항공")
        _ = await FlightFareLinker.handle(out, text: "[Web발신] 가나카드 대한항공 승인 89,000원 KE1201 12/20 김포-제주", model: model)
        var trip = try XCTUnwrap(model.snapshot.settings.travelTrips?.first)
        trip.title = "겨울 제주"
        _ = await model.saveTravelTrip(trip)
        let extended = await model.extendAutomaticTrip(toDay: trip.startDay.replacingOccurrences(of: "-20", with: "-22"), leavingFrom: ["제주"])
        XCTAssertTrue(extended)
        let after = try XCTUnwrap(model.snapshot.settings.travelTrips?.first)
        XCTAssertEqual(after.title, "겨울 제주", "a name the user chose is never overwritten (I-5 ③)")
        XCTAssertTrue(after.endDay.hasSuffix("-12-22"))
        // 다른 도시에서 떠나는 편이나, 사용자가 직접 만든 여행은 늘리지 않는다.
        let other = await model.extendAutomaticTrip(toDay: trip.startDay.replacingOccurrences(of: "-20", with: "-25"), leavingFrom: ["부산"])
        XCTAssertFalse(other)
    }

    func testAutomaticTripTitle() {
        XCTAssertEqual(FlightAutoCard.tripTitle(city: "제주", nights: 0, existing: [], language: .korean), "제주 당일")
        XCTAssertEqual(FlightAutoCard.tripTitle(city: "제주", nights: 2, existing: [], language: .korean), "제주 2박 3일")
        XCTAssertEqual(FlightAutoCard.tripTitle(city: "제주", nights: 0, existing: ["제주 당일", "제주 당일 2"], language: .korean), "제주 당일 3")
    }

    func testPaymentTextAddsOneFlightAndTripAndUndoKeepsItAway() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let text = "[Web발신] 가나카드 대한항공 승인 89,000원 일시불 11/29 10:03 KE1201 12/20 김포-제주"
        let entry = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "대한항공")
        let first = await FlightFareLinker.handle(entry, text: text, model: model)
        XCTAssertEqual(first, .attached)
        let trip = try XCTUnwrap(model.snapshot.settings.travelTrips?.first)
        XCTAssertEqual(trip.title, "제주 당일")
        XCTAssertEqual(trip.nameIsAutomatic, true)
        XCTAssertEqual(trip.startDay, trip.endDay)
        XCTAssertTrue(trip.startDay.hasSuffix("-12-20"), "boarding day, not the approval day")
        let cards = (model.snapshot.settings.travelTripItems ?? []).filter(\.isFlight)
        XCTAssertEqual(cards.count, 1)
        let card = try XCTUnwrap(cards.first)
        XCTAssertEqual(card.flightNumber, "KE1201")
        XCTAssertTrue(FlightAutoCard.isAutomatic(card))
        XCTAssertEqual(FlightFare.fareText(card, language: .korean), "₩89,000 · 자동 추가됨 · 결제 문자")
        // 같은 결제가 다시 처리돼도 카드는 한 장이고, 자동 표시(되돌리기)도 남는다(C-9-10 ②).
        _ = await FlightFareLinker.handle(entry, text: text, model: model)
        XCTAssertEqual((model.snapshot.settings.travelTripItems ?? []).filter(\.isFlight).count, 1)
        XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).filter(\.isFlight).first.map(FlightAutoCard.isAutomatic) ?? false)
        XCTAssertEqual(model.snapshot.settings.travelTrips?.count, 1)
        // 되돌리면 일정은 사라지고 같은 결제는 다시 넣지 않는다.
        let undone = await model.undoAutomaticFlight(card)
        XCTAssertTrue(undone)
        XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).filter(\.isFlight).isEmpty)
        let again = await FlightFareLinker.handle(entry, text: text, model: model)
        XCTAssertEqual(again, .ignored)
        XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).filter(\.isFlight).isEmpty)
        // 사용자가 이름을 고치면 자동 이름 표시가 꺼진다.
        var renamed = try XCTUnwrap(model.snapshot.settings.travelTrips?.first)
        renamed.title = "겨울 제주"
        let saved = await model.saveTravelTrip(renamed)
        XCTAssertTrue(saved)
        XCTAssertEqual(model.snapshot.settings.travelTrips?.first?.nameIsAutomatic, false)
    }

    func testAutomaticTripSwitchOffLeavesPaymentAlone() async {
        UserDefaults.standard.set(false, forKey: FlightAutoCard.autoTripKey)
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let entry = LedgerEntry(occurredAt: .now, amount: 89_000, currency: "KRW", title: "대한항공")
        let outcome = await FlightFareLinker.handle(entry, text: "[Web발신] 대한항공 승인 89,000원 KE1201 12/20 김포-제주", model: model)
        XCTAssertEqual(outcome, .ignored)
        XCTAssertNil(model.snapshot.settings.travelTrips)
    }
}
