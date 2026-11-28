import XCTest
@testable import TaptionPlan
import TaptionPlanCore

/// TGT1118A01: 지난 톨게이트로 통행료 알아내기. 영업소·좌표는 모두 가짜다(위도 10·경도 20 언저리).
@MainActor
final class LedgerTollGateTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_794_355_200) // 2026-11-11(수) 00:00 UTC
    private func at(_ hour: Double) -> Date { base.addingTimeInterval(hour * 3_600) }
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private let north = TollUnit(code: "901", name: "가짜북", route: "가짜선", lat: 10.0003, lng: 20.0)
    private let south = TollUnit(code: "902", name: "가짜남", route: "가짜선", lat: 10.1, lng: 20.0002)
    /// 길에서 약 110m 옆(지나긴 했지만 가깝지는 않음). 두 위치 사이에 있어 선으로 이어야 찾는다.
    private let side = TollUnit(code: "903", name: "가짜옆", route: "가짜선", lat: 10.045, lng: 20.001)
    private let far = TollUnit(code: "904", name: "가짜먼", route: "가짜선", lat: 10.05, lng: 20.01)
    private let away = TollUnit(code: "905", name: "가짜밖", route: "가짜선", lat: 30, lng: 40)

    /// 경도 20 위를 위도 10.00 → 10.10으로 1분마다 약 1.1km씩 달린다(8:00 출발).
    private func fixes(accuracy: Double = 10, start: Double = 8) -> [LedgerTollGate.Fix] {
        (0...10).map { LedgerTollGate.Fix(at: at(start + Double($0) / 60), latitude: 10 + Double($0) * 0.01, longitude: 20, accuracy: accuracy) }
    }

    private func pass(_ unit: TollUnit, _ hour: Double, meters: Double = 20, accuracy: Double = 10) -> LedgerTollGate.Pass {
        .init(code: unit.code, name: unit.name, at: at(hour), meters: meters, accuracy: accuracy, latitude: unit.lat, longitude: unit.lng)
    }

    // MARK: 판정

    func testFindsPassedPlazasInOrderIncludingBetweenSparseFixes() {
        let passes = LedgerTollGate.passes(units: [south, far, side, away, north], fixes: fixes().reversed())
        XCTAssertEqual(passes.map(\.code), ["901", "903", "902"], "먼 곳·범위 밖은 빼고 시각순")
        XCTAssertTrue(passes[0].isPrecise)
        XCTAssertFalse(passes[1].isPrecise, "110m 옆은 지났지만 확실하지 않다")
        XCTAssertEqual(passes[1].meters, 110, accuracy: 5)
        XCTAssertEqual(passes[1].at.timeIntervalSince(at(8)), 4.5 * 60, accuracy: 5, "두 위치 사이 가장 가까운 때")
        XCTAssertTrue(passes[2].isPrecise)

        let trip = LedgerTollGate.trip(passes)
        XCTAssertEqual(trip?.kind, .closed(entry: passes[0], exit: passes[2]))
        XCTAssertEqual(trip?.codes.from, "901")
        XCTAssertEqual(trip?.codes.to, "902")
        XCTAssertEqual(trip?.middlePrecise, false)
        XCTAssertEqual(trip?.isPrecise, true)
    }

    func testSparseFixesFarApartAreNotJoined() {
        let gappy = [LedgerTollGate.Fix(at: at(8), latitude: 10.04, longitude: 20, accuracy: 10),
                     LedgerTollGate.Fix(at: at(8.1), latitude: 10.05, longitude: 20, accuracy: 10)]
        XCTAssertTrue(LedgerTollGate.passes(units: [side], fixes: gappy).isEmpty, "6분 넘게 끊긴 위치는 잇지 않는다")
    }

    func testSingleMainlinePlazaAndUncertainShapes() {
        let single = LedgerTollGate.trip([pass(north, 8)])
        XCTAssertEqual(single?.kind, .single(pass(north, 8)))
        XCTAssertEqual(single?.codes.from, "901")
        XCTAssertEqual(single?.codes.to, "901", "본선 영업소는 같은 코드로 묻는다")
        XCTAssertNil(LedgerTollGate.trip([]))

        let middle = LedgerTollGate.trip([pass(north, 8), pass(side, 8.1), pass(south, 8.2)])
        XCTAssertEqual(middle?.middlePrecise, true)
        XCTAssertEqual(middle?.isPrecise, false, "사이에 또 가까이 지난 영업소가 있으면 확인을 받는다")
        XCTAssertEqual(LedgerTollGate.trip([pass(north, 8, meters: 120), pass(south, 8.2)])?.isPrecise, false)
        XCTAssertEqual(LedgerTollGate.trip([pass(north, 8, accuracy: 70), pass(south, 8.2)])?.isPrecise, false)
        let rough = LedgerTollGate.passes(units: [north, south], fixes: fixes(accuracy: 70))
        XCTAssertEqual(rough.count, 2)
        XCTAssertFalse(rough.contains(where: \.isPrecise), "위치 오차가 크면 확실하지 않다")
    }

    // MARK: 요금

    func testReadsFareReplies() {
        func reply(_ rows: String) -> Data { Data("{\"from\":\"901\",\"to\":\"902\",\"car\":1,\"fares\":[\(rows)]}".utf8) }
        let row = { (normal: Int, to: String) in "{\"from\":\"901\",\"to\":\"\(to)\",\"normal\":\(normal),\"distanceKm\":13.5}" }
        XCTAssertEqual(LedgerTollGate.fare(reply(row(900, "902")), from: "901", to: "902"), .known(normal: 900, distanceKm: 13.5))
        XCTAssertEqual(LedgerTollGate.fare(reply(row(900, "902") + "," + row(900, "902")), from: "901", to: "902"), .known(normal: 900, distanceKm: 13.5))
        XCTAssertEqual(LedgerTollGate.fare(reply(row(900, "902") + "," + row(1_100, "902")), from: "901", to: "902"), .ambiguous(normal: 1_100, distanceKm: 13.5))
        XCTAssertEqual(LedgerTollGate.fare(reply(row(900, "999") + "," + row(0, "902")), from: "901", to: "902"), .missing, "다른 영업소·0원은 없는 것")
        XCTAssertNil(LedgerTollGate.fare(Data("oops".utf8), from: "901", to: "902"))
    }

    func testCommuteDiscountNeedsUnderTwentyKilometres() {
        XCTAssertEqual(LedgerTollGate.applied(at: at(8.5), distanceKm: 13, vehicle: .standard, isOffDay: false, calendar: utc), .init(rate: 0.2, reason: .commuteFifth))
        XCTAssertEqual(LedgerTollGate.applied(at: at(8.5), distanceKm: 25, vehicle: .standard, isOffDay: false, calendar: utc), .init(rate: 0, reason: .none))
        XCTAssertEqual(LedgerTollGate.applied(at: at(6), distanceKm: 25, vehicle: .compact, isOffDay: false, calendar: utc), .init(rate: 0.5, reason: .compact))
        XCTAssertEqual(LedgerTollGate.applied(at: at(8.5), distanceKm: nil, vehicle: .standard, isOffDay: false, calendar: utc), .init(rate: 0.2, reason: .commuteFifth), "거리를 모르면 시각만 본다")
    }

    /// TOL1123A02: 차종 1~5종. 요금은 그 종으로 묻고(경차·전기차는 1종), 출퇴근 할인·주말 할증은 1~3종만.
    func testVehicleClassesPickFareClassAndTimeRates() {
        XCTAssertEqual(LedgerTollDiscount.Vehicle.allCases.map(\.fareClass), [1, 1, 1, 2, 3, 4, 5])
        XCTAssertEqual(LedgerTollDiscount.applied(at: at(8.5), vehicle: .class3, isOffDay: false, calendar: utc), .init(rate: 0.2, reason: .commuteFifth))
        XCTAssertEqual(LedgerTollDiscount.applied(at: at(8.5), vehicle: .class4, isOffDay: false, calendar: utc), .init(rate: 0, reason: .none), "4종 화물은 출퇴근 할인 없음")
        XCTAssertEqual(LedgerTollDiscount.applied(at: at(12), vehicle: .class2, isOffDay: true, calendar: utc), .init(rate: -0.05, reason: .weekend))
        XCTAssertEqual(LedgerTollDiscount.applied(at: at(12), vehicle: .class5, isOffDay: true, calendar: utc), .init(rate: 0, reason: .none), "5종은 주말 할증 없음")
        XCTAssertEqual(LedgerTollGate.applied(at: at(8.5), distanceKm: 25, vehicle: .class2, isOffDay: false, calendar: utc), .init(rate: 0, reason: .none), "20km 넘으면 2종도 할인 없음")
        XCTAssertEqual(LedgerTollFareStore.cacheName(from: "101", to: "102", car: 1), "101|102|1", "1종은 예전 열쇠 그대로")
        XCTAssertNotEqual(LedgerTollFareStore.cacheName(from: "101", to: "102", car: 3), LedgerTollFareStore.cacheName(from: "101", to: "102", car: 1))
        XCTAssertEqual(LedgerTollDiscount.name(.class3, language: .korean), "3종(대형)")
        let defaults = UserDefaults(suiteName: "vehicle-\(UUID().uuidString)")!
        defaults.set("class4", forKey: LedgerTollDiscount.vehicleKey)
        XCTAssertEqual(LedgerTollDiscount.vehicle(defaults), .class4)
        let trip = LedgerTollGate.Trip(kind: .single(pass(north, 12)), middlePrecise: false)
        let added = LedgerTollGate.addition(trip: trip, fare: .known(normal: 2_300, distanceKm: 5), vehicle: .class4,
                                            isOffDay: { _ in true }, calendar: utc, language: .korean)
        XCTAssertEqual(added?.entry.amount, 2_300, "4종 정상요금 그대로(할증 없음)")
    }

    /// TOL1123A03: 앱에 든 바닥 목록. 서버 목록과 코드로 합치고(서버 우선), 서버 목록이 없어도 민자 영업소를 알아본다.
    func testBundledUnitsMergeUnderServerListAndStillMatch() throws {
        let bundled = TollUnitBundled.units
        XCTAssertGreaterThan(bundled.count, 50)
        XCTAssertEqual(Set(bundled.map(\.code)).count, bundled.count, "코드는 한 번씩")
        XCTAssertTrue(bundled.allSatisfy { abs($0.lat) <= 90 && abs($0.lng) <= 180 && !$0.name.isEmpty })
        let fixed = try XCTUnwrap(bundled.first)
        let moved = TollUnit(code: fixed.code, name: "서버 이름", route: fixed.route, lat: fixed.lat + 0.001, lng: fixed.lng)
        let merged = TollUnitStore.merged([moved, north], bundled)
        XCTAssertEqual(merged.filter { $0.code == fixed.code }, [moved], "같은 코드는 서버 값")
        XCTAssertEqual(merged.count, bundled.count + 1)
        XCTAssertEqual(TollUnitStore.merged([], bundled), bundled)
        let drive = (0...6).map { LedgerTollGate.Fix(at: at(8 + Double($0) / 60), latitude: fixed.lat - 0.003 + Double($0) * 0.001, longitude: fixed.lng, accuracy: 10) }
        XCTAssertEqual(LedgerTollGate.passes(units: TollUnitStore.merged([], bundled), fixes: drive).first?.code, fixed.code, "서버 목록 없이도 지남")
    }

    // MARK: 표시와 넣기

    private func addition(_ trip: LedgerTollGate.Trip, _ fare: LedgerTollGate.Fare, vehicle: LedgerTollDiscount.Vehicle = .standard, direction: LedgerTollGate.Direction? = nil) -> LedgerTollGate.Addition? {
        LedgerTollGate.addition(trip: trip, fare: fare, vehicle: vehicle, isOffDay: { _ in false }, calendar: utc, language: .korean, direction: direction)
    }

    func testCertainClosedTripIsWrittenWithPlazasFareAndDiscount() throws {
        let trip = try XCTUnwrap(LedgerTollGate.trip([pass(north, 8.1), pass(south, 8.5)]))
        let made = try XCTUnwrap(addition(trip, .known(normal: 900, distanceKm: 13)))
        XCTAssertTrue(made.certain)
        XCTAssertEqual(made.entry.title, "가짜북 영업소 → 가짜남 영업소 통행료")
        XCTAssertEqual(made.entry.note, "지난 톨게이트로 자동 추가 · 가짜북 영업소 → 가짜남 영업소 · 정상요금 900원 · 출퇴근 할인 20%")
        XCTAssertEqual(made.entry.amount, 720)
        XCTAssertEqual(made.entry.occurredAt, at(8.5), "출구를 지난 때")
        XCTAssertEqual(made.entry.category, .transport)
        XCTAssertTrue(LedgerTollRepeat.isToll(made.entry))
        XCTAssertTrue(LedgerTollRepeat.isAuto(made.entry), "할인 든 금액이라 같은 길 규칙이 배우지 않는다")
        XCTAssertTrue(LedgerTollRepeat.learn(drives: [.init(from: "집", to: "회사", start: at(8), end: at(8.6))], entries: [made.entry], into: [:]).isEmpty)
        XCTAssertEqual(addition(trip, .known(normal: 900, distanceKm: 13), vehicle: .compact)?.entry.amount, 450)
    }

    func testUncertainCasesGoToReviewAndMissingFareFallsBack() throws {
        let closed = try XCTUnwrap(LedgerTollGate.trip([pass(north, 6.9), pass(south, 7.2)]))
        let edge = try XCTUnwrap(addition(closed, .known(normal: 900, distanceKm: 13)))
        XCTAssertFalse(edge.certain, "입구(50%)와 출구(20%) 시각의 할인이 다르다")
        XCTAssertEqual(edge.entry.amount, 720)
        XCTAssertEqual(addition(try XCTUnwrap(LedgerTollGate.trip([pass(north, 10), pass(south, 10.3, meters: 120)])), .known(normal: 900, distanceKm: 13))?.certain, false)
        XCTAssertEqual(addition(try XCTUnwrap(LedgerTollGate.trip([pass(north, 10), pass(south, 10.3)])), .ambiguous(normal: 1_100, distanceKm: 13))?.certain, false)
        XCTAssertNil(addition(closed, .missing), "요금이 없으면 같은 길 방식에 맡긴다")

        let single = try XCTUnwrap(addition(try XCTUnwrap(LedgerTollGate.trip([pass(north, 10)])), .known(normal: 900, distanceKm: 17.6)))
        XCTAssertTrue(single.certain)
        XCTAssertEqual(single.entry.title, "가짜북 영업소 통행료")
        XCTAssertEqual(single.entry.note, "지난 톨게이트로 자동 추가 · 가짜북 영업소 · 정상요금 900원")
        XCTAssertEqual(LedgerTollGate.plaza("가짜영업소", language: .korean), "가짜영업소")
        XCTAssertEqual(LedgerTollGate.plaza("가짜", language: .english), "가짜 toll plaza")
    }

    /// 아이폰 18 11/20: 「인천 영업소 통행료」로 들어가 고속도로 표지 없이 기차 아이콘이 붙었다(TGT1120A01).
    func testTitleNamesTheHighwaySoTheRouteShieldShows() throws {
        var incheon = pass(north, 9.5)
        incheon.name = "인천"
        incheon.route = "경인선"
        let single = try XCTUnwrap(addition(try XCTUnwrap(LedgerTollGate.trip([incheon])), .known(normal: 900, distanceKm: 10)))
        XCTAssertEqual(single.entry.title, "경인고속도로 통행료")
        XCTAssertEqual(single.entry.note, "지난 톨게이트로 자동 추가 · 인천 영업소 · 정상요금 900원", "09:30은 출근 할인(07~09시) 뒤라 정상요금")
        XCTAssertEqual(LedgerHighway.number(for: single.entry), 120)

        var entry = pass(north, 8.1), exit = pass(south, 8.5)
        entry.route = "수도권제1순환선"; exit.route = "수도권제1순환선"
        let closed = try XCTUnwrap(addition(try XCTUnwrap(LedgerTollGate.trip([entry, exit])), .known(normal: 900, distanceKm: 13)))
        XCTAssertEqual(closed.entry.title, "수도권제1순환고속도로 통행료")
        XCTAssertEqual(LedgerHighway.number(for: closed.entry), 100)
        exit.route = "경인선"
        XCTAssertEqual(addition(try XCTUnwrap(LedgerTollGate.trip([entry, exit])), .known(normal: 900, distanceKm: 13))?.entry.title,
                       "가짜북 영업소 → 가짜남 영업소 통행료", "노선이 바뀌면 영업소 이름으로")
        XCTAssertNil(LedgerTollGate.highway("  ", language: .korean))
        XCTAssertEqual(LedgerTollGate.highway("경인고속도로", language: .korean), "경인고속도로")
    }

    /// TGT1120A03: 같은 길 통행료처럼 제목 끝에 「(출근)」「(퇴근)」, 예전 제목은 지금 형식으로, 손으로 고친 제목은 그대로.
    func testTitleGetsCommuteSuffixAndOldTitlesAreRetitled() throws {
        var incheon = pass(north, 9.5)
        incheon.name = "인천"
        incheon.route = "경인선"
        let trip = try XCTUnwrap(LedgerTollGate.trip([incheon]))
        XCTAssertEqual(LedgerTollGate.title(trip: trip, direction: .toWork, language: .korean), "경인고속도로 통행료 (출근)")
        XCTAssertEqual(LedgerTollGate.title(trip: trip, direction: .toHome, language: .korean), "경인고속도로 통행료 (퇴근)")
        let made = try XCTUnwrap(addition(trip, .known(normal: 900, distanceKm: 10), direction: .toWork))
        XCTAssertEqual(made.entry.title, "경인고속도로 통행료 (출근)")
        XCTAssertEqual(LedgerHighway.number(for: made.entry), 120)

        var drive = LedgerTollRepeat.Drive(from: "집", to: "회사", start: at(9.4), end: at(10.2))
        drive.passes = [incheon]
        var old = made.entry
        old.title = "인천 영업소 통행료"
        let direction: (LedgerTollRepeat.Drive) -> LedgerTollGate.Direction? = { _ in .toWork }
        XCTAssertEqual(LedgerTollGate.retitled(old, drives: [drive], direction: direction, language: .korean)?.title, "경인고속도로 통행료 (출근)")
        old.title = "경인고속도로 통행료"
        XCTAssertEqual(LedgerTollGate.retitled(old, drives: [drive], direction: direction, language: .korean)?.title, "경인고속도로 통행료 (출근)")
        old.title = "내가 고친 이름"
        XCTAssertNil(LedgerTollGate.retitled(old, drives: [drive], direction: direction, language: .korean))
        XCTAssertNil(LedgerTollGate.retitled(made.entry, drives: [drive], direction: direction, language: .korean), "이미 맞는 제목")
    }

    func testCandidatesKeepHandledPaidUnsettledAndUnmatchedDrivesOut() {
        var drive = LedgerTollRepeat.Drive(from: "집", to: "회사", start: at(8), end: at(8.6))
        drive.passes = [pass(north, 8.1), pass(south, 8.5)]
        XCTAssertEqual(LedgerTollGate.candidates(drives: [drive], existing: [], handled: [], now: at(10)).map(\.drive.key), [drive.key])
        XCTAssertTrue(LedgerTollGate.candidates(drives: [drive], existing: [], handled: [drive.key], now: at(10)).isEmpty, "지운 것도 다시 넣지 않는다")
        XCTAssertTrue(LedgerTollGate.candidates(drives: [drive], existing: [], handled: [], now: at(8.65)).isEmpty, "도착 10분 전")
        var paid = LedgerEntry(occurredAt: at(8.6), amount: 900, title: "통행료")
        paid.category = .transport
        XCTAssertTrue(LedgerTollGate.candidates(drives: [drive], existing: [paid], handled: [], now: at(10)).isEmpty, "그 무렵 통행료가 이미 있다")
        let plain = LedgerTollRepeat.Drive(from: "집", to: "마트", start: at(8), end: at(8.6))
        XCTAssertTrue(LedgerTollGate.candidates(drives: [plain], existing: [], handled: [], now: at(10)).isEmpty, "영업소를 못 찾으면 같은 길 방식")
    }

    /// REV1124L9: 금방 되돌아오는 길(가는 길 도착 18분 뒤 출발)의 통행료가 가는 길 통행료에 가려 빠지지 않는다.
    func testQuickReturnIsNotHiddenByTheOutboundToll() {
        var outbound = LedgerTollRepeat.Drive(from: "집", to: "회사", start: at(8), end: at(8.6))
        outbound.passes = [pass(north, 8.1), pass(south, 8.5)]
        var back = LedgerTollRepeat.Drive(from: "회사", to: "집", start: at(8.9), end: at(9.7))
        back.passes = [pass(south, 9.0), pass(north, 9.6)]
        XCTAssertTrue(LedgerTollRepeat.covers(back, at(8.5)), "가는 길 통행료가 되돌아오는 길의 「그 무렵」에 든다")
        var paid = LedgerEntry(occurredAt: at(8.5), amount: 900, title: "통행료")
        paid.category = .transport
        XCTAssertEqual(LedgerTollGate.candidates(drives: [outbound, back], existing: [paid], handled: [], now: at(11)).map(\.drive.key), [back.key])
        var paidBack = paid
        paidBack.occurredAt = at(9.6)
        XCTAssertTrue(LedgerTollGate.candidates(drives: [outbound, back], existing: [paid, paidBack], handled: [], now: at(11)).isEmpty, "두 길 다 냈으면 더 넣지 않는다")
        // 되돌아오는 길이 아니면(다른 곳으로 이어 간 길) 예전처럼 그 무렵 통행료가 가린다.
        var onward = back
        onward.to = "카페"
        XCTAssertTrue(LedgerTollGate.candidates(drives: [outbound, onward], existing: [paid], handled: [], now: at(11)).isEmpty)
    }

    func testFragmentsMergeTheirPassesOnce() {
        var first = LedgerTollRepeat.Drive(from: "회사", to: "집", start: at(19), end: at(19.3))
        first.passes = [pass(north, 19.1, meters: 60)]
        var second = LedgerTollRepeat.Drive(from: "회사", to: "집", start: at(19.35), end: at(19.8))
        second.passes = [pass(north, 19.36, meters: 20), pass(south, 19.7)]
        let merged = LedgerTollRepeat.merged([second, first])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].passes.map(\.code), ["901", "902"])
        XCTAssertEqual(merged[0].passes[0].meters, 20, "같은 영업소는 더 가까웠던 것")
    }

    func testRouteUsesOnlyPreciseReadingsForPasses() async {
        func readings(noisyEnds: Bool) -> [SensorReading] {
            fixes().enumerated().map { index, fix in
                let rough = noisyEnds && index == 10
                var reading = SensorReading(timestamp: fix.at, point: GeoPoint(latitude: fix.latitude, longitude: fix.longitude, altitude: 0,
                                                                             horizontalAccuracy: rough ? 300 : 10, verticalAccuracy: 10))
                if noisyEnds, index == 0 { reading.locationFixQuality = .approximate }
                return reading
            }
        }
        let drive = LedgerTollRepeat.Drive(from: "집", to: "회사", start: at(7.9), end: at(8.5))
        XCTAssertEqual(LedgerTollRepeatRunner.withRoute(drive, readings: readings(noisyEnds: false), units: [north, south]).passes.map(\.code), ["901", "902"])
        XCTAssertTrue(LedgerTollRepeatRunner.withRoute(drive, readings: readings(noisyEnds: true), units: [north, south]).passes.isEmpty,
                      "대략 위치·오차 300m 위치로는 지났다고 보지 않는다")
        XCTAssertTrue(LedgerTollRepeatRunner.withRoute(drive, readings: readings(noisyEnds: false)).passes.isEmpty, "목록이 없으면 찾지 않는다")
        // REL1128A01 L11: 하루 묶음 셈은 메인 액터 밖에서 돌고 결과는 같다.
        let list = readings(noisyEnds: false)
        let routed = await LedgerTollRepeatRunner.routes([(drives: [drive, drive], readings: list)], units: [north, south])
        XCTAssertEqual(routed, Array(repeating: LedgerTollRepeatRunner.withRoute(drive, readings: list, units: [north, south]), count: 2))
    }

    func testUnitListDecodingIsBounded() {
        let one = "{\"code\":\"901\",\"name\":\"가짜북\",\"route\":\"가짜선\",\"routeNo\":\"999\",\"lat\":10.1,\"lng\":20.1}"
        XCTAssertEqual(TollUnitStore.decode(Data("{\"units\":[\(one)],\"count\":1}".utf8)), [TollUnit(code: "901", name: "가짜북", route: "가짜선", lat: 10.1, lng: 20.1)])
        XCTAssertNil(TollUnitStore.decode(Data("{\"units\":[]}".utf8)))
        XCTAssertNil(TollUnitStore.decode(Data("{\"error\":\"ex_key_missing\"}".utf8)))
        let many = Array(repeating: one, count: TollUnitStore.maximumUnits + 5).joined(separator: ",")
        XCTAssertEqual(TollUnitStore.decode(Data("{\"units\":[\(many)]}".utf8))?.count, TollUnitStore.maximumUnits)
    }

    /// TGT1120A02: 등록 안 한 곳(영화관)에서 집으로 온 차 이동도 지난 톨게이트로는 본다. 같은 길 방식에는 넣지 않는다.
    func testUnnamedStartDriveIsKeptForGatesOnly() {
        func move(_ from: String?, _ to: String?, _ start: String, _ end: String) -> AssistantActivityDay.Move {
            AssistantActivityDay.Move(from: from, to: to, mode: "car", start: start, end: end, minutes: 40)
        }
        let day = AssistantActivityDay(
            date: "2026-11-19", timeZone: "Asia/Seoul",
            summary: .init(categories: [], recordedMinutes: 0, steps: nil, plansScheduled: 0, plansCompleted: 0),
            records: [], memos: [],
            moves: [move("집", "회사", "2026-11-19T09:31+09:00", "2026-11-19T10:08+09:00"),
                    move("머문 곳", "집", "2026-11-19T20:58+09:00", "2026-11-19T21:42+09:00"),
                    move(nil, "집", "2026-11-19T22:00+09:00", "2026-11-19T22:10+09:00")]
        )
        let named = LedgerTollRepeatRunner.carDrives(day, language: .korean)
        XCTAssertEqual(named.map(\.from), ["집"])
        let all = LedgerTollRepeatRunner.carDrives(day, language: .korean, includeUnnamed: true)
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(all.map(\.named), [true, false, false])
        XCTAssertEqual(all[1].from, "", "이름 모르는 쪽은 비운다")
        XCTAssertEqual(all[1].to, "집", "아는 쪽은 남겨 출퇴근을 가린다")
    }

    /// 이름 모르는 이동은 거의 이어진 조각만 합친다. 20분 머문 뒤의 다른 이동과 한 통행료로 묶지 않는다(TGT1120A02 리뷰).
    func testUnnamedDrivesMergeOnlyWhenNearlyContiguous() {
        func drive(_ start: Double, _ end: Double, named: Bool) -> LedgerTollRepeat.Drive {
            var drive = LedgerTollRepeat.Drive(from: named ? "집" : "", to: named ? "회사" : "", start: at(start), end: at(end))
            drive.named = named
            return drive
        }
        XCTAssertEqual(LedgerTollRepeat.merged([drive(8, 8.3, named: false), drive(8.35, 8.6, named: false)]).count, 1, "3분 뒤 이어진 조각")
        XCTAssertEqual(LedgerTollRepeat.merged([drive(8, 8.3, named: false), drive(8.65, 9, named: false)]).count, 2, "21분 머문 뒤는 다른 이동")
        XCTAssertEqual(LedgerTollRepeat.merged([drive(8, 8.3, named: true), drive(8.65, 9, named: true)]).count, 1, "이름 있는 이동은 예전처럼 30분")
        XCTAssertEqual(LedgerTollGate.highway("호남지선", language: .korean), "호남고속도로 지선")
    }

    // MARK: 요금을 모를 때(TOL1123A01)

    /// 출발 이름 모르는 이동이 본선 영업소 하나를 지났고 요금표가 0건인 경우(11-23 출근 누락과 같은 모양).
    private func mainline(_ hour: Double) -> LedgerTollGate.Pass {
        var plaza = pass(north, hour)
        plaza.route = north.route
        return plaza
    }

    private func unknownDrive(cells: Int = 3, points: Int = 0) -> LedgerTollRepeat.Drive {
        var drive = LedgerTollRepeat.Drive(from: "", to: "회사", start: at(8), end: at(8.5))
        drive.named = false
        drive.passes = [mainline(8.2)]
        drive.cells = Set((0..<cells).map { "c\($0)" })
        drive.points = (0..<points).map { LedgerTollKakao.Point(at: at(8 + Double($0) / 100), latitude: 10, longitude: 20) }
        return drive
    }

    func testUnknownFareGoesToReviewWithZeroThenLearnsTheConfirmedAmount() throws {
        let drive = unknownDrive()
        let first = LedgerTollRepeatRunner.unknownFareReviews(
            drives: [drive], unknownFare: [drive.key], entries: [], handled: [], asked: [], direction: { _ in .toWork }, language: .korean)
        let review = try XCTUnwrap(first.first)
        XCTAssertEqual(review.key, drive.key)
        XCTAssertEqual(review.entry.amount, 0, "배운 금액이 없으면 0원으로 올려 사용자가 채운다")
        XCTAssertEqual(review.entry.title, "가짜고속도로 통행료 (출근)")
        XCTAssertEqual(review.entry.category, .transport)
        XCTAssertTrue(LedgerTollRepeat.isToll(review.entry), "통행료로 알아봐야 같은 무렵 두 번 넣지 않는다")
        XCTAssertTrue(review.entry.note?.contains("가짜북 영업소") == true)

        // 사용자가 900원으로 고쳐 확인하면 다음에는 그 금액으로 올린다.
        var confirmed = review.entry
        confirmed.amount = 900
        let later = unknownDrive()
        var next = later
        next.start = at(32); next.end = at(32.5)
        next.passes = [mainline(32.2)]
        let second = LedgerTollRepeatRunner.unknownFareReviews(
            drives: [next], unknownFare: [next.key], entries: [confirmed], handled: [], asked: [], direction: { _ in nil }, language: .korean)
        XCTAssertEqual(second.first?.entry.amount, 900)
        XCTAssertEqual(second.first?.entry.title, "가짜고속도로 통행료")
    }

    func testRepeatedCommuteAmountIsAddedWithoutAskingEvenBeforeKakao() throws {
        // TOL1123A05: 요금표 0건 본선이라도 같은 출근 통행료를 비슷한 시각에 확인한 적이 있으면(최근 두 번이 다르면 제외) 바로 넣는다.
        let drive = unknownDrive(cells: 20, points: 30)
        func paid(_ hour: Double, _ amount: Double, title: String = "가짜고속도로 통행료 (출근)") -> LedgerEntry {
            var entry = LedgerEntry(occurredAt: at(hour), amount: amount, title: title)
            entry.category = .transport
            return entry
        }
        let history = [paid(8.5 - 24, 900), paid(7.8 - 48, 900), paid(18.5 - 24, 720, title: "가짜고속도로 통행료 (퇴근)")]
        let auto = try XCTUnwrap(LedgerTollRepeatRunner.unknownFareReviews(
            drives: [drive], unknownFare: [drive.key], entries: history, handled: [], asked: [], direction: { _ in .toWork },
            language: .korean, calendar: utc).first)
        XCTAssertTrue(auto.automatic, "카카오를 기다리지 않는다")
        XCTAssertEqual(auto.entry.amount, 900)
        XCTAssertEqual(auto.entry.title, "가짜고속도로 통행료 (출근)")
        XCTAssertTrue(LedgerTollRepeat.isToll(auto.entry))
        XCTAssertTrue(auto.entry.note?.hasPrefix("지난 톨게이트 · 같은 출퇴근 금액") == true)

        func asks(_ entries: [LedgerEntry], direction: LedgerTollGate.Direction? = .toWork) -> Bool {
            LedgerTollRepeatRunner.unknownFareReviews(
                drives: [drive], unknownFare: [drive.key], entries: entries, handled: [], asked: [drive.key], direction: { _ in direction },
                language: .korean, calendar: utc).first?.automatic == false
        }
        XCTAssertFalse(asks([paid(8.5 - 24, 900)]), "확인한 기록이 한 번이라도 있으면 그 금액으로 바로 넣는다")
        XCTAssertTrue(asks([]), "처음이면 확인")
        XCTAssertTrue(asks([paid(8.5 - 24, 900), paid(8.5 - 48, 450)]), "최근 두 번 금액이 다르면 확인")
        XCTAssertTrue(asks([paid(12 - 24, 900), paid(12 - 48, 900)]), "시각이 멀면(할인 시간대가 다를 수 있다) 확인")
        XCTAssertTrue(asks(history, direction: nil), "쉬는 날·출퇴근 아닌 길은 확인")
        var canceled = paid(8.5 - 24, 900)
        canceled.canceledAt = at(9)
        XCTAssertTrue(asks([canceled]), "취소한 기록은 세지 않는다")
    }

    func testUnknownFareWaitsForKakaoAndSkipsHandledOrKnownFare() {
        let long = unknownDrive(cells: 20, points: 30)
        XCTAssertTrue(LedgerTollRepeatRunner.unknownFareReviews(
            drives: [long], unknownFare: [long.key], entries: [], handled: [], asked: [], direction: { _ in nil }, language: .korean,
            now: long.end.addingTimeInterval(600)).isEmpty,
            "카카오가 아직 물을 수 있으면 기다린다")
        // TOL1123A07: 카카오가 계속 실패해도 끝없이 기다리지 않는다(11-23 퇴근은 아무것도 뜨지 않았다).
        let late = LedgerTollRepeatRunner.unknownFareReviews(
            drives: [long], unknownFare: [long.key], entries: [], handled: [], asked: [], direction: { _ in nil }, language: .korean,
            now: long.end.addingTimeInterval(LedgerTollRepeatRunner.kakaoWait + 1))
        XCTAssertEqual(late.count, 1, "도착 뒤 한 시간이 지나면 묻지 못했어도 「확인 필요」에 올린다")
        XCTAssertEqual(late.first?.point?.latitude, long.passes.first?.latitude, "지도에서 그 톨게이트 위에 띄울 자리")
        XCTAssertEqual(LedgerTollRepeatRunner.unknownFareReviews(
            drives: [long], unknownFare: [long.key], entries: [], handled: [], asked: [long.key], direction: { _ in nil }, language: .korean).count, 1,
            "카카오가 물었는데도 못 넣었으면 올린다")
        XCTAssertTrue(LedgerTollRepeatRunner.unknownFareReviews(
            drives: [long], unknownFare: [long.key], entries: [], handled: [long.key], asked: [long.key], direction: { _ in nil }, language: .korean).isEmpty,
            "이미 처리한 이동은 다시 올리지 않는다")
        let short = unknownDrive()
        XCTAssertTrue(LedgerTollRepeatRunner.unknownFareReviews(
            drives: [short], unknownFare: [], entries: [], handled: [], asked: [], direction: { _ in nil }, language: .korean).isEmpty,
            "요금표가 0건이 아니면 건드리지 않는다")
    }

    func testUnknownFareReviewEntryIsRetitledLikeGateEntries() throws {
        let drive = unknownDrive()
        var entry = try XCTUnwrap(LedgerTollRepeatRunner.unknownFareReviews(
            drives: [drive], unknownFare: [drive.key], entries: [], handled: [], asked: [], direction: { _ in nil }, language: .korean).first).entry
        entry.title = LedgerTollGate.title(trip: try XCTUnwrap(LedgerTollGate.trip(drive.passes)), direction: nil, language: .korean, road: false)
        let fixed = LedgerTollGate.retitled(entry, drives: [drive], direction: { _ in .toWork }, language: .korean)
        XCTAssertEqual(fixed?.title, "가짜고속도로 통행료 (출근)")
    }

    func testCheckFieldsSayWhereTheTollStoppedWithoutCoordinates() {
        let drive = unknownDrive()
        let missing = LedgerTollRepeatRunner.checkFields(drive: drive, units: 1200, entries: [], handled: [], outcome: "fare_missing")
        XCTAssertEqual(missing, ["units": "1200", "passes": "1", "nearest_m": "20", "precise": "1", "named": "0", "gate": "fare_missing", "done": "0"])
        XCTAssertEqual(LedgerTollRepeatRunner.checkFields(drive: drive, units: 0, entries: [], handled: [], outcome: nil)["gate"], "no_units")
        var plain = drive
        plain.passes = []
        XCTAssertEqual(LedgerTollRepeatRunner.checkFields(drive: plain, units: 5, entries: [], handled: [drive.key], outcome: nil)["gate"], "no_pass")
        XCTAssertEqual(LedgerTollRepeatRunner.checkFields(drive: plain, units: 5, entries: [], handled: [drive.key], outcome: nil)["done"], "1")
        var paid = LedgerEntry(occurredAt: at(8.3), amount: 900, title: "통행료")
        paid.category = .transport
        XCTAssertEqual(LedgerTollRepeatRunner.checkFields(drive: drive, units: 5, entries: [paid], handled: [], outcome: nil)["gate"], "existing_toll")
        for value in missing.values { XCTAssertFalse(value.contains("."), "좌표 같은 소수는 담지 않는다") }
    }

    // MARK: TOL1123A07 영업소 좌표 바로잡기·민자 고정 요금·확인한 출퇴근

    func testCorrectionsMoveWrongPlazasAndDropUnverifiedOnes() {
        let units = [
            TollUnit(code: "097", name: "인천공항", route: "인천국제공항선", lat: 37.56985, lng: 126.668121),
            TollUnit(code: "099", name: "청라", route: "인천국제공항선", lat: 37.514316, lng: 126.620273),
            TollUnit(code: "500", name: "가짜", route: "가짜선", lat: 10, lng: 20),
        ]
        let fixed = TollUnitCorrections.apply(units)
        XCTAssertEqual(fixed.map(\.code), ["099", "500"], "자리를 확인하지 못한 잘못된 좌표는 판정에서 뺀다")
        XCTAssertEqual(fixed[0].lat, TollUnitCorrections.positions["099"]?.lat)
        XCTAssertEqual(fixed[1], units[2], "고칠 것이 없는 영업소는 그대로")
        // 고친 자리 바로 옆을 지나면 확실하게 잡힌다(전에는 4km 떨어져 못 잡았다).
        let spot = TollUnitCorrections.positions["099"]!
        let fixes = [LedgerTollGate.Fix(at: at(18.7), latitude: spot.lat, longitude: spot.lng + 0.0003, accuracy: 10),
                     LedgerTollGate.Fix(at: at(18.71), latitude: spot.lat - 0.003, longitude: spot.lng - 0.004, accuracy: 10)]
        let passes = LedgerTollGate.passes(units: fixed, fixes: fixes)
        XCTAssertEqual(passes.map(\.code), ["099"])
        XCTAssertTrue(passes.first?.isPrecise == true)
    }

    func testFixedPrivateFareIsKnownOnlyForClassOne() throws {
        var plaza = pass(north, 18.7)
        plaza.code = "099"
        let trip = LedgerTollGate.Trip(kind: .single(plaza), middlePrecise: false)
        XCTAssertEqual(TollUnitCorrections.fixedFare(trip, fareClass: 1), .known(normal: 2_500, distanceKm: nil))
        XCTAssertNil(TollUnitCorrections.fixedFare(trip, fareClass: 2), "다른 차종 금액은 모른다")
        XCTAssertNil(TollUnitCorrections.fixedFare(LedgerTollGate.Trip(kind: .single(pass(north, 8)), middlePrecise: false), fareClass: 1))
    }

    @MainActor
    func testConfirmedCommuteAmountSkipsReviewButFixedFareInDiscountHoursDoesNot() {
        var entry = LedgerEntry(occurredAt: at(9.5), amount: 900, title: "가짜고속도로 통행료 (출근)")
        entry.category = .transport
        let unsure = LedgerTollGate.Addition(entry: entry, applied: .init(rate: 0, reason: .none), certain: false)
        XCTAssertFalse(LedgerTollGate.isCertain(unsure, fixedFare: false, confirmedAmount: nil), "처음이면 확인")
        XCTAssertTrue(LedgerTollGate.isCertain(unsure, fixedFare: false, confirmedAmount: 900), "같은 금액을 확인한 출퇴근이면 바로")
        XCTAssertFalse(LedgerTollGate.isCertain(unsure, fixedFare: false, confirmedAmount: 720), "금액이 다르면 확인")
        let sure = LedgerTollGate.Addition(entry: entry, applied: .init(rate: 0, reason: .none), certain: true)
        XCTAssertTrue(LedgerTollGate.isCertain(sure, fixedFare: true, confirmedAmount: nil))
        let discounted = LedgerTollGate.Addition(entry: entry, applied: .init(rate: 0.5, reason: .commuteHalf), certain: true)
        XCTAssertFalse(LedgerTollGate.isCertain(discounted, fixedFare: true, confirmedAmount: nil), "민자 고정 요금은 할인 시간대면 확인")
    }

}

