import XCTest
@testable import TaptionPlan

/// 임시 경로·체류·층·수면·걸음 판정(ALG1102A01).
final class AlgorithmUpgradeTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func geo(_ meters: Double = 0, accuracy: Double = 10) -> GeoPoint {
        GeoPoint(latitude: 37.5 + meters / 111_320, longitude: 127, altitude: 10, horizontalAccuracy: accuracy, verticalAccuracy: 5)
    }

    private func fix(_ minutes: Double, meters: Double = 0, accuracy: Double = 10, motion: MotionKind = .unknown) -> SensorReading {
        var value = SensorReading(timestamp: start.addingTimeInterval(minutes * 60), point: geo(meters, accuracy: accuracy), motion: motion)
        value.gpsAvailable = true
        return value
    }

    // MARK: 임시 경로

    private func routeRequests(gapMinutes: Double, gapMeters: Double, after: MotionKind) -> [ExpectedRouteRequest] {
        let end = gapMinutes + 1
        let segment = TravelSegment(
            mode: .car, span: TimeSpan(start: start, end: start.addingTimeInterval(end * 60)),
            distanceMeters: gapMeters, confidence: .high, evidence: [], isConfirmed: false
        )
        return ExpectedRouteRequestEngine.requests(
            travel: [segment], places: [],
            readings: [fix(0, motion: .automotive), fix(0.5, meters: 200, motion: .automotive),
                       fix(gapMinutes + 0.5, meters: gapMeters, motion: after)],
            in: TimeSpan(start: start.addingTimeInterval(-3_600), end: start.addingTimeInterval(86_400)),
            through: start.addingTimeInterval(86_400),
            gpsLoggingInterval: 10
        )
    }

    /// 차를 탄 채 표본만 2분 비면 임시 경로를 만들지 않고, 3분이 넘게 비면 만든다.
    func testSparseVehicleGapIsNotATemporaryRoute() {
        XCTAssertTrue(routeRequests(gapMinutes: 2, gapMeters: 1_500, after: .automotive).isEmpty)
        XCTAssertFalse(routeRequests(gapMinutes: 10, gapMeters: 5_000, after: .automotive).isEmpty)
    }

    /// 내린 뒤의 틈은 드문 표본이 아니라 빠진 이동이다.
    func testGapEndingOnFootStaysMissing() {
        XCTAssertFalse(routeRequests(gapMinutes: 2, gapMeters: 1_500, after: .walking).isEmpty)
    }

    // MARK: 체류·장소

    /// 셀룰러 위치 한 점이 체류를 끊거나 중심을 끌지 못한다.
    func testCoarseFixDoesNotBreakStayOrPullCenter() throws {
        var readings = (0...20).map { fix(Double($0), meters: 5, accuracy: 10) }
        readings.insert(fix(10.5, meters: 3_000, accuracy: 2_000), at: 11)
        let stays = PlaceDetectionEngine().detectStays(readings: readings)
        XCTAssertEqual(stays.count, 1)
        let point = try XCTUnwrap(stays.first?.point)
        XCTAssertEqual((point.latitude - 37.5) * 111_320, 5, accuracy: 1)
    }

    /// 정밀한 표본이 부정확한 표본보다 중심을 더 끈다.
    func testCenterIsWeightedByAccuracy() throws {
        let readings = (0...20).map { minute in
            minute.isMultiple(of: 2) ? fix(Double(minute), meters: 0, accuracy: 5) : fix(Double(minute), meters: 40, accuracy: 50)
        }
        let point = try XCTUnwrap(PlaceDetectionEngine().detectStays(readings: readings).first?.point)
        XCTAssertLessThan((point.latitude - 37.5) * 111_320, 5)
    }

    /// 하루에 같은 자리를 두 번 들르면 키가 하나로 묶이고, 아는 이름의 키는 그대로다.
    func testSameSpotVisitsShareKeyAndKnownKeyIsFixed() {
        let first = (0...20).map { fix(Double($0), meters: 0) }
        let away = [fix(21, meters: 5_000)]
        let second = (30...50).map { fix(Double($0), meters: 22) }
        let stays = PlaceDetectionEngine().detectStays(readings: first + away + second)
        XCTAssertEqual(stays.count, 2)
        XCTAssertEqual(stays[0].placeKey, stays[1].placeKey)

        let known = String(format: "%.4f,%.4f", 37.5002, 127.0)
        let named = PlaceDetectionEngine().detectStays(readings: first + away + second, knownNames: [known: "회사"])
        XCTAssertTrue(named.allSatisfy { $0.placeKey == known && $0.displayName == "회사" })
    }

    /// 회사 반경 안의 식당은 반경 끝이어도 식당이고, 크기가 비슷한 장소는 거리·정확도로 가른다.
    func testPlaceScoreBalancesDistanceAccuracyAndSize() {
        var company = FrequentPlace(kind: .company, name: "회사", point: geo(0), floor: nil)
        company.radiusMeters = 200
        var restaurant = FrequentPlace(kind: .restaurant, name: "식당", point: geo(40), floor: nil)
        restaurant.radiusMeters = 30
        let engine = FrequentPlaceResolutionEngine()
        XCTAssertEqual(engine.nearestMatch(to: geo(40), candidates: [company, restaurant])?.kind, .restaurant)
        XCTAssertEqual(engine.nearestMatch(to: geo(0), candidates: [company, restaurant])?.kind, .company)
        XCTAssertEqual(engine.nearestMatch(to: geo(12, accuracy: 60), candidates: [company, restaurant])?.kind, .restaurant)

        var cafe = FrequentPlace(kind: .restaurant, name: "카페", point: geo(0), floor: nil)
        cafe.radiusMeters = 40
        var other = FrequentPlace(kind: .company, name: "사무실", point: geo(40), floor: nil)
        other.radiusMeters = 40
        XCTAssertEqual(engine.nearestMatch(to: geo(10), candidates: [cafe, other])?.name, "카페")
        XCTAssertEqual(engine.nearestMatch(to: geo(30), candidates: [cafe, other])?.name, "사무실")
    }

    // MARK: 층·고도

    private func altitude(_ minutes: Double, _ meters: Double, session: UUID) -> SensorReading {
        SensorReading(timestamp: start.addingTimeInterval(minutes * 60), relativeAltitudeMeters: meters, altimeterSessionID: session)
    }

    /// 세 시간에 걸친 3m 변화는 날씨다. 처음과 끝만 보면 한 층을 오른 것으로 보였다.
    func testSlowBarometerDriftIsNotAFloorChange() {
        let session = UUID()
        let readings = stride(from: 0.0, through: 180, by: 5).map { altitude($0, 3.2 * $0 / 180, session: session) }
        XCTAssertNil(FloorEstimator(minimumStableSampleCount: 3).estimate(readings: readings, placeKey: "office", baselineFloor: 5))
    }

    /// 밤새 조용한 휴대폰의 빠른 흐름(11-01 원본: 약 0.02m/s로 7.6m)도 층 이동이 아니다.
    func testQuietPhoneOvernightDriftIsNotAFloorChange() {
        let session = UUID()
        let readings = [altitude(0, 0, session: session), altitude(6, -7.6, session: session), altitude(10, -7.7, session: session),
                        altitude(14, -7.6, session: session), altitude(18, -7.6, session: session)]
        XCTAssertNil(FloorEstimator(minimumStableSampleCount: 3).estimate(readings: readings, placeKey: "home", baselineFloor: 20))
    }

    /// 걸음이 늘면서 오른 것은 느려도 이동이다.
    func testClimbWithStepsCounts() throws {
        let session = UUID()
        let readings = (0...4).map { index -> SensorReading in
            var value = altitude(Double(index) * 2, Double(index) * 3, session: session)
            value.stepCount = index * 50
            return value
        } + [altitude(9, 12, session: session), altitude(10, 12, session: session), altitude(11, 12, session: session)]
        let result = try XCTUnwrap(FloorEstimator(minimumStableSampleCount: 3).estimate(readings: readings, placeKey: "station", baselineFloor: 1))
        XCTAssertEqual(result.toFloor, 5)
    }

    /// 오른 뒤 흐른 기압은 층 수에 들어가지 않는다.
    func testRealClimbIsCountedDespiteLaterDrift() throws {
        let session = UUID()
        var readings = [altitude(0, 0, session: session), altitude(5, 0, session: session), altitude(6, 3.1, session: session), altitude(7, 6.1, session: session)]
        readings += stride(from: 10.0, through: 180, by: 10).map { altitude($0, 6.1 + 4 * ($0 - 10) / 170, session: session) }
        let result = try XCTUnwrap(FloorEstimator(minimumStableSampleCount: 3).estimate(readings: readings, placeKey: "office", baselineFloor: 5))
        XCTAssertEqual(result.toFloor, 7)
        XCTAssertEqual(result.relativeAltitudeMeters ?? 0, 6.1, accuracy: 0.2)
    }

    /// 다른 방문에서 잰 기압 기준은 날씨 오차가 끼어 비교하지 않는다. 기압 오차를 넣어도 장소가 뒤집히지 않는다.
    func testFloorHeightDropsMinAndMaxBeforeAveraging() throws {
        XCTAssertNil(PlaceHeightCapture.trimmedMean([1, 2]))
        XCTAssertEqual(try XCTUnwrap(PlaceHeightCapture.trimmedMean([100, 1, 2, 3, -50])), 2, accuracy: 0.0001)
        let values = (0..<18).map { _ in 100.5 } + [90, 130]
        XCTAssertEqual(try XCTUnwrap(PlaceHeightCapture.trimmedMean(values)), 100.5, accuracy: 0.0001)

        let center = GeoPoint(latitude: 37.5, longitude: 127, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 5)
        var place = FrequentPlace(kind: .company, name: "회사")
        place.setMapLocation(center)
        var here = SensorReading(timestamp: .now, point: center, motion: .stationary)
        here.gpsAvailable = true
        here.relativeAltitudeMeters = 5
        XCTAssertTrue(PlaceHeightCapture.isInside(place, reading: here))
        var far = here
        far.point?.latitude = 37.6
        XCTAssertFalse(PlaceHeightCapture.isInside(place, reading: far), "멀리서 고치면 그 지점의 높이가 아니다")
        let reference = try XCTUnwrap(PlaceHeightCapture.reference(from: here, pressures: [101, 101, 101.3], altitudes: [40, 42, 60]))
        XCTAssertEqual(try XCTUnwrap(reference.pressureKilopascals), 101, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(reference.point?.altitude), 42, accuracy: 0.0001)
        XCTAssertNil(reference.relativeAltitudeMeters)
        XCTAssertNil(PlaceHeightCapture.reference(from: here, pressures: [], altitudes: []))
    }

    func testHomeChoresNeedSeveralSeparateBouts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 19)))
        let stay = TimeSpan(start: start, end: start.addingTimeInterval(3600))
        func reading(_ second: Int, _ motion: MotionKind, screen: Bool = false) -> SensorReading {
            var value = SensorReading(timestamp: start.addingTimeInterval(Double(second)), point: nil, motion: motion)
            value.screenIsOn = screen
            return value
        }
        func bouts(_ count: Int, seconds: Int, screen: Bool = false) -> [SensorReading] {
            (0..<count).flatMap { index -> [SensorReading] in
                let base = index * (3400 / count)
                return stride(from: 0, through: seconds, by: 30).map { reading(base + $0, .walking, screen: screen) }
                    + [reading(base + seconds + 200, .stationary)]
            }
        }
        XCTAssertNotNil(HomeChorePattern.assess(bouts(5, seconds: 180), in: stay, calendar: calendar), "여러 번 나눠 움직였다")
        XCTAssertNil(HomeChorePattern.assess(bouts(1, seconds: 900), in: stay, calendar: calendar), "한 번의 긴 걷기")
        XCTAssertNil(HomeChorePattern.assess(bouts(5, seconds: 180, screen: true), in: stay, calendar: calendar), "화면을 보며 움직였다")
        XCTAssertNil(HomeChorePattern.assess(bouts(5, seconds: 30), in: stay, calendar: calendar), "움직인 시간이 짧다")
        // 높인 기준(HSW1114A01): 세 번만 움직였거나, 움직인 시간이 8분에 못 미치거나, 머문 시간이 15분이 안 되면 아니다.
        XCTAssertNil(HomeChorePattern.assess(bouts(3, seconds: 240), in: stay, calendar: calendar), "세 번뿐")
        XCTAssertNil(HomeChorePattern.assess(bouts(5, seconds: 90), in: stay, calendar: calendar), "모두 합쳐 7분 30초")
        XCTAssertNil(HomeChorePattern.assess(bouts(5, seconds: 180), in: TimeSpan(start: start, end: start.addingTimeInterval(600)), calendar: calendar), "머문 시간이 짧다")
        let night = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 2)))
        XCTAssertNil(HomeChorePattern.assess(bouts(5, seconds: 180), in: TimeSpan(start: night, end: night.addingTimeInterval(3600)), calendar: calendar), "심야")
    }

    func testPressureReferenceOnlyCountsInsideTheVisit() {
        func company(capturedAt: Date) -> FrequentPlace {
            var place = FrequentPlace(kind: .company, name: "회사", point: geo(0), floor: 8)
            place.radiusMeters = 200
            place.floorReferencePoints = [FloorCalibrationPoint(
                floor: 8, point: GeoPoint(latitude: 37.5, longitude: 127, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: -1),
                relativeAltitudeMeters: nil, pressureKilopascals: 101.3,
                altimeterSessionID: nil, capturedAt: capturedAt
            )]
            return place
        }
        var restaurant = FrequentPlace(kind: .restaurant, name: "식당", point: geo(0), floor: 1)
        restaurant.radiusMeters = 30
        var reading = SensorReading(timestamp: start, point: GeoPoint(latitude: 37.5, longitude: 127, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: -1), motion: .stationary)
        reading.pressureKilopascals = 100.9 // 다섯 시간 사이 날씨로 40hPa/100 ≈ 33m
        let stale = company(capturedAt: start.addingTimeInterval(-5 * 3_600))
        XCTAssertFalse(PlaceHeightMatch.isAtOtherHeight(stale, among: [stale, restaurant], readings: [reading]))
        let fresh = company(capturedAt: start.addingTimeInterval(-600))
        XCTAssertTrue(PlaceHeightMatch.isAtOtherHeight(fresh, among: [fresh, restaurant], readings: [reading]))
    }

    // MARK: 수면

    private func nightReading(_ minutes: Double, steps: Int?, charging: Bool = false) -> SensorReading {
        SensorReading(
            timestamp: start.addingTimeInterval(minutes * 60),
            motion: .stationary, motionConfidence: .high, stepCount: steps,
            powerState: charging ? .charging : .unplugged, screenBrightness: 0.1, screenIsOn: false
        )
    }

    /// 낮에 쌓인 걸음 수가 그대로 있어도 밤은 쪼개지지 않는다.
    func testAccumulatedStepsDoNotBreakSleep() {
        let readings = stride(from: 0.0, through: 480, by: 5).map { nightReading($0, steps: 8_000) }
        let span = TimeSpan(start: start, end: start.addingTimeInterval(481 * 60))
        let records = PhoneSleepWakeEngine.records(
            readings: readings, actuals: [], inside: span, watchAvailable: false, maximumSampleGap: 20 * 60, asOf: span.end
        )
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?.startedAt, start.addingTimeInterval(5 * 60))

        let charging = stride(from: 0.0, through: 480, by: 5).map { nightReading($0, steps: 8_000, charging: true) }
        XCTAssertEqual(ChargingInactivitySleepEngine.records(
            readings: charging, actuals: [], inside: span, watchAvailable: false, maximumSampleGap: 20 * 60, asOf: span.end
        ).count, 1)
    }

    /// 실제로 걸음이 늘고 이어지면 깬 것이다.
    func testRealStepIncreaseWakesUp() throws {
        var readings = stride(from: 0.0, through: 240, by: 5).map { nightReading($0, steps: 8_000) }
        readings += stride(from: 245.0, through: 300, by: 5).map { minute in
            var value = nightReading(minute, steps: 8_000 + Int(minute - 240) * 10)
            value.motion = .stationary
            return value
        }
        let span = TimeSpan(start: start, end: start.addingTimeInterval(301 * 60))
        let records = PhoneSleepWakeEngine.records(
            readings: readings, actuals: [], inside: span, watchAvailable: false, maximumSampleGap: 20 * 60, asOf: span.end
        )
        let end = try XCTUnwrap(records.first?.endedAt)
        XCTAssertLessThan(end, start.addingTimeInterval(250 * 60))
    }

    // MARK: 걸음·거리

    private func stepReading(_ minutes: Double, steps: Int, device: TrackingDevice, meters: Double = 0) -> SensorReading {
        var value = fix(minutes, meters: meters, motion: .walking)
        value.stepCount = steps
        value.sourceDevice = device
        return value
    }

    /// 아이폰과 워치 누적값이 번갈아 와도 가짜 증가가 없다.
    func testInterleavedDeviceCountersAreSeparated() {
        let readings = [
            stepReading(0, steps: 5_000, device: .iPhone), stepReading(1, steps: 300, device: .appleWatch),
            stepReading(2, steps: 5_100, device: .iPhone), stepReading(3, steps: 400, device: .appleWatch),
            stepReading(4, steps: 5_200, device: .iPhone), stepReading(5, steps: 480, device: .appleWatch),
        ]
        XCTAssertEqual(DeviceStepCounter.increases(in: readings), [.iPhone: 200, .appleWatch: 180])
        XCTAssertEqual(DeviceStepCounter.increase(in: readings), 200)
    }

    /// 깨끗한 야외 걷기로 재서 실내 걸음을 옮기고, 재지 못하면 기본 보폭이라고 적는다.
    func testBreakdownSeparatesGPSAndStepEstimates() throws {
        func walk(_ from: Double, minutes: Double, steps: Int, meters: Double, accuracy: Double) -> (TravelSegment, [SensorReading]) {
            let span = TimeSpan(start: start.addingTimeInterval(from * 60), end: start.addingTimeInterval((from + minutes) * 60))
            let segment = TravelSegment(mode: .walking, span: span, distanceMeters: meters, confidence: .high, evidence: [], isConfirmed: false)
            let readings = (0...4).map { index -> SensorReading in
                var value = fix(from + minutes * Double(index) / 4, meters: meters * Double(index) / 4, accuracy: accuracy, motion: .walking)
                value.stepCount = steps * index / 4
                value.sourceDevice = .iPhone
                return value
            }
            return (segment, readings)
        }
        let outside = walk(0, minutes: 10, steps: 1_000, meters: 750, accuracy: 8)
        let outside2 = walk(20, minutes: 5, steps: 500, meters: 375, accuracy: 8)
        let inside = walk(40, minutes: 5, steps: 400, meters: 5, accuracy: 65)
        let travel = [outside.0, outside2.0, inside.0]
        let breakdown = WalkingDistanceBreakdown.make(travel: travel, readings: outside.1 + outside2.1 + inside.1)
        XCTAssertTrue(breakdown.isStrideCalibrated)
        XCTAssertEqual(breakdown.stride, 0.75, accuracy: 0.01)
        XCTAssertEqual(breakdown.parts[inside.0.id]?.gpsMeters, 0)
        XCTAssertEqual(breakdown.parts[inside.0.id]?.stepEstimatedMeters ?? 0, 300, accuracy: 5)
        XCTAssertEqual(breakdown.parts[outside.0.id]?.stepEstimatedMeters, 0)
        let notes = breakdown.annotating(travel)
        XCTAssertEqual(notes[0].distanceMeters, 750, "저장 거리는 바꾸지 않는다")
        XCTAssertTrue(notes[2].evidence.contains { $0.hasPrefix("걸음 추정") && $0.contains("재어 둔 보폭") })

        let uncalibrated = WalkingDistanceBreakdown.make(travel: [inside.0], readings: inside.1)
        XCTAssertFalse(uncalibrated.isStrideCalibrated)
        XCTAssertTrue(uncalibrated.annotating([inside.0])[0].evidence.contains { $0.contains("기본 보폭") })
    }

    /// 회사에서 일정이 있는 시간만 회의가 되고 나머지는 근무로 남는다(HWK1103A01).
    func testCompanyStaySplitsIntoMeetingAtCalendarEvent() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 9))!
        let hour: TimeInterval = 3_600
        let span = TimeSpan(start: start, end: start.addingTimeInterval(9 * hour))
        func event(_ title: String, _ from: TimeInterval, _ to: TimeInterval) -> CalendarRecord {
            CalendarRecord(id: title, calendarID: "c", title: title, span: TimeSpan(start: start.addingTimeInterval(from * hour), end: start.addingTimeInterval(to * hour)), isAllDay: false, calendarTitle: "업무")
        }
        let stay = PlaceStay(placeKey: "office", displayName: "회사", span: span, confidence: .high)
        let records = StationaryContextActualEngine.records(
            stays: [stay], placeKinds: ["office": .company],
            calendarEvents: [event("주간 공유", 1, 2), event("점심 식사", 3, 4)],
            inside: span, calendar: calendar, now: span.end
        )
        XCTAssertEqual(records.map(\.behavior), ["work", "meeting", "work"])
        XCTAssertEqual(records.map(\.categoryID), ["work", "work", "work"])
        XCTAssertEqual(records[1].startedAt, start.addingTimeInterval(hour))
        XCTAssertEqual(records[1].endedAt, start.addingTimeInterval(2 * hour))
    }

    // MARK: 일정 제목 분류 (CAL1103A01)

    private func event(_ title: String, _ from: TimeInterval, _ to: TimeInterval, calendarID: String = "c") -> CalendarRecord {
        CalendarRecord(id: "\(calendarID)-\(title)", calendarID: calendarID, title: title, span: TimeSpan(start: start.addingTimeInterval(from * 3_600), end: start.addingTimeInterval(to * 3_600)), isAllDay: false, calendarTitle: "", calendarColorHex: nil, sourceTitle: nil)
    }

    private func titledRecords(
        _ events: [CalendarRecord],
        place: FrequentPlaceKind?,
        stored: [String: CalendarTitleDetail] = [:]
    ) -> [ActualRecord] {
        let span = TimeSpan(start: start, end: start.addingTimeInterval(6 * 3_600))
        let stay = PlaceStay(placeKey: "place", displayName: "어딘가", span: span, confidence: .high)
        return StationaryContextActualEngine.records(
            stays: [stay], placeKinds: place.map { ["place": $0] } ?? [:],
            calendarEvents: events, calendarTitleDetails: stored,
            inside: span, now: span.end
        )
    }

    func testSubwayEndsWhenWalkingStartsAfterTheLastVehicleSample() throws {
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func sample(_ minute: Double, _ motion: MotionKind) -> SensorReading {
            SensorReading(
                timestamp: start.addingTimeInterval(minute * 60),
                point: GeoPoint(latitude: 37.5, longitude: 126.8, altitude: 10, horizontalAccuracy: 2_000, verticalAccuracy: 5),
                motion: motion
            )
        }
        let span = TimeSpan(start: start, end: start.addingTimeInterval(44 * 60))
        var ride = TravelSegment(mode: .subway, span: span, distanceMeters: 1_000, confidence: .high, evidence: [], isConfirmed: false)
        let place = UUID()
        ride.toPlaceID = place
        // 12분에 3분 환승, 34분에 마지막 차량, 35분부터 걷기.
        let readings = [sample(1, .automotive), sample(12, .walking), sample(15, .walking), sample(16, .automotive), sample(34, .automotive), sample(35, .walking), sample(40, .walking)]
        let result = SubwayAlighting.applying([ride], readings: readings, corrections: [])
        XCTAssertEqual(result.map(\.mode), [.subway, .walking])
        XCTAssertEqual(result[0].span.end, start.addingTimeInterval(35 * 60), "걷기를 시작한 시각이 하차다")
        XCTAssertEqual(result[1].span.end, span.end)
        XCTAssertEqual(result[1].toPlaceID, place)
        XCTAssertEqual(SubwayAlighting.applying(result, readings: readings, corrections: []).map(\.span), result.map(\.span), "다시 돌려도 같다")

        let short = [sample(34, .automotive), sample(35, .walking), sample(37, .walking)]
        XCTAssertEqual(SubwayAlighting.applying([ride], readings: short, corrections: []).count, 1, "3분이 안 되면 자르지 않는다")
        ride.isConfirmed = true
        XCTAssertEqual(SubwayAlighting.applying([ride], readings: readings, corrections: []).count, 1, "사용자가 정한 구간은 그대로다")
    }

    func testStickmanFacingIgnoresBriefHeadingNoise() {
        var pending: (facesLeft: Bool, since: TimeInterval)?
        XCTAssertFalse(MapHomeStickmanFacing.settle(wanted: true, current: false, pending: &pending, now: 10))
        XCTAssertFalse(MapHomeStickmanFacing.settle(wanted: true, current: false, pending: &pending, now: 10.2))
        XCTAssertFalse(MapHomeStickmanFacing.settle(wanted: false, current: false, pending: &pending, now: 10.25))
        XCTAssertFalse(MapHomeStickmanFacing.settle(wanted: true, current: false, pending: &pending, now: 10.3))
        XCTAssertTrue(MapHomeStickmanFacing.settle(wanted: true, current: false, pending: &pending, now: 10.65))
        // 지하철·기차는 기다리지 않고 바로 돈다(DIR1106A01).
        var railPending: (facesLeft: Bool, since: TimeInterval)?
        XCTAssertTrue(MapHomeStickmanFacing.settle(wanted: true, current: false, pending: &railPending, now: 10,
                                                   hold: MapHomeStickmanFacing.turnHold(for: .subway)))
        XCTAssertEqual(MapHomeStickmanFacing.turnHold(for: .train), 0)
        XCTAssertGreaterThan(MapHomeStickmanFacing.turnHold(for: .car), 0)
    }

    /// GPS 방향은 붙은 두 표본이 아니라 앞뒤 15초 창의 이동으로 구한다. 멈춰 있으면 nil(하루 끝 방향을 쓰지 않는다).
    func testReadingHeadingUsesWindowAndIgnoresJitter() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        func reading(_ second: Double, east meters: Double, north jitter: Double = 0) -> SensorReading {
            SensorReading(timestamp: base.addingTimeInterval(second), point: GeoPoint(
                latitude: 37.5 + jitter / 111_000, longitude: 127 + meters / 88_200,
                altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10))
        }
        // 동쪽으로 1.5m/s, 표본마다 위아래 4m 잡음, 중간에 뒤로 3m 튐.
        var moving = (0..<20).map { reading(Double($0), east: Double($0) * 1.5, north: $0 % 2 == 0 ? 4 : -4) }
        moving[10] = reading(10, east: 12)
        XCTAssertEqual(MapHomeApplePlaybackMath.heading(at: base.addingTimeInterval(10), readings: moving), 90)
        // 제자리 잡음만 있으면 방향이 없다. 하루 마지막 두 표본(서쪽 이동)의 방향을 빌려 쓰지 않는다.
        let still = (0..<20).map { reading(Double($0), east: $0 % 2 == 0 ? 1 : -1) }
            + [reading(600, east: 0), reading(610, east: -200)]
        XCTAssertNil(MapHomeApplePlaybackMath.heading(at: base.addingTimeInterval(10), readings: still))
    }

    func testCalendarTitleVerdictOrder() {
        let key = CalendarTitleClassification.key(" 팀 회의 ")
        XCTAssertEqual(key, "팀 회의")
        XCTAssertEqual(CalendarTitleClassification.ruleDetailID(for: "팀 회의"), "work.meeting")
        XCTAssertEqual(CalendarTitleClassification.ruleDetailID(for: "Team lunch"), "eating.meal")
        XCTAssertNil(CalendarTitleClassification.ruleDetailID(for: "Concerto practice"), "영어는 단어 전체가 같아야 한다")
        XCTAssertEqual(CalendarTitleClassification.ruleDetailID(for: "Classic concert"), "activity.performanceMovie")
        XCTAssertEqual(CalendarTitleClassification.verdict(for: "팀 회의", stored: [:]), .init(detailID: "work.meeting", origin: .rule))
        XCTAssertEqual(
            CalendarTitleClassification.verdict(for: "팀 회의", stored: [key: .init(detailID: "study.class")]),
            .init(detailID: "study.class", origin: .user)
        )
        XCTAssertEqual(
            CalendarTitleClassification.verdict(for: "팀 회의", stored: [key: .init(detailID: nil)]),
            .init(detailID: nil, origin: .user)
        )
    }

    /// ICN1119A06: 공연·영화 제목은 「활동 - 공연/영화 관람」으로 자동 분류된다(가짜 이름 사용).
    func testPerformanceAndMovieTitlesAreClassified() throws {
        let title = "홍길동 내한공연 (가짜아트센터 서울)"
        XCTAssertEqual(CalendarTitleClassification.ruleDetailID(for: title), "activity.performanceMovie")
        let resolved = try XCTUnwrap(CalendarTitleClassification.detail(for: title, stored: [:], at: nil))
        XCTAssertEqual(resolved.categoryID, "activity")
        XCTAssertEqual(resolved.detail.id, "activity.performanceMovie")
        XCTAssertEqual(resolved.detail.title, "공연/영화 관람")
        XCTAssertEqual(resolved.detail.behavior, "performanceMovie")
        XCTAssertEqual(resolved.detail.systemImage, "ticket.fill")
        XCTAssertNil(CalendarTitleClassification.detail(for: title, stored: [:], at: .home), "집에 있으면 실제로 가지 않은 공연이다")
        XCTAssertTrue(CalendarTitleClassification.selectableDetailIDs.contains("activity.performanceMovie"))
        for text in ["뮤지컬 가짜극장", "CGV 영화", "예술의전당 클래식", "가짜 오페라 시사회", "Jazz concert", "Movie night", "Piano recital", "메가박스 가짜점"] {
            XCTAssertEqual(CalendarTitleClassification.ruleDetailID(for: text), "activity.performanceMovie", text)
        }
        XCTAssertEqual(CalendarTitleClassification.ruleDetailID(for: "팀 회의 공연 준비"), "work.meeting", "앞선 규칙이 먼저")
    }

    func testSelectableDetailsAreRealTwoLevelDetails() {
        let ids = CalendarTitleClassification.selectableDetailIDs
        XCTAssertTrue(ids.contains("work.meeting"))
        XCTAssertTrue(ids.contains("health.hospital"))
        XCTAssertFalse(ids.contains { $0.hasPrefix("movement.") || $0.hasPrefix("unconfirmed.") || ["sleep.core", "sleep.deep", "sleep.rem"].contains($0) })
        XCTAssertFalse(ids.contains("work.route"))
        XCTAssertTrue(ids.contains("work.rest"), "휴식 자세도 일정에서 고를 수 있다")
        XCTAssertTrue(ids.contains("health.recovery"))
        XCTAssertFalse(ids.contains("exercise.workout"), "운동은 건강 앱 기록으로만 정한다")
        for rule in ["팀 회의", "치과 진료", "미용실", "학원", "수업", "점심", "장보기", "빨래", "요리", "청소", "명상", "독서", "데이트", "가족", "친구", "통화", "내한공연"] {
            XCTAssertTrue(ids.contains(CalendarTitleClassification.ruleDetailID(for: rule) ?? ""), rule)
        }
    }

    func testCalendarTitleBecomesDetailOnlyDuringEvent() {
        let records = titledRecords([event("치과 진료", 1, 3)], place: nil)
        XCTAssertEqual(records.map(\.behavior).filter { $0 == "hospital" }.count, 1)
        let hospital = records.first { $0.behavior == "hospital" }
        XCTAssertEqual(hospital?.categoryID, "health")
        XCTAssertEqual(hospital?.title, "병원")
        XCTAssertEqual(hospital?.startedAt, start.addingTimeInterval(3_600))
        XCTAssertEqual(hospital?.endedAt, start.addingTimeInterval(3 * 3_600))
        XCTAssertTrue(hospital?.evidence.contains { $0.contains("치과 진료") && $0.contains("단어 규칙") } == true)
        XCTAssertNotNil(hospital.map(CalendarTitleClassification.isCalendarDerived))
    }

    func testAutomaticTitleVerdictRespectsThePlace() {
        XCTAssertFalse(titledRecords([event("병원 예약", 1, 3)], place: .home).contains { $0.behavior == "hospital" }, "집에 있었으면 가지 않은 것이다")
        let company = titledRecords([event("데이트", 1, 3)], place: .company)
        XCTAssertTrue(company.contains { $0.behavior == "meeting" }, "회사에서 일정이 있으면 회의다")
        XCTAssertFalse(company.contains { $0.behavior == "dating" })
    }

    func testUserTitleChoiceWins() {
        let title = "주간 공유"
        let chosen = titledRecords([event(title, 1, 3)], place: .company, stored: [title: .init(detailID: "study.academy")])
        XCTAssertTrue(chosen.contains { $0.behavior == "academy" && $0.categoryID == "study" })
        let ignored = titledRecords([event(title, 1, 3)], place: .company, stored: [title: .init(detailID: nil)])
        XCTAssertEqual(ignored.map(\.behavior), ["work"], "분류 안 함이면 회의로 보지 않는다")
    }

    func testGoogleEventsSurviveDeviceCalendarRefreshAndAreNotDoubled() {
        let google = event("팀 회의", 1, 2, calendarID: CalendarRecord.googleAccountCalendarID)
        let span = TimeSpan(start: start, end: start.addingTimeInterval(24 * 3_600))
        let stored = CalendarSyncPolicy.mergingGoogleEvents(existing: [], fresh: [google], in: span)
        XCTAssertEqual(stored, [google])
        XCTAssertEqual(CalendarSyncPolicy.mergingEvents(existing: stored, fresh: [], in: span, liveCalendarIDs: ["c"]), [google])
        XCTAssertEqual(CalendarSyncPolicy.mergingGoogleEvents(existing: stored, fresh: [], in: span), [], "구글에서 지운 일정은 사라진다")
        let device = event("팀 회의", 1, 2)
        XCTAssertEqual(CalendarSyncPolicy.mergingEvents(existing: stored, fresh: [device], in: span, liveCalendarIDs: ["c"]), [device])
        XCTAssertEqual(CalendarSyncPolicy.mergingGoogleEvents(existing: [device], fresh: [google], in: span), [device])
    }

    func testLockedRecordFollowsCalendarUnlessUserOwned() {
        let span = TimeSpan(start: start, end: start.addingTimeInterval(3_600))
        func record(_ title: String, _ behavior: String, evidence: [String]) -> ActualRecord {
            ActualRecord(id: UUID(), planID: nil, routineID: nil, title: title, categoryID: "work", startedAt: span.start, endedAt: span.end, source: .location, confidence: .high, createdAt: span.start, behavior: behavior, evidence: evidence, modelVersion: "t")
        }
        var locked = record("근무", "work", evidence: ["자주가는 곳: 회사"])
        locked.isClassificationLocked = true
        let meeting = record("회의", "meeting", evidence: ["캘린더 일정 '주간 공유'"])
        let adopted = ActivityClassificationLockEngine.mergingLockedClassifications(existing: [locked], fresh: [meeting], inside: span)
        XCTAssertEqual(adopted.map(\.behavior), ["meeting"])
        var lockedMeeting = meeting
        lockedMeeting.isClassificationLocked = true
        let removed = ActivityClassificationLockEngine.mergingLockedClassifications(existing: [lockedMeeting], fresh: [record("근무", "work", evidence: [])], inside: span)
        XCTAssertEqual(removed.map(\.behavior), ["work"], "일정을 지우면 회의도 사라진다")
        var corrected = lockedMeeting
        corrected.manuallyCorrected = true
        let kept = ActivityClassificationLockEngine.mergingLockedClassifications(existing: [corrected], fresh: [record("근무", "work", evidence: [])], inside: span)
        XCTAssertEqual(kept.map(\.behavior), ["meeting"], "사용자가 고친 기록은 그대로다")
    }

    func testCalendarTitleDetailsDecodeFromOldSettingsAndStayOffCloud() throws {
        var settings = AppFeatureSettings.defaults
        XCTAssertEqual(settings.calendarTitleDetails, [:])
        settings.calendarTitleDetails["팀 회의"] = .init(detailID: "work.meeting")
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(AppFeatureSettings.self, from: data).calendarTitleDetails, settings.calendarTitleDetails)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "calendarTitleDetails")
        let decoded = try JSONDecoder().decode(AppFeatureSettings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(decoded.calendarTitleDetails, [:], "옛 설정도 읽는다")
    }
}

