import Foundation
import XCTest
import TaptionPlanCore
@testable import TaptionMapHomeKit

/// 앱 `MapHomeLiveMapTests`에서 옮긴 재생·실시간 줌 시험(PKG1212A03).
final class PlaybackZoomTests: XCTestCase {
    func testPlaybackZoomSmootherLimitsRateAndFollowsTimeNotTicks() {
        let smoother = MapHomePlaybackZoomSmoother()
        var distance = 250.0
        var uptime = 100.0
        // 첫 호출은 기준 시각만 잡는다.
        XCTAssertEqual(smoother.next(current: distance, target: 40_000, uptime: uptime), distance)
        // 1초 동안 30틱: 초당 로그 변화 상한(0.9) 안에서만 멀어진다.
        for _ in 0..<30 {
            uptime += 1.0 / 30
            distance = smoother.next(current: distance, target: 40_000, uptime: uptime)
        }
        XCTAssertLessThanOrEqual(log(distance / 250), MapHomePlaybackZoomSmoother.maximumLogRate + 0.001)
        XCTAssertGreaterThan(distance, 250)
        // 틱 수가 달라도 같은 시간이면 비슷한 결과(시간 기준).
        let coarse = MapHomePlaybackZoomSmoother()
        var coarseDistance = 250.0
        var coarseUptime = 100.0
        _ = coarse.next(current: coarseDistance, target: 40_000, uptime: coarseUptime)
        for _ in 0..<5 {
            coarseUptime += 0.2
            coarseDistance = coarse.next(current: coarseDistance, target: 40_000, uptime: coarseUptime)
        }
        XCTAssertEqual(log(coarseDistance), log(distance), accuracy: 0.15)
        // 정지와 이동이 번갈아도 한 번에 크게 튀지 않는다.
        var flipping = 2_000.0
        var t = 200.0
        let flip = MapHomePlaybackZoomSmoother()
        _ = flip.next(current: flipping, target: 250, uptime: t)
        var largestStep = 0.0
        for index in 0..<60 {
            t += 1.0 / 30
            let before = flipping
            flipping = flip.next(current: flipping, target: index % 20 < 10 ? 250 : 40_000, uptime: t)
            largestStep = max(largestStep, abs(log(flipping / before)))
        }
        XCTAssertLessThan(largestStep, MapHomePlaybackZoomSmoother.maximumLogRate / 30 + 0.0001)
        // 목표에 가까워지면 넘지 않고 수렴한다.
        var near = 300.0
        let settle = MapHomePlaybackZoomSmoother()
        var u = 0.0
        _ = settle.next(current: near, target: 250, uptime: u)
        for _ in 0..<300 { u += 0.05; near = settle.next(current: near, target: 250, uptime: u) }
        XCTAssertEqual(near, 250, accuracy: 1)
        XCTAssertGreaterThanOrEqual(near, 250)
    }

    func testZoomScaleBaselineIsEightyFiveAndRangeIsWider() {
        typealias Policy = MapHomePlaybackZoomPolicy
        XCTAssertEqual(MapHomeCameraZoomMath.scale(distance: Policy.baselineDistance), 85)
        XCTAssertEqual(MapHomeCameraZoomMath.scale(distance: MapHomeCameraZoomMath.distance(forScale: 92)), 92)
        XCTAssertEqual(MapHomeCameraZoomMath.distance(forScale: 100), MapHomeCameraZoomMath.minimumDistance, accuracy: 0.001)
        XCTAssertEqual(MapHomeCameraZoomMath.distance(forScale: 0), MapHomeCameraZoomMath.maximumDistance, accuracy: 1)
        // 탈것 곡선: 느리면 92, 빠르면 42, 그 사이는 단조 감소.
        XCTAssertEqual(Policy.scale(forVehicleSpeed: 0.2), 85, accuracy: 0.001)
        XCTAssertEqual(Policy.scale(forVehicleSpeed: 40), 50, accuracy: 0.001)
        XCTAssertEqual(Policy.scale(forVehicleSpeed: 200), 50, accuracy: 0.001)
        XCTAssertGreaterThan(Policy.scale(forVehicleSpeed: 3), Policy.scale(forVehicleSpeed: 12))
        XCTAssertGreaterThan(Policy.scale(forVehicleSpeed: 12), Policy.scale(forVehicleSpeed: 30))
        // 센서 속도만 아는 경우: 정지·걷기는 85, 그 위는 탈것 곡선, 모르면 nil.
        XCTAssertEqual(try XCTUnwrap(Policy.targetDistance(speedMetersPerSecond: 0)), Policy.baselineDistance, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(Policy.targetDistance(speedMetersPerSecond: 2.0)), Policy.baselineDistance, accuracy: 0.001)
        XCTAssertGreaterThan(try XCTUnwrap(Policy.targetDistance(speedMetersPerSecond: 20)), Policy.baselineDistance * 10)
        XCTAssertNil(Policy.targetDistance(speedMetersPerSecond: nil))
    }