/// KDR1118A01: 도로공사로 모를 때만 카카오 길찾기. 좌표는 모두 가짜다.
@MainActor
final class LedgerTollKakaoTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_794_355_200)
    private func at(_ hour: Double) -> Date { base.addingTimeInterval(hour * 3_600) }
    private func points(_ count: Int, start: Double = 18) -> [LedgerTollKakao.Point] {
        (0..<count).map { .init(at: at(start + Double($0) / 60), latitude: 10 + Double($0) * 0.01, longitude: 20) }
    }
    private func drive(cells: Int = 20, points count: Int = 30, from: String = "회사", to: String = "집") -> LedgerTollRepeat.Drive {
        var drive = LedgerTollRepeat.Drive(from: from, to: to, start: at(18), end: at(18.5))
        drive.cells = Set((0..<cells).map { "1000_\($0)" })
        drive.points = LedgerTollKakao.sampled(points(count))
        return drive
    }

    func testSamplesStartEndAndFiveBetween() throws {
        let all = points(40)
        let picked = LedgerTollKakao.sampled(all.shuffled())
        XCTAssertEqual(picked.count, 7)
        XCTAssertEqual(picked.first, all.first)
        XCTAssertEqual(picked.last, all.last)
        XCTAssertEqual(LedgerTollKakao.sampled(Array(all.prefix(4))).count, 4, "적으면 그대로")
        let body = try XCTUnwrap(LedgerTollKakao.body(all))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual((object["waypoints"] as? [Any])?.count, 5, "경유지는 최대 5개")
        XCTAssertEqual(Set(object.keys), ["origin", "destination", "waypoints"], "점 말고는 보내지 않는다")
        XCTAssertNil(LedgerTollKakao.body(Array(all.prefix(1))))
    }

    func testOnlyUnhandledLongDrivesWithoutTollAreAsked() {
        let long = drive()
        let now = at(20)
        XCTAssertEqual(LedgerTollKakao.candidates(drives: [long], existing: [], handled: [], asked: [], now: now).count, 1)
        XCTAssertTrue(LedgerTollKakao.candidates(drives: [long], existing: [], handled: [long.key], asked: [], now: now).isEmpty, "다른 방식으로 넣었다")
        XCTAssertTrue(LedgerTollKakao.candidates(drives: [long], existing: [], handled: [], asked: [long.key], now: now).isEmpty, "이미 물었다")
        XCTAssertTrue(LedgerTollKakao.candidates(drives: [drive(cells: 3)], existing: [], handled: [], asked: [], now: now).isEmpty, "동네 길")
        XCTAssertTrue(LedgerTollKakao.candidates(drives: [drive(points: 1)], existing: [], handled: [], asked: [], now: now).isEmpty, "위치가 모자람")
        XCTAssertTrue(LedgerTollKakao.candidates(drives: [long], existing: [], handled: [], asked: [], now: at(18.55)).isEmpty, "도착 10분 전")
        var paid = LedgerEntry(occurredAt: at(18.4), amount: 3_000, title: "통행료")
        paid.category = .transport
        XCTAssertTrue(LedgerTollKakao.candidates(drives: [long], existing: [paid], handled: [], asked: [], now: now).isEmpty, "그 무렵 통행료가 있다")
    }

    func testEntryNamesHighwayAndIsAutoButNotLearned() throws {
        let route = try XCTUnwrap(LedgerTollKakao.decode(Data(#"{"found":true,"toll":6600,"distance":40000,"duration":2400,"roads":["가짜대로","가짜공항고속도로","가짜로"]}"#.utf8)))
        let entry = try XCTUnwrap(LedgerTollKakao.entry(drive: drive(), route: route, language: .korean))
        XCTAssertEqual(entry.title, "가짜공항고속도로 통행료")
        XCTAssertEqual(entry.amount, 6_600)
        XCTAssertEqual(entry.note, "카카오 길찾기로 자동 추가 · 회사 → 집 · 카카오 예상 통행료")
        XCTAssertTrue(LedgerTollRepeat.isToll(entry))
        XCTAssertTrue(LedgerTollRepeat.isAuto(entry), "할인 든 예상 금액이라 같은 길 규칙이 배우지 않는다")
        XCTAssertNil(LedgerTollKakao.entry(drive: drive(), route: .init(found: true, toll: 0, roads: []), language: .korean), "통행료 없는 길")
        XCTAssertNil(LedgerTollKakao.entry(drive: drive(), route: .init(found: false, toll: 0, roads: []), language: .korean))
        XCTAssertEqual(LedgerTollKakao.entry(drive: drive(), route: .init(found: true, toll: 900, roads: ["가짜로"]), language: .korean)?.title, "고속도로 통행료")
        XCTAssertNil(LedgerTollKakao.decode(Data(#"{"error":"unavailable"}"#.utf8)))

        // 확인해 남긴 카카오 통행료로 같은 길 규칙의 길 모양을 배우지 않는다(다른 길일 수 있다).
        let rules = ["회사→집": LedgerTollRepeat.Rule(amount: 900, currency: "KRW", title: "통행료 (퇴근)", learnedAt: at(0), base: 900)]
        var accepted = entry
        accepted.occurredAt = at(18.5)
        XCTAssertNil(LedgerTollRepeat.learn(drives: [drive()], entries: [accepted], into: rules)["회사→집"]?.route)
    }

    func testMergedFragmentsKeepSampledPoints() {
        var first = LedgerTollRepeat.Drive(from: "회사", to: "집", start: at(18), end: at(18.2))
        first.points = LedgerTollKakao.sampled(points(10))
        var second = LedgerTollRepeat.Drive(from: "회사", to: "집", start: at(18.25), end: at(18.5))
        second.points = LedgerTollKakao.sampled(points(10, start: 18.25))
        let merged = LedgerTollRepeat.merged([first, second])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].points.count, 7)
        XCTAssertEqual(merged[0].points.first?.at, at(18))
        XCTAssertEqual(merged[0].points.last, second.points.last)
    }
}
