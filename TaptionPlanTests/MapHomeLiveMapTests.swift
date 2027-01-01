import AVFoundation
import Synchronization
import CoreLocation
import MapKit
import Observation
import SwiftUI
import XCTest
@testable import TaptionPlan

/// MAP1019C01: 날씨 상태·집 날씨 아이콘·경로 속도 그라데이션·실시간 자동 줌·GPS 로그.
final class MapHomeLiveMapTests: XCTestCase {
    @MainActor
    func testDictationFailureClearsBusyStateWithoutSending() {
        let dictation = MapHomeDictation()
        dictation.isTranscribing = true
        var failure: String?
        dictation.onRecognitionFailure = { failure = $0 }
        dictation.onTranscribed = { _ in XCTFail("실패한 입력을 전송하면 안 된다") }
        dictation.handleRecognitionFailure()
        XCTAssertFalse(dictation.isListening)
        XCTAssertFalse(dictation.isTranscribing)
        XCTAssertNotNil(failure)
        XCTAssertEqual(failure, dictation.errorMessage)
    }

    @MainActor
    func testDictationEmptyFinalAfterStopReportsFailure() {
        let dictation = MapHomeDictation()
        dictation.isTranscribing = true
        var failures = 0
        dictation.onRecognitionFailure = { _ in failures += 1 }
        dictation.onTranscribed = { _ in XCTFail("빈 결과를 보내면 안 된다") }
        dictation.receive("  ", finished: true)
        XCTAssertEqual(failures, 1)
        XCTAssertFalse(dictation.isTranscribing)
    }

    // MARK: - Past weather split (WTH1101A01)

    func testWeatherSpanCrossingNowSplitsIntoPastAndRemainingParts() {
        XCTAssertEqual(MapHomeWeatherPastSplit.ranges(start: 0, end: 1_440, currentMinute: 600), [0..<600, 600..<1_440])
        XCTAssertEqual(MapHomeWeatherPastSplit.ranges(start: 0, end: 600, currentMinute: 600), [0..<600])
        XCTAssertEqual(MapHomeWeatherPastSplit.ranges(start: 700, end: 900, currentMinute: 600), [700..<900])
        XCTAssertEqual(MapHomeWeatherPastSplit.ranges(start: 0, end: 1_440, currentMinute: nil), [0..<1_440])
    }

    // MARK: - Counter content gate (PRF1101B01)

    @MainActor
    func testCounterContentGateSkipsOnlyWithinTheSamePlaybackTick() {
        XCTAssertEqual(MapHomeCounterBadgeThrottle.playbackTick(isPlaying: false, uptime: 10), nil)
        XCTAssertEqual(MapHomeCounterBadgeThrottle.playbackTick(isPlaying: true, uptime: 10.1), 40)
        let gate = { (tick: Int?) in MapHomeCounterContentGate(playbackTick: tick) { EmptyView() } }
        XCTAssertTrue(gate(40) == gate(40))
        XCTAssertFalse(gate(40) == gate(41))
        XCTAssertFalse(gate(nil) == gate(nil), "재생 중이 아니면 늘 다시 그린다")
    }

    // MARK: - Counter badge throttle (PRF1030A01)

    @MainActor
    func testCounterBadgeThrottleReusesValueWithinPlaybackIntervalOnly() {
        let throttle = MapHomeCounterBadgeThrottle()
        let key = MapHomeCounterBadgeThrottle.Key(
            revision: 1, day: Date(timeIntervalSince1970: 0), kinds: [.work], english: false
        )
        var computeCount = 0
        func read(_ uptime: TimeInterval, playing: Bool = true, key: MapHomeCounterBadgeThrottle.Key = key) -> String? {
            throttle.badges(key: key, isPlaying: playing, uptime: uptime) {
                computeCount += 1
                return [MapHomeCounterBadge(kind: .work, text: "\(computeCount)")]
            }.first?.text
        }
        XCTAssertEqual(read(10.00), "1")
        XCTAssertEqual(read(10.10), "1", "재생 중 0.25초 안에는 직전 값을 쓴다")
        XCTAssertEqual(read(10.30), "2", "0.25초가 지나면 다시 계산한다")
        XCTAssertEqual(read(10.31, playing: false), "3", "재생이 아니면 묶지 않는다")
        var changed = key
        changed.revision = 2
        XCTAssertEqual(read(10.32, key: changed), "4", "기록이 바뀌면 바로 다시 계산한다")
    }

    // MARK: - Weather status

    func testWeatherStatusRecordsFailureKindAndClearsOnSuccess() {
        var status = WeatherServiceStatus()
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertNil(status.latestFailure)

        XCTAssertTrue(status.recordFailure(.authentication, at: t0))
        XCTAssertEqual(status.latestFailure, .authentication)
        // 같은 종류의 실패가 이어져도 값은 바뀌지 않는다.
        XCTAssertFalse(status.recordFailure(.authentication, at: t0.addingTimeInterval(30)))
        XCTAssertEqual(status.failureAt, t0)
        // 종류가 바뀌면 갱신한다.
        XCTAssertTrue(status.recordFailure(.general, at: t0.addingTimeInterval(60)))
        XCTAssertEqual(status.latestFailure, .general)

        XCTAssertTrue(status.recordSuccess(at: t0.addingTimeInterval(120)))
        XCTAssertNil(status.latestFailure)
        XCTAssertEqual(status.lastSuccessAt, t0.addingTimeInterval(120))
    }

    func testWeatherStatusSuccessIsNotRepublishedWithinInterval() {
        var status = WeatherServiceStatus()
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        XCTAssertTrue(status.recordSuccess(at: t0))
        XCTAssertFalse(status.recordSuccess(at: t0.addingTimeInterval(10)))
        XCTAssertTrue(status.recordSuccess(at: t0.addingTimeInterval(
            WeatherServiceStatus.successRefreshInterval + 1
        )))
        // 실패가 있었다면 곧바로 성공으로 되돌린다.
        _ = status.recordFailure(.general, at: t0.addingTimeInterval(100))
        XCTAssertTrue(status.recordSuccess(at: t0.addingTimeInterval(101)))
        XCTAssertNil(status.failure)
    }

    func testWeatherFailureKindClassifiesAuthenticationError() {
        XCTAssertEqual(
            WeatherFailureKind.kind(for: WeatherContextServiceError.authenticationFailed),
            .authentication
        )
        XCTAssertEqual(
            WeatherFailureKind.kind(for: WeatherContextServiceError.temporarilyUnavailable),
            .general
        )
        XCTAssertEqual(WeatherFailureKind.kind(for: URLError(.notConnectedToInternet)), .general)
    }

    func testWeatherKitJWTFailureIsDetectedEvenWhenWrapped() {
        let inner = NSError(
            domain: "WeatherDaemon.WDSJWTAuthenticatorServiceListener.Errors",
            code: 2
        )
        let wrapped = NSError(
            domain: "WeatherKit.WeatherError",
            code: 2,
            userInfo: [NSUnderlyingErrorKey: inner]
        )
        XCTAssertTrue(AppleWeatherContextService.isWeatherKitAuthenticationFailure(inner))
        XCTAssertTrue(AppleWeatherContextService.isWeatherKitAuthenticationFailure(wrapped))
        XCTAssertFalse(AppleWeatherContextService.isWeatherKitAuthenticationFailure(
            NSError(domain: NSURLErrorDomain, code: -1009)
        ))
    }

    func testWeatherAuthenticationRetryIsFifteenMinutes() {
        XCTAssertEqual(AppleWeatherContextService.authenticationRetryInterval, 15 * 60)
        XCTAssertEqual(
            WeatherContextServiceError.authenticationFailed.message(preference: .korean),
            "Apple 날씨(WeatherKit) 인증에 실패했습니다."
        )
        XCTAssertEqual(
            WeatherContextServiceError.authenticationFailed.message(preference: .english),
            "Apple Weather (WeatherKit) authentication failed."
        )
    }

    func testWeatherNoticeAppearsOnlyWhenNoWeatherAndLatestAttemptFailed() {
        var status = WeatherServiceStatus()
        let t0 = Date(timeIntervalSince1970: 3_000_000)
        XCTAssertNil(MapHomeWeatherNoticePolicy.notice(status: status, hasDisplayableWeather: false))

        _ = status.recordFailure(.authentication, at: t0)
        XCTAssertEqual(
            MapHomeWeatherNoticePolicy.notice(status: status, hasDisplayableWeather: false),
            .authenticationFailed
        )
        XCTAssertNil(MapHomeWeatherNoticePolicy.notice(status: status, hasDisplayableWeather: true))

        var general = WeatherServiceStatus()
        _ = general.recordFailure(.general, at: t0)
        XCTAssertEqual(
            MapHomeWeatherNoticePolicy.notice(status: general, hasDisplayableWeather: false),
            .unreachable
        )

        _ = status.recordSuccess(at: t0.addingTimeInterval(5))
        XCTAssertNil(MapHomeWeatherNoticePolicy.notice(status: status, hasDisplayableWeather: false))
    }

    // MARK: - Weather rail with data

    func testWeatherRailShowsCompleteContextsForTheSelectedDay() throws {
        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        let current = weather(at: day.addingTimeInterval(9 * 3_600), symbol: "sun.max", celsius: 20)
        var forecast = weather(at: day.addingTimeInterval(12 * 3_600), symbol: "cloud", celsius: 15)
        forecast.isForecast = true
        var stale = weather(at: day.addingTimeInterval(15 * 3_600), symbol: "cloud.rain", celsius: 10)
        stale.isStale = true

        let complete = [current, forecast, stale].filter(MapHomeWeatherDisplayPolicy.isComplete)
        XCTAssertEqual(complete.count, 2, "오래된 값은 레일에 올리지 않는다")
        let spans = MapHomeWeatherTimelineMath.persistentSpans(
            for: day,
            contexts: complete,
            calendar: calendar,
            minimumTemperatureChangeCelsius: MapHomeWeatherTimelineMath.fullDayTemperatureChangeCelsius
        )
        XCTAssertEqual(spans.count, 2)
        XCTAssertEqual(spans[0].span.start, day.addingTimeInterval(9 * 3_600))
        XCTAssertEqual(spans[0].span.end, day.addingTimeInterval(12 * 3_600))
        XCTAssertEqual(spans[1].span.end, day.addingTimeInterval(24 * 3_600))
    }