extension AlgorithmUpgradeTests {
    /// GOO1106A01: 일정 제목이 든 근거는 내보내기·iCloud 동기화 전에 모두 빠진다.
    func testCalendarTitleEvidenceIsRemovedFromEveryPrefix() {
        let kept = ["iPhone Core Motion", "참석자 3명"]
        let evidence = kept + ["일정 제목 '팀 회의' · 단어 규칙", "식사 일정 '점심'", "캘린더 일정 '1:1'", "일정 '주간 보고'"]
        XCTAssertEqual(CalendarTitleClassification.withoutCalendarTitleEvidence(evidence), kept)
    }
}

/// 머문 곳 겹침 색인이 예전의 「배열에서 처음 맞는 것」과 같은 답을 내는지(PRF1209A01).
final class PlaceStayOverlapIndexTests: XCTestCase {
    func testIndexMatchesLinearFirstMatchOnRandomStays() {
        var seed: UInt64 = 0x1209_A01
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        let base = Date(timeIntervalSince1970: 1_780_000_000)
        func span() -> TimeSpan {
            let start = base.addingTimeInterval(Double(next(40_000)) * 60)
            // 길이가 0인 것, 며칠짜리도 섞는다.
            let minutes = [0, 1, 5, 30, 90, 600, 4_000][next(7)] * (1 + next(3))
            return TimeSpan(start: start, end: start.addingTimeInterval(Double(minutes) * 60))
        }
        let places: [PlaceStay] = (0..<1_500).map { index in
            PlaceStay(
                placeKey: "p\(index)", displayName: "p\(index)", span: span(), confidence: .high,
                point: next(5) == 0 ? nil : GeoPoint(
                    latitude: Double(index), longitude: 0, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10
                )
            )
        }
        let index = PlaceStayOverlapIndex(places)
        for _ in 0..<2_000 {
            let query = span()
            let expected = places.first(where: { $0.point != nil && $0.span.overlapsMostly(query) })?.point
            XCTAssertEqual(index.firstPoint(mostlyOverlapping: query), expected)
        }
        XCTAssertNil(PlaceStayOverlapIndex([]).firstPoint(mostlyOverlapping: span()))
    }
}

