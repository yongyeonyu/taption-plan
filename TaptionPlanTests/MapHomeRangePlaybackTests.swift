import CoreLocation
import XCTest
@testable import TaptionPlan

/// PLR1104A01: 여러 날 구간을 고른 영상 길이에 맞춘다.
final class MapHomeRangePlaybackTests: XCTestCase {
    private typealias Plan = MapHomeRangeTripPlan

    private let start = Date(timeIntervalSince1970: 1_750_000_000)
    private var span: TimeSpan { TimeSpan(start: start, end: start.addingTimeInterval(4 * 86_400)) }

    private func sample(_ minutes: Double, _ latitude: Double, _ longitude: Double) -> Plan.Sample {
        Plan.Sample(time: start.timeIntervalSinceReferenceDate + minutes * 60, latitude: latitude, longitude: longitude)
    }

    /// 머물고, 조금 걸어 옮기고, 또 머문다.
    private func localTrip() -> [Plan.Sample] {
        var samples = stride(from: 0.0, through: 60, by: 5).map { sample($0, 13.75, 100.50) }
        samples += (1...20).map { sample(60 + Double($0), 13.75 + Double($0) * 0.001, 100.50) }
        samples += stride(from: 85.0, through: 200, by: 5).map { sample($0, 13.77, 100.50) }
        return samples
    }

    /// 서울에 머물다 비행(표본 없음)으로 방콕에 도착해 머문다.
    private func flightTrip() -> [Plan.Sample] {
        var samples = stride(from: 0.0, through: 60, by: 5).map { sample($0, 37.46, 126.44) }
        samples += stride(from: 400.0, through: 500, by: 5).map { sample($0, 13.69, 100.75) }
        return samples
    }

    func testLegacyDurationIsCappedIncludingOverview() throws {
        let short = try XCTUnwrap(Plan.make(samples: localTrip(), span: span, durationSeconds: 30))
        let long = try XCTUnwrap(Plan.make(samples: localTrip(), span: span, durationSeconds: 60))
        XCTAssertEqual(short.frames(fps: 60).count, 1_800)
        XCTAssertEqual(long.frames(fps: 60).count, 1_800)
    }