    /// 캐시를 거쳐도 값이 같고, 날씨 값이나 날이 바뀌면 새로 계산한다(LGS1115A01).
    @MainActor
    func testCachedWeatherSpansMatchFreshOnesAndFollowChanges() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let day = calendar.date(from: DateComponents(year: 2031, month: 4, day: 2))!
        let first = [weather(at: day.addingTimeInterval(9 * 3_600), symbol: "sun.max", celsius: 12)]
        let second = first + [weather(at: day.addingTimeInterval(13 * 3_600), symbol: "cloud.rain", celsius: 7)]
        func starts(_ spans: [(context: WeatherContext, span: TimeSpan)]) -> [Date] { spans.map(\.span.start) }
        for contexts in [first, first, second, first] {
            XCTAssertEqual(
                starts(MapHomeWeatherTimelineMath.cachedPersistentSpans(for: day, contexts: contexts, calendar: calendar)),
                starts(MapHomeWeatherTimelineMath.persistentSpans(for: day, contexts: contexts, calendar: calendar))
            )
        }
        let nextDay = day.addingTimeInterval(86_400)
        XCTAssertEqual(
            starts(MapHomeWeatherTimelineMath.cachedPersistentSpans(for: nextDay, contexts: second, calendar: calendar)),
            starts(MapHomeWeatherTimelineMath.persistentSpans(for: nextDay, contexts: second, calendar: calendar))
        )
    }

    /// 날짜와 무관한 구간 묶음을 한 번 만들고 그날 몫만 자른 값이, 예전처럼 날마다 끝까지 훑어 자른 값과 같다(PRF1213A07).
    /// 여러 날에 걸친 무작위 날씨(같은 분·예보·온도 오르내림)로 앞뒤 날을 오가며 본다.
    @MainActor
    func testWeatherRailDaySliceMatchesFullScanAcrossDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let firstDay = calendar.date(from: DateComponents(year: 2031, month: 4, day: 2))!
        let symbols = ["sun.max", "cloud", "cloud.rain", "cloud.sun"]
        func key(_ spans: [(context: WeatherContext, span: TimeSpan)]) -> [String] {
            spans.map { "\($0.context.id)|\($0.context.symbolName)|\($0.span.start.timeIntervalSince1970)|\($0.span.end.timeIntervalSince1970)" }
        }
        // 예전 자르기: 모든 구간을 앞에서부터 본다.
        func fullScan(_ runs: [MapHomeWeatherTimelineMath.DisplayRun], day: Date) -> [(context: WeatherContext, span: TimeSpan)] {
            let dayStart = calendar.startOfDay(for: day)
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart)!
            return runs.enumerated().compactMap { index, run in
                let next = index + 1 < runs.count ? runs[index + 1].start : dayEnd
                let start = max(run.start, dayStart)
                let end = min(max(next, run.start.addingTimeInterval(1)), dayEnd)
                guard start < end, start < dayEnd, end > dayStart else { return nil }
                return (context: run.context, span: TimeSpan(start: start, end: end))
            }
        }
        for round in 0..<12 {
            var rng = WeatherRailSeededGenerator(state: UInt64(round) &+ 7)
            var contexts: [WeatherContext] = []
            var minute = Int.random(in: 0...600, using: &rng)
            while minute < 5 * 1_440 {
                var value = weather(
                    at: firstDay.addingTimeInterval(TimeInterval(minute * 60 + Int.random(in: 0...59, using: &rng))),
                    symbol: symbols.randomElement(using: &rng)!,
                    celsius: Double(Int.random(in: 5...12, using: &rng))
                )
                value.isForecast = Int.random(in: 0..<5, using: &rng) == 0
                contexts.append(value)
                minute += [0, 1, 20, 60, 180, 700].randomElement(using: &rng)!
            }
            contexts.shuffle(using: &rng)
            for change in [0, MapHomeWeatherTimelineMath.fullDayTemperatureChangeCelsius] {
                let runs = MapHomeWeatherTimelineMath.displayRuns(contexts: contexts, calendar: calendar, minimumTemperatureChangeCelsius: change)
                for offset in [-1, 0, 1, 2, 3, 4, 5, 2, 0, 6] {
                    let day = calendar.date(byAdding: .day, value: offset, to: firstDay)!
                    let expected = key(fullScan(runs, day: day))
                    XCTAssertEqual(key(MapHomeWeatherTimelineMath.spans(of: runs, for: day, calendar: calendar)), expected, "round \(round) day \(offset)")
                    XCTAssertEqual(
                        key(MapHomeWeatherTimelineMath.cachedPersistentSpans(
                            for: day.addingTimeInterval(3_600), contexts: contexts, calendar: calendar,
                            minimumTemperatureChangeCelsius: change
                        )),
                        expected,
                        "round \(round) day \(offset) cached"
                    )
                }
            }
        }
    }

    // MARK: - Home weather badge

    func testHomeWeatherBadgePicksClosestCompleteContextAndRoundsTemperature() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let far = weather(at: now.addingTimeInterval(-3_600), symbol: "cloud", celsius: 10)
        let near = weather(at: now.addingTimeInterval(-300), symbol: "sun.max", celsius: 21.6)
        let badge = try XCTUnwrap(MapHomeHomeWeatherBadgePolicy.badge(from: [far, near], now: now))
        XCTAssertEqual(badge.symbolName, "sun.max")
        XCTAssertEqual(badge.temperatureText, "22°")
        let cold = weather(at: now, symbol: "snowflake", celsius: -2.6)
        XCTAssertEqual(
            try XCTUnwrap(MapHomeHomeWeatherBadgePolicy.badge(from: [cold], now: now)).temperatureText,
            "-3°"
        )
    }

    func testHomeWeatherBadgeIsHiddenWithoutFreshCompleteData() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(MapHomeHomeWeatherBadgePolicy.badge(from: [], now: now))
        var stale = weather(at: now, symbol: "sun.max", celsius: 20)
        stale.isStale = true
        XCTAssertNil(MapHomeHomeWeatherBadgePolicy.badge(from: [stale], now: now))
        let old = weather(
            at: now.addingTimeInterval(-MapHomeHomeWeatherBadgePolicy.maximumAge - 60),
            symbol: "sun.max",
            celsius: 20
        )
        XCTAssertNil(MapHomeHomeWeatherBadgePolicy.badge(from: [old], now: now))
        var noFetch = weather(at: now, symbol: "sun.max", celsius: 20)
        noFetch.fetchedAt = nil
        XCTAssertNil(MapHomeHomeWeatherBadgePolicy.badge(from: [noFetch], now: now))
    }

    func testHomeWeatherBadgePrefersObservationOverForecastAtSameTime() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var forecast = weather(at: now, symbol: "cloud", celsius: 10)
        forecast.isForecast = true
        let observed = weather(at: now, symbol: "sun.max", celsius: 12)
        let badge = try XCTUnwrap(MapHomeHomeWeatherBadgePolicy.badge(from: [forecast, observed], now: now))
        XCTAssertEqual(badge.symbolName, "sun.max")
    }

    func testWeatherSymbolFallsBackToConditionWhenProviderSymbolIsEmpty() {
        func symbol(_ condition: String, _ provided: String = "") -> String {
            MapHomeHomeWeatherBadgePolicy.symbolName(for: WeatherContext(
                observedAt: .now, condition: condition, symbolName: provided, temperatureCelsius: 1
            ))
        }
        XCTAssertEqual(symbol("rain", "cloud.heavyrain.fill"), "cloud.heavyrain.fill")
        XCTAssertEqual(symbol("clear"), "sun.max")
        XCTAssertEqual(symbol("partlyCloudy"), "cloud.sun")
        XCTAssertEqual(symbol("mostlyCloudy"), "cloud")
        XCTAssertEqual(symbol("heavyRain"), "cloud.rain")
        XCTAssertEqual(symbol("thunderstorms"), "cloud.bolt.rain")
        XCTAssertEqual(symbol("flurries"), "cloud.snow")
        XCTAssertEqual(symbol("foggy"), "cloud.fog")
        XCTAssertEqual(symbol("???"), "cloud")
    }

    // MARK: - Route speed gradient

    func testPlaybackSpeedUsesNeighbouringPointsWhenNoTravelSegmentExists() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        func reading(_ offset: TimeInterval, longitude: Double, speed: Double? = nil) -> SensorReading {
            var value = SensorReading(timestamp: base.addingTimeInterval(offset))
            value.point = GeoPoint(latitude: 37.5, longitude: longitude, altitude: 0,
                                   horizontalAccuracy: 5, verticalAccuracy: 5)
            value.speedMetersPerSecond = speed
            return value
        }
        // 위도 37.5°에서 경도 0.001° ≈ 88m. 60초에 약 88m → 약 1.5m/s(걷기).
        let walking = [reading(0, longitude: 127.000), reading(60, longitude: 127.001)]
        let slow = MapHomePlaybackSpeed.speed(at: base.addingTimeInterval(30), travel: [], readings: walking)
        XCTAssertEqual(try XCTUnwrap(slow), 88.0 / 60.0, accuracy: 0.3)
        // 60초에 약 8.8km → 약 147m/s는 거리 비례 줌의 상한을 넘는 빠른 이동.
        let fast = [reading(0, longitude: 127.0), reading(60, longitude: 127.1)]
        XCTAssertGreaterThan(
            try XCTUnwrap(MapHomePlaybackSpeed.speed(at: base.addingTimeInterval(30), travel: [], readings: fast)), 30
        )
        // 제자리: 같은 좌표 두 점은 0, 한쪽 점만 있으면 가까운 센서 속도, 둘 다 멀면 nil.
        let still = [reading(0, longitude: 127.0), reading(600, longitude: 127.0)]
        XCTAssertEqual(MapHomePlaybackSpeed.speed(at: base.addingTimeInterval(300), travel: [], readings: still), 0)
        let single = [reading(0, longitude: 127.0, speed: 1.2)]
        XCTAssertEqual(MapHomePlaybackSpeed.speed(at: base.addingTimeInterval(60), travel: [], readings: single), 1.2)
        XCTAssertNil(MapHomePlaybackSpeed.speed(at: base.addingTimeInterval(600), travel: [], readings: single))
        XCTAssertNil(MapHomePlaybackSpeed.speed(at: base, travel: [], readings: []))
    }

    /// 재생 드라이버의 색인 속도는 선형 탐색과 같은 값을 낸다(PRF1101A01).
    func testPlaybackLookupSpeedMatchesLinearScan() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        var readings: [SensorReading] = []
        for index in 0..<400 {
            var value = SensorReading(timestamp: base.addingTimeInterval(Double(index / 2) * 7))
            if index % 5 != 0 {
                value.point = GeoPoint(latitude: 37.5, longitude: 127 + Double(index) * 0.0001, altitude: 0,
                                       horizontalAccuracy: 5, verticalAccuracy: 5)
            }
            value.speedMetersPerSecond = Double(index % 7)
            readings.append(value)
        }
        let lookup = MapHomePlaybackLookup(readings: readings, travel: [], places: [])
        for offset in stride(from: -30.0, through: 1_500, by: 3.5) {
            let date = base.addingTimeInterval(offset)
            XCTAssertEqual(
                lookup.speed(at: date),
                MapHomePlaybackSpeed.speed(at: date, travel: [], readings: readings),
                "offset \(offset)"
            )
        }
        XCTAssertNil(MapHomePlaybackLookup(readings: [], travel: [], places: []).speed(at: base))
    }

    /// 카메라가 그대로면 바뀐 마커만 다시 투영하고, 화면에서 멀리 벗어난 발자국은 건너뛴다(PRF1101A01).
    func testMarkerProjectorReprojectsOnlyChangedMarkersAndCullsFarPawprints() {
        var projector = MapHomeMarkerProjector()
        let camera = MapHomeMarkerProjector.Camera(
            latitude: 37.5, longitude: 127, altitude: 1_000, heading: 0, pitch: 0, size: CGSize(width: 390, height: 844)
        )
        let visible = MapHomeMarkerProjector.Bounds(south: 37.49, west: 126.99, north: 37.51, east: 127.01)
        func marker(_ id: String, _ latitude: Double, _ longitude: Double) -> MapHomeVectorMarker {
            MapHomeVectorMarker(id: id, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        }
        let project: (CLLocationCoordinate2D) -> CGPoint = { CGPoint(x: $0.longitude * 1_000, y: $0.latitude * 1_000) }
        var markers = [
            marker("displayed-location", 38.5, 128), // 화면 밖이어도 늘 투영
            marker("pawprint-0", 37.5, 127),
            marker("pawprint-1", 38.5, 128), // 멀리 벗어난 발자국은 건너뜀
        ]
        let first = projector.points(markers: markers, camera: camera, visible: visible, project: project)
        XCTAssertEqual(projector.lastProjectionCount, 2)
        XCTAssertNotNil(first["displayed-location"])
        XCTAssertNotNil(first["pawprint-0"])
        XCTAssertNil(first["pawprint-1"])

        markers[1] = marker("pawprint-0", 37.501, 127)
        let second = projector.points(markers: markers, camera: camera, visible: visible, project: project)
        XCTAssertEqual(projector.lastProjectionCount, 1, "카메라가 같으면 바뀐 마커만")
        XCTAssertEqual(second["pawprint-0"], project(markers[1].coordinate))
        XCTAssertEqual(second["displayed-location"], first["displayed-location"])

        var moved = camera
        moved.longitude += 0.001
        _ = projector.points(markers: markers, camera: moved, visible: visible, project: project)
        XCTAssertEqual(projector.lastProjectionCount, 2, "카메라가 움직이면 보이는 것 전부 다시")
    }

    func testContentRevisionChangesWithAnyField() {
        let base = MapHomeContentRevision.of("route", true, 3, 0.5)
        XCTAssertEqual(base, MapHomeContentRevision.of("route", true, 3, 0.5))
        XCTAssertNotEqual(base, MapHomeContentRevision.of("route", false, 3, 0.5))
        XCTAssertNotEqual(base, MapHomeContentRevision.of("route", true, 3, 0.6))
    }

    func testMapFrameRateIsMaximumOnlyWhileMoving() {
        XCTAssertEqual(MapHomeMapFrameRate.preferred(isMoving: true), .maximum)
        XCTAssertEqual(MapHomeMapFrameRate.preferred(isMoving: false), .default)
    }

    func testForegroundLocationRelaxesWhenStationary() {
        XCTAssertTrue(ForegroundLiveLocationPolicy.isStationary(motionIsStationary: true, speed: 0.2))
        XCTAssertFalse(ForegroundLiveLocationPolicy.isStationary(motionIsStationary: true, speed: 1.5))
        XCTAssertFalse(ForegroundLiveLocationPolicy.isStationary(motionIsStationary: false, speed: nil))
        XCTAssertEqual(ForegroundLiveLocationPolicy.accuracy(stationary: true).distanceFilter, 15)
        XCTAssertEqual(ForegroundLiveLocationPolicy.accuracy(stationary: false).distanceFilter, 5)
    }

    func testDeviceMotionBatchFlushesFirstSampleThenOncePerInterval() {
        let batch = DeviceMotionBatch(flushInterval: 1)
        let zero = SensorVector3(x: 0, y: 0, z: 0)
        let sample = DeviceMotionSnapshot(
            gravity: zero, userAcceleration: zero, rotationRate: zero, attitudeRadians: zero,
            magneticFieldMicroteslas: zero, magneticFieldAccuracy: 0, headingDegrees: nil
        )
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(batch.append(sample, at: start)?.count, 1)
        XCTAssertNil(batch.append(sample, at: start.addingTimeInterval(0.25)))
        XCTAssertNil(batch.append(sample, at: start.addingTimeInterval(0.5)))
        XCTAssertEqual(batch.append(sample, at: start.addingTimeInterval(1))?.count, 3)
    }

    func testDayTravelSummaryGroupsByModeAndSortsByDistance() {
        func segment(_ mode: TravelMode, _ meters: Double) -> TravelSegment {
            TravelSegment(
                mode: mode,
                span: TimeSpan(start: .now, end: .now.addingTimeInterval(60)),
                distanceMeters: meters,
                confidence: .high,
                evidence: [],
                isConfirmed: true
            )
        }
        let entries = MapHomeDayTravelSummary.entries(from: [
            segment(.walking, 400), segment(.subway, 12_300), segment(.walking, 650),
            segment(.cycling, 5), segment(.car, .nan),
        ])
        XCTAssertEqual(entries.map(\.mode), [.subway, .walking])
        XCTAssertEqual(entries[1].meters, 1_050, accuracy: 0.001)
        XCTAssertEqual(AppRegion.current.distanceText(meters: 1_050), "1.1 km")
        XCTAssertEqual(AppRegion.current.distanceText(meters: 420), "420 m")
    }

    private func photo(_ id: String, minute: Double, lat: Double, lon: Double, hidden: Bool = false) -> PhotoMoment {
        let day = Calendar.autoupdatingCurrent.startOfDay(for: .now)
        return PhotoMoment(
            id: id,
            capturedAt: day.addingTimeInterval(minute * 60),
            pixelWidth: 10,
            pixelHeight: 10,
            isFavorite: false,
            isHiddenFromTimeline: hidden,
            location: GeoPoint(latitude: lat, longitude: lon, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5),
            linkedPlanID: nil,
            linkedPlaceID: nil
        )
    }

    func testPawprintWindowedSpeedIgnoresSingleSampleJitter() {
        // 1초 간격으로 10 m씩(10 m/s) 가다가 한 점만 튄 경로.
        let route = makeRoute(stepsMeters: Array(repeating: 10.0, count: 120))
        var coordinates = route.coordinates
        coordinates[60].latitude += 0.0005
        let jittered = MapHomePawprintSpeedColor.windowedSpeed(
            coordinates: coordinates, timestamps: route.timestamps, index: 60
        )
        let clean = MapHomePawprintSpeedColor.windowedSpeed(
            coordinates: route.coordinates, timestamps: route.timestamps, index: 60
        )
        let instant = MapHomePawprintSpeedColor.speed(
            from: coordinates[60], at: route.timestamps[60],
            to: coordinates[61], at: route.timestamps[61]
        )
        XCTAssertEqual(try XCTUnwrap(clean), 10, accuracy: 1)
        XCTAssertLessThan(abs(try XCTUnwrap(jittered) - 10), abs(try XCTUnwrap(instant) - 10))
        // 같은 점은 경로가 더 길어져도(재생 진행) 같은 속도를 낸다.
        let shorter = MapHomePawprintSpeedColor.windowedSpeed(
            coordinates: Array(route.coordinates.prefix(100)),
            timestamps: Array(route.timestamps.prefix(100)), index: 60
        )
        XCTAssertEqual(try XCTUnwrap(shorter), try XCTUnwrap(clean), accuracy: 0.001)
    }

    func testMediaRequestCancelledOnceBeforeOrAfterIDArrives() {
        let cancelled = Mutex<[Int32]>([])
        let early = LockedRequestID { id in cancelled.withLock { $0.append(id) } }
        early.cancel()
        early.set(1)
        early.cancel()
        let late = LockedRequestID { id in cancelled.withLock { $0.append(id) } }
        late.set(2)
        late.cancel()
        late.cancel()
        XCTAssertEqual(cancelled.withLock { $0 }, [1, 2])
    }

    func testPhotoClustersGroupNearbyAndIgnoreHiddenOrUnlocated() {
        var noLocation = photo("n", minute: 5, lat: 0, lon: 0)
        noLocation.location = nil
        let moments = [
            photo("a", minute: 60, lat: 37.5000, lon: 127.0000),
            photo("b", minute: 70, lat: 37.5002, lon: 127.0000),
            photo("c", minute: 80, lat: 37.6000, lon: 127.1000),
            photo("h", minute: 90, lat: 37.5000, lon: 127.0000, hidden: true),
            noLocation,
        ]
        let clusters = MapHomePhotoPolicy.clusters(from: moments, radiusMeters: 100)
        XCTAssertEqual(clusters.map(\.count), [2, 1])
        XCTAssertEqual(clusters[0].moments.map(\.id), ["a", "b"])
        XCTAssertGreaterThan(
            MapHomePhotoPolicy.clusterRadiusMeters(cameraDistance: 20_000),
            MapHomePhotoPolicy.clusterRadiusMeters(cameraDistance: 500)
        )
    }

    @MainActor
    func testPhotoClusterCacheTracksHiddenStateAndCaptureTime() throws {
        let cache = MapHomePhotoClusterCache()
        var moment = photo("sample", minute: 600, lat: 0, lon: 0)
        let first = try XCTUnwrap(cache.clusters(for: [moment], radiusMeters: 50).first)
        moment.capturedAt.addTimeInterval(3600)
        let changed = try XCTUnwrap(cache.clusters(for: [moment], radiusMeters: 50).first)
        XCTAssertNotEqual(first, changed)
        XCTAssertEqual(changed.moments.first?.capturedAt, moment.capturedAt)
        moment.isHiddenFromTimeline = true
        XCTAssertTrue(cache.clusters(for: [moment], radiusMeters: 50).isEmpty)
        moment.isHiddenFromTimeline = false
        XCTAssertEqual(cache.clusters(for: [moment], radiusMeters: 50), [changed])
    }

    func testPhotoHighlightUsesNearestAndKeepsFirstOnTie() throws {
        let cluster = try XCTUnwrap(MapHomePhotoPolicy.clusters(from: [
            photo("first", minute: 600, lat: 0, lon: 0),
            photo("second", minute: 620, lat: 0, lon: 0)
        ], radiusMeters: 50).first)
        XCTAssertEqual(MapHomePhotoPolicy.highlightedCover(cluster, selectedMinute: 610)?.id, "first")
        XCTAssertEqual(MapHomePhotoPolicy.highlightedCover(cluster, selectedMinute: 650)?.id, "second")
        XCTAssertNil(MapHomePhotoPolicy.highlightedCover(cluster, selectedMinute: 651))
    }

    func testPhotoHighlightAndPlaybackWindow() throws {
        let cluster = try XCTUnwrap(MapHomePhotoPolicy.clusters(
            from: [photo("a", minute: 600, lat: 37.5, lon: 127.0)], radiusMeters: 50
        ).first)
        XCTAssertEqual(MapHomePhotoPolicy.highlightedCover(cluster, selectedMinute: 625)?.id, "a")
        XCTAssertNil(MapHomePhotoPolicy.highlightedCover(cluster, selectedMinute: 640))
        XCTAssertTrue(MapHomePhotoPolicy.playbackVisibleMoments(in: cluster, playbackMinute: 590).isEmpty)
        XCTAssertEqual(MapHomePhotoPolicy.playbackVisibleMoments(in: cluster, playbackMinute: 610).count, 1)
        XCTAssertTrue(MapHomePhotoPolicy.playbackVisibleMoments(in: cluster, playbackMinute: 640).isEmpty)
    }

    func testRecordingLayersDefaultsAndRoundTrip() {
        let defaults = MapHomeRecordingLayers(rawValue: "")
        XCTAssertFalse(defaults.cat)
        XCTAssertTrue(defaults.routes)
        XCTAssertFalse(defaults.mapMemos)
        var changed = defaults
        changed.cat = true
        changed.timeSidebar = false
        XCTAssertEqual(MapHomeRecordingLayers(rawValue: changed.rawValue), changed)
        XCTAssertEqual(MapHomeRecordingLayers(rawValue: "not json"), defaults)
    }

    func testRecordingLayersCounterWidgetKeepsStoredSalaryKey() {
        XCTAssertTrue(MapHomeRecordingLayers(rawValue: "{}").counterWidget)
        XCTAssertFalse(MapHomeRecordingLayers(rawValue: #"{"salary":false}"#).counterWidget)
        var changed = MapHomeRecordingLayers()
        changed.counterWidget = false
        XCTAssertTrue(changed.rawValue.contains(#""salary":false"#))
        XCTAssertEqual(MapHomeRecordingLayers(rawValue: changed.rawValue), changed)
    }

    // MARK: - 받아쓰기 엔진 고르기 · Cohere Nano (CTR1208A02)

    /// Cohere를 골랐어도 모델이 없거나 모르는 언어면 Apple 인식으로 돌아간다.
    func testDictationEngineFallsBackToAppleWithoutModelOrLanguage() {
        XCTAssertEqual(DictationCohere.languageCode(forLocale: "ko-KR"), "ko")
        XCTAssertEqual(DictationCohere.languageCode(forLocale: "zh_Hans_CN"), "zh")
        XCTAssertNil(DictationCohere.languageCode(forLocale: "th-TH"))
        XCTAssertEqual(DictationCohere.engine(preference: .cohereNano, modelsReady: true, languageCode: "ko"), .cohereNano)
        XCTAssertEqual(DictationCohere.engine(preference: .cohereNano, modelsReady: false, languageCode: "ko"), .apple)
        XCTAssertEqual(DictationCohere.engine(preference: .cohereNano, modelsReady: true, languageCode: nil), .apple)
        XCTAssertEqual(DictationCohere.engine(preference: .apple, modelsReady: true, languageCode: "ko"), .apple)
        XCTAssertEqual(DictationEnginePreference(rawValue: "") ?? .apple, .apple)
    }

    /// 48kHz 소리는 세 표본씩 평균 내 16kHz가 되고, 이미 16kHz면 그대로다.
    func testDictationResamplingAveragesDownToSixteenKilohertz() {
        let source: [Float] = [0, 3, 6, 9, 12, 15, 1, 1, 1]
        XCTAssertEqual(DictationCohere.resampled(source, from: 48_000), [3, 12, 1])
        XCTAssertEqual(DictationCohere.resampled(source, from: 16_000), source)
        XCTAssertEqual(DictationCohere.resampled([], from: 48_000), [])
        XCTAssertEqual(DictationCohere.resampled([Float](repeating: 0.5, count: 44_100), from: 44_100).count, 16_000)
    }

    /// 새 소리가 쌓였을 때만 다시 받아 적고, 구간이 길어지면 확정한 글자 뒤로 이어 간다.
    func testDictationCohereWindowDecodesCommitsAndJoins() {
        var window = DictationCohereWindow()
        let rate = 16_000.0
        XCTAssertFalse(window.shouldDecode(sampleCount: 8_000, sampleRate: rate)) // 0.5초: 너무 짧다
        XCTAssertTrue(window.shouldDecode(sampleCount: 16_000, sampleRate: rate))
        XCTAssertTrue(window.receive(" 어제 이동 거리는 ", sampleCount: 16_000, sampleRate: rate))
        XCTAssertEqual(window.text, "어제 이동 거리는")
        XCTAssertFalse(window.shouldDecode(sampleCount: 17_000, sampleRate: rate)) // 새 소리 0.06초
        XCTAssertFalse(window.receive("어제 이동 거리는", sampleCount: 24_000, sampleRate: rate)) // 글자가 그대로면 침묵으로 본다
        XCTAssertFalse(window.shouldCommit(sampleCount: 24_000, sampleRate: rate))
        XCTAssertTrue(window.shouldCommit(sampleCount: Int(rate * 28), sampleRate: rate))
        window.commit()
        XCTAssertTrue(window.shouldDecode(sampleCount: 16_000, sampleRate: rate)) // 새 구간은 처음부터 센다
        XCTAssertTrue(window.receive("얼마야", sampleCount: 16_000, sampleRate: rate))
        XCTAssertEqual(window.text, "어제 이동 거리는 얼마야")
        XCTAssertTrue(window.receive("", sampleCount: 20_000, sampleRate: rate))
        XCTAssertEqual(window.text, "어제 이동 거리는")
    }

    /// 모델은 세 파일이 모두 있을 때만 준비된 것으로 보고, 여유 공간이 모자라면 받지 않는다.
    func testDictationModelNeedsAllFilesAndFreeSpace() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-model-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNil(DictationModelStore.modelDirectory(root: root))
        let folder = root.appendingPathComponent(DictationModelStore.folderName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in DictationModelStore.requiredFiles.dropLast() {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        XCTAssertNil(DictationModelStore.modelDirectory(root: root))
        try Data().write(to: folder.appendingPathComponent(DictationModelStore.requiredFiles.last!))
        XCTAssertEqual(DictationModelStore.modelDirectory(root: root)?.standardizedFileURL, folder.standardizedFileURL)
        XCTAssertFalse(DictationModelStore.hasRoom(freeBytes: 1_000_000_000))
        XCTAssertTrue(DictationModelStore.hasRoom(freeBytes: 2_000_000_000))
        XCTAssertTrue(DictationModelStore.hasRoom(freeBytes: nil))
    }

    /// 탭이 모은 소리에서 확정한 구간만 버리고, 그 사이 들어온 소리는 남긴다.
    func testDictationSampleBoxDropsOnlyCommittedSamples() {
        let box = DictationSampleBox()
        [Float](repeating: 1, count: 4).withUnsafeBufferPointer { box.append($0) }
        let taken = box.snapshot().count
        [Float](repeating: 2, count: 2).withUnsafeBufferPointer { box.append($0) }
        box.dropFirst(taken)
        XCTAssertEqual(box.snapshot(), [2, 2])
        box.dropFirst(10)
        XCTAssertEqual(box.snapshot(), [])
    }

    // MARK: - 메모 받아쓰기

    /// 구간이 바뀐 뒤 새 구간이 앞 구간 끝말을 다시 들려줘도 한 번만 남는다(VOI1126A01).
    func testDictationSegmentRepeatingTailIsNotDoubled() {
        var transcript = MapHomeDictationTranscript()
        for partial in ["어제 이동거리는", "얼마", "이동거리는 얼마야"] { transcript.receive(partial) }
        XCTAssertEqual(transcript.text, "어제 이동거리는 얼마야")
        transcript.receive("어제 이동거리는 얼마야")
        XCTAssertEqual(transcript.text, "어제 이동거리는 얼마야")
        transcript.commitSegment()
        XCTAssertEqual(transcript.text, "어제 이동거리는 얼마야")
    }

    func testDictationKeepsRepeatsThatAreNotTheSameWords() {
        for (partials, expected) in [
            (["점심 12000원", "저", "12000원 저녁"], "점심 12000원 12000원 저녁"),
            (["내일 회의 자료", "예", "회의 자료실 예약"], "내일 회의 자료 회의 자료실 예약"),
        ] {
            var transcript = MapHomeDictationTranscript()
            for partial in partials { transcript.receive(partial) }
            XCTAssertEqual(transcript.text, expected)
        }
    }

    func testDictationRepeatedPartialsDoNotDuplicate() {
        var transcript = MapHomeDictationTranscript()
        for partial in ["오늘", "오늘 회의", "오늘 회의", "오늘 회의는", "오늘 회의는"] {
            transcript.receive(partial)
        }
        XCTAssertEqual(transcript.text, "오늘 회의는")
    }

    func testDictationRevisedPartialReplacesInsteadOfAppending() {
        var transcript = MapHomeDictationTranscript()
        for partial in ["오늘 회의는", "오늘의 회의는", "오늘의 회의는 열시", "오늘 회의는 열 시에"] {
            transcript.receive(partial)
        }
        XCTAssertEqual(transcript.text, "오늘 회의는 열 시에")
        XCTAssertEqual(transcript.committed, "")
    }

    func testDictationShortFirstPartialIsRevisedNotKept() {
        var transcript = MapHomeDictationTranscript()
        transcript.receive("네")
        transcript.receive("내일 회의")
        XCTAssertEqual(transcript.text, "내일 회의")
    }

    func testDictationSegmentResetContinuesInOrder() {
        var transcript = MapHomeDictationTranscript()
        transcript.receive("오늘 회의는 열시")
        transcript.receive("그리고")
        transcript.receive("그리고 점심은")
        XCTAssertEqual(transcript.text, "오늘 회의는 열시 그리고 점심은")
    }

    func testDictationContinuesAfterRecognizerRestart() {
        var transcript = MapHomeDictationTranscript()
        transcript.receive("첫 문장")
        transcript.commitSegment()
        XCTAssertEqual(transcript.text, "첫 문장")
        transcript.receive("둘째")
        transcript.receive("둘째 문장")
        transcript.receive("둘째 문장")
        XCTAssertEqual(transcript.text, "첫 문장 둘째 문장")
    }

    func testDictationWholeTranscriptAfterResetDoesNotDuplicate() {
        var transcript = MapHomeDictationTranscript()
        transcript.receive("오늘 회의는 열시")
        transcript.receive("그리고 점심은")
        transcript.receive("오늘 회의는 열시 그리고 점심은")
        XCTAssertEqual(transcript.text, "오늘 회의는 열시 그리고 점심은")
    }

    func testDictationBaseKeepsMemoBeforeStart() {
        XCTAssertEqual(MapHomeDictationTranscript.base(from: ""), "")
        XCTAssertEqual(MapHomeDictationTranscript.base(from: "장보기"), "장보기 ")
        XCTAssertEqual(MapHomeDictationTranscript.base(from: "장보기\n"), "장보기\n")
    }

    // MARK: - 하루 카드 날짜

    func testDailyCardDayPolicyBlocksFutureDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 9 * 3_600))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 15)))
        let today = calendar.startOfDay(for: now)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))

        XCTAssertEqual(MapHomeDailyCardDayPolicy.clamped(tomorrow, now: now, calendar: calendar), today)
        XCTAssertEqual(MapHomeDailyCardDayPolicy.clamped(yesterday.addingTimeInterval(3_600), now: now, calendar: calendar), yesterday)
        XCTAssertEqual(MapHomeDailyCardDayPolicy.moved(today, by: -1, now: now, calendar: calendar), yesterday)
        XCTAssertEqual(MapHomeDailyCardDayPolicy.moved(yesterday, by: 1, now: now, calendar: calendar), today)
        XCTAssertEqual(MapHomeDailyCardDayPolicy.moved(today, by: 1, now: now, calendar: calendar), today)
        XCTAssertTrue(MapHomeDailyCardDayPolicy.canMoveForward(from: yesterday, now: now, calendar: calendar))
        XCTAssertFalse(MapHomeDailyCardDayPolicy.canMoveForward(from: today, now: now, calendar: calendar))
    }

    /// CARD1022N01: 고르기 목록에 사진 수·메모 수가 있고, 그날 값이 채워진다.
    @MainActor
    func testDailyCardPickerOffersPhotoAndMemoCounts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 9 * 3_600))
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 2, hour: 15)))
        let start = calendar.startOfDay(for: day)
        let memos = [
            ActionMemo(occurredAt: start.addingTimeInterval(3_600), kind: .idea, text: "그날"),
            ActionMemo(occurredAt: start.addingTimeInterval(-3_600), isTimeless: true, kind: .idea, text: "시각 없음", createdAt: start.addingTimeInterval(7_200)),
            ActionMemo(occurredAt: start.addingTimeInterval(-60), kind: .idea, text: "전날")
        ]
        let ids = MapHomeCardMetricOption.all.map(\.id)
        XCTAssertTrue(ids.contains(MapHomeCalendarTimeKind.photos.rawValue))
        XCTAssertTrue(ids.contains(MapHomeCardMetricOption.memosID))
        XCTAssertEqual(Set(ids).count, ids.count)

        let content = MapHomeDailyCardContent(data: .placeholder, values: [:])
            .addingCounts(day: day, memos: memos, photoCount: 5, calendar: calendar)
        XCTAssertEqual(content.values[MapHomeCardMetricOption.memosID], 2)
        XCTAssertEqual(content.values[MapHomeCalendarTimeKind.photos.rawValue], 5)
        let memoOption = try XCTUnwrap(MapHomeCardMetricOption(id: MapHomeCardMetricOption.memosID))
        XCTAssertEqual(memoOption.valueText(2), "2")
        XCTAssertEqual(memoOption.title(.english), "Memos")
        XCTAssertNil(MapHomeCardMetricOption(id: "unknown"))
    }

    /// 시작 화면도 재생 기본 배율(85)이다. 배율 계산 시험은 `TaptionMapHomeKit`으로 옮겼다(PKG1212A03).
    func testStartupCameraStartsAtPlaybackBaselineDistance() {
        XCTAssertEqual(MapHomeStartupCameraPolicy.distance, MapHomePlaybackZoomPolicy.baselineDistance, accuracy: 0.001)
    }

    func testPlaybackZoomModeRoundTripsAndDefaultsToAdaptive() {
        XCTAssertEqual(MapHomePlaybackZoomMode(rawValue: "fixed"), .fixed)
        XCTAssertNil(MapHomePlaybackZoomMode(rawValue: "unknown"))
        XCTAssertEqual(MapHomePlaybackZoomMode.allCases, [.adaptive, .fixed])
        XCTAssertEqual(MapHomePlaybackZoomMode.fixed.koreanTitle, "현재 배율로 고정")
        XCTAssertEqual(MapHomePlaybackZoomMode.adaptive.koreanTitle, "속도에 따라 가변")
    }

    func testLongTripsFitTheWholeRouteAndShortVehicleTripsStayAtBaseline() {
        typealias Plan = MapHomePlaybackZoomPlan
        let base = MapHomePlaybackZoomPolicy.baselineScale
        // 인천→대구: 약 290km, 3시간, 범위 대각선 약 250km. 집(등록 장소)에서 출발해도 85 고정이 아니라 경로 전체 맞춤.
        let trip = Plan(inputs: [.init(
            startMinute: 600, endMinute: 780, mode: .car, speedMetersPerSecond: 27,
            touchesRegisteredPlace: true, distanceMeters: 290_000, extentMeters: 250_000
        )])
        let fit = MapHomePlaybackZoomPolicy.fitScale(forExtentMeters: 250_000)
        XCTAssertEqual(trip.scale(atMinute: 690), fit, accuracy: 0.001, "가운데는 경로 전체 맞춤으로 고정")
        XCTAssertGreaterThan(fit, 15)
        XCTAssertLessThan(fit, 45, "250km 범위는 매우 넓게 본다")
        XCTAssertEqual(trip.scale(atMinute: 601), base, "시작은 85로 확대")
        XCTAssertEqual(trip.scale(atMinute: 779), base, "도착도 85로 확대")
        // 가운데에서는 시간이 지나도 배율이 변하지 않는다(고정).
        XCTAssertEqual(trip.scale(atMinute: 650), trip.scale(atMinute: 720), accuracy: 0.0001)
        // 범위가 더 좁은 긴 이동은 더 가깝게 본다.
        XCTAssertGreaterThan(
            MapHomePlaybackZoomPolicy.fitScale(forExtentMeters: 60_000),
            MapHomePlaybackZoomPolicy.fitScale(forExtentMeters: 250_000)
        )
        XCTAssertEqual(MapHomePlaybackZoomPolicy.fitScale(forExtentMeters: 5_000_000), 35, "하한")
        XCTAssertLessThanOrEqual(MapHomePlaybackZoomPolicy.fitScale(forExtentMeters: 100), 70, "상한")
        // 1km 미만 탈것은 85 고정, 1~50km는 속도 비례.
        let hop = Plan(inputs: [.init(
            startMinute: 0, endMinute: 10, mode: .bus, speedMetersPerSecond: 6,
            touchesRegisteredPlace: false, distanceMeters: 800, extentMeters: 700)])
        XCTAssertEqual(hop.scale(atMinute: 5), base)
        let city = Plan(inputs: [.init(
            startMinute: 0, endMinute: 40, mode: .bus, speedMetersPerSecond: 12,
            touchesRegisteredPlace: false, distanceMeters: 28_800, extentMeters: 20_000)])
        XCTAssertLessThan(city.scale(atMinute: 20), base - 10)
        // 걷기는 거리가 길어도(예: 하루 종일 걷기) 85 고정이다.
        let hike = Plan(inputs: [.init(
            startMinute: 0, endMinute: 600, mode: .walking, speedMetersPerSecond: 1.4,
            touchesRegisteredPlace: false, distanceMeters: 60_000, extentMeters: 40_000)])
        XCTAssertEqual(hike.scale(atMinute: 300), base)
    }

    func testStationaryGovernorZoomsInStepByStepToTheBaseDistance() {
        let governor = MapHomeLiveZoomGovernor()
        var distance = 15_000.0
        var uptime = 100.0
        var steps = 0
        while let next = governor.nextDistance(current: distance, speedMetersPerSecond: 0, uptime: uptime) {
            XCTAssertLessThan(next, distance)
            distance = next
            uptime += MapHomeLiveZoomGovernor.minimumInterval + 0.01
            steps += 1
            XCTAssertLessThan(steps, 40)
        }
        XCTAssertLessThan(abs(log(distance / MapHomePlaybackZoomPolicy.baselineDistance)), MapHomeLiveZoomGovernor.hysteresis)
        XCTAssertLessThan(Double(steps) * MapHomeLiveZoomGovernor.minimumInterval, 45, "약 45초 안에 기본 거리에 닿는다")
    }

    func testGradientColorsFollowThePawprintSpeedScale() {
        XCTAssertEqual(MapHomeRouteSpeedGradient.colorHex(forMetersPerSecond: 0), "#D11F1F")
        XCTAssertEqual(MapHomeRouteSpeedGradient.colorHex(forMetersPerSecond: 150 / 3.6), "#1F1FD1")
        XCTAssertEqual(
            MapHomeRouteSpeedGradient.colorHex(forMetersPerSecond: 500),
            "#1F1FD1",
            "시속 150km를 넘으면 파랑에 머문다"
        )
        XCTAssertEqual(
            MapHomeRouteSpeedGradient.colorHex(forMetersPerSecond: 75 / 3.6), "#1FD11F",
            "중간 속도는 초록: 빨강→초록→파랑을 반씩 나눈다"
        )
        let quarter = MapHomeRouteSpeedGradient.colorHex(forMetersPerSecond: 37.5 / 3.6)
        XCTAssertNotEqual(quarter, "#D11F1F")
        XCTAssertNotEqual(quarter, "#1FD11F")
    }

    func testGradientSplitsSlowThenFastRouteIntoRedThenBluePieces() throws {
        let route = makeRoute(stepsMeters: Array(repeating: 1.0, count: 50) + Array(repeating: 30.0, count: 50))
        let pieces = try XCTUnwrap(MapHomeRouteSpeedGradient.pieces(
            coordinates: route.coordinates,
            timestamps: route.timestamps
        ))
        XCTAssertLessThanOrEqual(pieces.count, MapHomeRouteSpeedGradient.maximumPieces)
        XCTAssertEqual(pieces.first?.startIndex, 0)
        XCTAssertEqual(pieces.last?.endIndex, route.coordinates.count - 1)
        for (earlier, later) in zip(pieces, pieces.dropFirst()) {
            XCTAssertEqual(earlier.endIndex, later.startIndex, "인접 구간은 끝점을 공유해 끊기지 않는다")
            XCTAssertLessThan(earlier.startIndex, earlier.endIndex)
        }
        let first = try XCTUnwrap(pieces.first)
        let last = try XCTUnwrap(pieces.last)
        XCTAssertLessThan(first.speedMetersPerSecond, 3)
        XCTAssertGreaterThan(last.speedMetersPerSecond, 20)
        XCTAssertNotEqual(first.colorHex, last.colorHex)
    }

    func testGradientPieceCountIsCappedAndShortRoutesUseOnePiece() throws {
        let long = makeRoute(stepsMeters: Array(repeating: 2.0, count: 5_000))
        let capped = try XCTUnwrap(MapHomeRouteSpeedGradient.pieces(
            coordinates: long.coordinates, timestamps: long.timestamps
        ))
        XCTAssertLessThanOrEqual(capped.count, MapHomeRouteSpeedGradient.maximumPieces)
        let custom = try XCTUnwrap(MapHomeRouteSpeedGradient.pieces(
            coordinates: long.coordinates, timestamps: long.timestamps, maximumPieces: 8
        ))
        XCTAssertLessThanOrEqual(custom.count, 8)
        let short = makeRoute(stepsMeters: [2, 2])
        XCTAssertEqual(
            MapHomeRouteSpeedGradient.pieces(
                coordinates: short.coordinates, timestamps: short.timestamps
            )?.count,
            1
        )
    }

    func testGradientColorsOfDrawnPiecesDoNotChangeAsRouteGrows() throws {
        let steps = (0..<400).map { Double(1 + ($0 / 40) * 3) }
        let full = makeRoute(stepsMeters: steps)
        let partial = makeRoute(stepsMeters: Array(steps.prefix(250)))
        let fullPieces = try XCTUnwrap(MapHomeRouteSpeedGradient.pieces(
            coordinates: full.coordinates, timestamps: full.timestamps
        ))
        let partialPieces = try XCTUnwrap(MapHomeRouteSpeedGradient.pieces(
            coordinates: partial.coordinates, timestamps: partial.timestamps
        ))
        // 마지막 몇 구간(성장 중인 머리)을 뺀 이미 그린 구간은 색이 같아야 한다.
        for index in 0..<(partialPieces.count - 3) {
            XCTAssertEqual(partialPieces[index].startIndex, fullPieces[index].startIndex)
            XCTAssertEqual(partialPieces[index].colorHex, fullPieces[index].colorHex)
        }
    }

    func testGradientFallsBackToSingleColorWhenSpeedIsUnknown() {
        let route = makeRoute(stepsMeters: [3, 3, 3])
        let sameTime = Array(repeating: route.timestamps[0], count: route.timestamps.count)
        XCTAssertNil(MapHomeRouteSpeedGradient.pieces(
            coordinates: route.coordinates, timestamps: sameTime
        ))
        XCTAssertNil(MapHomeRouteSpeedGradient.pieces(
            coordinates: route.coordinates, timestamps: Array(route.timestamps.dropLast())
        ))
        XCTAssertNil(MapHomeRouteSpeedGradient.pieces(
            coordinates: [route.coordinates[0]], timestamps: [route.timestamps[0]]
        ))
        XCTAssertNil(MapHomeRouteGradientSlicer.slices(
            overlayID: "x", coordinates: route.coordinates, timestamps: sameTime
        ))
    }

    func testGradientFillsPiecesWithoutTimeFromNeighbors() throws {
        let route = makeRoute(stepsMeters: Array(repeating: 2.0, count: 12))
        var timestamps = route.timestamps
        // 가운데 구간(간선 4~7)의 점들이 모두 같은 시각이라 그 구간 속도를 알 수 없다.
        for index in 5...8 { timestamps[index] = timestamps[4] }
        let pieces = try XCTUnwrap(MapHomeRouteSpeedGradient.pieces(
            coordinates: route.coordinates, timestamps: timestamps
        ))
        XCTAssertEqual(pieces.count, 3)
        XCTAssertTrue(pieces.allSatisfy { $0.speedMetersPerSecond.isFinite && $0.speedMetersPerSecond >= 0 })
        XCTAssertEqual(MapHomeRouteSpeedGradient.fillGaps([nil, 4, nil, nil, 6, nil]) ?? [], [4, 4, 4, 4, 6, 6])
        XCTAssertNil(MapHomeRouteSpeedGradient.fillGaps([nil, nil]))
    }

    func testMovingAverageSoftensSuddenColorChange() {
        let smoothed = MapHomeRouteSpeedGradient.movingAverage([0, 0, 30, 0, 0])
        XCTAssertEqual(smoothed.count, 5)
        XCTAssertEqual(smoothed[2], 10, accuracy: 0.0001)
        XCTAssertEqual(smoothed[1], 10, accuracy: 0.0001)
        XCTAssertEqual(smoothed[0], 0, accuracy: 0.0001)
    }

    func testGradientSlicesShareGeometryAndCarryColors() throws {
        let route = makeRoute(stepsMeters: Array(repeating: 1.0, count: 20) + Array(repeating: 25.0, count: 20))
        let slices = try XCTUnwrap(MapHomeRouteGradientSlicer.slices(
            overlayID: "route-1", coordinates: route.coordinates, timestamps: route.timestamps
        ))
        XCTAssertEqual(slices.first?.id, "route-1#g0")
        XCTAssertEqual(Set(slices.map(\.id)).count, slices.count)
        XCTAssertTrue(slices.allSatisfy { $0.coordinates.count >= 2 })
        XCTAssertEqual(slices.first?.coordinates.first?.longitude, route.coordinates.first?.longitude)
        XCTAssertEqual(slices.last?.coordinates.last?.longitude, route.coordinates.last?.longitude)
        XCTAssertNotEqual(slices.first?.colorHex, slices.last?.colorHex)
    }

    // MARK: - Live zoom

    // MARK: - GPS fix log

    func testGPSFixFieldsAndMetricsContainNoCoordinates() {
        let fields = GPSFixDiagnostics.fields(
            accepted: true, reason: "moving", source: "device", hasAltitude: true
        )
        let metrics = GPSFixDiagnostics.metrics(
            horizontalAccuracy: 4.6, speed: 1.26, course: 87.4, batchCount: 2
        )
        XCTAssertEqual(fields, [
            "gate": "accepted", "reason": "moving", "source": "device", "has_altitude": "true",
        ])
        XCTAssertEqual(metrics["accuracy_m"], 5)
        XCTAssertEqual(metrics["speed_mps"] ?? -1, 1.3, accuracy: 0.0001)
        XCTAssertEqual(metrics["course_deg"], 87)
        XCTAssertEqual(metrics["batch_count"], 2)
        for key in Set(fields.keys).union(metrics.keys) {
            XCTAssertFalse(key.contains("lat") || key.contains("lon") || key.contains("coord"), key)
        }
    }

    func testGPSFixMetricsOmitUnknownValues() {
        let metrics = GPSFixDiagnostics.metrics(
            horizontalAccuracy: -1, speed: -1, course: -1, batchCount: 1
        )
        XCTAssertEqual(Set(metrics.keys), ["batch_count"])
        XCTAssertEqual(
            GPSFixDiagnostics.fields(accepted: false, reason: "still", source: "device", hasAltitude: false)["gate"],
            "ignored"
        )
    }

    func testGPSFixGateReasons() {
        XCTAssertEqual(GPSFixDiagnostics.reason(
            accepted: false, hasPreviousLocation: true, isTrulyStill: true, motionIsStationary: true
        ), "still")
        XCTAssertEqual(GPSFixDiagnostics.reason(
            accepted: true, hasPreviousLocation: false, isTrulyStill: false, motionIsStationary: false
        ), "first_fix")
        XCTAssertEqual(GPSFixDiagnostics.reason(
            accepted: true, hasPreviousLocation: true, isTrulyStill: true, motionIsStationary: true
        ), "still_heartbeat")
        XCTAssertEqual(GPSFixDiagnostics.reason(
            accepted: true, hasPreviousLocation: true, isTrulyStill: false, motionIsStationary: false
        ), "moving")
        XCTAssertEqual(GPSFixDiagnostics.source(isSimulated: true, isFromAccessory: true), "simulated")
        XCTAssertEqual(GPSFixDiagnostics.source(isSimulated: false, isFromAccessory: true), "accessory")
        XCTAssertEqual(GPSFixDiagnostics.source(isSimulated: false, isFromAccessory: false), "device")
    }

    func testGPSFixIsCoalescedToOnePerSecondByNoiseGate() {
        var gate = TaptionDiagnosticsNoiseGate()
        let t0 = Date(timeIntervalSince1970: 5_000_000)
        XCTAssertEqual(gate.admit(GPSFixDiagnostics.eventName, at: t0), 0)
        XCTAssertNil(gate.admit(GPSFixDiagnostics.eventName, at: t0.addingTimeInterval(0.2)))
        XCTAssertNil(gate.admit(GPSFixDiagnostics.eventName, at: t0.addingTimeInterval(0.9)))
        XCTAssertEqual(gate.admit(GPSFixDiagnostics.eventName, at: t0.addingTimeInterval(1.1)), 2)
    }

    func testGPSFixIsWrittenToLogImmediatelyAndCoalesced() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GPSFixLogTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = TaptionPlanDiagnosticsLogger(
            directoryURL: directory,
            fallbackDirectoryURL: directory
        )
        let fields = GPSFixDiagnostics.fields(
            accepted: true, reason: "moving", source: "device", hasAltitude: false
        )
        let metrics = GPSFixDiagnostics.metrics(
            horizontalAccuracy: 5, speed: 1.4, course: 90, batchCount: 1
        )
        logger.record(GPSFixDiagnostics.eventName, fields: fields, metrics: metrics)
        logger.record(GPSFixDiagnostics.eventName, fields: fields, metrics: metrics)
        // 기록은 큐에서 바로 파일에 쓰이므로 플러시를 기다릴 필요 없이 읽힌다.
        var lines = logger.combinedLog().split(separator: "\n")
            .filter { $0.contains("\"event\":\"gps_fix\"") }
        XCTAssertEqual(lines.count, 1, "1초 안의 두 번째 fix는 합쳐진다")
        Thread.sleep(forTimeInterval: 1.1)
        logger.record(GPSFixDiagnostics.eventName, fields: fields, metrics: metrics)
        lines = logger.combinedLog().split(separator: "\n")
            .filter { $0.contains("\"event\":\"gps_fix\"") }
        XCTAssertEqual(lines.count, 2)
        let last = try XCTUnwrap(lines.last)
        XCTAssertTrue(last.contains("\"suppressed_since_last\":\"1\""), String(last))
        XCTAssertTrue(last.contains("\"accuracy_m\":5"), String(last))
        XCTAssertFalse(last.contains("latitude"))
        XCTAssertFalse(last.contains("longitude"))
    }

    // MARK: - Helpers

    private func weather(at date: Date, symbol: String, celsius: Double) -> WeatherContext {
        WeatherContext(
            observedAt: date,
            fetchedAt: date,
            isStale: false,
            isForecast: false,
            providerName: "WeatherKit",
            condition: "clear",
            symbolName: symbol,
            temperatureCelsius: celsius
        )
    }

    /// 경도 방향으로 구간마다 `stepsMeters`만큼 가는 1초 간격 경로.
    private func makeRoute(stepsMeters: [Double]) -> (coordinates: [CLLocationCoordinate2D], timestamps: [Date]) {
        let latitude = 37.5
        let metersPerDegreeLongitude = 111_320 * cos(latitude * .pi / 180)
        var longitude = 127.0
        var coordinates = [CLLocationCoordinate2D(latitude: latitude, longitude: longitude)]
        var timestamps = [Date(timeIntervalSince1970: 1_800_000_000)]
        for step in stepsMeters {
            longitude += step / metersPerDegreeLongitude
            coordinates.append(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
            timestamps.append(timestamps[timestamps.count - 1].addingTimeInterval(1))
        }
        return (coordinates, timestamps)
    }
}