    func testPlaybackZoomPlanFixesWalkingPlacesAndStaysAndOnlyVehiclesZoom() {
        typealias Plan = MapHomePlaybackZoomPlan
        let plan = Plan(inputs: [
            .init(startMinute: 100, endMinute: 115, mode: .walking, speedMetersPerSecond: 1.4, touchesRegisteredPlace: false),
            .init(startMinute: 200, endMinute: 240, mode: .subway, speedMetersPerSecond: 20, touchesRegisteredPlace: false),
            .init(startMinute: 300, endMinute: 330, mode: .car, speedMetersPerSecond: 15, touchesRegisteredPlace: true),
            .init(startMinute: 400, endMinute: 420, mode: nil, speedMetersPerSecond: 1.0, touchesRegisteredPlace: false),
            .init(startMinute: 500, endMinute: 520, mode: .bus, speedMetersPerSecond: nil, touchesRegisteredPlace: false),
        ])
        let base = MapHomePlaybackZoomPolicy.baselineScale
        XCTAssertEqual(plan.scale(atMinute: 50), base, "정지·구간 밖은 85")
        XCTAssertEqual(plan.scale(atMinute: 105), base, "걷기는 85 고정")
        XCTAssertLessThan(plan.scale(atMinute: 220), base - 20, "지하철은 크게 축소")
        XCTAssertEqual(plan.scale(atMinute: 300.5), base, "등록 장소에서 이어지는 이동은 출발 몇 분만 85")
        XCTAssertLessThan(plan.scale(atMinute: 310), base - 20, "가운데는 속도에 따라 크게 축소")
        XCTAssertEqual(plan.scale(atMinute: 329.5), base, "도착 몇 분도 85")
        XCTAssertEqual(plan.scale(atMinute: 410), base, "모드를 모르는 느린 이동은 걷기로 보고 85")
        XCTAssertEqual(plan.scale(atMinute: 510), base, "속도를 모르면 85")
        XCTAssertEqual(plan.scale(atMinute: 240), base, "구간 끝은 85로 돌아온다")
    }

    func testPlaybackZoomPlanDampsShortSegmentsAndHoldsAcrossShortGaps() {
        typealias Plan = MapHomePlaybackZoomPlan
        let base = MapHomePlaybackZoomPolicy.baselineScale
        let full = Plan(inputs: [.init(startMinute: 0, endMinute: 30, mode: .train, speedMetersPerSecond: 30, touchesRegisteredPlace: false)])
        let short = Plan(inputs: [.init(startMinute: 0, endMinute: 1, mode: .train, speedMetersPerSecond: 30, touchesRegisteredPlace: false)])
        XCTAssertLessThan(full.scale(atMinute: 5), short.scale(atMinute: 0.5), "짧은 구간은 덜 축소")
        XCTAssertGreaterThan(short.scale(atMinute: 0.5), base - 15)
        // 탈것 구간 사이 2분 틈은 앞 구간 배율을 유지하고, 10분 틈은 85로 돌아온다.
        let near = Plan(inputs: [
            .init(startMinute: 0, endMinute: 20, mode: .bus, speedMetersPerSecond: 10, touchesRegisteredPlace: false),
            .init(startMinute: 22, endMinute: 40, mode: .bus, speedMetersPerSecond: 10, touchesRegisteredPlace: false),
        ])
        XCTAssertEqual(near.scale(atMinute: 21), near.scale(atMinute: 10), accuracy: 0.001)
        let far = Plan(inputs: [
            .init(startMinute: 0, endMinute: 20, mode: .bus, speedMetersPerSecond: 10, touchesRegisteredPlace: false),
            .init(startMinute: 30, endMinute: 50, mode: .bus, speedMetersPerSecond: 10, touchesRegisteredPlace: false),
        ])
        XCTAssertEqual(far.scale(atMinute: 25), base)
    }