    func testItemsFillBodyWithoutGapsAndTimeIncreases() throws {
        let plan = try XCTUnwrap(Plan.make(samples: localTrip(), span: span, durationSeconds: 60))
        XCTAssertEqual(plan.items.first?.startSecond ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(plan.items.last?.endSecond ?? -1, plan.bodySeconds, accuracy: 0.001)
        for (first, second) in zip(plan.items, plan.items.dropFirst()) {
            XCTAssertEqual(first.endSecond, second.startSecond, accuracy: 0.001)
        }
        var previous = -Double.infinity
        for second in stride(from: 0.0, to: plan.bodySeconds, by: 0.25) {
            let position = try XCTUnwrap(plan.position(atSecond: second))
            XCTAssertGreaterThanOrEqual(position.time, previous)
            previous = position.time
        }
    }

    func testMovementReceivesEntireBody() throws {
        let plan = try XCTUnwrap(Plan.make(samples: localTrip(), span: span, durationSeconds: 60))
        XCTAssertEqual(plan.items.map(\.kind), [.move])
        XCTAssertEqual(plan.items.first?.endSecond, 28)
    }

    func testFlightFollowsGreatCircleAndIsCapped() throws {
        var samples = flightTrip()
        // 도착 뒤 긴 이동이 더 있어야 비행 상한이 적용된다.
        samples += (1...40).map { sample(500 + Double($0), 13.69 + Double($0) * 0.002, 100.75) }
        samples += stride(from: 545.0, through: 600, by: 5).map { sample($0, 13.77, 100.75) }
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: 60))
        let flight = try XCTUnwrap(plan.items.first { $0.kind == .flight })
        XCTAssertLessThanOrEqual(flight.endSecond - flight.startSecond, Plan.Tuning.flightSecondsLimit + 0.001)
        let middle = flight.points[flight.points.count / 2]
        // 대권 경로의 가운데는 위경도 직선의 가운데와 다르다.
        XCTAssertGreaterThan(abs(middle.latitude - (37.46 + 13.69) / 2), 0.3)
        // 전체 경로를 담으려면 예전 상한(약 336km)보다 훨씬 멀어야 한다.
        XCTAssertGreaterThan(plan.overviewDistance, 3_000_000)
    }

    /// 센서가 걷기라도 헬스킷이 같은 시각 걷기로 인식하지 않았으면 걷기로 쓰지 않는다(대표 결정 2026-11-22).
    func testSensorWalkingNeedsHealthKitWalking() {
        let time = start.addingTimeInterval(600)
        let reading = SensorReading(
            timestamp: time,
            point: GeoPoint(latitude: 13.75, longitude: 100.50, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 3),
            motion: .walking, motionConfidence: .high
        )
        XCTAssertNil(Plan.samples(from: [reading]).first?.mode)
        let confirmed = TimeSpan(start: time.addingTimeInterval(-120), end: time.addingTimeInterval(120))
        XCTAssertEqual(Plan.samples(from: [reading], healthWalkingSpans: [confirmed]).first?.mode, .walking)
        let elsewhere = TimeSpan(start: time.addingTimeInterval(3_600), end: time.addingTimeInterval(3_900))
        XCTAssertNil(Plan.samples(from: [reading], healthWalkingSpans: [elsewhere]).first?.mode)
    }

    /// 자동차 판정은 헬스킷 기록과 상관없이 그대로 쓴다.
    func testSensorCarIsNotChangedByHealthKit() {
        let reading = SensorReading(
            timestamp: start.addingTimeInterval(600),
            point: GeoPoint(latitude: 13.75, longitude: 100.50, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 3),
            motion: .automotive, motionConfidence: .high
        )
        XCTAssertEqual(Plan.samples(from: [reading]).first?.mode, .car)
    }

    /// 걷는 빠르기의 걸음 기록과 걷기 운동만 걷기 구간이다.
    func testHealthWalkingSpansKeepOnlyWalkingEvidence() {
        let walk = TimeSpan(start: start, end: start.addingTimeInterval(120))
        let steps = AppleMovementEvidence(
            span: walk, source: .iPhone, kind: .steps, stepCount: 200, sourceName: "HealthKit"
        )
        // 10분 묶음에 30걸음(주차장까지 걷고 운전): 그 10분 전체를 걷기로 보지 않는다.
        let sparseSteps = AppleMovementEvidence(
            span: TimeSpan(start: start, end: start.addingTimeInterval(600)), source: .iPhone, kind: .steps, stepCount: 30, sourceName: "HealthKit"
        )
        let emptySteps = AppleMovementEvidence(
            span: span, source: .iPhone, kind: .steps, stepCount: 0, sourceName: "HealthKit"
        )
        let walkingWorkout = AppleMovementEvidence(
            span: span, source: .appleWatch, kind: .workout, workoutMode: .walking, sourceName: "HealthKit"
        )
        let carWorkout = AppleMovementEvidence(
            span: span, source: .appleWatch, kind: .workout, workoutMode: .car, sourceName: "HealthKit"
        )
        XCTAssertEqual(Plan.healthWalkingSpans(from: [steps, sparseSteps, emptySteps, walkingWorkout, carWorkout]), [walk, span])
    }

    func testIsolatedJumpIsRemoved() {
        let samples = [
            sample(0, 13.75, 100.50), sample(1, 13.7501, 100.50),
            sample(2, 35.0, 139.0),
            sample(3, 13.7502, 100.50), sample(4, 13.7503, 100.50),
        ]
        XCTAssertEqual(Plan.removingIsolatedJumps(samples).count, 4)
    }

    func testRoutePointsStayUnderLimit() throws {
        let samples: [Plan.Sample] = (0..<20_000).map { index in
            let step = Double(index)
            let zigzag: Double = index % 2 == 0 ? 0.003 : 0
            return sample(step * 0.2, 13.0 + step * 0.0002 + zigzag, 100.0 + step * 0.0002)
        }
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: 60))
        XCTAssertLessThanOrEqual(plan.route.count, Plan.Tuning.maximumRoutePoints + Plan.Tuning.flightSegments)
    }

    /// 한 달을 1분 간격으로 받아도 계획은 바로 만들어져야 한다.
    func testMonthOfSamplesBuildsQuickly() throws {
        let samples: [Plan.Sample] = (0..<44_640).map { index in
            let step = Double(index)
            let zigzag: Double = index % 2 == 0 ? 0.003 : 0
            return sample(step, 13.0 + step * 0.0001 + zigzag, 100.0 + step * 0.0001)
        }
        let started = Date()
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: 90))
        XCTAssertEqual(plan.frames(fps: 60).count, 1_800)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20)
    }

    func testRoutePointTimesIncreaseAndMatchPositions() throws {
        let plan = try XCTUnwrap(Plan.make(samples: localTrip(), span: span, durationSeconds: 60))
        for (first, second) in zip(plan.route, plan.route.dropFirst()) {
            XCTAssertLessThanOrEqual(first.second, second.second)
        }
    }

    func testFramesAreDeterministicAndEndOnOverview() throws {
        let plan = try XCTUnwrap(Plan.make(samples: flightTrip(), span: span, durationSeconds: 30))
        let first = plan.frames(fps: 60), second = plan.frames(fps: 60)
        for (lhs, rhs) in zip(first, second) {
            XCTAssertEqual(lhs.cameraDistance, rhs.cameraDistance)
            XCTAssertEqual(lhs.coordinate?.latitude, rhs.coordinate?.latitude)
        }
        let last = try XCTUnwrap(first.last)
        XCTAssertEqual(last.cameraDistance, plan.overviewDistance, accuracy: plan.overviewDistance * 0.001)
        XCTAssertEqual(try XCTUnwrap(last.coordinate?.latitude), plan.overviewCenter.latitude, accuracy: 0.001)
    }

    func testDateLineFlightDoesNotSpanTheWorld() throws {
        var samples = stride(from: 0.0, through: 60, by: 5).map { sample($0, 21.3, -157.9) }
        samples += stride(from: 500.0, through: 600, by: 5).map { sample($0, 35.5, 139.8) }
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: 30))
        // 호놀룰루-도쿄는 태평양을 건넌다. 중심 경도가 태평양 쪽이어야 한다.
        XCTAssertGreaterThan(abs(plan.overviewCenter.longitude), 150)
    }

    func testHiddenPlaceLeavesNoTrace() throws {
        let home = Plan.Point(latitude: 13.75, longitude: 100.50)
        let plan = try XCTUnwrap(Plan.make(samples: localTrip(), span: span, durationSeconds: 60, hiddenPlaces: [home]))
        for item in plan.items {
            for point in item.points {
                XCTAssertGreaterThan(Plan.meters(point, home), Plan.Tuning.hiddenPlaceMeters)
            }
        }
        XCTAssertGreaterThan(Plan.meters(plan.overviewCenter, home), Plan.Tuning.hiddenPlaceMeters)
    }

    func testDayFramesHoldOutsideHiddenPlace() throws {
        let home = Plan.Point(latitude: 13.75, longitude: 100.50)
        let inside = CLLocationCoordinate2D(latitude: 13.75, longitude: 100.50)
        let outsideA = CLLocationCoordinate2D(latitude: 13.76, longitude: 100.50)
        let outsideB = CLLocationCoordinate2D(latitude: 13.77, longitude: 100.50)
        let frames: [MapHomePlaybackTimeline.Frame] = [inside, outsideA, inside, outsideB, inside].enumerated().map {
            (Double($0.offset), $0.element, 1_000)
        }
        let latitudes = Plan.masked(frames, hiddenPlaces: [home]).map { $0.coordinate?.latitude }
        XCTAssertEqual(latitudes, [13.76, 13.76, 13.76, 13.77, 13.77])
        XCTAssertEqual(Plan.masked(frames, hiddenPlaces: []).first?.coordinate?.latitude, 13.75)
    }

    func testDayEntirelyInsideHiddenPlaceHasNoFrames() {
        let home = Plan.Point(latitude: 13.75, longitude: 100.50)
        let frames: [MapHomePlaybackTimeline.Frame] = [
            (0, CLLocationCoordinate2D(latitude: 13.75, longitude: 100.50), 1_000),
        ]
        XCTAssertTrue(Plan.masked(frames, hiddenPlaces: [home]).isEmpty)
    }

    func testPhotoSequenceKeepsOverviewAndAllPhotosWithinThirtySeconds() throws {
        for fps in [24, 30, 60] {
            let n = fps * 30
            let anchors = (0..<24).map { $0 * n / 25 }
            let steps = MapHomePlaybackVideoRenderer.photoSequence(frameCount: n, fps: fps, anchors: anchors, isRange: true)
            XCTAssertEqual(steps.count, n)
            XCTAssertEqual(steps.first?.frame, 0)
            XCTAssertEqual(steps.last?.frame, n - 1)
            XCTAssertEqual(Set(steps.compactMap(\.photo)), Set(anchors.indices))
            for (a,b) in zip(steps, steps.dropFirst()) {
                XCTAssertLessThanOrEqual(a.frame, b.frame)
                if b.photo != nil { XCTAssertEqual(a.frame, b.frame) }
            }
            let day = MapHomePlaybackVideoRenderer.photoSequence(frameCount: n, fps: fps, anchors: anchors, isRange: false)
            XCTAssertGreaterThan(day.count, n)
        }
    }

    func testAutomaticLength() {
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 2), 15)
        XCTAssertEqual(MapHomeRangePreset.storedSeconds(180), 0)
        XCTAssertEqual(MapHomeRangePreset.storedSeconds(15), 15)
        XCTAssertNil(Plan.make(samples: localTrip(), span: span, durationSeconds: .infinity))
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 4), 20)
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 31), 30)
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 365), 30)
    }

    func testFlightOnlyTripEndsWithoutPaddingAtStops() throws {
        let plan = try XCTUnwrap(Plan.make(samples: flightTrip(), span: span, durationSeconds: 60))
        let flight = try XCTUnwrap(plan.items.first { $0.kind == .flight })
        XCTAssertEqual(plan.items.last?.endSecond ?? 0, plan.bodySeconds, accuracy: 0.001)
        XCTAssertEqual(flight.endSecond - flight.startSecond, Plan.Tuning.flightSecondsLimit, accuracy: 0.001)
    }

    func testNoSamplesMakesNoPlan() {
        XCTAssertNil(Plan.make(samples: [], span: span, durationSeconds: 60))
    }

    func testSingleSpotStillMakesPlan() throws {
        let samples = stride(from: 0.0, through: 60, by: 5).map { sample($0, 13.75, 100.50) }
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: 30))
        XCTAssertEqual(plan.frames(fps: 60).count, 1_800)
        XCTAssertEqual(plan.totalMeters, 0)
    }

    private func seoulCalendar() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        return calendar
    }

    private func spanDays(_ preset: MapHomeRangePreset, now: Date, calendar: Calendar, customStart: Date? = nil) -> (span: TimeSpan, days: Int) {
        let span = preset.span(selectedDate: now, customStart: customStart ?? now, customEnd: now, now: now, calendar: calendar)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: span.start), to: calendar.startOfDay(for: span.end)).day ?? 0
        return (span, days + 1)
    }

    func testPresetSpans() throws {
        let calendar = try seoulCalendar()
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 15)))
        let today = calendar.startOfDay(for: now)
        let selected = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 2, hour: 9)))
        let day = MapHomeRangePreset.day.span(selectedDate: selected, customStart: now, customEnd: now, now: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: day.start), DateComponents(month: 9, day: 2))
        XCTAssertEqual(day.duration, 86_400, accuracy: 1)
        XCTAssertEqual(MapHomeRangePreset.day.span(selectedDate: now, customStart: now, customEnd: now, now: now, calendar: calendar).start, today)

        let week = spanDays(.week, now: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: week.span.start), DateComponents(month: 10, day: 29))
        XCTAssertEqual(week.span.end, now)
        XCTAssertEqual(week.days, 7)

        let month = spanDays(.month, now: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: month.span.start), DateComponents(month: 10, day: 5))
        XCTAssertEqual(month.days, 31)

        let year = spanDays(.year, now: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: year.span.start), DateComponents(year: 2025, month: 11, day: 5))
        XCTAssertEqual(year.days, 365)

        let early = try XCTUnwrap(calendar.date(byAdding: .day, value: -200, to: now))
        let custom = spanDays(.custom, now: now, calendar: calendar, customStart: early)
        XCTAssertEqual(custom.span.start, calendar.startOfDay(for: early))
        XCTAssertEqual(custom.days, 201)
    }

    func testYearSpanOverLeapDayStaysInLimit() throws {
        let calendar = try seoulCalendar()
        let leapDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2028, month: 2, day: 29, hour: 12)))
        let onLeap = spanDays(.year, now: leapDay, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: onLeap.span.start), DateComponents(year: 2027, month: 3, day: 1))
        XCTAssertEqual(onLeap.days, 366)
        let afterLeap = try XCTUnwrap(calendar.date(from: DateComponents(year: 2028, month: 3, day: 1, hour: 12)))
        XCTAssertEqual(spanDays(.year, now: afterLeap, calendar: calendar).days, 366)
        let monthEnd = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 31, hour: 12)))
        let month = spanDays(.month, now: monthEnd, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: month.span.start), DateComponents(month: 3, day: 1))
    }

    func testCustomSpanIsLimitedTo366Days() throws {
        let calendar = try seoulCalendar()
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 15)))
        let early = try XCTUnwrap(calendar.date(byAdding: .day, value: -800, to: now))
        let custom = MapHomeRangePreset.custom.span(selectedDate: now, customStart: early, customEnd: now, now: now, calendar: calendar)
        XCTAssertEqual(custom.start, calendar.startOfDay(for: early))
        XCTAssertEqual(custom.duration, Double(MapHomeRangePreset.maximumDays) * 86_400, accuracy: 3_600)
    }

    func testStoredPresetReadsOldValues() {
        XCTAssertEqual(MapHomeRangePreset.stored("recentSevenDays"), .week)
        XCTAssertEqual(MapHomeRangePreset.stored("lastMonth"), .month)
        for preset in MapHomeRangePreset.allCases {
            XCTAssertEqual(MapHomeRangePreset.stored(preset.rawValue), preset)
        }
        XCTAssertEqual(MapHomeRangePreset.stored("unknown"), .day)
        XCTAssertEqual(MapHomeRangePreset.allCases.count, 5)
    }

    func testAutomaticLengthRules() {
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 14), 30)
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 15), 30)
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 32), 30)
        XCTAssertEqual(MapHomeRangePreset.automaticSeconds(forDays: 366), 30)
    }

    func testThinningKeepsStaysAndCapsADay() {
        let still = stride(from: 0.0, to: 1_440, by: 1.0 / 60).map { sample($0, 37.5, 127) }
        let thinnedStill = Plan.thinned(still)
        XCTAssertLessThanOrEqual(thinnedStill.count, 290)
        XCTAssertEqual(thinnedStill.last, still.last)
        let moving = (0..<86_400).map { sample(Double($0) / 60, 37.5 + Double($0) * 0.0003, 127) }
        let thinnedMoving = Plan.thinned(moving)
        XCTAssertEqual(thinnedMoving.count, Plan.Tuning.maximumDaySamples)
        XCTAssertEqual(thinnedMoving.first, moving.first)
        XCTAssertEqual(thinnedMoving.last, moving.last)
    }

    /// 1년 동안 매일 출퇴근하고 달마다 다른 곳에 다녀온다. 하루마다 머문 곳과 이동이 쌓인다.
    private func yearOfCommutes(days: Int) -> [Plan.Sample] {
        var samples: [Plan.Sample] = []
        for day in 0..<days {
            let base = Double(day) * 1_440
            var today: [Plan.Sample] = []
            today += stride(from: 0.0, through: 480, by: 1).map { sample(base + $0, 37.50, 127.00) }
            today += (1...40).map { sample(base + 480 + Double($0), 37.50 + Double($0) * 0.001, 127.00 + sin(Double($0)) * 0.0005) }
            today += stride(from: 521.0, through: 1_020, by: 1).map { sample(base + $0, 37.54, 127.00) }
            today += (1...40).map { sample(base + 1_020 + Double($0), 37.54 - Double($0) * 0.001, 127.00) }
            if day % 30 == 15 {
                today += (1...30).map { sample(base + 1_060 + Double($0), 37.50 - Double($0) * 0.02, 127.00 + Double($0) * 0.01) }
                today += stride(from: 1_091.0, through: 1_200, by: 5).map { sample(base + $0, 36.90, 127.30) }
                today += (1...30).map { sample(base + 1_200 + Double($0), 36.90 + Double($0) * 0.02, 127.30 - Double($0) * 0.01) }
                today += stride(from: 1_231.0, to: 1_440, by: 1).map { sample(base + $0, 37.50, 127.00) }
            } else {
                today += stride(from: 1_061.0, to: 1_440, by: 1).map { sample(base + $0, 37.50, 127.00) }
            }
            samples += Plan.thinned(today)
        }
        return samples
    }

    func testYearOfCommutesKeepsLimitsAndFrameCount() throws {
        let days = MapHomeRangePreset.maximumDays
        let samples = yearOfCommutes(days: days)
        XCTAssertLessThanOrEqual(samples.count, days * Plan.Tuning.maximumDaySamples)
        let span = TimeSpan(start: start, end: start.addingTimeInterval(Double(days) * 86_400))
        let seconds = Double(MapHomeRangePreset.automaticSeconds(forDays: days))
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: seconds))
        XCTAssertLessThanOrEqual(plan.items.reduce(0) { $0 + $1.points.count }, Plan.Tuning.maximumRoutePoints)
        XCTAssertLessThanOrEqual(plan.route.count, Plan.Tuning.maximumRoutePoints)
        XCTAssertLessThanOrEqual(plan.items.count, Int(plan.bodySeconds / Plan.Tuning.minimumItemSeconds))
        XCTAssertEqual(plan.frames(fps: 60).count, Int(seconds) * 60)
        XCTAssertEqual(plan.dayCount, days)
        XCTAssertEqual(plan.items.last?.endSecond ?? 0, plan.bodySeconds, accuracy: 0.001)
        // 합쳐도 계기판 거리는 실제 이동 합에 가깝다(하루 왕복 약 8.9km).
        XCTAssertGreaterThan(plan.totalMeters, Double(days) * 8_000)
        let end = try XCTUnwrap(plan.position(atSecond: plan.bodySeconds))
        XCTAssertEqual(end.meters, plan.totalMeters, accuracy: 1)
    }

    /// 머문 곳만 수천 개여도 끝난다. 예전에는 점 상한 반복이 끝나지 않았다.
    func testManyFarStaysFinishWithinPointLimit() throws {
        var samples: [Plan.Sample] = []
        for index in 0..<3_000 {
            let base = Double(index) * 30
            let latitude = 30 + Double(index % 100) * 0.1, longitude = 120 + Double(index / 100) * 0.1
            samples += stride(from: 0.0, through: 20, by: 5).map { sample(base + $0, latitude, longitude) }
        }
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: 120))
        XCTAssertLessThanOrEqual(plan.items.reduce(0) { $0 + $1.points.count }, Plan.Tuning.maximumRoutePoints)
        XCTAssertEqual(plan.frames(fps: 60).count, 1_800)
    }

    func testShortTripIsNotCoarsened() throws {
        let plan = try XCTUnwrap(Plan.make(samples: localTrip(), span: span, durationSeconds: 60))
        XCTAssertEqual(plan.meterScale, 1)
    }

    func testProjectionAlignsCameraWithCroppedMapAcrossDateLine() throws {
        typealias Renderer = MapHomePlaybackVideoRenderer
        let size = CGSize(width: 360, height: 640)
        let center = CLLocationCoordinate2D(latitude: 0, longitude: 179.9)
        let camera = CLLocationCoordinate2D(latitude: 0.1, longitude: -179.9)
        let landmark = CLLocationCoordinate2D(latitude: 0.15, longitude: -179.85)
        for snapScale in [CGFloat(1.5), CGFloat(2.0)] {
            let rect = try XCTUnwrap(Renderer.mapRect(
                center: center, zoom: 6, target: camera, targetZoom: 6.25, size: size, snapshotScale: snapScale
            ))
            let offset = Renderer.projectedOffset(camera, from: center, zoom: 6)
            let ratio = rect.width / (snapScale * size.width)
            XCTAssertGreaterThan(offset.x, 0)
            XCTAssertLessThan(offset.y, 0)
            XCTAssertEqual(rect.midX + offset.x * ratio, size.width / 2, accuracy: 0.001)
            XCTAssertEqual(rect.midY + offset.y * ratio, size.height / 2, accuracy: 0.001)
            let projectedCamera = Renderer.overlayProject(
                camera, center: center, zoom: 6, projectedRect: rect, size: size, snapshotScale: snapScale
            )
            XCTAssertEqual(projectedCamera.x, size.width / 2, accuracy: 0.001)
            XCTAssertEqual(projectedCamera.y, size.height / 2, accuracy: 0.001)
            let projectedLandmark = Renderer.overlayProject(
                landmark, center: center, zoom: 6, projectedRect: rect, size: size, snapshotScale: snapScale
            )
            let expectedOffset = Renderer.projectedOffset(landmark, from: camera, zoom: 6.25)
            XCTAssertEqual(projectedLandmark.x, size.width / 2 + expectedOffset.x, accuracy: 0.01)
            XCTAssertEqual(projectedLandmark.y, size.height / 2 + expectedOffset.y, accuracy: 0.01)
        }
    }

    func testSnapshotScaleRespects4096PixelLimit() {
        typealias Renderer = MapHomePlaybackVideoRenderer
        XCTAssertEqual(Renderer.snapshotScale(size: CGSize(width: 360, height: 640), scale: 3), 2.0)
        XCTAssertEqual(Renderer.snapshotScale(size: CGSize(width: 682, height: 682), scale: 3), 2.0)
        XCTAssertEqual(Renderer.snapshotScale(size: CGSize(width: 683, height: 682), scale: 3), 1.5)
        XCTAssertEqual(Renderer.snapshotScale(size: CGSize(width: 1024, height: 1024), scale: 2), 2.0)
        XCTAssertEqual(Renderer.snapshotScale(size: CGSize(width: 1025, height: 1024), scale: 2), 1.5)
        XCTAssertEqual(Renderer.snapshotScale(size: CGSize(width: 720, height: 1280), scale: 3), 1.5)
    }

    func testMapPlanTwoXReducesSnapshotsAndCoversEveryView() {
        typealias Renderer = MapHomePlaybackVideoRenderer
        let size = CGSize(width: 360, height: 640)
        let views = (0..<24).map { i in
            Renderer.MapViewpoint(center: .init(latitude: 0, longitude: Double(i) * 0.25), distance: 100, zoom: 6)
        }
        let plan15 = Renderer.mapPlan(views, size: size, snapshotScale: 1.5)
        let plan20 = Renderer.mapPlan(views, size: size, snapshotScale: 2.0)
        XCTAssertLessThanOrEqual(plan20.count, plan15.count)
        XCTAssertLessThan(plan20.count, plan15.count)
        var cursor = plan20[...]
        for view in views {
            while let first = cursor.first, Renderer.mapRect(
                center: first.center, zoom: first.zoom, target: view.center, targetZoom: view.zoom,
                size: size, snapshotScale: 2.0
            ) == nil { cursor.removeFirst() }
            XCTAssertFalse(cursor.isEmpty)
        }
    }

    func testArrivalPhotoFinishesBeforeOverview() throws {
        let steps = MapHomePlaybackVideoRenderer.photoSequence(frameCount: 900, fps: 30, anchors: [899], isRange: true)
        let last = try XCTUnwrap(steps.lastIndex { $0.photo != nil })
        XCTAssertLessThan(steps[last].frame, 840)
        XCTAssertEqual(steps.last?.frame, 899)
        XCTAssertGreaterThan(steps.count - last, 50)
    }

    func testMapPlanCoversMotionAndZoom() {
        typealias Renderer = MapHomePlaybackVideoRenderer
        let size = CGSize(width: 360, height: 640)
        let views = (0..<12).map { i in
            Renderer.MapViewpoint(center: .init(latitude: 0, longitude: Double(i) * 0.4),
                                  distance: 100, zoom: i < 10 ? 6 : 9)
        }
        XCTAssertTrue(Renderer.mapPlan([], size: size).isEmpty)
        XCTAssertEqual(Renderer.mapPlan([views[0], views[0]], size: size).count, 1)
        var plan = Renderer.mapPlan(views, size: size)[...]
        XCTAssertLessThan(plan.count, 6)
        for view in views {
            while let first = plan.first, Renderer.mapRect(center: first.center, zoom: first.zoom,
                target: view.center, targetZoom: view.zoom, size: size) == nil { plan.removeFirst() }
            XCTAssertFalse(plan.isEmpty)
        }
    }

    func testVideoCameraProjectionMovesUntilViewportExitsImage() throws {
        let size = CGSize(width: 360, height: 640)
        func rect(_ latitude: Double, _ longitude: Double, zoom: Double = 6) -> CGRect? {
            MapHomePlaybackVideoRenderer.mapRect(center: .init(latitude: 0, longitude: 0), zoom: 6,
                target: .init(latitude: latitude, longitude: longitude), targetZoom: zoom, size: size)
        }
        let base = try XCTUnwrap(rect(0, 0))
        XCTAssertEqual(base.midX, size.width / 2)
        XCTAssertEqual(base.midY, size.height / 2)
        XCTAssertLessThan(try XCTUnwrap(rect(0, 0.5)).midX, base.midX)
        XCTAssertGreaterThan(try XCTUnwrap(rect(0.5, 0)).midY, base.midY)
        XCTAssertNil(rect(0, 2))
        XCTAssertNil(rect(0, 0, zoom: 8))
        XCTAssertNil(rect(0, 0, zoom: 5))
    }

    func testVideoBackgroundReuseRequiresUnchangedCamera() {
        typealias Renderer = MapHomePlaybackVideoRenderer
        let origin = CLLocationCoordinate2D(latitude: 1, longitude: 2)
        let current = (coordinate: origin, distance: 500.0)
        XCTAssertFalse(Renderer.reusesCamera(nil, next: (1, origin, 500)))
        XCTAssertTrue(Renderer.reusesCamera(current, next: (2, origin, 500)))
        XCTAssertTrue(Renderer.reusesCamera(current, next: (3, nil, 900)))
        XCTAssertFalse(Renderer.reusesCamera(current, next: (4, origin, 900)))
        XCTAssertFalse(Renderer.reusesCamera(current, next: (5, .init(latitude: 2, longitude: 2), 500)))
    }

    func testVideoFrameWaitsLongOnlyForLargeCameraMoves() {
        typealias Renderer = MapHomePlaybackVideoRenderer
        let start = (coordinate: CLLocationCoordinate2D(latitude: 37.5, longitude: 127), distance: 2_000.0)
        let small = (coordinate: CLLocationCoordinate2D(latitude: 37.5001, longitude: 127), distance: 2_000.0)
        let far = (coordinate: CLLocationCoordinate2D(latitude: 37.6, longitude: 127), distance: 2_000.0)
        let zoomed = (coordinate: start.coordinate, distance: 8_000.0)
        XCTAssertEqual(Renderer.frameTimeout(from: nil, to: start), Renderer.frameTimeout)
        XCTAssertEqual(Renderer.frameTimeout(from: start, to: small), Renderer.smallMoveFrameTimeout)
        XCTAssertEqual(Renderer.frameTimeout(from: start, to: far), Renderer.frameTimeout)
        XCTAssertEqual(Renderer.frameTimeout(from: start, to: zoomed), Renderer.frameTimeout)
        XCTAssertEqual(Renderer.frameTimeout(from: nil, to: start, atPlaybackSpeed: true), Renderer.frameTimeout)
        XCTAssertEqual(Renderer.frameTimeout(from: start, to: small, atPlaybackSpeed: true), Renderer.playbackSpeedFrameTimeout)
        XCTAssertEqual(Renderer.frameTimeout(from: start, to: far, atPlaybackSpeed: true), Renderer.playbackSpeedLargeMoveTimeout)
    }

    // MARK: MVR1121A03 앱 이동 구간 값 사용

    private func segment(_ mode: TravelMode, from: Double, to: Double) -> TravelSegment {
        TravelSegment(mode: mode, span: TimeSpan(start: start.addingTimeInterval(from * 60), end: start.addingTimeInterval(to * 60)),
                      distanceMeters: 1_000, confidence: .high, evidence: [], isConfirmed: false)
    }

    func testModeSpansKeepOverlappingSegmentsInOrder() {
        let spans = Plan.modeSpans(from: [
            segment(.car, from: 60, to: 80), segment(.walking, from: 10, to: 20), segment(.bus, from: 30, to: 30),
            segment(.subway, from: 10_000, to: 10_010),
        ], in: TimeSpan(start: start, end: start.addingTimeInterval(86_400)))
        XCTAssertEqual(spans.map(\.mode), [.walking, .car], "길이 없는 것과 범위 밖은 뺀다")
        XCTAssertEqual(Plan.modeSpan(containing: start.timeIntervalSinceReferenceDate + 70 * 60, in: spans)?.mode, .car)
        XCTAssertNil(Plan.modeSpan(containing: start.timeIntervalSinceReferenceDate + 40 * 60, in: spans))
        let nested = Plan.modeSpans(from: [segment(.car, from: 0, to: 100), segment(.walking, from: 40, to: 45)],
                                    in: TimeSpan(start: start, end: start.addingTimeInterval(86_400)))
        XCTAssertEqual(Plan.modeSpan(containing: start.timeIntervalSinceReferenceDate + 42 * 60, in: nested)?.mode, .walking)
        XCTAssertEqual(Plan.modeSpan(containing: start.timeIntervalSinceReferenceDate + 90 * 60, in: nested)?.mode, .car, "짧은 구간 뒤에도 긴 구간을 찾는다")
        // 긴 구간 안에 짧은 구간이 다섯 개 넘게 끼어도 긴 구간을 놓치지 않는다.
        var crowdedSegments = [segment(.car, from: 0, to: 200)]
        for index in 0..<6 {
            let from = Double(10 + index * 20)
            crowdedSegments.append(segment(.walking, from: from, to: from + 5))
        }
        let crowded = Plan.modeSpans(from: crowdedSegments, in: span)
        XCTAssertEqual(Plan.modeSpan(containing: start.timeIntervalSinceReferenceDate + 190 * 60, in: crowded)?.mode, .car)
        XCTAssertEqual(Plan.modeSpan(containing: start.timeIntervalSinceReferenceDate + 112 * 60, in: crowded)?.mode, .walking)
        XCTAssertEqual(crowded.count, 13, "자동차 7조각 + 걷기 6조각, 서로 겹치지 않는다")
    }

    func testSamplesInsideAppSegmentTakeItsMode() {
        var samples = localTrip()
        for index in samples.indices where samples[index].time > start.timeIntervalSinceReferenceDate + 60 * 60 { samples[index].mode = .walking }
        let spans = Plan.modeSpans(from: [segment(.car, from: 60, to: 81)], in: span)
        let applied = Plan.applying(spans, to: samples)
        let inside = applied.filter { $0.time > start.timeIntervalSinceReferenceDate + 60 * 60 && $0.time <= start.timeIntervalSinceReferenceDate + 81 * 60 }
        XCTAssertFalse(inside.isEmpty)
        XCTAssertTrue(inside.allSatisfy { $0.mode == .car })
        XCTAssertEqual(applied.last?.mode, .walking, "구간 밖 표본은 센서 판정 그대로")
        XCTAssertEqual(Plan.applying([], to: samples), samples)
    }

    @MainActor func testOverlayUsesAppSegmentBeforeSensorSamples() throws {
        var samples = localTrip()
        for index in samples.indices { samples[index].mode = .walking }
        let plan = try XCTUnwrap(Plan.make(samples: samples, span: span, durationSeconds: 30))
        let spans = Plan.modeSpans(from: [segment(.car, from: 60, to: 81)], in: span)
        let withTravel = MapHomeRangeVideoOverlay(plan: plan, language: .korean, accessoryID: nil, samples: samples, travel: spans)
        let without = MapHomeRangeVideoOverlay(plan: plan, language: .korean, accessoryID: nil, samples: samples)
        let moving = start.timeIntervalSinceReferenceDate + 70 * 60
        XCTAssertEqual(withTravel.recordedMode(atTime: moving), .car)
        XCTAssertEqual(without.recordedMode(atTime: moving), .walking)
        var checked = 0
        var second = 0.0
        while second < plan.bodySeconds {
            if let position = plan.position(atSecond: second), position.kind == .move,
               Plan.modeSpan(containing: position.time, in: spans) != nil {
                XCTAssertEqual(withTravel.stickman(atSecond: second)?.action, MapHomeStickmanActionResolver.action(for: .car))
                checked += 1
            }
            second += 0.05
        }
        XCTAssertGreaterThan(checked, 0)
    }
}