extension MapHomeLiveMapTests {
    func testPastWeatherIsDimmedOnlyWhenEndedBeforeOneHourAgo() {
        let now = Date()
        func context(end: Date, forecast: Bool = false) -> WeatherContext {
            WeatherContext(
                observedAt: end.addingTimeInterval(-3_600),
                validUntil: end,
                isForecast: forecast,
                condition: "c",
                symbolName: "sun.max",
                temperatureCelsius: 10
            )
        }
        XCTAssertEqual(MapHomeWeatherDisplayPolicy.pillOpacity(for: context(end: now.addingTimeInterval(-7_200)), now: now), MapHomeWeatherDisplayPolicy.fixedPastPillOpacity)
        XCTAssertEqual(MapHomeWeatherDisplayPolicy.pillOpacity(for: context(end: now.addingTimeInterval(-1_800)), now: now), 1)
        XCTAssertEqual(MapHomeWeatherDisplayPolicy.pillOpacity(for: context(end: now.addingTimeInterval(3_600)), now: now), 1)
        XCTAssertEqual(
            MapHomeWeatherDisplayPolicy.opacity(for: context(end: now.addingTimeInterval(-7_200), forecast: true)),
            MapHomeWeatherDisplayPolicy.forecastOpacity
        )
        XCTAssertEqual(
            MapHomeWeatherDisplayPolicy.pillOpacity(for: context(end: now.addingTimeInterval(-7_200), forecast: true), now: now),
            1
        )
    }