/// 지하철 그림의 띠는 타고 있는 노선 색으로 칠한다(SUB1209A01).
@MainActor
final class SubwayLineColorTests: XCTestCase {
    func testLineNamesMapToTheirColorsWithOrWithoutSuffix() {
        XCTAssertEqual(SubwayLineColor.hex(for: "2호선"), 0x00A84D)
        XCTAssertEqual(SubwayLineColor.hex(for: "공항철도"), 0x0090D2)
        XCTAssertEqual(SubwayLineColor.hex(for: "경의중앙선"), SubwayLineColor.hex(for: "경의중앙"))
        XCTAssertEqual(SubwayLineColor.hex(for: "신림선"), 0x6789CA)
        XCTAssertNil(SubwayLineColor.hex(for: "?"))
    }

    func testTransferRideUsesTheLineOfTheNearestStop() {
        let start = Date(timeIntervalSince1970: 1_792_300_000)
        let route = SubwayRoutePath(
            stops: [
                SubwayRouteStop(lineName: "2호선", order: 1, stationName: "가", latitude: 37.50, longitude: 126.90),
                SubwayRouteStop(lineName: "2호선", order: 2, stationName: "나", latitude: 37.52, longitude: 126.88),
                SubwayRouteStop(lineName: "공항철도", order: 3, stationName: "다", latitude: 37.56, longitude: 126.80),
            ],
            lineNames: ["2호선", "공항철도"], transferStationNames: ["나"]
        )
        let ride = TravelSegment(mode: .subway, span: TimeSpan(start: start, end: start.addingTimeInterval(1_800)),
                                 distanceMeters: 12_000, confidence: .high, evidence: [], subwayRoute: route)
        let at = start.addingTimeInterval(600)
        XCTAssertEqual(MapHomeRideLabel.stripeHex(at: at, travel: [ride], latitude: 37.501, longitude: 126.899, label: "2호선→공항철도"), 0x00A84D)
        XCTAssertEqual(MapHomeRideLabel.stripeHex(at: at, travel: [ride], latitude: 37.555, longitude: 126.81, label: "2호선→공항철도"), 0x0090D2)
        // 역 좌표가 없으면 이름표의 첫 노선.
        let bare = TravelSegment(mode: .subway, span: ride.span, distanceMeters: 1_000, confidence: .high, evidence: [])
        XCTAssertEqual(MapHomeRideLabel.stripeHex(at: at, travel: [bare], latitude: 37.5, longitude: 126.9, label: "공항철도→2호선"), 0x0090D2)
        XCTAssertNil(MapHomeRideLabel.stripeHex(at: at.addingTimeInterval(7_200), travel: [ride], latitude: 37.5, longitude: 126.9, label: nil))
        XCTAssertEqual(MapHomeRideLabel.overhang(nil), 0)
        XCTAssertGreaterThan(MapHomeRideLabel.overhang("2호선→공항철도"), 10)
    }
}