    func testPlaybackZoomInputBuilderMeasuresSpeedAndRegisteredPlaceContact() throws {
        let dayStart = Date(timeIntervalSince1970: 1_800_000_000)
        func point(_ meters: Double) -> GeoPoint {
            GeoPoint(latitude: 37.5, longitude: 127.0 + meters / (111_320 * cos(37.5 * .pi / 180)),
                     altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
        }
        func reading(minute: Double, meters: Double) -> SensorReading {
            SensorReading(timestamp: dayStart.addingTimeInterval(minute * 60), point: point(meters))
        }
        // 10분 동안 12km: 20m/s. 출발점은 등록 장소(0m)에서 100m 이내.
        let readings = (0...10).map { reading(minute: 100 + Double($0), meters: Double($0) * 1_200) }
        let inputs = MapHomePlaybackZoomInputBuilder.inputs(
            ranges: [MapHomePlaybackMovementRange(startMinute: 100, endMinute: 110, mode: .car)],
            dayStart: dayStart, travel: [], readings: readings, places: [point(100)]
        )
        XCTAssertEqual(inputs.count, 1)
        XCTAssertEqual(try XCTUnwrap(inputs[0].speedMetersPerSecond), 20, accuracy: 0.5)
        XCTAssertTrue(inputs[0].touchesRegisteredPlace)
        let away = MapHomePlaybackZoomInputBuilder.inputs(
            ranges: [MapHomePlaybackMovementRange(startMinute: 100, endMinute: 110, mode: .car)],
            dayStart: dayStart, travel: [], readings: readings, places: [point(5_000_000)]
        )
        XCTAssertFalse(away[0].touchesRegisteredPlace)
        XCTAssertNil(MapHomePlaybackZoomInputBuilder.speed(from: dayStart, to: dayStart.addingTimeInterval(600), travel: [], readings: []))
        // 거리와 범위: 10분 동안 12km를 직선으로 가면 거리 12km, 범위 대각선 12km.
        XCTAssertEqual(try XCTUnwrap(inputs[0].distanceMeters), 12_000, accuracy: 100)
        XCTAssertEqual(try XCTUnwrap(inputs[0].extentMeters), 12_000, accuracy: 100)
    }

    func testLiveFollowSpeedTreatsStaleSlowReadingAsStationary() {
        typealias Speed = MapHomeLiveFollowSpeed
        XCTAssertEqual(Speed.speed(latestAge: 3, latestSpeed: 1.2), 1.2)
        XCTAssertNil(Speed.speed(latestAge: 3, latestSpeed: nil), "최근 값에 속도가 없으면 알 수 없음")
        XCTAssertEqual(Speed.speed(latestAge: 40, latestSpeed: 0.2), 0, "멈춰서 fix가 끊기면 정지")
        XCTAssertEqual(Speed.speed(latestAge: 120, latestSpeed: 1.5), 0, "걷기 이하로 끊기면 정지")
        XCTAssertEqual(Speed.speed(latestAge: 40, latestSpeed: nil), 0)
        XCTAssertNil(Speed.speed(latestAge: 40, latestSpeed: 20), "달리다 끊기면(터널) 정지로 단정하지 않는다")
        XCTAssertNil(Speed.speed(latestAge: 3, latestSpeed: -1))
    }

    func testLiveZoomZoomsOutWhenFastAndInWhenSlow() throws {
        let fast = MapHomeLiveZoomGovernor()
        let out = try XCTUnwrap(fast.nextDistance(current: 1_000, speedMetersPerSecond: 25, uptime: 10))
        XCTAssertGreaterThan(out, 1_000)
        XCTAssertLessThan(out, MapHomeCameraZoomMath.distance(forScale: MapHomePlaybackZoomPolicy.fastestScale))

        let slow = MapHomeLiveZoomGovernor()
        let into = try XCTUnwrap(slow.nextDistance(current: 8_000, speedMetersPerSecond: 0, uptime: 10))
        XCTAssertLessThan(into, 8_000)
        XCTAssertGreaterThan(into, MapHomePlaybackZoomPolicy.baselineDistance)
    }

    func testLiveZoomReturnsToDefaultDistanceWhenStopped() throws {
        let governor = MapHomeLiveZoomGovernor()
        var distance = 12_000.0
        var uptime = 100.0
        for _ in 0..<30 {
            if let next = governor.nextDistance(
                current: distance, speedMetersPerSecond: 0, uptime: uptime
            ) { distance = next }
            uptime += MapHomeLiveZoomGovernor.minimumInterval + 0.1
        }
        XCTAssertEqual(
            distance, MapHomePlaybackZoomPolicy.baselineDistance,
            accuracy: MapHomePlaybackZoomPolicy.baselineDistance * 0.2
        )
    }

    func testLiveZoomIgnoresSmallDifferencesAndRespectsMinimumInterval() throws {
        let near = MapHomePlaybackZoomPolicy.baselineDistance
        let governor = MapHomeLiveZoomGovernor()
        // 목표(기본 줌)와 15% 안쪽 차이는 무시한다.
        XCTAssertNil(governor.nextDistance(current: near * 1.1, speedMetersPerSecond: 0, uptime: 0))
        XCTAssertNil(governor.nextDistance(current: near * 0.9, speedMetersPerSecond: 0, uptime: 5))
        // 경계 밖이면 움직인다.
        XCTAssertNotNil(governor.nextDistance(current: near * 1.2, speedMetersPerSecond: 0, uptime: 10))
        // 변경 직후 최소 간격 동안은 다시 바꾸지 않는다.
        XCTAssertNil(governor.nextDistance(current: near * 3, speedMetersPerSecond: 0, uptime: 11))
        XCTAssertNotNil(governor.nextDistance(
            current: near * 3, speedMetersPerSecond: 0,
            uptime: 10 + MapHomeLiveZoomGovernor.minimumInterval + 0.01
        ))
    }

    func testLiveZoomKeepsDistanceWhenSpeedIsUnknown() {
        let governor = MapHomeLiveZoomGovernor()
        XCTAssertNil(governor.nextDistance(current: 3_000, speedMetersPerSecond: nil, uptime: 0))
        XCTAssertNil(governor.nextDistance(current: 3_000, speedMetersPerSecond: -1, uptime: 5))
        XCTAssertNil(governor.nextDistance(current: 3_000, speedMetersPerSecond: .nan, uptime: 10))
        XCTAssertNil(governor.nextDistance(current: .nan, speedMetersPerSecond: 0, uptime: 15))
        XCTAssertNil(governor.nextDistance(current: 0, speedMetersPerSecond: 0, uptime: 20))
    }

    func testLiveZoomPausesAfterUserAdjustmentAndResumes() {
        let governor = MapHomeLiveZoomGovernor()
        governor.pauseForUserAdjustment(uptime: 100)
        XCTAssertTrue(governor.isPaused(uptime: 110))
        XCTAssertNil(governor.nextDistance(current: 8_000, speedMetersPerSecond: 0, uptime: 110))
        let resume = 100 + MapHomeLiveZoomGovernor.userPauseDuration + 0.1
        XCTAssertFalse(governor.isPaused(uptime: resume))
        XCTAssertNotNil(governor.nextDistance(current: 8_000, speedMetersPerSecond: 0, uptime: resume))

        governor.pauseForUserAdjustment(uptime: 200)
        governor.reset()
        XCTAssertFalse(governor.isPaused(uptime: 201))
    }

    func testLiveZoomSmoothsSpeedSpikes() throws {
        let spike = MapHomeLiveZoomGovernor()
        _ = spike.nextDistance(current: 500, speedMetersPerSecond: 0, uptime: 0)
        let smoothed = spike.nextDistance(current: 500, speedMetersPerSecond: 30, uptime: 10)
        let direct = MapHomeLiveZoomGovernor()
        let jumped = direct.nextDistance(current: 500, speedMetersPerSecond: 30, uptime: 10)
        XCTAssertLessThan(try XCTUnwrap(smoothed), try XCTUnwrap(jumped))
    }

    func testPlaybackZoomFollowsInstantSpeedInsideVehicleSegments() {
        typealias Plan = MapHomePlaybackZoomPlan
        let base = MapHomePlaybackZoomPolicy.baselineScale
        let plan = Plan(inputs: [.init(
            startMinute: 100, endMinute: 160, mode: .car, speedMetersPerSecond: 15,
            touchesRegisteredPlace: false, distanceMeters: 30_000, extentMeters: 20_000
        )])
        let fast = plan.scale(atMinute: 130, speedMetersPerSecond: 25)
        let slow = plan.scale(atMinute: 130, speedMetersPerSecond: 3.5)
        XCTAssertLessThan(fast, slow, "빠를수록 더 축소")
        XCTAssertLessThan(fast, base - 20)
        XCTAssertEqual(plan.scale(atMinute: 130, speedMetersPerSecond: 1.0), base, "걷기 이하로 느려지면 85까지 확대")
        XCTAssertEqual(plan.scale(atMinute: 130, speedMetersPerSecond: nil), plan.scale(atMinute: 130), "속도를 모르면 계획 그대로")
        XCTAssertEqual(plan.scale(atMinute: 50, speedMetersPerSecond: 25), base, "구간 밖은 85")
    }

    func testZoomSmootherZoomsInMoreGentlyThanOut() {
        let outSmoother = MapHomePlaybackZoomSmoother()
        let inSmoother = MapHomePlaybackZoomSmoother()
        _ = outSmoother.next(current: 250, target: 800, uptime: 0)
        _ = inSmoother.next(current: 800, target: 250, uptime: 0)
        let out = outSmoother.next(current: 250, target: 800, uptime: 0.5)
        let into = inSmoother.next(current: 800, target: 250, uptime: 0.5)
        XCTAssertGreaterThan(abs(log(out / 250)), abs(log(into / 800)), "줌인이 더 천천히")
    }

    func testPlaybackZoomProfileSmoothsSpeedAndFixesRegisteredPlaces() throws {
        let dayStart = Date(timeIntervalSince1970: 1_800_000_000)
        // 위도 37.5°에서 경도 0.001° ≈ 88.3m. 30초마다 한 점.
        let metersPerDegree = 111_320 * cos(37.5 * .pi / 180)
        var longitude = 127.0
        var readings: [SensorReading] = []
        func addPoint(_ seconds: TimeInterval) {
            var value = SensorReading(timestamp: dayStart.addingTimeInterval(seconds))
            value.point = GeoPoint(latitude: 37.5, longitude: longitude, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
            readings.append(value)
        }
        // 0~10분 정지, 10~40분 20m/s(72km/h), 40~60분 정지.
        for step in 0...120 {
            let seconds = Double(step) * 30
            if seconds > 600, seconds <= 2_400 { longitude += 20 * 30 / metersPerDegree }
            addPoint(seconds)
        }
        let midPoint = readings[50].point!   // 25분 지점
        let profile = try XCTUnwrap(MapHomePlaybackZoomProfile.build(readings: readings, places: [], dayStart: dayStart, endMinute: 60))
        let base = MapHomePlaybackZoomPolicy.baselineScale
        XCTAssertEqual(try XCTUnwrap(profile.scale(atMinute: 3)), base, accuracy: 0.001, "정지는 85")
        XCTAssertLessThan(try XCTUnwrap(profile.scale(atMinute: 25)), base - 20, "빠를 때 크게 축소")
        // 평탄화: 30초 사이 변화는 상한 이하
        for index in 1..<profile.scales.count {
            XCTAssertLessThanOrEqual(abs(profile.scales[index] - profile.scales[index - 1]), MapHomePlaybackZoomProfile.maximumStepChange + 0.001)
        }
        // 등록 지점이 경로 한가운데에 있으면 그 근처는 85로 고정
        let fixed = try XCTUnwrap(MapHomePlaybackZoomProfile.build(readings: readings, places: [midPoint], dayStart: dayStart, endMinute: 60))
        XCTAssertEqual(try XCTUnwrap(fixed.scale(atMinute: 25)), base, accuracy: 0.001, "등록 지점은 확대 고정")
        XCTAssertLessThan(try XCTUnwrap(fixed.scale(atMinute: 33)), base - 5, "지점에서 멀어지면 다시 속도 비례")
        XCTAssertNil(profile.scale(atMinute: 61), "범위 밖은 nil")
        XCTAssertNil(MapHomePlaybackZoomProfile.build(readings: [], places: [], dayStart: dayStart))
    }

    /// GPS 기록 간격이 5분이어도 차로 달리는 구간은 축소되고, 기록 공백은 정지로 보지 않고 이동 구간 계획을 따른다(PLZ1212A01).
    func testPlaybackZoomProfileZoomsOutWithSparseGPSAndLeavesGapsToThePlan() throws {
        let dayStart = Date(timeIntervalSince1970: 1_800_000_000)
        let metersPerDegree = 111_320 * cos(37.5 * .pi / 180)
        var longitude = 127.0
        var readings: [SensorReading] = []
        func addPoint(_ seconds: TimeInterval) {
            var value = SensorReading(timestamp: dayStart.addingTimeInterval(seconds))
            value.point = GeoPoint(latitude: 37.5, longitude: longitude, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
            readings.append(value)
        }
        // 0~60분 25m/s(90km/h), 5분마다 한 점.
        for step in 0...12 {
            if step > 0 { longitude += 25 * 300 / metersPerDegree }
            addPoint(Double(step) * 300)
        }
        let base = MapHomePlaybackZoomPolicy.baselineScale
        let sparse = try XCTUnwrap(MapHomePlaybackZoomProfile.build(readings: readings, places: [], dayStart: dayStart, endMinute: 120))
        XCTAssertLessThan(try XCTUnwrap(sparse.scale(atMinute: 30)), base - 20, "5분 간격 기록이어도 달리는 중에는 크게 축소")

        // 60~120분은 기록이 없다가 120분에 한 점(지하·꺼짐). 공백 칸은 모름이어야 한다.
        longitude += 25 * 3_600 / metersPerDegree
        addPoint(7_200)
        let gapped = try XCTUnwrap(MapHomePlaybackZoomProfile.build(readings: readings, places: [], dayStart: dayStart, endMinute: 180))
        XCTAssertNil(gapped.scale(atMinute: 90), "기록 공백은 정지(85)로 단정하지 않는다")
        XCTAssertEqual(try XCTUnwrap(gapped.scale(atMinute: 150)), base, accuracy: 0.001, "기록이 끝난 뒤는 정지")
        let plan = MapHomePlaybackZoomPlan(inputs: [
            .init(startMinute: 60, endMinute: 120, mode: .car, speedMetersPerSecond: 25, touchesRegisteredPlace: false,
                  distanceMeters: 40_000, extentMeters: 30_000),
        ], profile: gapped)
        XCTAssertLessThan(plan.scale(atMinute: 90, speedMetersPerSecond: nil), base - 20, "공백 구간은 이동 기록의 속도로 축소")
        XCTAssertEqual(gapped, gapped, "모르는 칸이 있어도 같은 프로파일은 같다")
    }

    func testPlaybackZoomPlanUsesProfileOutsideFittedLongHauls() throws {
        let profile = MapHomePlaybackZoomProfile(startMinute: 0, scales: Array(repeating: 50, count: 2_881))
        let plan = MapHomePlaybackZoomPlan(inputs: [
            .init(startMinute: 100, endMinute: 160, mode: .car, speedMetersPerSecond: 15, touchesRegisteredPlace: false, distanceMeters: 30_000, extentMeters: 20_000),
            .init(startMinute: 600, endMinute: 780, mode: .car, speedMetersPerSecond: 27, touchesRegisteredPlace: false, distanceMeters: 290_000, extentMeters: 250_000),
        ], profile: profile)
        XCTAssertEqual(plan.scale(atMinute: 130, speedMetersPerSecond: nil), 50, accuracy: 0.001, "프로파일 값을 쓴다")
        XCTAssertEqual(plan.scale(atMinute: 690, speedMetersPerSecond: nil), plan.scale(atMinute: 690), "경로 전체 맞춤은 계획 그대로")
        XCTAssertEqual(plan.scale(atMinute: 30, speedMetersPerSecond: nil), 50, accuracy: 0.001)
    }
}