    func testHomeLayoutStyleDefaultsToClassicAndReservesBottomSpace() {
        XCTAssertEqual(MapHomeLayoutStyle(rawValue: "unknown") ?? .classic, .classic)
        XCTAssertFalse(MapHomeLayoutStyle.classic.movesActionsToBottom)
        XCTAssertEqual(MapHomeLayoutStyle.classic.bottomReservedHeight, 0)
        for style in [MapHomeLayoutStyle.tabBar] {
            XCTAssertTrue(style.movesActionsToBottom)
            XCTAssertGreaterThan(style.bottomReservedHeight, 44)
            XCTAssertEqual(MapHomeLayoutStyle(rawValue: style.rawValue), style)
        }
    }

    func testDaysUntilNextWeeklyRewardCountsInSevenDayCycles() {
        typealias Policy = MapHomeGrowthPolicy
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: 0), 7)
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: 1), 6)
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: 6), 1)
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: 7), 7, "7일째에 보상을 받은 직후에는 다음 7일")
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: 8), 6, "8일째부터 0으로 떨어지지 않는다")
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: 13), 1)
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: 14), 7)
        XCTAssertEqual(Policy.daysUntilNextWeeklyReward(level: -3), 7)
    }

    func testCalendarCountMetricsFormatCellsAndPanel() {
        typealias Policy = MapHomeCalendarTimeTotalsPolicy
        XCTAssertEqual(Policy.countCellText(count: 0), "")
        XCTAssertEqual(Policy.countCellText(count: 3), "3")
        XCTAssertEqual(Policy.countText(count: 4, kind: .places, language: .korean), "4곳")
        XCTAssertEqual(Policy.countText(count: 6, kind: .trips, language: .korean), "6회")
        XCTAssertTrue(MapHomeCalendarTimeKind.places.isCount)
        XCTAssertTrue(MapHomeCalendarTimeKind.trips.isCount)
        XCTAssertFalse(MapHomeCalendarTimeKind.distance.isCount)
        XCTAssertTrue(MapHomeCalendarTimeKind.distance.usesAccentTint)
        XCTAssertFalse(MapHomeCalendarTimeKind.sleep.usesAccentTint)
    }

    func testLongHaulFitStaysFixedRegardlessOfInstantSpeed() {
        typealias Plan = MapHomePlaybackZoomPlan
        let trip = Plan(inputs: [.init(
            startMinute: 600, endMinute: 780, mode: .car, speedMetersPerSecond: 27,
            touchesRegisteredPlace: false, distanceMeters: 290_000, extentMeters: 250_000
        )])
        XCTAssertEqual(
            trip.scale(atMinute: 690, speedMetersPerSecond: 0.5),
            trip.scale(atMinute: 690),
            "경로 전체 맞춤은 순간 속도로 흔들리지 않는다"
        )
    }

    func testPlacingUnlocatedPhotosUsesNearestMovementReadingWithinGap() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        func reading(_ seconds: TimeInterval, longitude: Double) -> SensorReading {
            var value = SensorReading(timestamp: base.addingTimeInterval(seconds))
            value.point = GeoPoint(latitude: 37.5, longitude: longitude, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
            return value
        }
        func moment(_ id: String, _ seconds: TimeInterval, located: Bool = false, screenshot: Bool = false) -> PhotoMoment {
            PhotoMoment(
                id: id, capturedAt: base.addingTimeInterval(seconds), pixelWidth: 10, pixelHeight: 10,
                isFavorite: false, isHiddenFromTimeline: false,
                location: located ? GeoPoint(latitude: 1, longitude: 2, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5) : nil,
                isScreenshot: screenshot ? true : nil
            )
        }
        let readings = [reading(0, longitude: 127.000), reading(600, longitude: 127.010)]
        let placed = MapHomePhotoPolicy.placingUnlocated(
            [moment("near-first", 100, screenshot: true), moment("near-second", 500), moment("own", 100, located: true), moment("far", 5_000)],
            readings: readings
        )
        XCTAssertEqual(placed[0].location?.longitude, 127.000, "가까운 첫 기록의 위치")
        XCTAssertEqual(placed[0].isLocationEstimated, true)
        XCTAssertEqual(placed[0].isScreenshot, true, "스크린샷 표시는 유지")
        XCTAssertEqual(placed[1].location?.longitude, 127.010)
        XCTAssertEqual(placed[2].location?.longitude, 2, "사진 자신의 위치가 있으면 그대로")
        XCTAssertNil(placed[2].isLocationEstimated)
        XCTAssertNil(placed[3].location, "기록이 20분 밖이면 위치를 만들지 않는다")
        XCTAssertEqual(MapHomePhotoPolicy.locatedMoments(placed).count, 3)
        let edges = MapHomePhotoPolicy.placingUnlocated(
            [moment("before", -10), moment("tie", 300), moment("after", 610)],
            readings: readings
        )
        XCTAssertEqual(edges.map { $0.location }, [readings[0].point, readings[0].point, readings[1].point])
    }

    func testPhotoMomentDecodesOlderRecordWithoutScreenshotFields() throws {
        let json = #"{"id":"a","capturedAt":0,"pixelWidth":1,"pixelHeight":1,"isFavorite":false,"isHiddenFromTimeline":false}"#
        let decoded = try JSONDecoder().decode(PhotoMoment.self, from: Data(json.utf8))
        XCTAssertNil(decoded.isScreenshot)
        XCTAssertNil(decoded.isLocationEstimated)
    }

    func testActionMemoTimelessFlagRoundTripsAndOlderRecordsHaveTime() throws {
        let timeless = ActionMemo(occurredAt: Date(timeIntervalSince1970: 1_800_000_000), isTimeless: true, kind: .idea, text: "큐 메모")
        let decoded = try JSONDecoder().decode(ActionMemo.self, from: JSONEncoder().encode(timeless))
        XCTAssertEqual(decoded.isTimeless, true)
        XCTAssertEqual(decoded.text, "큐 메모")
        let older = #"{"id":"00000000-0000-0000-0000-000000000001","kind":"idea","text":"옛 메모","createdAt":0}"#
        let legacy = try JSONDecoder().decode(ActionMemo.self, from: Data(older.utf8))
        XCTAssertNil(legacy.isTimeless, "옛 기록은 시간이 있는 메모")
        XCTAssertNil(legacy.mapPoint)
    }

    func testMemoDisplayModeDefaultsAndTitles() {
        XCTAssertEqual(MapHomeMemoDisplayMode(rawValue: "unknown") ?? .all, .all)
        XCTAssertEqual(MapHomeMemoDisplayMode.allCases.map(\.rawValue), ["all", "located", "hidden"])
        XCTAssertFalse(MapHomeMemoDisplayMode.hidden.koreanTitle.isEmpty)
    }

    func testAccessorySymbolFollowsLandmarkPatternAndFallsBack() throws {
        let landmark = try XCTUnwrap(MapHomeLandmarkCatalog.candidates.first)
        XCTAssertEqual(MapHomeGrowthAccessoryCatalog.symbol(for: landmark.accessoryID), landmark.systemImage)
        XCTAssertEqual(MapHomeGrowthAccessoryCatalog.landmark(for: landmark.accessoryID)?.id, landmark.id)
        XCTAssertNil(MapHomeGrowthAccessoryCatalog.landmark(for: "cat.accessory.unknown"))
        XCTAssertNotNil(MapHomeGrowthAccessoryCatalog.symbol(for: "cat.accessory.unknown"), "옛 id는 기본 심볼")
        XCTAssertNil(MapHomeGrowthAccessoryCatalog.symbol(for: nil))
        XCTAssertNil(MapHomeGrowthAccessoryCatalog.symbol(for: ""))
    }

    func testLandPlacementCandidatesAndExplicitPlacement() {
        typealias Policy = MapHomeGrowthPolicy
        var season = MapHomeGrowthSeason(year: 2026)
        season.landPlots = ["a", "b", "c"]
        let first = Policy.placementCandidates(in: season)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first[0].x, 0)
        XCTAssertEqual(first[0].y, 0)
        XCTAssertFalse(Policy.placeLandPlot("a", atX: 3, y: 3, in: &season), "첫 땅은 집 자리(0,0)에만")
        XCTAssertTrue(Policy.placeLandPlot("a", atX: 0, y: 0, in: &season))
        let around = Policy.placementCandidates(in: season)
        XCTAssertEqual(Set(around.map { "\($0.x),\($0.y)" }), ["1,0", "0,1", "-1,0", "0,-1"])
        XCTAssertFalse(Policy.placeLandPlot("b", atX: 1, y: 1, in: &season), "변을 맞대지 않은 칸은 불가")
        XCTAssertTrue(Policy.placeLandPlot("b", atX: 0, y: -1, in: &season))
        XCTAssertFalse(Policy.placeLandPlot("b", atX: 1, y: 0, in: &season), "이미 놓은 땅은 다시 못 놓는다")
        XCTAssertFalse(Policy.placeLandPlot("c", atX: 0, y: -1, in: &season), "이미 차지한 칸은 불가")
        XCTAssertTrue(Policy.placeLandPlot("c", atX: -1, y: -1, in: &season), "새 땅과 변을 맞댄 칸")
        XCTAssertEqual(season.landPlotPlacements?.count, 3)
    }

    func testWeeklyChoicesSkipAlreadyChosenLandmarks() {
        var season = MapHomeGrowthSeason(year: 2026)
        let all = MapHomeLandmarkCatalog.candidates
        XCTAssertEqual(all.count, 52)
        var seen = Set<String>()
        // 한 해 52번 고르면 매번 아직 안 고른 랜드마크만 나오고, 고른 것은 다시 나오지 않는다.
        for _ in 0..<52 {
            let choices = MapHomeLandmarkCatalog.weeklyChoices(for: season)
            XCTAssertFalse(choices.isEmpty)
            XCTAssertTrue(choices.allSatisfy { !seen.contains($0.id) }, "이미 고른 후보가 다시 나왔다")
            let picked = choices[0]
            seen.insert(picked.id)
            season.chosenEvolutions.append(picked.id)
        }
        XCTAssertEqual(seen.count, 52)
        XCTAssertTrue(MapHomeLandmarkCatalog.weeklyChoices(for: season).isEmpty, "다 모으면 후보가 없다")
        XCTAssertTrue(MapHomeLandmarkCatalog.isCollectionComplete(season))
    }

    @MainActor
    func testCalendarStepCacheDoesNotCrossModels() async throws {
        let first = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        let second = AppModel(repository: InMemoryPlanRepository(snapshot: .empty), cloudSyncService: nil)
        let now = Date()
        first.calendarSensorStepCache = .init(month: now, timeZone: .current, today: now, at: now, pastDays: [now: 200])
        XCTAssertNil(second.calendarSensorStepCache)
        let future = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 2, to: now))
        let result = await first.calendarDailyStepCounts(month: future)
        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(first.calendarSensorStepCache?.pastDays[now], 200)
    }

    func testMergedStepCountsPrefersHealthAndFallsBackToSensor() {
        let day1 = Date(timeIntervalSince1970: 1_800_000_000)
        let day2 = day1.addingTimeInterval(86_400)
        let day3 = day2.addingTimeInterval(86_400)
        let merged = MapHomeCalendarTimeTotalsPolicy.mergedStepCounts(
            health: [day1: 8_000, day2: 3_000],
            sensor: [day2: 5_000, day3: 1_200]
        )
        XCTAssertEqual(merged[day1], 8_000, "건강 앱만 있으면 그 값")
        XCTAssertEqual(merged[day2], 3_000, "둘 다 있으면 건강 앱 합계(기기 간 겹침 정리됨, max 금지)")
        XCTAssertEqual(merged[day3], 1_200, "센서만 있으면 그 값")
    }

    func testKoreanNetPayMatchesSalaryCalculatorFor50Million() {
        // 연봉 5,000만 원(부양 1인·식대 20만): 공개 계산기 월 실수령 약 357만 원.
        let b = MapHomeKoreanNetPay.monthly(gross: 50_000_000 / 12)
        XCTAssertEqual(b.pension, 188_417, accuracy: 1)
        XCTAssertEqual(b.employment, 35_700, accuracy: 1)
        XCTAssertEqual(b.net, 3_573_640, accuracy: 2_000)
        XCTAssertEqual(MapHomeKoreanNetPay.monthly(gross: 0).net, 0)
        XCTAssertLessThan(MapHomeKoreanNetPay.monthly(gross: 160_000_000 / 12).net, 160_000_000 / 12 * 0.75, "고연봉은 공제가 커진다")
    }

    func testHourlyInputTaxesHourlyRateAndAddsWeeklyHolidayOnlyFromFifteenHours() {
        typealias P = MapHomeSalaryPolicy
        var settings = P.Settings()
        settings.isHourly = true
        settings.hourly = 10_000
        XCTAssertEqual(P.hourlyRate(settings, monthWorkSeconds: 0, projectedMonthWorkSeconds: 0) ?? 0, 9_670, accuracy: 0.001)
        settings.hourlyTax = .none
        settings.includesWeeklyHoliday = true
        let forty = 40 * 30.4 / 7 * 3_600
        XCTAssertEqual(P.hourlyRate(settings, monthWorkSeconds: 0, projectedMonthWorkSeconds: forty) ?? 0, 12_000, accuracy: 0.5)
        let ten = 10 * 30.4 / 7 * 3_600
        XCTAssertEqual(P.hourlyRate(settings, monthWorkSeconds: 0, projectedMonthWorkSeconds: ten) ?? 0, 10_000, accuracy: 0.5)
        XCTAssertEqual(P.inputMonthly(settings), 0)
    }

    func testSalaryTextGroupsDigitsAndLinksHourlyWithAnnual() {
        typealias P = MapHomeSalaryPolicy
        XCTAssertEqual(P.grouped("55000000"), "55,000,000")
        XCTAssertEqual(P.grouped("12a3"), "123")
        XCTAssertEqual(P.grouped(""), "")
        var hourly = P.Settings()
        hourly.isHourly = true
        hourly.hourly = 10_000
        XCTAssertEqual(P.linkedAnnualGross(hourly), 25_080_000, accuracy: 0.5)
        var annual = P.Settings()
        annual.annualPay = 25_080_000
        XCTAssertEqual(P.linkedHourlyGross(annual), 10_000, accuracy: 0.5)
    }

    func testSalaryRateUsesMonthlyPayBasisAndEditedAccumulation() throws {
        typealias P = MapHomeSalaryPolicy
        var settings = P.Settings(annualPay: 25_080_000, isNetInput: true)
        // 세후 입력, 예측 근무 없음: 연봉 ÷ 12 ÷ 209.
        XCTAssertEqual(try XCTUnwrap(P.hourlyRate(settings, monthWorkSeconds: 0, projectedMonthWorkSeconds: 0)), 10_000, accuracy: 0.01)
        // 예상 근무 190시간이면 월급 ÷ 190: 덜 일하면 시급이 오른다.
        XCTAssertEqual(try XCTUnwrap(P.hourlyRate(settings, monthWorkSeconds: 100 * 3_600, projectedMonthWorkSeconds: 190 * 3_600)), 2_090_000 / 190, accuracy: 0.01)
        // 월급을 넣으면 연봉 대신 월급.
        settings.monthlyPay = 4_180_000
        XCTAssertEqual(try XCTUnwrap(P.baseHourlyRate(settings)), 20_000, accuracy: 0.01)
        // 누적을 고치면 누적 시급 = 누적 ÷ 근무 시간.
        settings.monthAccumOverride = 1_500_000
        XCTAssertEqual(try XCTUnwrap(P.hourlyRate(settings, monthWorkSeconds: 100 * 3_600, projectedMonthWorkSeconds: 200 * 3_600)), 15_000, accuracy: 0.01)
        XCTAssertEqual(P.accumulated(settings, monthWorkSeconds: 100 * 3_600), 1_500_000)
        // 세전 입력 + 세후 보기는 세후 월급 기준.
        let gross = P.Settings(annualPay: 50_000_000, isNetInput: false, showsNet: true)
        XCTAssertEqual(P.displayedMonthly(gross), MapHomeKoreanNetPay.monthly(gross: 50_000_000 / 12).net, accuracy: 0.01)
        XCTAssertNil(P.hourlyRate(P.Settings(), monthWorkSeconds: 0, projectedMonthWorkSeconds: 0))
    }

    func testSalaryProjectionUsesWeekdayTrendAndMatchesPayAtMonthEnd() throws {
        typealias P = MapHomeSalaryPolicy
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        func d(_ m: Int, _ day: Int, _ h: Int = 12) -> Date { calendar.date(from: DateComponents(year: 2026, month: m, day: day, hour: h))! }
        // 9월·10월 초 평일마다 8시간, 금요일만 6시간 근무.
        var daily: [Date: TimeInterval] = [:]
        var day = d(9, 1, 0)
        while day < d(10, 15, 0) {
            let weekday = calendar.component(.weekday, from: day)
            if (2...6).contains(weekday) { daily[day] = weekday == 6 ? 6 * 3_600 : 8 * 3_600 }
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        // 10월 15일(목) 정오, 오늘 4시간 근무 중.
        daily[d(10, 15, 0)] = 4 * 3_600
        let projected = P.projectedMonthWorkSeconds(dailyWork: daily, now: d(10, 15), calendar: calendar)
        // 10월 평일 22일(금 5일): 17×8 + 5×6 = 166시간이 추세 예측.
        XCTAssertEqual(projected / 3_600, 166, accuracy: 0.01)
        // 월말(10월 31일 밤)에는 예측 = 실제 누적이라 월급과 맞아떨어진다.
        var full = daily
        day = d(10, 15, 0)
        while day < d(11, 1, 0) {
            let weekday = calendar.component(.weekday, from: day)
            full[day] = (2...6).contains(weekday) ? 8 * 3_600 : 0
            day = calendar.date(byAdding: .day, value: 1, to: day)!
        }
        let actualSeconds = full.filter { calendar.component(.month, from: $0.key) == 10 }.values.reduce(0, +)
        let endProjected = P.projectedMonthWorkSeconds(dailyWork: full, now: d(10, 31, 23), calendar: calendar)
        XCTAssertEqual(endProjected, actualSeconds, accuracy: 1)
        let settings = P.Settings(annualPay: 0, isNetInput: true, monthlyPay: 3_000_000)
        let rate = try XCTUnwrap(P.hourlyRate(settings, monthWorkSeconds: actualSeconds, projectedMonthWorkSeconds: endProjected))
        XCTAssertEqual(P.earnings(workSeconds: actualSeconds, hourlyRate: rate), 3_000_000, accuracy: 0.01)
    }

    func testSalaryLiveSecondsAddElapsedOnlyWhileWorkingInTickSteps() {
        typealias P = MapHomeSalaryPolicy
        let base = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(P.liveWorkSeconds(base: 3_600, baseDate: base, isWorking: true, now: base + 25, tick: 10), 3_620)
        XCTAssertEqual(P.liveWorkSeconds(base: 3_600, baseDate: base, isWorking: false, now: base + 25, tick: 10), 3_600)
        XCTAssertEqual(P.earnings(workSeconds: 36, hourlyRate: 10_000), 100, accuracy: 0.001)
        XCTAssertTrue(P.isWorking(workNow: 3_660, workMinuteAgo: 3_600))
        XCTAssertFalse(P.isWorking(workNow: 3_600, workMinuteAgo: 3_600))
    }

    func testSalaryMonthSummaryCountsCommuteOnlyOnWorkDays() throws {
        let day1 = Date(timeIntervalSince1970: 0), day2 = Date(timeIntervalSince1970: 86_400)
        let summary = MapHomeSalaryPolicy.monthSummary(
            totals: [
                day1: ["work": 8 * 3_600, "movement": 2 * 3_600],
                day2: ["movement": 3 * 3_600],
            ],
            hourlyRate: 10_000
        )
        XCTAssertEqual(summary.workSeconds, 8 * 3_600)
        XCTAssertEqual(summary.commuteSeconds, 2 * 3_600, "근무 없는 날 이동은 출퇴근으로 세지 않는다")
        XCTAssertEqual(summary.earnings, 80_000, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(summary.effectiveHourlyRate), 8_000, accuracy: 0.01)
    }

    func testSalaryPlaybackCountsOnlyWorkSpansUntilPlaybackTimeInTicks() {
        typealias P = MapHomeSalaryPolicy
        let day = Date(timeIntervalSince1970: 0)
        let spans = [
            TimeSpan(start: day + 9 * 3_600, end: day + 12 * 3_600),
            TimeSpan(start: day + 13 * 3_600, end: day + 18 * 3_600),
        ]
        XCTAssertEqual(P.workSeconds(in: spans, until: day + 8 * 3_600), 0, "출근 전에는 0")
        XCTAssertEqual(P.workSeconds(in: spans, until: day + 12.5 * 3_600), 3 * 3_600, "점심시간에는 늘지 않는다")
        XCTAssertEqual(P.workSeconds(in: spans, until: day + 14 * 3_600), 4 * 3_600)
        XCTAssertEqual(P.workSeconds(in: spans, until: .distantFuture), 8 * 3_600)
        XCTAssertEqual(P.quantized(125, tick: 60), 120)
        XCTAssertEqual(P.quantized(125, tick: 1), 125)
    }

    func testSalaryPayModelLearnsOvertimeFromReceivedPayAndStaysExactAtMonthEnd() throws {
        typealias P = MapHomeSalaryPolicy
        let base = 3_000_000.0
        // 기록 없음: 고정 = 기본 월급, 수당 = 통상시급 × 1.5.
        let none = P.fitPayModel(baseMonthly: base, samples: [])
        XCTAssertEqual(none.fixedMonthly, base)
        XCTAssertEqual(none.overtimeHourly, base / 209 * 1.5, accuracy: 0.01)
        XCTAssertEqual(none.sampleCount, 0)
        // 두 달 기록: 209h → 300만, 249h → 380만이면 수당 시급 2만, 고정 300만.
        let model = P.fitPayModel(baseMonthly: base, samples: [.init(hours: 209, pay: 3_000_000), .init(hours: 249, pay: 3_800_000)])
        XCTAssertEqual(model.overtimeHourly, 20_000, accuracy: 0.01)
        XCTAssertEqual(model.fixedMonthly, 3_000_000, accuracy: 1)
        XCTAssertEqual(model.sampleCount, 2)
        // 수당 모델로 본 월급: 229h → 300만 + 20h × 2만 = 340만, 209h 미만은 고정분.
        XCTAssertEqual(P.expectedMonthlyPay(model, workHours: 229), 3_400_000, accuracy: 0.01)
        XCTAssertEqual(P.expectedMonthlyPay(model, workHours: 180), 3_000_000, accuracy: 0.01)
        // 근무 시간이 모자란 달(20h 미만)은 무시, 이상값은 묶인다.
        let noisy = P.fitPayModel(baseMonthly: base, samples: [.init(hours: 5, pay: 9_000_000), .init(hours: 300, pay: 90_000_000)])
        XCTAssertEqual(noisy.sampleCount, 1)
        XCTAssertLessThanOrEqual(noisy.overtimeHourly, base / 209 * 3 + 0.01)
        // 세후 입력 기준, 예상 249h인 달: 시급 = 380만 ÷ 249h. 월말(실제 249h) 누적 = 380만.
        let settings = P.Settings(annualPay: 0, isNetInput: true, monthlyPay: base)
        let samples = [P.PaySample(hours: 209, pay: 3_000_000), P.PaySample(hours: 249, pay: 3_800_000)]
        let rate = try XCTUnwrap(P.hourlyRate(settings, monthWorkSeconds: 249 * 3_600, projectedMonthWorkSeconds: 249 * 3_600, samples: samples))
        XCTAssertEqual(rate, 3_800_000 / 249, accuracy: 0.01)
        XCTAssertEqual(P.earnings(workSeconds: 249 * 3_600, hourlyRate: rate), 3_800_000, accuracy: 0.01)
        // 월 중간: 지금까지 100h, 예상 249h면 시급은 같고 누적은 그 비율.
        let midRate = try XCTUnwrap(P.hourlyRate(settings, monthWorkSeconds: 100 * 3_600, projectedMonthWorkSeconds: 249 * 3_600, samples: samples))
        XCTAssertEqual(midRate, rate, accuracy: 0.01)
        // JSON 저장은 0원 달을 버린다.
        let decoded = P.decodePayHistory(P.encodePayHistory(["2026-09": 2_900_000, "2026-08": 0]))
        XCTAssertEqual(decoded, ["2026-09": 2_900_000])
    }

    func testSalaryProjectionWithoutHistoryUsesStandardMonthNotTheDaysSoFar() {
        typealias P = MapHomeSalaryPolicy
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        // 기록 없이 오늘(10월 21일 수요일)까지 9시간만 일한 경우: 예상은 월 소정근로 209시간이어야 한다.
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 21))!
        let today = calendar.startOfDay(for: now)
        let projected = P.projectedMonthWorkSeconds(dailyWork: [today: 9 * 3_600], now: now, calendar: calendar)
        XCTAssertEqual(projected / 3_600, 209, accuracy: 0.5)
    }

    func testPlaceZoneHysteresisKeepsPreviousStateInsideBand() {
        typealias Z = MapHomePlaceZone
        let radius = 100.0
        // 85m 안쪽은 안, 115m 바깥쪽은 밖, 사이(85~115m)는 이전 상태 유지.
        XCTAssertEqual(Z.next(distance: 80, radius: radius, previous: .outside), .inside)
        XCTAssertEqual(Z.next(distance: 120, radius: radius, previous: .inside), .outside)
        XCTAssertEqual(Z.next(distance: 100, radius: radius, previous: .inside), .inside, "경계 흔들림은 상태를 바꾸지 않는다")
        XCTAssertEqual(Z.next(distance: 100, radius: radius, previous: .outside), .outside)
    }

    func testPlaceZoneTransitionsIgnoreJitterAtBoundary() {
        typealias Z = MapHomePlaceZone
        let start = Date(timeIntervalSince1970: 0)
        // 안 → 경계에서 흔들림(95~105m) → 밖(130m) → 다시 안(70m).
        let samples: [(date: Date, distance: Double)] = [
            (start, 70), (start.addingTimeInterval(60), 98), (start.addingTimeInterval(120), 104),
            (start.addingTimeInterval(180), 96), (start.addingTimeInterval(240), 130),
            (start.addingTimeInterval(300), 110), (start.addingTimeInterval(360), 70),
        ]
        let changes = Z.transitions(samples: samples, radius: 100)
        XCTAssertEqual(changes.map(\.state), [.inside, .outside, .inside])
        XCTAssertEqual(changes.first?.date, start)
        XCTAssertEqual(changes[1].date, start.addingTimeInterval(240))
    }

    func testPlaceZoneArrivalNeedsDwellAndDepartureNeedsMovement() {
        typealias Z = MapHomePlaceZone
        let t0 = Date(timeIntervalSince1970: 0)
        func at(_ minutes: Double, _ distance: Double, moving: Bool = false) -> Z.Sample {
            Z.Sample(date: t0.addingTimeInterval(minutes * 60), distance: distance, isMoving: moving)
        }
        // 잠깐 들렀다 나간 경우(머무름 없음) → 도착 없음.
        let brief = [at(0, 500), at(1, 40), at(2, 40), at(3, 500, moving: true)]
        XCTAssertFalse(Z.events(samples: brief, radius: 100).contains { if case .arrived = $0 { return true } else { return false } })
        // 들어와서 6분 머무름 → 도착 확정.
        let stay = [at(0, 500), at(1, 40), at(4, 40), at(7, 40)]
        XCTAssertTrue(Z.events(samples: stay, radius: 100).contains { if case .arrived = $0 { return true } else { return false } })
        // 나갔지만 가만히 있음(걸어 나가지 않음) → 출발 없음.
        let stillOut = [at(0, 40), at(1, 40), at(2, 300), at(5, 300)]
        XCTAssertFalse(Z.events(samples: stillOut, radius: 100).contains { if case .departed = $0 { return true } else { return false } })
        // 나가서 움직임 → 출발 확정.
        let leaving = [at(0, 40), at(1, 40), at(2, 300, moving: true), at(5, 400, moving: true)]
        XCTAssertTrue(Z.events(samples: leaving, radius: 100).contains { if case .departed = $0 { return true } else { return false } })
    }

    /// 벡터 지도 스타일 JSON이 모두 올바르고 레이어 id가 겹치지 않는다. 판타지(RPG) 지도에는 갈색 바탕 위에
    /// 대비되는 색(노랑·파랑·보라 등)의 보조 레이어가 들어 있다(UIX1031A15).
    func testVectorStyleJSONIsValidAndRPGHasAccentLayers() throws {
        for style in MapHomeVectorStyle.allCases {
            let object = try JSONSerialization.jsonObject(with: Data(style.json.utf8)) as? [String: Any]
            let layers = try XCTUnwrap(object?["layers"] as? [[String: Any]], "\(style)")
            let ids = layers.compactMap { $0["id"] as? String }
            XCTAssertEqual(ids.count, Set(ids).count, "\(style) 레이어 id 중복")
        }
        let rpg = try JSONSerialization.jsonObject(with: Data(MapHomeVectorStyle.rpg.json.utf8)) as? [String: Any]
        let ids = Set((rpg?["layers"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String })
        for accent in ["rpg-landuse-accent", "rpg-landcover-extra", "rpg-building-tall", "rpg-road-main", "rpg-road-highway", "rpg-rail"] {
            XCTAssertTrue(ids.contains(accent), accent)
        }
    }
}

