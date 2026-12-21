import XCTest
import TaptionRouteEngine
import TaptionPlanStore
@testable import TaptionPlan

/// 기차·버스·배 예약 알림 → 카드(TRN1120A01 D-8). 문구는 지어낸 예시이고 실제 이름·번호가 아니다.
@MainActor
final class RideIngestTests: XCTestCase {
    static let ktx = "[Web발신]\n[코레일] 홍*동님 승차권 예약\n12월 20일 KTX 101열차\n서울(08:00)→부산(10:39)\n3호차 12A\n59,800원 예약번호 1234-5678"
    static let srt = "[SRT] 12/20 수서(09:00)→부산(11:30) SRT 301 5호차 7B 결제완료 52,600원"
    static let bus = "[티머니고속버스] 예매완료 12/20 07:00 서울경부→부산 우등 23,800원 좌석 12"
    static let ferry = "[가보고싶은섬] 승선권 예매 12월 20일 인천항 → 백령도 코리아호 승선 08:00 출항 08:30 일반실 65,000원"
    static let flight = "[대한항공] 예약 확정 KE1201 12/20 김포 09:00 → 제주 10:10"

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.autoTripKey)
        UserDefaults.standard.removeObject(forKey: FlightInbox.key)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.autoTripKey)
        UserDefaults.standard.removeObject(forKey: FlightInbox.key)
        super.tearDown()
    }

    func testTrainNoticeReadsNumberRouteTimesSeatAndFare() throws {
        let ride = try XCTUnwrap(RideParser.parse(Self.ktx))
        XCTAssertEqual(ride.vehicle, .train)
        XCTAssertEqual(ride.serviceNumber, "KTX 101")
        XCTAssertEqual(ride.origin, "서울")
        XCTAssertEqual(ride.destination, "부산")
        XCTAssertEqual(ride.date, FlightAlertDate(month: 12, day: 20))
        XCTAssertEqual(ride.departure, FlightAlertTime(hour: 8, minute: 0))
        XCTAssertEqual(ride.arrival, FlightAlertTime(hour: 10, minute: 39))
        XCTAssertEqual(ride.car, "3")
        XCTAssertEqual(ride.seat, "12A")
        XCTAssertEqual(ride.fare, 59_800)
        XCTAssertEqual(ride.reservation, "1234-5678")
        XCTAssertEqual(ride.status, "booked")
        let srt = try XCTUnwrap(RideParser.parse(Self.srt))
        XCTAssertEqual(srt.serviceNumber, "SRT 301")
        XCTAssertEqual(srt.origin, "수서")
        // 「ITX-새마을」의 「-」를 구간으로 읽지 않는다.
        let itx = try XCTUnwrap(RideParser.parse("[코레일] 12/21 ITX-새마을 1001 용산역(07:10)→전주역(10:05) 예약"))
        XCTAssertEqual(itx.serviceNumber, "ITX-새마을 1001")
        XCTAssertEqual(itx.origin, "용산")
        XCTAssertEqual(itx.destination, "전주")
    }

    func testBusAndFerryNotices() throws {
        let bus = try XCTUnwrap(RideParser.parse(Self.bus))
        XCTAssertEqual(bus.vehicle, .expressBus)
        XCTAssertEqual(bus.origin, "서울경부")
        XCTAssertEqual(bus.destination, "부산")
        XCTAssertEqual(bus.departure, FlightAlertTime(hour: 7, minute: 0))
        XCTAssertEqual(bus.serviceName, "우등")
        XCTAssertEqual(bus.serviceNumber, "07:00 서울경부→부산")
        XCTAssertEqual(bus.fare, 23_800)
        XCTAssertEqual(RideParser.parse("[시외버스] 예매 12/20 10:20 출발 원주 도착 강릉 일반 13,000원")?.vehicle, .intercityBus)
        let ferry = try XCTUnwrap(RideParser.parse(Self.ferry))
        XCTAssertEqual(ferry.vehicle, .ferry)
        XCTAssertEqual(ferry.origin, "인천항")
        XCTAssertEqual(ferry.destination, "백령도")
        XCTAssertEqual(ferry.boarding, FlightAlertTime(hour: 8, minute: 0))
        XCTAssertEqual(ferry.departure, FlightAlertTime(hour: 8, minute: 30), "departure is the sailing time, not boarding")
        XCTAssertEqual(ferry.serviceNumber, "코리아호")
        XCTAssertEqual(ferry.serviceName, "일반실")
    }

    func testFerryNoticeSeparatesReservationVesselAndSailingTimes() throws {
        let notice = "[여객선] 승선권 번호: MOCK-ABCD 예매완료 2027-12-20\n출항지: 가상항 입항지: 견본항\n선박명: 별바다호\n승선 22:30 출항 23:00 입항 01:15"
        let ride = try XCTUnwrap(RideParser.parse(notice))
        XCTAssertEqual(ride.vehicle, .ferry)
        XCTAssertEqual(ride.origin, "가상항")
        XCTAssertEqual(ride.destination, "견본항")
        XCTAssertEqual(ride.reservation, "MOCK-ABCD")
        XCTAssertEqual(ride.serviceNumber, "별바다호")
        XCTAssertEqual(ride.boarding, FlightAlertTime(hour: 22, minute: 30))
        XCTAssertEqual(ride.departure, FlightAlertTime(hour: 23, minute: 0))
        XCTAssertEqual(ride.arrival, FlightAlertTime(hour: 1, minute: 15))
        let start = try XCTUnwrap(AppModel.rideStart(ride, day: "2027-12-20"))
        let end = try XCTUnwrap(AppModel.rideEnd(ride, start: start, day: "2027-12-20"))
        XCTAssertEqual(end.timeIntervalSince(start), 135 * 60)
        XCTAssertNil(RideParser.parse("[여객선] 승선권번호 MOCK-ABCD 2027-12-20 예약 완료 출항 08:00"), "예약번호를 구간으로 읽으면 안 된다")
        XCTAssertNil(RideParser.parse("[여객선] 예약번호 2027-12-20 가상항→견본항 출항 08:00"), "예약번호를 탑승 날짜로 읽으면 안 된다")
        XCTAssertNil(RideParser.parse("[여객선] 2027-12-20 가상항→견본항 좌석번호: 12 승선 08:00")?.serviceNumber, "번호를 선박명으로 읽으면 안 된다")
        let fallback = try XCTUnwrap(RideParser.parse("[여객선] 2027-12-20 가상항 - 견본항 별바다호 승선권 예매 출항 08:00"))
        XCTAssertEqual(fallback.origin, "가상항")
        XCTAssertEqual(fallback.destination, "견본항")
        XCTAssertEqual(fallback.serviceNumber, "별바다호")
    }

    func testFerryBoardingChangeDoesNotMoveSailingTime() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let booking = "[여객선] 2027-12-20 가상항→견본항 별바다호 승선권 번호 MOCK-ABCD 예매완료 승선 08:00 출항 08:30"
        let first = try XCTUnwrap(RideParser.parse(booking))
        // 가상 장소의 여행을 직접 준비해 실제 지명이나 외부 조회를 쓰지 않는다.
        let trip = TravelTrip(id: "fixture-trip", title: "시험 여행", startDay: "2027-12-20", endDay: "2027-12-20", countryCode: "KR")
        let saved = await model.saveTravelTrip(trip)
        XCTAssertTrue(saved)
        let inserted = await model.ingestRide(first, raw: booking, now: now)
        XCTAssertEqual(inserted, .rideAttached(kind: "ferry", created: true))
        let before = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first)
        var old = before
        old.ride?.serviceNumber = "예약번호"
        old.title = "예약번호 가상항→견본항"
        model.snapshot.settings.travelTripItems = [old]

        let change = "[여객선] 2027-12-20 가상항→견본항 별바다호 승선권 번호 MOCK-ABCD 예약 변경 승선 08:15"
        let updated = try XCTUnwrap(RideParser.parse(change))
        XCTAssertNil(updated.departure)
        XCTAssertNil(AppModel.rideStart(updated, day: "2027-12-20"))
        let result = await model.ingestRide(updated, raw: change, now: now)
        XCTAssertEqual(result, .rideAttached(kind: "ferry", created: false))
        let after = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first)
        XCTAssertEqual(after.itemID, before.itemID)
        XCTAssertEqual(after.title, before.title)
        XCTAssertEqual(after.ride?.serviceNumber, "별바다호")
        XCTAssertEqual(after.start, before.start)
        XCTAssertEqual(after.end, before.end)
        XCTAssertEqual(after.ride?.departureTime, "08:30")
        XCTAssertEqual(after.ride?.boardingTime, "08:15")
        XCTAssertEqual(after.ride?.status, "changed")
    }

    func testFourKindsDoNotCrossOver() {
        XCTAssertEqual(RideParser.parse(Self.ktx)?.vehicle, .train)
        XCTAssertEqual(RideParser.parse(Self.bus)?.vehicle, .expressBus)
        XCTAssertEqual(RideParser.parse(Self.ferry)?.vehicle, .ferry)
        XCTAssertNil(RideParser.parse(Self.flight), "a flight notice stays with flights")
        XCTAssertNil(RideParser.parse("[대한항공] KE1201 탑승 안내 김포공항 국내선 2층 09:00"))
        // 결제 문자에는 구간이 없어 승인 날짜로 카드를 만들지 않는다.
        XCTAssertNil(RideParser.parse("[Web발신] 가나카드 승인 59,800원 일시불 11/29 10:03 코레일"))
        XCTAssertNil(RideParser.parse("(광고) [코레일] 12/20 서울→부산 특가"))
        XCTAssertTrue(FlightIngest.looksLikeFlightAlert(Self.ktx))
        XCTAssertTrue(FlightIngest.looksLikeFlightAlert(Self.flight))
    }

    func testGenericTicketWordDoesNotOverrideExplicitBusOrFerry() {
        XCTAssertEqual(RideParser.parse(Self.bus + " 승차권")?.vehicle, .expressBus)
        XCTAssertEqual(RideParser.parse(Self.ferry + " 승차권")?.vehicle, .ferry)
        XCTAssertEqual(RideParser.parse("[시외버스] 승차권 예매 12/20 10:20 원주→강릉")?.vehicle, .intercityBus)
    }

    func testMarketingMarkersRejectEveryRideKind() {
        for marker in ["(광고)", "[광고]", "（광고）", "［광고］"] {
            for text in [Self.ktx, Self.bus, Self.ferry] {
                XCTAssertNil(RideParser.parse(marker + " " + text))
                XCTAssertFalse(FlightIngest.looksLikeFlightAlert(marker + " " + text))
            }
        }
    }

    func testRideMergeFillsAmountAndKeepsDistinctReservationsSeparate() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let first = "[코레일] 12/20 KTX 101 서울(08:00)→부산(10:39) 예약번호 1234-5678"
        _ = await model.ingestFlightAlert(first, source: .paste)
        let merged = await model.ingestFlightAlert(Self.ktx, source: .intent)
        XCTAssertEqual(merged, .rideAttached(kind: "train", created: false))
        let card = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first(where: { $0.kind == "train" }))
        XCTAssertEqual(card.ride?.fareAmount, 59_800)
        XCTAssertEqual(card.ride?.fareCurrency, "KRW")
        XCTAssertEqual(card.ride?.fareSource, "alert")
        let distinct = Self.ktx.replacingOccurrences(of: "1234-5678", with: "9876-5432")
        let created = await model.ingestFlightAlert(distinct, source: .intent)
        XCTAssertEqual(created, .rideAttached(kind: "train", created: true))
        XCTAssertEqual((model.snapshot.settings.travelTripItems ?? []).filter { $0.kind == "train" }.count, 2)
    }

    func testTrainNoticeMakesOneCardAndAutoTrip() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let first = await model.ingestFlightAlert(Self.ktx, source: .paste)
        XCTAssertEqual(first, .rideAttached(kind: "train", created: true))
        let trip = try XCTUnwrap(model.snapshot.settings.travelTrips?.first)
        XCTAssertEqual(trip.title, "부산 당일")
        XCTAssertEqual(trip.countryCode, "KR")
        XCTAssertTrue(trip.startDay.hasSuffix("-12-20"))
        let cards = (model.snapshot.settings.travelTripItems ?? []).filter { $0.kind == "train" }
        XCTAssertEqual(cards.count, 1)
        let card = try XCTUnwrap(cards.first)
        XCTAssertEqual(card.title, "KTX 101 서울→부산")
        XCTAssertEqual(card.end.timeIntervalSince(card.start), 159 * 60)
        XCTAssertEqual(card.ride?.seatNumber, "12A")
        XCTAssertEqual(card.ride?.departureTime, "08:00")
        XCTAssertEqual(card.source, "alert")
        XCTAssertEqual(RideInfoRow.text(try XCTUnwrap(card.ride), language: .korean), "KTX 101 · 3호차 · 좌석 12A · 출발 08:00 · 도착 10:39 · ₩59,800")
        // 같은 예약이 다시 와도 카드는 한 장.
        let again = await model.ingestFlightAlert(Self.ktx, source: .paste)
        XCTAssertEqual(again, .rideAttached(kind: "train", created: false))
        XCTAssertEqual((model.snapshot.settings.travelTripItems ?? []).filter { $0.kind == "train" }.count, 1)
        XCTAssertEqual(model.snapshot.settings.travelTrips?.count, 1)
    }

    func testFerryCancellationKeepsTheCard() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        _ = await model.ingestFlightAlert(Self.ferry, source: .paste)
        let card = try XCTUnwrap((model.snapshot.settings.travelTripItems ?? []).first { $0.kind == "ferry" })
        XCTAssertEqual(card.ride?.boardingTime, "08:00")
        XCTAssertEqual(card.ride?.departureTime, "08:30")
        let cancel = await model.ingestFlightAlert("[가보고싶은섬] 12월 20일 인천항→백령도 코리아호 기상 악화로 결항되었습니다", source: .paste)
        XCTAssertEqual(cancel, .rideAttached(kind: "ferry", created: false))
        let after = try XCTUnwrap((model.snapshot.settings.travelTripItems ?? []).first { $0.kind == "ferry" })
        XCTAssertEqual(after.itemID, card.itemID, "the card stays")
        XCTAssertEqual(after.ride?.status, "cancelled")
        XCTAssertEqual(after.ride?.departureTime, "08:30")
        // 붙일 카드가 없는 취소는 새 카드를 만들지 않는다.
        let stray = await model.ingestFlightAlert("[코레일] 12/22 KTX 205 부산(18:00)→서울(20:40) 예약 취소되었습니다", source: .paste)
        XCTAssertEqual(stray, .rideNeedsReview)
        XCTAssertFalse((model.snapshot.settings.travelTripItems ?? []).contains { $0.kind == "train" })
    }

    func testWithoutTimeOrTripNothingIsMadeUp() async throws {
        UserDefaults.standard.set(false, forKey: FlightAutoCard.autoTripKey)
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let noTrip = await model.ingestFlightAlert(Self.bus, source: .paste)
        XCTAssertEqual(noTrip, .noTrip)
        XCTAssertEqual(FlightInbox.pending().count, 1, "kept until a trip exists")
        UserDefaults.standard.removeObject(forKey: FlightAutoCard.autoTripKey)
        let text = "[코레일] 12월 20일 KTX 101 서울→부산 예약"
        let ride = try XCTUnwrap(RideParser.parse(text))
        let noTime = await model.ingestRide(ride, raw: text, trainLookup: { _, _, _, _ in .unavailable(.keyMissing) })
        XCTAssertEqual(noTime, .rideNeedsReview, "no time, no made-up card")
        XCTAssertTrue(FlightInbox.pending().contains { $0.text == text })
        XCTAssertNil(model.snapshot.settings.travelTrips)
    }

    func testTrainScheduleRequiresResolvedStationsAndOneMatchingService() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let text = "[가상철도] 2027-12-20 KTX 101 서울역→부산역 예약"
        let ride = try XCTUnwrap(RideParser.parse(text))
        XCTAssertNil(ride.departure)
        let matching = TrainListing(trainNumber: "101", trainType: "KTX", serviceNumber: "KTX 101", origin: "서울", destination: "부산",
                                    departureTime: "08:00", arrivalTime: "10:39", durationMinutes: 159, dayOffset: 0, fare: 59_800)
        var wrongNumber = matching
        wrongNumber.trainNumber = "102"
        var wrongKind = matching
        wrongKind.trainType = "SRT"
        var ambiguous = matching
        ambiguous.departureTime = "09:00"
        var unknownKind = matching
        unknownKind.trainType = nil
        var wrongRoute = matching
        wrongRoute.destination = "가상역"
        var result = TrainLookup.Result(trains: [matching], source: "fixture", resolved: false, candidates: nil)
        XCTAssertNil(RideParser.applyingTrainSchedule(result, to: ride))
        let unresolved = await model.ingestRide(ride, raw: text, trainLookup: { _, _, _, _ in .found(result) })
        XCTAssertEqual(unresolved, .rideNeedsReview)
        XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).isEmpty)
        result.resolved = true
        for rejected in [[wrongNumber], [wrongKind], [unknownKind], [wrongRoute], [matching, ambiguous]] {
            result.trains = rejected
            XCTAssertNil(RideParser.applyingTrainSchedule(result, to: ride))
            let unknown = await model.ingestRide(ride, raw: text, trainLookup: { _, _, _, _ in .found(result) })
            XCTAssertEqual(unknown, .rideNeedsReview)
            XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).isEmpty)
        }
        // 잘못된 행이 먼저 오더라도 식별자·종류가 일치하는 하나의 행에서만 시각을 보완한다.
        result.trains = [wrongNumber, wrongKind, matching]
        let reply = await model.ingestRide(ride, raw: text, trainLookup: { from, to, day, number in
            XCTAssertEqual(from, "서울")
            XCTAssertEqual(to, "부산")
            XCTAssertEqual(day, "2027-12-20")
            XCTAssertEqual(number, "KTX 101")
            return .found(result)
        })
        XCTAssertEqual(reply, .rideAttached(kind: "train", created: true))
        let card = try XCTUnwrap(model.snapshot.settings.travelTripItems?.first(where: { $0.kind == "train" }))
        XCTAssertEqual(card.ride?.departureTime, "08:00")
        XCTAssertEqual(card.ride?.arrivalTime, "10:39")
        XCTAssertEqual(card.end.timeIntervalSince(card.start), 159 * 60)
        XCTAssertFalse(FlightInbox.pending().contains { $0.text == text })
    }

    func testUnconfirmedAndIncompleteRideAlertsStayInLocalInbox() async {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let notices = [
            "[가상철도] 2027-12-20 KTX 101 서울(08:00)→부산(10:40) 예약 대기",
            "[고속버스] 예매번호 TEST123 2027-12-20",
            "[여객선] 2027-12-20 인천항→백령도 승선권 예매 승선 08:00",
            "[고속버스] 2027-12-20 10:00 서울경부→부산 시간표"
        ]
        for notice in notices {
            XCTAssertTrue(FlightIngest.looksLikeFlightAlert(notice, now: now))
            let reply = await model.ingestFlightAlert(notice, source: .share, now: now)
            XCTAssertEqual(reply, .rideNeedsReview)
        }
        XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).isEmpty)
        XCTAssertTrue((model.snapshot.settings.travelTrips ?? []).isEmpty)
        XCTAssertEqual(FlightInbox.pending().map(\.text), notices)
        await FlightInbox.drain(into: model, now: now.addingTimeInterval(86_400))
        XCTAssertEqual(FlightInbox.pending().map(\.text), notices)
        XCTAssertTrue((model.snapshot.settings.travelTripItems ?? []).isEmpty)
        XCTAssertFalse(FlightIngest.message(for: .rideNeedsReview, language: .korean).contains("TEST123"))
    }

    func testAmbiguousRideNoticeRequiresChoiceAndKeepsReceiptDate() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 12, day: 1)))
        let first = Self.ktx
        let second = Self.ktx.replacingOccurrences(of: "1234-5678", with: "1111-2222")
        let firstReply = await model.ingestFlightAlert(first, source: .paste, now: now, calendar: calendar)
        let secondReply = await model.ingestFlightAlert(second, source: .paste, now: now, calendar: calendar)
        XCTAssertEqual(firstReply, .rideAttached(kind: "train", created: true))
        XCTAssertEqual(secondReply, .rideAttached(kind: "train", created: true))
        let change = "[코레일] 12/20 KTX 101 서울(08:20)→부산(10:58) 예약 변경"
        let reply = await model.ingestFlightAlert(change, source: .share, now: now, calendar: calendar)
        guard case .needsConfirmation(let request) = reply else { return XCTFail("카드를 직접 골라야 한다") }
        XCTAssertEqual(request.receivedAt, now)
        XCTAssertEqual(request.candidates.count, 2)
        XCTAssertFalse(request.allowsNew)
        XCTAssertEqual(FlightInbox.pending().map(\.text), [change])
        let before = try XCTUnwrap(model.snapshot.settings.travelTripItems)
        XCTAssertTrue(before.allSatisfy { $0.ride?.departureTime == "08:00" })
        let result = await model.resolveFlightConfirmation(request, attachTo: request.candidates[1].cardID)
        XCTAssertEqual(result, .rideAttached(kind: "train", created: false))
        let after = try XCTUnwrap(model.snapshot.settings.travelTripItems)
        XCTAssertEqual(after.count, 2)
        XCTAssertEqual(after[0].ride?.departureTime, "08:00")
        XCTAssertEqual(after[1].ride?.departureTime, "08:20")
        XCTAssertTrue(FlightInbox.pending().isEmpty)
    }

    func testStoredCancellationNeedsExplicitRetryAndSelection() async throws {
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        await model.bootstrap()
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 12, day: 1)))
        let cancelled = "[코레일] 12/20 KTX 101 서울→부산 예약 취소"
        let received = await model.ingestFlightAlert(cancelled, source: .share, now: now, calendar: calendar)
        XCTAssertEqual(received, .rideNeedsReview)
        XCTAssertEqual(FlightInbox.pending().first?.needsRideReview, true)
        let created = await model.ingestFlightAlert(Self.ktx, source: .paste, now: now, calendar: calendar)
        XCTAssertEqual(created, .rideAttached(kind: "train", created: true))
        await FlightInbox.drain(into: model, now: now.addingTimeInterval(60))
        XCTAssertEqual(model.snapshot.settings.travelTripItems?.first?.ride?.status, "booked")
        let retry = await model.ingestFlightAlert(cancelled, source: .paste, now: now, calendar: calendar, reviewingRide: true)
        guard case .needsConfirmation(let request) = retry else { return XCTFail("취소할 카드를 직접 골라야 한다") }
        XCTAssertFalse(request.allowsNew)
        XCTAssertEqual(request.candidates.count, 1)
        XCTAssertEqual(model.snapshot.settings.travelTripItems?.first?.ride?.status, "booked")
        let resolved = await model.resolveFlightConfirmation(request, attachTo: request.candidates.first?.cardID)
        XCTAssertEqual(resolved, .rideAttached(kind: "train", created: false))
        XCTAssertEqual(model.snapshot.settings.travelTripItems?.first?.ride?.status, "cancelled")
        XCTAssertTrue(FlightInbox.pending().isEmpty)
    }

    func testRideFieldsRoundTripAndOldBytesStay() throws {
        var item = TravelTripItem(tripID: "t", itemID: "i", kind: "train", title: "x", start: .init(timeIntervalSince1970: 0), end: .init(timeIntervalSince1970: 60),
                                  startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil)
        let plain = try JSONEncoder().encode(item)
        XCTAssertFalse(String(decoding: plain, as: UTF8.self).contains("rideLog"))
        item.ride = TravelRideFields(vehicleKind: "train", serviceNumber: "KTX 101")
        XCTAssertEqual(item.ride?.serviceNumber, "KTX 101")
        item.rideLog = "{broken"
        XCTAssertNil(item.ride)
        item.ride = nil
        XCTAssertNil(item.rideLog)
    }
    func testTrainAndBusLookupDecode() {
        let train = Data(#"{"source":"tago","resolved":true,"trains":[{"trainNumber":"101","trainType":"KTX","serviceNumber":"KTX 101","departureTime":"08:00","arrivalTime":"10:39","durationMinutes":159,"dayOffset":0,"fare":59800},{"trainNumber":"9","departureTime":"25:00","dayOffset":0}]}"#.utf8)
        guard case .found(let result) = TrainLookup.decode(train, status: 200) else { return XCTFail() }
        XCTAssertEqual(result.trains.map(\.trainNumber), ["101"], "a bad clock is dropped")
        XCTAssertEqual(TrainLookup.decode(Data(), status: 503), .unavailable(.keyMissing))
        XCTAssertEqual(TrainLookup.decode(Data(), status: 404), .unavailable(.routeMissing))
        XCTAssertEqual(TrainLookup.decode(Data(), status: 429), .unavailable(.limited))
        XCTAssertEqual(TrainLookup.query(from: "서울", to: "부산", day: "2026-12-20", train: "KTX 101").last?.value, "101")
        let pick = Data(#"{"source":"tago","resolved":false,"candidates":{"from":[{"id":"A","name":"부산사상"}],"to":[]},"trains":[]}"#.utf8)
        guard case .found(let choices) = TrainLookup.decode(pick, status: 200) else { return XCTFail() }
        XCTAssertFalse(choices.resolved)
        XCTAssertEqual(choices.candidates?.from.first?.name, "부산사상")
        let today = Data(#"{"source":"tago","available":false,"resolved":true,"note":"intercity_today_only","buses":[]}"#.utf8)
        guard case .found(let bus) = BusLookup.decode(today, status: 200) else { return XCTFail() }
        XCTAssertTrue(bus.isTodayOnly)
        XCTAssertFalse(bus.isAvailable)
        XCTAssertEqual(BusLookup.query(from: "서울경부", to: "부산", day: "2026-12-20", kind: .intercity).last?.value, "intercity")
    }
}