final class MapHomeAppleMapSmoothnessTests: XCTestCase {
    func testHomeStaysVisibleAtAnyZoomButOtherPlacesMayHide() {
        XCTAssertEqual(MapHomePlaceDisplayPolicy.priority(for: .home), .required)
        for destination in MapHomeLocationDestination.allCases where destination != .home {
            XCTAssertLessThan(
                MapHomePlaceDisplayPolicy.priority(for: destination).rawValue,
                MKFeatureDisplayPriority.required.rawValue
            )
        }
        XCTAssertGreaterThan(
            MapHomePlaceDisplayPolicy.zPriority(for: .home).rawValue,
            MapHomePlaceDisplayPolicy.zPriority(for: .company).rawValue
        )
        XCTAssertGreaterThan(MapHomePlaceDisplayPolicy.vectorZIndex(for: .home), MapHomePlaceDisplayPolicy.vectorZIndex(for: .company))
        XCTAssertLessThan(MapHomePlaceDisplayPolicy.vectorZIndex(for: .home), MapHomeLayerPriority.stickman)
    }

    func testVectorProjectionNeverCullsHomeMarker() {
        var projector = MapHomeMarkerProjector()
        let far = CLLocationCoordinate2D(latitude: 10, longitude: 10)
        let points = projector.points(
            markers: [
                MapHomeVectorMarker(id: "place-home", coordinate: far),
                MapHomeVectorMarker(id: MapHomeMarkerProjector.cullablePrefix + "1", coordinate: far),
            ],
            camera: .init(latitude: 37, longitude: 127, altitude: 1_000, heading: 0, pitch: 0, size: CGSize(width: 400, height: 800)),
            visible: .init(south: 36.9, west: 126.9, north: 37.1, east: 127.1),
            project: { _ in CGPoint(x: -999, y: -999) }
        )
        XCTAssertNotNil(points["place-home"])
        XCTAssertNil(points[MapHomeMarkerProjector.cullablePrefix + "1"])
    }

    /// 카메라 거리와 중심을 한 번에 계산해도 화랑이가 표적점에 온다(CTR1103A02).
    func testCameraCenterSourceKeepsTargetWhileZooming() {
        let viewport = CGSize(width: 400, height: 800)
        let target = CGPoint(x: 200, y: 500)
        let location = CGPoint(x: 240, y: 460)
        for zoomScale: CGFloat in [0.5, 1, 1.1, 2] {
            let source = MapHomeCameraLayoutMath.cameraCenterSourcePoint(
                currentLocationPoint: location,
                targetPoint: target,
                viewportSize: viewport,
                zoomScale: zoomScale
            )
            // 새 중심(source)을 화면 가운데로 옮기고 zoomScale배 하면 location이 target에 온다.
            XCTAssertEqual(viewport.width / 2 + (location.x - source.x) * zoomScale, target.x, accuracy: 0.001)
            XCTAssertEqual(viewport.height / 2 + (location.y - source.y) * zoomScale, target.y, accuracy: 0.001)
        }
    }

    /// 실제 지도에서: 재생 카메라 한 번에 좌표가 표적점으로 오고, 거리도 맞는다.
    @MainActor
    func testAtomicCameraCommandPutsCoordinateOnTarget() {
        let mapView = MKMapView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        mapView.camera = MKMapCamera(
            lookingAtCenter: CLLocationCoordinate2D(latitude: 37.5, longitude: 126.9), fromDistance: 4_000, pitch: 0, heading: 0
        )
        let target = CGPoint(x: 200, y: 520)
        let coordinate = CLLocationCoordinate2D(latitude: 37.502, longitude: 126.903)
        MapHomeAppleCameraCommand.center(coordinate, at: target, distance: 3_000, on: mapView)
        let point = mapView.convert(coordinate, toPointTo: mapView)
        XCTAssertEqual(point.x, target.x, accuracy: 3)
        XCTAssertEqual(point.y, target.y, accuracy: 3)
        XCTAssertEqual(mapView.camera.centerCoordinateDistance, 3_000, accuracy: 300)
    }

    /// 마커에 붙은 카운터는 마커가 어디로 가든 상대 위치가 같고, 마커가 사라지면 채널 방식으로 돌아간다.
    @MainActor
    func testCounterFollowsMarkerAsChildAndFallsBackWithoutIt() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let follower = MapHomeLivePointFollowerView(rootView: Color.clear.frame(width: 240, height: 320))
        follower.frame = root.bounds
        root.addSubview(follower)
        let marker = UIView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        root.addSubview(marker)
        let attachment = MapHomeMarkerAttachment()
        let channel = MapHomeLivePointChannel()
        channel.send(CGPoint(x: 100, y: 500))
        var reported = CGRect.zero
        follower.configure(
            channel: channel, attachment: attachment, fallback: .zero,
            offset: CGSize(width: 0, height: -228), onFrame: { reported = $0 }
        )
        XCTAssertTrue(follower.host.view.superview === follower)
        XCTAssertEqual(follower.host.view.center, CGPoint(x: 100, y: 272))

        attachment.attach(marker, markerOffset: CGSize(width: 0, height: -18))
        XCTAssertTrue(follower.host.view.superview === marker)
        let relative = follower.host.view.center
        XCTAssertEqual(relative, CGPoint(x: 40, y: 40 - 210))
        for center in [CGPoint(x: 10, y: 20), CGPoint(x: 300, y: 700)] {
            marker.center = center
            XCTAssertEqual(follower.host.view.center, relative, "마커가 움직여도 상대 좌표는 그대로다")
            channel.send(CGPoint(x: center.x, y: center.y + 18))
            XCTAssertEqual(reported.midX, center.x, accuracy: 0.5, "탭 판정 자리는 마커를 따라간다")
            XCTAssertEqual(reported.midY, center.y - 210, accuracy: 0.5)
        }

        attachment.attach(nil)
        XCTAssertTrue(follower.host.view.superview === follower)
        XCTAssertEqual(follower.host.view.center, CGPoint(x: 300, y: 718 - 228))
    }

    func testFogProjectionIsAffineAndCirclesAreCulledAndMerged() {
        let projection = MapHomeFogProjection(
            origin: MKMapPoint(x: 1_000, y: 2_000),
            originPoint: CGPoint(x: 100, y: 200),
            xAxis: CGVector(dx: 0.5, dy: 0),
            yAxis: CGVector(dx: 0, dy: 0.5)
        )
        let point = projection.point(for: MKMapPoint(x: 1_100, y: 1_900))
        XCTAssertEqual(point.x, 150, accuracy: 0.001)
        XCTAssertEqual(point.y, 150, accuracy: 0.001)

        let rect = CGRect(x: 0, y: 0, width: 400, height: 800)
        var centers: [(point: CGPoint, radius: CGFloat)] = (0..<300).map { index in
            (CGPoint(x: 100 + CGFloat(index % 3), y: 100), 72)
        }
        centers.append((CGPoint(x: 100, y: 100), 96))
        centers.append((CGPoint(x: 5_000, y: 100), 72))
        centers.append((CGPoint(x: 300, y: 300), 72))
        let circles = MapHomeFogProjection.visibleCircles(centers: centers, in: rect)
        XCTAssertEqual(circles.count, 3)
        XCTAssertTrue(circles.contains { $0.radius == 96 })
        XCTAssertFalse(circles.contains { $0.point.x == 5_000 })
    }

    // MARK: - TRN1105A01

    private func transitReading(_ offset: TimeInterval, _ motion: MotionKind, streak: Int = 0) -> SensorReading {
        var value = SensorReading(timestamp: Date(timeIntervalSinceReferenceDate: 1_000 + offset))
        value.motion = motion
        value.subwayWiFiObservationStreak = streak
        return value
    }

    private func transitSegment(_ start: TimeInterval, _ end: TimeInterval, _ mode: TravelMode, confirmed: Bool = false) -> TravelSegment {
        TravelSegment(
            mode: mode,
            span: TimeSpan(start: Date(timeIntervalSinceReferenceDate: 1_000 + start), end: Date(timeIntervalSinceReferenceDate: 1_000 + end)),
            distanceMeters: 1_000,
            confidence: .high,
            evidence: [],
            isConfirmed: confirmed
        )
    }

    func testLiveTransitKeepsSubwayAfterConfirmedSegmentEnds() {
        let date = Date(timeIntervalSinceReferenceDate: 1_060)
        let mode = MapHomeLiveTransitPolicy.mode(at: date, travel: [transitSegment(-600, 0, .subway)], readings: [transitReading(50, .automotive)])
        XCTAssertEqual(mode, .subway)
    }

    func testLiveTransitStopsAfterWalkingOrLongGap() {
        let date = Date(timeIntervalSinceReferenceDate: 1_060)
        let subway = [transitSegment(-600, 0, .subway)]
        XCTAssertNil(MapHomeLiveTransitPolicy.mode(at: date, travel: subway, readings: [transitReading(20, .walking), transitReading(50, .automotive)]))
        XCTAssertNil(MapHomeLiveTransitPolicy.mode(at: date, travel: subway, readings: [transitReading(55, .walking)]))
        XCTAssertNil(MapHomeLiveTransitPolicy.mode(at: date, travel: [transitSegment(-1_200, -700, .subway)], readings: [transitReading(50, .automotive)]))
    }

    func testLiveTransitUsesSubwayWiFiBeforeSegmentIsConfirmed() {
        let date = Date(timeIntervalSinceReferenceDate: 1_060)
        XCTAssertEqual(MapHomeLiveTransitPolicy.mode(at: date, travel: [], readings: [transitReading(50, .automotive, streak: 2)]), .subway)
        XCTAssertEqual(MapHomeLiveTransitPolicy.mode(at: date, travel: [transitSegment(0, 100, .car)], readings: [transitReading(50, .automotive, streak: 2)]), .subway)
        XCTAssertNil(MapHomeLiveTransitPolicy.mode(at: date, travel: [], readings: [transitReading(50, .automotive, streak: 1)]))
    }

    func testLiveTransitLeavesCarAlone() {
        let date = Date(timeIntervalSinceReferenceDate: 1_060)
        XCTAssertNil(MapHomeLiveTransitPolicy.mode(at: date, travel: [transitSegment(-600, 0, .car)], readings: [transitReading(50, .automotive)]))
        XCTAssertNil(MapHomeLiveTransitPolicy.mode(at: date, travel: [transitSegment(0, 100, .car, confirmed: true)], readings: [transitReading(50, .automotive, streak: 5)]))
    }
}

/// 지도 검색 범위와 앱 안 자료 찾기(SRC1107A01).
final class MapHomeSearchPolicyTests: XCTestCase {
    func testSearchPinCentersAndZoomsWithoutLosingCloseView() throws {
        let pin = MapHomeSearchResult(title: "시험", subtitle: "", coordinate: .init(latitude: 1, longitude: 2))
        let marker = MapHomeAppleAnnotationKind.search(pin)
        XCTAssertEqual(marker.mapZPriority, .max)
        XCTAssertTrue(marker.staysVisible)
        XCTAssertFalse(marker.passesTouchesToMap)
        for distance in [80.0, 50_000.0] {
            let current = MapCamera(centerCoordinate: .init(latitude: 0, longitude: 0),
                                    distance: distance, heading: 35, pitch: 15)
            let camera = try XCTUnwrap(MapHomeSearchPolicy.resultCamera(for: pin, current: current))
            XCTAssertEqual(camera.centerCoordinate.latitude, pin.coordinate.latitude)
            XCTAssertEqual(camera.centerCoordinate.longitude, pin.coordinate.longitude)
            XCTAssertEqual(camera.distance, min(distance, 350), accuracy: 0.01)
            XCTAssertEqual(camera.heading, current.heading)
            XCTAssertEqual(camera.pitch, current.pitch)
        }
    }

    func testSearchPinBeforeFirstCameraFrameAndInvalidCoordinate() {
        let pin = MapHomeSearchResult(title: "시험", subtitle: "", coordinate: .init(latitude: 1, longitude: 2))
        XCTAssertEqual(MapHomeSearchPolicy.resultCamera(for: pin, current: nil)?.distance, 350)
        let invalid = MapHomeSearchResult(title: "", subtitle: "", coordinate: kCLLocationCoordinate2DInvalid)
        XCTAssertNil(MapHomeSearchPolicy.resultCamera(for: invalid, current: nil))
    }

    func testSearchCentersOnCurrentLocation() {
        // 대표 지시(SRC1108A01): 보고 있는 지도와 상관없이 현재 위치 둘레를 먼저 찾는다.
        let visible = CLLocationCoordinate2D(latitude: 35.1, longitude: 129.0)
        let tokyo = CLLocationCoordinate2D(latitude: 35.68, longitude: 139.76)
        let region = MapHomeSearchPolicy.region(visibleCenter: visible, visibleSpan: MKCoordinateSpan(latitudeDelta: 3, longitudeDelta: 3), current: tokyo)
        XCTAssertEqual(region.center.latitude, 35.68, accuracy: 1e-9)
        XCTAssertEqual(region.center.longitude, 139.76, accuracy: 1e-9)
        XCTAssertEqual(region.span.latitudeDelta, MapHomeSearchPolicy.minimumSpanDegrees)
        let unknown = MapHomeSearchPolicy.region(visibleCenter: visible, visibleSpan: MKCoordinateSpan(latitudeDelta: 1, longitudeDelta: 1), current: nil)
        XCTAssertEqual(unknown.center.latitude, 35.1, accuracy: 1e-9, "위치를 모르면 보고 있는 지도")
        XCTAssertEqual(unknown.span.latitudeDelta, 1)
    }

    @MainActor
    func testSearchWidensAroundSameCenterButNeverWorldwide() {
        // SRC1108A02: 근처에 없으면 같은 중심으로 6배씩 두 번까지만 넓힌다. 전 세계로 넘기면 해외 결과가 먼저 떴다.
        let base = MapHomeSearchPolicy.region(visibleCenter: CLLocationCoordinate2D(latitude: 0, longitude: 0), visibleSpan: MKCoordinateSpan(latitudeDelta: 0, longitudeDelta: 0), current: CLLocationCoordinate2D(latitude: 37.53, longitude: 126.83))
        let widest = MapHomeSearchCompleter.widened(base, step: MapHomeSearchCompleter.maxWidenSteps)
        XCTAssertEqual(widest.center.latitude, 37.53, accuracy: 1e-9)
        XCTAssertEqual(widest.span.latitudeDelta, 18, accuracy: 1e-9, "0.5° × 6 × 6 = 18°: 한반도와 주변까지만")
        XCTAssertLessThanOrEqual(MapHomeSearchCompleter.widened(base, step: 5).span.latitudeDelta, 60)
    }

    func testLocalMatchesFindMiddleOfNameInVisitedPlacesNearestFirst() {
        func point(_ lat: Double, _ lon: Double) -> GeoPoint {
            GeoPoint(latitude: lat, longitude: lon, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5)
        }
        let span = TimeSpan(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 600))
        let park = PlaceStay(placeKey: "a", displayName: "회사", buildingName: "LG사이언스파크", span: span, confidence: .medium, point: point(37.56, 126.83))
        let far = PlaceStay(placeKey: "b", displayName: "부산 사이언스홀", span: span, confidence: .medium, point: point(35.1, 129.0))
        let again = PlaceStay(placeKey: "c", displayName: "회사", buildingName: "LG사이언스파크", span: span, confidence: .medium, point: point(37.56, 126.83))
        let here = CLLocationCoordinate2D(latitude: 37.53, longitude: 126.66)
        let matches = MapHomeSearchPolicy.localMatches("사이언스", places: [], visited: [far, park, again], origin: here, language: .korean)
        XCTAssertEqual(matches.map(\.title), ["LG사이언스파크", "부산 사이언스홀"], "중간 글자로 찾고, 가까운 곳이 먼저, 같은 이름은 한 번")
        XCTAssertEqual(MapHomeSearchPolicy.localMatches("lg사이", places: [], visited: [park], language: .korean).first?.title, "LG사이언스파크", "대소문자 무시")
    }

    func testLocalMatchesFindSavedPlacesBeforeStations() {
        let office = FrequentPlace(kind: .company, name: "가정동 사무실", point: GeoPoint(latitude: 37.52, longitude: 126.67, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5))
        let matches = MapHomeSearchPolicy.localMatches("가정", places: [office], language: .korean)
        XCTAssertEqual(matches.first?.title, "가정동 사무실")
        XCTAssertTrue(matches.dropFirst().contains { $0.title.hasPrefix("가정") }, "가정역도 찾는다")
        XCTAssertLessThanOrEqual(matches.count, MapHomeSearchPolicy.localLimit)
        XCTAssertTrue(MapHomeSearchPolicy.localMatches("", places: [office], language: .korean).isEmpty)
    }
}

/// 장소 도착·출발·기상 알림 판정. 같은 일은 같은 열쇠로 한 번만 알린다(ALM1021A01).
final class MapHomeAlarmPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func stay(_ startMinutesAgo: Double, _ endMinutesAgo: Double, key: String = "office") -> PlaceStay {
        PlaceStay(placeKey: key, displayName: "회사", span: TimeSpan(start: now - startMinutesAgo * 60, end: now - endMinutesAgo * 60), confidence: .medium)
    }

    func testArrivalIsRecentOnlyAndKeyStableAcrossRecompute() {
        let kinds = ["office": FrequentPlaceKind.company]
        let fresh = MapHomeAlarmPolicy.placeEvents(stays: [stay(23, 0)], placeKinds: kinds, now: now, language: .korean)
        XCTAssertEqual(fresh.map(\.kind), [.arriveCompany])
        let recomputed = MapHomeAlarmPolicy.placeEvents(stays: [stay(23.2, 0)], placeKinds: kinds, now: now, language: .korean)
        XCTAssertEqual(recomputed.first?.key, fresh.first?.key, "다시 계산돼 몇 초 달라져도 같은 10분 칸이면 같은 일")
        XCTAssertTrue(MapHomeAlarmPolicy.placeEvents(stays: [stay(90, 0)], placeKinds: kinds, now: now, language: .korean).isEmpty, "45분 넘은 도착은 알리지 않는다")
        XCTAssertTrue(MapHomeAlarmPolicy.placeEvents(stays: [stay(20, 0)], placeKinds: [:], now: now, language: .korean).isEmpty, "등록하지 않은 곳")
    }

    func testDepartureWaitsAndIgnoresQuickReturn() {
        let kinds = ["office": FrequentPlaceKind.company]
        func leaves(_ stays: [PlaceStay]) -> [MapHomeAlarmKind] {
            MapHomeAlarmPolicy.placeEvents(stays: stays, placeKinds: kinds, now: now, language: .korean).map(\.kind).filter { $0 == .leaveCompany }
        }
        XCTAssertEqual(leaves([stay(300, 20)]), [.leaveCompany])
        XCTAssertTrue(leaves([stay(300, 5)]).isEmpty, "떠난 지 10분이 안 됐다")
        XCTAssertTrue(leaves([stay(300, 30), stay(25, 0)]).isEmpty, "10분 안에 다시 왔다")
    }

    func testWakeIsOncePerDayAndNeedsSettledEnd() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        func phases(_ endMinutesAgo: Double) -> [DayPhaseSpan] {
            [DayPhaseSpan(phase: .sleep, span: TimeSpan(start: now - 8 * 3_600, end: now - endMinutesAgo * 60))]
        }
        let first = MapHomeAlarmPolicy.wakeEvent(phases: phases(10), now: now, calendar: calendar, language: .korean)
        let again = MapHomeAlarmPolicy.wakeEvent(phases: phases(12), now: now, calendar: calendar, language: .korean)
        XCTAssertEqual(first?.kind, .wakeUp)
        XCTAssertEqual(first?.key, again?.key, "하루 한 번")
        XCTAssertNil(MapHomeAlarmPolicy.wakeEvent(phases: phases(1), now: now, calendar: calendar, language: .korean), "막 깬 2분 안")
        XCTAssertNil(MapHomeAlarmPolicy.wakeEvent(phases: phases(60), now: now, calendar: calendar, language: .korean), "45분 넘게 지난 기상")
    }
}


/// 가계부가 홈을 덮는 동안 홈 갱신을 멈추는 문(LGS1115A01).
final class MapHomeLiveGateTests: XCTestCase {
    func testHomeIsLiveOnlyWhenSceneIsActiveAndNothingCoversIt() {
        XCTAssertTrue(MapHomeCoverSet.isHomeLive(isSceneActive: true, isCovered: false))
        XCTAssertFalse(MapHomeCoverSet.isHomeLive(isSceneActive: true, isCovered: true))
        XCTAssertFalse(MapHomeCoverSet.isHomeLive(isSceneActive: false, isCovered: false))
        XCTAssertFalse(MapHomeCoverSet.isHomeLive(isSceneActive: false, isCovered: true))
    }

    func testCoverSetReportsOnlyRealChanges() {
        var covers = MapHomeCoverSet()
        XCTAssertFalse(covers.isCovered)
        XCTAssertFalse(covers.set(.ledger, covering: false))
        XCTAssertTrue(covers.set(.ledger, covering: true))
        XCTAssertTrue(covers.isCovered)
        XCTAssertFalse(covers.set(.ledger, covering: true))
        XCTAssertTrue(covers.set(.ledger, covering: false))
        XCTAssertFalse(covers.isCovered)
    }

    func testHeldValueFollowsLiveValueAndFreezesWhileCovered() {
        var live = 1
        var reads = 0
        var held = MapHomeHeldValue(0)
        let read: () -> Int = { reads += 1; return live }
        XCTAssertEqual(held.read(isCovered: false, live: read), 1)
        live = 2
        XCTAssertEqual(held.read(isCovered: false, live: read), 2)
        XCTAssertEqual(reads, 2)

        // 덮인 동안은 붙들어 둔 값만 돌려주고 관찰 값은 읽지 않는다.
        live = 3
        XCTAssertEqual(held.read(isCovered: true, live: read), 2)
        live = 4
        XCTAssertEqual(held.read(isCovered: true, live: read), 2)
        XCTAssertEqual(reads, 2)

        // 덮개가 걷히면 첫 읽기에 최신 값으로 따라잡는다.
        XCTAssertEqual(held.read(isCovered: false, live: read), 4)
        XCTAssertEqual(reads, 3)
    }

    /// 같은 화면 밝기를 다시 받으면 기본 저장소를 건드리지 않는다(홈의 `@AppStorage`를 깨우지 않게).
    func testScreenActivityStoreSkipsUnchangedWrites() {
        PhoneScreenActivityStore.update(brightness: 0.42, isOn: true)
        var changes = 0
        let token = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: UserDefaults.standard, queue: nil
        ) { _ in changes += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        PhoneScreenActivityStore.update(brightness: 0.42, isOn: true)
        XCTAssertEqual(changes, 0)
        PhoneScreenActivityStore.update(brightness: 0.5, isOn: true)
        XCTAssertGreaterThan(changes, 0)
        XCTAssertEqual(PhoneScreenActivityStore.snapshot().brightness, 0.5)
        XCTAssertTrue(PhoneScreenActivityStore.snapshot().isOn)
    }

    func testMissingScreenBrightnessPreservesLastObservation() throws {
        let name = "ScreenActivityTest-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(PhoneScreenActivityStore.update(brightness: 0.42, isOn: true, defaults: defaults).brightness, 0.42)
        let background = PhoneScreenActivityStore.update(brightness: nil, isOn: false, defaults: defaults)
        XCTAssertEqual(background.brightness, 0.42)
        XCTAssertFalse(background.isOn)
        XCTAssertEqual(PhoneScreenActivityStore.snapshot(defaults: defaults), background)
        let next = PhoneScreenActivityStore.update(brightness: 0.8, isOn: true, defaults: defaults)
        XCTAssertEqual(next.brightness, 0.8)
        XCTAssertTrue(next.isOn)
    }

    /// 다른 설정이 저장돼도 홈을 깨우지 않고, 같은 키가 밖에서 바뀌면 따라간다(PRF1202A01).
    @MainActor
    func testQuietStorageOnlyReportsItsOwnChanges() {
        let name = "quiet-storage-test-\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        let storage = MapHomeQuietStorage(wrappedValue: false, "test.dotted.key", store: store)
        final class Counter: @unchecked Sendable { var changes = 0 }
        let counter = Counter()
        func watch() { withObservationTracking { _ = storage.wrappedValue } onChange: { counter.changes += 1 } }

        watch()
        store.set(1, forKey: "other")
        XCTAssertEqual(counter.changes, 0)

        store.set(true, forKey: "test.dotted.key")
        XCTAssertEqual(counter.changes, 1)
        XCTAssertTrue(storage.wrappedValue)

        storage.wrappedValue = false
        XCTAssertEqual(store.object(forKey: "test.dotted.key") as? Bool, false)
        store.removeObject(forKey: "test.dotted.key")
        XCTAssertFalse(storage.wrappedValue)
    }

    /// 메인 스레드가 막혀 있어도 다른 스레드의 설정 저장은 기다리지 않고, 값은 뒤에 따라온다(PRF1202A01).
    @MainActor
    func testQuietStorageDoesNotMakeBackgroundWritesWaitForMain() async throws {
        let name = "quiet-storage-test-\(UUID().uuidString)"
        let store = UserDefaults(suiteName: name)!
        defer { store.removePersistentDomain(forName: name) }
        let storage = MapHomeQuietStorage(wrappedValue: false, "test.dotted.key", store: store)
        XCTAssertFalse(storage.wrappedValue)

        let finished = DispatchSemaphore(value: 0)
        // 다른 스레드는 같은 설정 묶음을 이름으로 다시 열지 않고 이 객체에 바로 쓴다.
        nonisolated(unsafe) let shared = store
        Thread.detachNewThread {
            shared.set(true, forKey: "test.dotted.key")
            finished.signal()
        }
        // 메인 스레드를 막은 채 기다린다.
        XCTAssertEqual(finished.wait(timeout: .now() + 3), .success)
        XCTAssertFalse(storage.wrappedValue)

        for _ in 0..<200 where !storage.wrappedValue {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(storage.wrappedValue)
    }

    @MainActor
    func testLedgerPresenterDrivesTheGate() {
        let presenter = LedgerPresenter.shared
        let wasPresented = presenter.isPresented
        defer { presenter.isPresented = wasPresented }
        presenter.isPresented = true
        XCTAssertTrue(MapHomeLiveGate.shared.isCovered)
        presenter.isPresented = false
        XCTAssertFalse(MapHomeLiveGate.shared.isCovered)
    }

    // MARK: - Status band (HUX1116A02)

    func testStatusBandShowsEmptyDayOnlyOnPastDaysAndPermissionsOnlyToday() {
        XCTAssertEqual(MapHomeStatusBandPolicy.kind(isToday: false, dayIsEmpty: true, permissionsReady: false), .emptyDay)
        XCTAssertNil(MapHomeStatusBandPolicy.kind(isToday: false, dayIsEmpty: false, permissionsReady: false))
        XCTAssertEqual(MapHomeStatusBandPolicy.kind(isToday: true, dayIsEmpty: true, permissionsReady: false), .permissions)
        XCTAssertNil(MapHomeStatusBandPolicy.kind(isToday: true, dayIsEmpty: true, permissionsReady: true))
    }

    func testStatusBandHomeTipOnlyFirstThreeLaunchesTodayAfterPermissions() {
        XCTAssertNil(MapHomeStatusBandPolicy.kind(isToday: true, dayIsEmpty: false, permissionsReady: true, tipLaunches: 0))
        XCTAssertEqual(MapHomeStatusBandPolicy.kind(isToday: true, dayIsEmpty: false, permissionsReady: true, tipLaunches: 1), .homeTip)
        XCTAssertEqual(MapHomeStatusBandPolicy.kind(isToday: true, dayIsEmpty: false, permissionsReady: true, tipLaunches: 3), .homeTip)
        XCTAssertNil(MapHomeStatusBandPolicy.kind(isToday: true, dayIsEmpty: false, permissionsReady: true, tipLaunches: 4))
        XCTAssertEqual(MapHomeStatusBandPolicy.kind(isToday: true, dayIsEmpty: false, permissionsReady: false, tipLaunches: 1), .permissions)
        XCTAssertNil(MapHomeStatusBandPolicy.kind(isToday: false, dayIsEmpty: false, permissionsReady: true, tipLaunches: 1))
    }

    func testMenuFinderMatchesBothLanguagesAndKeywords() {
        let all = MapHomeMenuShortcut.allCases
        XCTAssertEqual(MapHomeMenuFinder.matches("카운터", in: all), [.counter])
        XCTAssertTrue(MapHomeMenuFinder.matches("COUNTER", in: all).contains(.counter))
        XCTAssertTrue(MapHomeMenuFinder.matches("백업", in: all).contains(.dataProtection))
        XCTAssertTrue(MapHomeMenuFinder.matches("  ", in: all).isEmpty)
        XCTAssertTrue(MapHomeMenuFinder.matches("단축어Siri", in: all).contains(.shortcuts))
    }

    @MainActor
    func testDaySummaryBandTextSkipsEmptyPartsAndCacheReusesValue() {
        XCTAssertNil(MapHomeDaySummaryBandPolicy.summary(places: 0, steps: nil, spent: 0, language: .korean))
        XCTAssertEqual(MapHomeDaySummaryBandPolicy.summary(places: 4, steps: 0, spent: 0, language: .korean), "머문 곳 4")
        let full = MapHomeDaySummaryBandPolicy.summary(places: 4, steps: 6240, spent: 18500, language: .korean)
        XCTAssertEqual(full?.components(separatedBy: " · ").count, 3)
        let cache = MapHomeDaySummaryBandCache()
        let key = MapHomeDaySummaryBandCache.Key(revision: 1, day: .distantPast, ledgerRevision: 0, english: false, minute: 0)
        var calls = 0
        _ = cache.value(for: key) { calls += 1; return "a" }
        XCTAssertEqual(cache.value(for: key) { calls += 1; return "b" }, "a")
        XCTAssertEqual(calls, 1)
        var next = key
        next.isComplete = true
        XCTAssertEqual(cache.value(for: next) { "loaded" }, "loaded")
        next.sealedSteps = 100
        XCTAssertEqual(cache.value(for: next) { "sealed" }, "sealed")
        next.revision = 2
        XCTAssertEqual(cache.value(for: next) { calls += 1; return "c" }, "c")
    }

    func testMenuRecentsKeepsNewestThreeWithoutDuplicates() {
        var raw = ""
        for shortcut in [MapHomeMenuShortcut.alerts, .dayCard, .alerts, .ledger, .car] {
            raw = MapHomeMenuFinder.recents(raw, adding: shortcut)
        }
        XCTAssertEqual(MapHomeMenuFinder.recentShortcuts(raw), [.car, .ledger, .alerts])
        XCTAssertEqual(MapHomeMenuFinder.recentShortcuts("alerts,unknown,car"), [.alerts, .car])
        XCTAssertFalse(MapHomeMenuShortcut.counter.opensSheet)
        XCTAssertTrue(MapHomeMenuShortcut.placeBook.opensSheet)
    }

    func testTravelFeatureDisabledByDefault() {
        XCTAssertFalse(TravelFeature.isEnabled)
        XCTAssertFalse(TravelFeature.allowsJob(.tripShare))
        XCTAssertTrue(TravelFeature.allowsJob(.ledger))
        XCTAssertFalse(TravelFeature.allowsAction(.openScreen(.travel)))
        XCTAssertFalse(TravelFeature.allowsAction(.openScreen(.passport)))
        XCTAssertTrue(TravelFeature.allowsAction(.openScreen(.ledger)))
        XCTAssertFalse(TravelFeature.allowsKind(.addTrip))
        XCTAssertFalse(TravelFeature.allowsKind(.operation("updateTripItem")))
        XCTAssertFalse(TravelFeature.allowsKind(.operation("addLedgerTrip")))
        XCTAssertTrue(TravelFeature.allowsKind(.setTravelMode))
        XCTAssertTrue(TravelFeature.allowsKind(.addExpense))
        XCTAssertTrue(MapHomeMenuShortcut.allCases.contains(.passport))
    }

    func testStatusBandDismissalIsPerKindAndDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let day = calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 23))!
        let key = MapHomeStatusBandPolicy.dayKey(day, calendar: calendar)
        XCTAssertEqual(key, "2026-11-03")
        XCTAssertEqual(MapHomeStatusBandPolicy.dismissalToken(.emptyDay, dayKey: key), "emptyDay:2026-11-03")
        XCTAssertNotEqual(
            MapHomeStatusBandPolicy.dismissalToken(.emptyDay, dayKey: key),
            MapHomeStatusBandPolicy.dismissalToken(.permissions, dayKey: key)
        )
    }

    func testVectorContentProjectsMarkersOnlyWhenViewportNeedsRefresh() {
        let marker = MapHomeVectorMarker(id: "test-marker", coordinate: .init(latitude: 0, longitude: 0))
        let movedMarker = MapHomeVectorMarker(id: marker.id, coordinate: .init(latitude: 1, longitude: 0))
        let frame = CGRect(x: 0, y: 0, width: 300, height: 600)

        func needsProjection(
            _ markers: [MapHomeVectorMarker], bounds: CGRect? = nil,
            cameraMoved: Bool = false, hasStyle: Bool = true, forceViewport: Bool = false
        ) -> Bool {
            MapHomeVectorViewport.needsContentProjection(
                cameraMoved: cameraMoved, hasStyle: hasStyle, forceViewport: forceViewport,
                previousMarkers: [marker], markers: markers, previousBounds: frame, bounds: bounds ?? frame
            )
        }

        XCTAssertFalse(needsProjection([marker]))
        XCTAssertTrue(needsProjection([movedMarker]))
        XCTAssertTrue(needsProjection([]))
        XCTAssertTrue(needsProjection([marker], bounds: frame.insetBy(dx: 10, dy: 0)))
        XCTAssertFalse(needsProjection([movedMarker], hasStyle: false))
        XCTAssertTrue(needsProjection([marker], forceViewport: true))
        XCTAssertTrue(needsProjection([marker], hasStyle: false, forceViewport: true))
        // 새 스타일이나 마커가 들어와도 카메라 명령이 이미 투영했다면 중복하지 않는다.
        XCTAssertFalse(needsProjection([movedMarker], cameraMoved: true, forceViewport: true))
    }

    /// 4개 벡터 경로 소스 중 바뀐 소스만 골라 `MLNShapeSource.shape` 불필요한 재대입을 막는다(PRF1215A01).
    func testMapHomeVectorSourceDiffOnlyMarksChangedSources() {
        let routeA = MapHomeVectorRouteContentKey(id: "a", geometrySignature: 1, colorHex: "#111111", opacity: 0.9)
        let routeB = MapHomeVectorRouteContentKey(id: "b", geometrySignature: 2, colorHex: "#222222", opacity: 0.9)
        let initial = MapHomeVectorContentKey(historical: [routeA], active: nil, expected: [], subway: [])
        let firstDiff = MapHomeVectorSourceDiff.between(previous: nil, current: initial)
        XCTAssertEqual(firstDiff, MapHomeVectorSourceDiff(historical: true, active: false, expected: false, subway: false))

        let sameDiff = MapHomeVectorSourceDiff.between(previous: initial, current: initial)
        XCTAssertFalse(sameDiff.anyChanged)

        let nextDay = MapHomeVectorContentKey(historical: [routeB], active: routeA, expected: [], subway: [])
        let dayDiff = MapHomeVectorSourceDiff.between(previous: initial, current: nextDay)
        XCTAssertEqual(dayDiff, MapHomeVectorSourceDiff(historical: true, active: true, expected: false, subway: false))
    }
}

private struct WeatherRailSeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension MapHomeLiveMapTests {
    @MainActor
    func testHistoricalRoutesReuseAndInvalidate() {
        let cache = MapHomeMapRenderCache()
        func overlay(_ i: Int) -> MapHomeTimelineRouteOverlay {
            .init(id: String(i), categoryID: "walk", opacity: 1, speedMetersPerSecond: nil,
                  coordinates: [], coordinateTimestamps: [])
        }
        var input = (0..<101).map(overlay)
        var builds = 0
        func build(_ item: MapHomeTimelineRouteOverlay) -> [MapHomeVectorRoute] {
            builds += 1
            return [.init(id: item.id, coordinates: [], geometrySignature: 1, colorHex: "#000000", opacity: 1)]
        }
        let start = CACurrentMediaTime()
        let old = (0..<300).map { _ in input.dropLast().flatMap(build).count }
        let mid = CACurrentMediaTime()
        XCTAssertEqual(builds, 30000)
        builds = 0
        let new = (0..<300).map { _ in cache.historicalRoutes(input, color: "a", build: build).count }
        let end = CACurrentMediaTime()
        print("PRF1231A02 history ms", (mid-start)*1000, (end-mid)*1000)
        XCTAssertEqual(old, new)
        XCTAssertEqual(builds, 100)
        let first = cache.historicalRoutes(input, color: "a", build: build)
        input[50] = overlay(999)
        let next = cache.historicalRoutes(input, color: "a", build: build)
        XCTAssertEqual(next[50].id, "999")
        func snapshot(_ values: [MapHomeVectorRoute]) -> MapHomeVectorRouteSnapshot {
            .init(historical: values, active: nil, expected: [], subway: [], segments: [])
        }
        XCTAssertFalse(snapshot(next).canReuse(nil, sameStyle: true))
        XCTAssertFalse(snapshot(next).canReuse(snapshot(next), sameStyle: false))
        XCTAssertTrue(snapshot(next).canReuse(snapshot(next), sameStyle: true))
        XCTAssertNotEqual(snapshot(first), snapshot(next))
        XCTAssertEqual(snapshot(next), snapshot(next.map { $0 }))
        _ = cache.historicalRoutes(input, color: "b", build: build)
        cache.invalidateRouteData()
        _ = cache.historicalRoutes(input, color: "b", build: build)
        XCTAssertEqual(builds, 400)
        XCTAssertTrue(cache.historicalRoutes([], color: "b", build: build).isEmpty)
    }
}

extension MapHomeLiveMapTests {
    func testIndexedMarkerBoundsAndDuplicateIDs() {
        var projector = MapHomeMarkerProjector()
        let camera = MapHomeMarkerProjector.Camera(latitude: 0, longitude: 0, altitude: 5,
                                                    heading: 0, pitch: 0, size: .zero)
        func marker(_ id: String, _ y: Double, _ x: Double) -> MapHomeVectorMarker {
            .init(id: id, coordinate: .init(latitude: y, longitude: x))
        }
        var input = [marker("home", 50, 0), marker("pawprint-a", 3, -179),
                     marker("pawprint-b", -3, 179), marker("pawprint-a", 0, 0)]
        func result(_ west: Double, _ east: Double) -> [String: CGPoint] {
            projector.points(markers: input, camera: camera,
                             visible: .init(south: -1, west: west, north: 1, east: east)) {
                CGPoint(x: $0.longitude, y: $0.latitude)
            }
        }
        XCTAssertEqual(result(-1, 1).count, 1)
        XCTAssertEqual(result(179, -179).count, 3)
        XCTAssertEqual(result(179, -179)["pawprint-a"]?.y, 3)
        XCTAssertEqual(projector.lastProjectionCount, 0)
        input[0] = marker("home", 51, 0)
        XCTAssertEqual(result(179, -179)["home"]?.y, 51)
        XCTAssertEqual(projector.lastProjectionCount, 1)
        input[1] = marker("pawprint-a", 0, 0)
        XCTAssertEqual(result(179, -179).count, 2)
        input.removeAll()
        XCTAssertTrue(result(-1, 1).isEmpty)
    }

    func testIndexedMarkerPanCost() {
        let markers = (0..<1000).map { i in
            MapHomeVectorMarker(id: "pawprint-\(i)", coordinate: .init(latitude: Double(i % 100) / 10,
                                                                        longitude: Double(i / 100)))
        }
        let times = (0..<180).map { Double($0) / 30 }
        func bounds(_ y: Double) -> MapHomeMarkerProjector.Bounds {
            .init(south: y, west: 2, north: y + 0.1, east: 3)
        }
        func project(_ c: CLLocationCoordinate2D) -> CGPoint { CGPoint(x: c.longitude, y: c.latitude) }
        let start = CACurrentMediaTime()
        let reference = times.map { y in
            var points: [String: CGPoint] = [:]
            var seen: [String: (Double, Double, CGPoint?)] = [:]
            seen.reserveCapacity(markers.count)
            points.reserveCapacity(markers.count)
            let area = bounds(y).expanded()
            for marker in markers where seen[marker.id] == nil {
                let c = marker.coordinate
                let point = marker.id.hasPrefix("pawprint-") && !area.contains(c) ? nil : project(c)
                seen[marker.id] = (c.latitude, c.longitude, point)
                if let point { points[marker.id] = point }
            }
            return points
        }
        let mid = CACurrentMediaTime()
        var projector = MapHomeMarkerProjector()
        let indexed = times.map { y in
            projector.points(markers: markers, camera: .init(latitude: y, longitude: 2, altitude: 5,
                heading: 0, pitch: 0, size: .zero), visible: bounds(y), project: project)
        }
        let end = CACurrentMediaTime()
        XCTAssertEqual(reference, indexed)
        print("PRF1231A03 marker ms", (mid-start)*1000, (end-mid)*1000)
    }
}

extension MapHomeLiveMapTests {
    @MainActor
    func testTinyASRFailureStopsWithoutSending() {
        let recorder = MapHomeDictation()
        recorder.isListening = true
        recorder.isTranscribing = true
        var failures = 0
        recorder.onTranscribed = { _ in XCTFail("실패한 음성 발송") }
        recorder.onRecognitionFailure = { _ in failures += 1 }
        recorder.failTinyDictation()
        XCTAssertFalse(recorder.isListening)
        XCTAssertFalse(recorder.isTranscribing)
        XCTAssertEqual(failures, 1)
    }

    func testTinyASRSelectionAndIntegrity() {
        XCTAssertEqual(DictationCohere.engine(preference: .tinyASR, modelsReady: true, languageCode: "ko"), .tinyASR)
        XCTAssertEqual(DictationCohere.engine(preference: .tinyASR, modelsReady: false, languageCode: "ko"), .apple)
        XCTAssertEqual(DictationCohere.engine(preference: .tinyASR, modelsReady: true, languageCode: "en"), .apple)
        XCTAssertThrowsError(try TinyDictationModel.korean.validate(Data([0])))
        XCTAssertThrowsError(try TinyDictationModel.vad.validate(Data(count: TinyDictationModel.vad.count)))
    }

    func testTinyASRKoreanAudio() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/validation/ASR1231A01/fixture")
        let voice = root.appendingPathComponent("voice.wav")
        guard FileManager.default.fileExists(atPath: voice.path) else { throw XCTSkip("한국어 합성 음성 및 모델이 있는 Mac 전용") }
        let download = FileManager.default.fileExists(atPath: root.appendingPathComponent("download.enabled").path)
        let folder = root.appendingPathComponent(download ? "download" : "models")
        if download, !TinyDictationModel.ready(at: folder) { try await TinyDictationModel.install(at: folder) }
        for file in TinyDictationModel.files where !download {
            let data = try file.unpack(folder.appendingPathComponent(file.name + ".gz"))
            let target = folder.appendingPathComponent(file.name)
            if !FileManager.default.fileExists(atPath: target.path) { try data.write(to: target, options: .withoutOverwriting) }
        }
        XCTAssertTrue(TinyDictationModel.ready(at: folder))
        let file = try AVAudioFile(forReading: voice)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: try XCTUnwrap(buffer.floatChannelData)[0], count: Int(buffer.frameLength)))
        let runtime = TinyDictationRuntime(directory: folder)
        let partial = try await runtime.transcribe(samples, sampleRate: file.processingFormat.sampleRate, final: false)
        XCTAssertFalse(partial.isEmpty)
        let text = try await runtime.transcribe(samples, sampleRate: file.processingFormat.sampleRate, final: true)
        for word in ["어제", "시간", "오늘", "이동", "거리"] { XCTAssertTrue(text.contains(word), word) }
    }
}
