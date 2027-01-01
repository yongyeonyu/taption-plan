import CoreLocation
import XCTest
@testable import TaptionPlan

final class RouteTimelineDataTests: XCTestCase {
    @MainActor
    func testIdleWeatherBudget() {
        for kind in [MapHomeHomeWeatherKind.cloud, .partlyCloudy, .fog] {
            XCTAssertEqual(kind.frameInterval(playing: false, windSpeed: 2), 1.0 / 8)
            XCTAssertEqual(kind.frameInterval(playing: true, windSpeed: 2), 1.0 / 24)
            XCTAssertEqual(kind.frameInterval(playing: false, windSpeed: 7), 1.0 / 24)
        }
        XCTAssertEqual(MapHomeHomeWeatherKind.rain.frameInterval(playing: false, windSpeed: 0), 1.0 / 24)
    }

    @MainActor
    func testDayCacheReusesGeometryAndRejectsInvalidPaths() throws {
        let day = TaptionPlanDayKey(date: date(0))
        let points = (0..<4096).map { CLLocationCoordinate2D(latitude: 1, longitude: Double($0) / 10000) }
        let times = points.indices.map { date(0).addingTimeInterval(Double($0)) }
        func route(_ stamps: [Date]) -> MapHomeTimelineRouteOverlay {
            MapHomeTimelineRouteOverlay(id: "test", categoryID: "test", opacity: 1, speedMetersPerSecond: nil,
                                        coordinates: points, coordinateTimestamps: stamps)
        }
        let payload = MapHomeDayCachePayload(sourceUpdatedAt: nil, rawRevision: 7, sourceFingerprint: "test",
            readingsFingerprint: nil, centerLatitude: 1, centerLongitude: 0, latitudeDelta: 1, longitudeDelta: 1,
            timeline: [route(times)], expected: [], subway: [], subwayMinute: nil, temporaryLocations: nil)
        MapHomeDayCacheMemory.store(payload, day: day, algorithmKey: "test", styleKey: "test", generation: 1)
        let hit = try XCTUnwrap(MapHomeDayCacheMemory.payload(day: day, algorithmKey: "test", styleKey: "test", generation: 1))
        let cached = try XCTUnwrap(hit.timeline.first)
        XCTAssertTrue(MapHomeDayCachePayload.validTimeline(cached))
        points.withUnsafeBufferPointer { original in
            cached.coordinates.withUnsafeBufferPointer { XCTAssertEqual($0.baseAddress, original.baseAddress) }
        }
        XCTAssertFalse(MapHomeDayCachePayload.validTimeline(route([])))
        XCTAssertFalse(MapHomeDayCachePayload.validPath([points[0], .init(latitude: 91, longitude: 0)]))
        XCTAssertNil(MapHomeDayCacheMemory.payload(day: day, algorithmKey: "test", styleKey: "test", generation: 2))
    }

    func testPhotoMergeMatchesStableSortAndCancels() throws {
        let invalid = SensorReading(timestamp: Date(timeIntervalSinceReferenceDate: .nan))
        let readings = [1, 3, 3, 7].map { SensorReading(timestamp: date($0)) }
        let photos = [8, 3, 0, 3, 5].map { SensorReading(timestamp: date($0)) } + [invalid]
        for raw in [[], readings, Array(readings.reversed()), readings + [invalid]] {
            for additions in [[], photos] {
                let expected = (raw + additions).filter { RouteTimelineTimestamp.isValid($0.timestamp) }
                    .sorted { $0.timestamp < $1.timestamp }
                let actual = try AppModel.mergePhotoReadings(additions, into: raw)
                XCTAssertEqual(actual.map(\.id), expected.map(\.id))
            }
        }
        var checks = 0
        let raw = Array(repeating: readings[0], count: 1024)
        XCTAssertThrowsError(try AppModel.mergePhotoReadings(photos, into: raw) {
            checks += 1
            if checks == 3 { throw CancellationError() }
        }) { XCTAssertTrue($0 is CancellationError) }
    }

    func testPhotoBackfillBoundariesAndUnorderedLocations() {
        let point = GeoPoint(latitude: 0, longitude: 0, altitude: 0, horizontalAccuracy: 1, verticalAccuracy: 1)
        let span = TimeSpan(start: date(0), end: date(60))
        let raw = [40, 10].map { minute in
            var reading = SensorReading(timestamp: date(minute))
            reading.point = point
            return reading
        } + [SensorReading(timestamp: date(20))]
        let photos = [-1, 0, 5, 15, 16, 20, 25, 35, 45, 46, 60].map { minute in
            PhotoMoment(id: String(minute), capturedAt: date(minute), pixelWidth: 2, pixelHeight: 2,
                        isFavorite: false, isHiddenFromTimeline: minute == 25, location: point)
        }
        for input in [raw, Array(raw.reversed())] {
            let result = AppModel.photoBackfillReadings(in: span, existingReadings: input, photos: photos)
            XCTAssertEqual(result.map(\.timestamp), [0, 16, 20, 46].map { date($0) })
        }
    }

    func testPhotoMergeLargeSortedArchive() throws {
        let start = date(0)
        let raw = (0..<2706).map { SensorReading(timestamp: start.addingTimeInterval(Double($0) * 20)) }
        let photos = (0..<12).reversed().map { SensorReading(timestamp: start.addingTimeInterval(Double($0) * 4050)) }
        var old: [Double] = [], new: [Double] = []
        for _ in 0..<5 {
            let t = ProcessInfo.processInfo.systemUptime
            let baseline = try RouteTimelineCancellableSort.sorted(
                (raw + photos).filter { RouteTimelineTimestamp.isValid($0.timestamp) },
                by: { $0.timestamp < $1.timestamp }, cancellationCheck: { try Task.checkCancellation() })
            let u = ProcessInfo.processInfo.systemUptime
            let result = try AppModel.mergePhotoReadings(photos, into: raw)
            let v = ProcessInfo.processInfo.systemUptime
            old.append((u - t) * 1000)
            new.append((v - u) * 1000)
            XCTAssertEqual(result.map(\.id), baseline.map(\.id))
        }
        print("PRF0101A06 median_ms", old.sorted()[2], new.sorted()[2])
    }

    @MainActor
    func testEarlyHistorySourceRequiresSameSpanRevisionAndZone() {
        let span = TimeSpan(start: date(0), end: date(1440))
        let read = AppModel.HistorySourceRead(span: span, revision: 3, zone: "UTC",
            task: Task { (snapshot: TaptionDataSnapshot.empty, fingerprint: nil) })
        XCTAssertTrue(read.matches(span: span, revision: 3, zone: "UTC"))
        XCTAssertFalse(read.matches(span: span, revision: 4, zone: "UTC"))
        XCTAssertFalse(read.matches(span: span, revision: 3, zone: "Asia/Seoul"))
        XCTAssertFalse(read.matches(span: TimeSpan(start: date(1440), end: date(2880)), revision: 3, zone: "UTC"))
    }

    func testDaySourceNarrowingKeepsOverlappingRecordsAndFingerprint() {
        let day = TimeSpan(start: date(0), end: date(1440))
        var source = TaptionDataSnapshot.empty
        source.actuals = [
            ActualRecord(planID: nil, title: "첫째", categoryID: "activity",
                startedAt: date(-10), endedAt: date(10), source: .location),
            ActualRecord(planID: nil, title: "둘째", categoryID: "activity",
                startedAt: date(1500), endedAt: date(1510), source: .location)
        ]
        source.places = [
            PlaceStay(placeKey: "place-a", displayName: "가짜 장소",
                span: TimeSpan(start: date(1430), end: date(1450)),
                confidence: .high),
            PlaceStay(placeKey: "place-b", displayName: "가짜 다른 장소",
                span: TimeSpan(start: date(1500), end: date(1510)),
                confidence: .high)
        ]
        source.travel = [
            TravelSegment(mode: .walking, span: TimeSpan(start: date(20), end: date(30)),
                distanceMeters: 100, confidence: .high, evidence: [], isConfirmed: false),
            TravelSegment(mode: .walking, span: TimeSpan(start: date(1500), end: date(1510)),
                distanceMeters: 100, confidence: .high, evidence: [], isConfirmed: false)
        ]
        let narrowed = PlanDayDataSnapshot.sourceForDay(source, in: day)
        XCTAssertEqual(PlanDayDataSnapshot.fingerprintOfDaySource(narrowed, cancellationCheck: {}),
                       PlanDayDataSnapshot.sourceFingerprint(date: day.start, source: source, calendar: calendar))
        XCTAssertThrowsError(try PlanDayDataSnapshot.fingerprintOfDaySource(narrowed) { throw CancellationError() })
        XCTAssertEqual(narrowed.actuals.count, 1)
        XCTAssertEqual(narrowed.places.count, 1)
        XCTAssertEqual(narrowed.travel.count, 1)
        let readings = SensorReadingsLoadResult(readings: [], isComplete: true)
        let original = PlanDayDataSnapshot.make(date: date(0), sourceRevision: 1,
            source: source, sensorResult: readings, calendar: calendar)
        let selected = PlanDayDataSnapshot.make(date: date(0), sourceRevision: 1,
            source: narrowed, sensorResult: readings, calendar: calendar)
        XCTAssertEqual(selected, original)
    }

    @MainActor
    func testIncompleteLoadFallsBackOnlyToMatchingCompleteDay() async {
        let selected = date(300)
        func snapshot(_ day: Date, complete: Bool = true, version: UInt64 = TaptionPlanV3Store.projectionVersion) -> PlanDayDataSnapshot {
            PlanDayDataSnapshot(day: day, sourceRevision: 1, sourceUpdatedAt: day, projectionVersion: version,
                                actuals: [], places: [], travel: [], readings: [], isComplete: complete)
        }
        let start = Calendar.autoupdatingCurrent.startOfDay(for: selected)
        let valid = snapshot(start)
        let invalid = [snapshot(start.addingTimeInterval(-1)), snapshot(selected, complete: false),
                       snapshot(selected, version: .max)]
        for candidate in invalid {
            let recovered = await MapHomeRouteReadingsPolicy.fallbackSnapshot(for: selected, displayed: candidate) { valid }
            XCTAssertEqual(recovered, valid)
            let rejected = await MapHomeRouteReadingsPolicy.fallbackSnapshot(for: selected, displayed: nil) { candidate }
            XCTAssertNil(rejected)
        }
        let retained = await MapHomeRouteReadingsPolicy.fallbackSnapshot(for: selected, displayed: valid) {
            XCTFail("같은 날짜의 완전한 기록을 다시 읽음")
            return nil
        }
        XCTAssertEqual(retained, valid)
    }

    @MainActor
    func testCompletedHistoryCancelsPreviewBeforeReading() async {
        let preview = Task { @MainActor in
            await MapHomeDayPreview.load(delayForFullLoad: true, isCurrent: { true }, read: {
                XCTFail("본 조회가 끝나면 미리보기를 읽지 않아야 한다")
            }, apply: { _ in XCTFail("취소한 미리보기") })
        }
        await Task.yield()
        preview.cancel()
        await preview.value
    }

    @MainActor
    func testSlowHistoryWaitsBeforeReadingPreview() async {
        let start = ContinuousClock.now
        var applied = 0
        await MapHomeDayPreview.load(delayForFullLoad: true, isCurrent: { true }, read: {
            XCTAssertGreaterThanOrEqual(start.duration(to: .now), .milliseconds(120))
            return 1
        }, apply: { applied += $0 })
        XCTAssertEqual(applied, 1)
    }

    @MainActor
    func testPreviewRejectsSelectionChangeDuringRead() async {
        var generation = 1
        await MapHomeDayPreview.load(delayForFullLoad: false, isCurrent: { generation == 1 }, read: {
            generation += 1
            return 1
        }, apply: { _ in XCTFail("선택이 바뀐 뒤 이전 미리보기 적용") })
        XCTAssertEqual(generation, 2)
    }

    @MainActor
    func testCancelledMinutePreviewCannotReplaceCompletedDay() async {
        var pending: CheckedContinuation<Int, Never>?
        var displayed = 0
        let preview = Task { @MainActor in
            await MapHomeDayPreview.load(delayForFullLoad: false, isCurrent: { true }, read: {
                await withCheckedContinuation { pending = $0 }
            }, apply: { displayed = $0 })
        }
        while pending == nil { await Task.yield() }
        preview.cancel()
        // 미리보기의 읽기가 아직 끝나지 않아도 본 조회 결과를 보여 줄 수 있다.
        displayed = 2
        pending?.resume(returning: 1)
        await preview.value
        XCTAssertEqual(displayed, 2)
    }

    @MainActor
    func testRouteReadingsLoadStateHidesPreviousDayRoutesDuringSwitch() {
        let dayA = Calendar.autoupdatingCurrent.startOfDay(for: date(0))
        let dayB = dayA.addingTimeInterval(-86_400)
        let state = MapHomeRouteReadingsLoadState.loaded(dayA)
        XCTAssertTrue(state.belongs(to: dayA))
        XCTAssertFalse(state.belongs(to: dayB))
        XCTAssertFalse(state.isLoaded(for: dayB))
        XCTAssertFalse(state.isResolved(for: dayB))
    }

    @MainActor
    func testFastMergedDayReadingsMatchesPolicyOrderAndDeduplication() {
        let span = TimeSpan(start: date(0), end: date(1440))
        let first = reading(10, latitude: 37.1)
        let second = reading(20, latitude: 37.2)
        let ordered = [first, second]
        XCTAssertEqual(
            MapHomeView.fastMergedDayReadings(existing: [], loaded: ordered, in: span, replacingPhotoLocations: true),
            MapHomeRouteReadingsPolicy.merging(existing: [], loaded: ordered, in: span, replacingPhotoLocations: true)
        )
        let reversed = [second, first]
        XCTAssertEqual(
            MapHomeView.fastMergedDayReadings(existing: [], loaded: reversed, in: span, replacingPhotoLocations: true),
            MapHomeRouteReadingsPolicy.merging(existing: [], loaded: reversed, in: span, replacingPhotoLocations: true)
        )
        let duplicated = [first, first, second]
        XCTAssertEqual(
            MapHomeView.normalizedTransitBoardingReadings(stored: duplicated, live: [], latest: nil),
            [first, second]
        )
    }

    func testPastDayReusesOrderedStorageAndDeduplicatesChangedTimes() {
        let span = TimeSpan(start: date(0), end: date(1440))
        let rows = (0..<2706).map { index -> SensorReading in
            var value = reading(0, latitude: 0)
            value.timestamp = span.start.addingTimeInterval(Double(index))
            return value
        }
        let live = [reading(1500, latitude: 0)]
        var before = [Double]()
        var after = [Double]()
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            let reference = MapHomeRouteReadingsPolicy.mergeAndSort(existing: rows, loaded: live, in: span,
                                                                    replacingPhotoLocations: false)
            let middle = ProcessInfo.processInfo.systemUptime
            let result = MapHomeRouteReadingsPolicy.merging(existing: rows, loaded: live, in: span)
            let end = ProcessInfo.processInfo.systemUptime
            before.append((middle - start) * 1000)
            after.append((end - middle) * 1000)
            XCTAssertEqual(result, reference)
            rows.withUnsafeBufferPointer { original in
                result.withUnsafeBufferPointer { XCTAssertEqual(original.baseAddress, $0.baseAddress) }
            }
        }
        print("PRF0101A04 merge-ms", before.sorted()[2], after.sorted()[2])
        var later = rows[0]
        later.timestamp = rows[2].timestamp
        let duplicates = [rows[0], rows[1], later]
        XCTAssertEqual(MapHomeRouteReadingsPolicy.merging(existing: [], loaded: duplicates, in: span), [rows[1], later])
        XCTAssertEqual(MapHomeRouteReadingsPolicy.merging(existing: duplicates, loaded: live, in: span), [rows[1], later])
    }

    func testPlaybackAndScrubbingStayAtOfficeAfterEarlierHomeMovement() throws {
        let readings = [reading(30, latitude: 37), reading(31, latitude: 37.0001),
            reading(600, latitude: 37.1), reading(601, latitude: 37.1)]
        let projection = MapHomeWBSPlaybackProjection.make(selectedDate: date(0),
            places: [], travel: [], readings: readings, calendar: calendar)
        XCTAssertFalse(projection.legs.isEmpty)
        XCTAssertNotNil(projection.frame(at: date(30).addingTimeInterval(30)))
        XCTAssertNil(projection.frame(at: date(610)))

        // Sequential playback and a direct seek resolve the same timestamp,
        // including a stationary arrival that produced no movement leg.
        for minute in [600, 601, 610, 610] {
            let location = try XCTUnwrap(MapHomePlaybackLocation.resolve(at: date(minute),
                frame: projection.frame(at: date(minute)), normalizedReadings: readings,
                calendar: calendar))
            XCTAssertEqual(location.coordinate, readings.last?.point)
            XCTAssertEqual(location.cameraCoordinate, location.coordinate)
        }
    }

    func testPlaybackArrivalUsesLastFixAtExactMovementEnd() throws {
        let readings = [reading(599, latitude: 37), reading(600, latitude: 37.0001)]
        let projection = MapHomeWBSPlaybackProjection.make(selectedDate: date(0),
            places: [], travel: [], readings: readings, calendar: calendar)
        XCTAssertNotNil(projection.frame(at: date(599)))
        XCTAssertNil(projection.frame(at: date(600)))
        for minute in [600, 601, 620] {
            let location = try XCTUnwrap(MapHomePlaybackLocation.resolve(at: date(minute),
                frame: projection.frame(at: date(minute)), normalizedReadings: readings,
                calendar: calendar))
            XCTAssertEqual(location.coordinate, readings.last?.point)
            XCTAssertEqual(location.cameraCoordinate, readings.last?.point)
        }
    }

    func testPlaybackGapUsesOfficeFixInsteadOfFutureReturnHome() throws {
        let readings = [reading(600, latitude: 37.1), reading(700, latitude: 37)]
        let location = try XCTUnwrap(MapHomePlaybackLocation.resolve(at: date(650),
            frame: nil, normalizedReadings: readings, calendar: calendar))
        XCTAssertEqual(location.coordinate, readings.first?.point)
        XCTAssertEqual(location.cameraCoordinate, readings.first?.point)
    }

    func testPlaybackDoesNotReuseStaleFrameOrAnotherDayOrFutureFix() throws {
        let readings = [reading(30, latitude: 37), reading(31, latitude: 37.0001)]
        let projection = MapHomeWBSPlaybackProjection.make(selectedDate: date(0),
            places: [], travel: [], readings: readings, calendar: calendar)
        let oldFrame = try XCTUnwrap(projection.frame(at: date(30)))
        XCTAssertNil(MapHomePlaybackLocation.resolve(at: date(600), frame: oldFrame,
            normalizedReadings: [], calendar: calendar))
        XCTAssertNil(MapHomePlaybackLocation.resolve(at: date(0), frame: nil,
            normalizedReadings: readings, calendar: calendar))
        XCTAssertNil(MapHomePlaybackLocation.resolve(at: date(1440), frame: oldFrame,
            normalizedReadings: readings, calendar: calendar))
    }

    func testPlaybackSeesLateStationaryFixWithoutNewMovementLeg() throws {
        let initial = [reading(30, latitude: 37), reading(31, latitude: 37.0001)]
        let projection = MapHomeWBSPlaybackProjection.make(selectedDate: date(0),
            places: [], travel: [], readings: initial, calendar: calendar)
        let updated = initial + [reading(600, latitude: 37.1)]
        let next = MapHomeWBSPlaybackProjection.make(selectedDate: date(0),
            places: [], travel: [], readings: updated, calendar: calendar)
        XCTAssertEqual(projection, next)
        let location = try XCTUnwrap(MapHomePlaybackLocation.resolve(at: date(610),
            frame: projection.frame(at: date(610)), normalizedReadings: updated,
            calendar: calendar))
        XCTAssertEqual(location.coordinate, updated.last?.point)
        XCTAssertEqual(location.cameraCoordinate, location.coordinate)
    }

    func testPlaybackLocationPreservesSleepAnchorForMarkerAndCamera() throws {
        let readings = [reading(20, latitude: 37), reading(30, latitude: 37.01)]
        let projection = MapHomeWBSPlaybackProjection.make(selectedDate: date(0),
            places: [], travel: [], readings: readings,
            confirmedSleepSpans: [TimeSpan(start: date(20), end: date(40))], calendar: calendar)
        let frame = try XCTUnwrap(projection.frame(at: date(30)))
        let location = try XCTUnwrap(MapHomePlaybackLocation.resolve(at: date(30),
            frame: frame, normalizedReadings: readings, calendar: calendar))
        XCTAssertEqual(location.coordinate, readings.first?.point)
        XCTAssertEqual(location.cameraCoordinate, readings.first?.point)
        XCTAssertEqual(readings.last?.point?.latitude, 37.01)
    }

    func testPlaybackLocationPreservesConfirmedSubwayOverOldGPS() throws {
        var (travel, readings) = confirmedSubwayFixture()
        travel.subwayRoute = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정역", "마곡나루역"]))
        let expected = try XCTUnwrap(RouteTimelineDataEngine.confirmedSubwayCoordinates(
            for: travel, through: date(425)).last)
        let location = try XCTUnwrap(MapHomePlaybackLocation.resolve(at: date(425),
            frame: nil, normalizedReadings: [readings[0]], confirmedTravel: [travel],
            expectedCoordinate: readings[0].point, calendar: calendar))
        // 오래된 GPS에 붙지 않고 노선을 따라 앞으로 간다.
        let old = try XCTUnwrap(readings[0].point)
        XCTAssertGreaterThan(abs(location.coordinate.latitude - old.latitude), 0.01)
        XCTAssertEqual(location.coordinate.latitude, expected.latitude, accuracy: 0.002)
        XCTAssertEqual(location.cameraCoordinate, location.coordinate)
    }

    /// 자동으로 분류된 지하철(사용자가 확정하지 않은 구간)도 재생 중에는 노선 위를 달린다.
    /// `isConfirmed`는 "모드를 직접 고쳤다"는 뜻이라 자동 구간은 늘 false이고, 예전에는
    /// 그 구간에서 재생 프레임도 확정 노선도 없어 화랑이가 사라졌다(대표 지적, 2026-10-28).
    /// 표본이 빈 지하철 구간은 앞뒤 표본 사이를 일정한 속도로 잇고, 차로 바뀌지 않는다(PLB1103A01).
    func testSubwayGapMovesAtEstimatedSpeedBetweenSamples() throws {
        let route = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정역", "마곡나루역"]))
        let start = date(420)
        let segment = TravelSegment(mode: .subway, span: TimeSpan(start: start, end: start.addingTimeInterval(1800)),
            distanceMeters: 18_000, confidence: .high, evidence: [], isConfirmed: false, subwayRoute: route)
        let points = route.coordinates
        let a = points[points.count / 4], b = points[points.count * 3 / 4]
        func sample(_ point: GeoPoint, _ minutes: Double) -> SensorReading {
            var value = SensorReading(timestamp: start.addingTimeInterval(minutes * 60), point: point, motion: .automotive)
            value.gpsAvailable = true
            return value
        }
        let readings = [sample(a, 5), sample(b, 15)]
        func at(_ minutes: Double) throws -> GeoPoint {
            try XCTUnwrap(MapHomePlaybackLocation.subwayCoordinate(at: start.addingTimeInterval(minutes * 60), travel: [segment], readings: readings))
        }
        let first = try at(5), middle = try at(10), last = try at(15)
        XCTAssertEqual(first.latitude, a.latitude, accuracy: 0.001)
        XCTAssertEqual(last.latitude, b.latitude, accuracy: 0.001)
        let toMiddle = abs(middle.longitude - first.longitude), total = abs(last.longitude - first.longitude)
        XCTAssertGreaterThan(toMiddle, total * 0.2)
        XCTAssertLessThan(toMiddle, total * 0.8)
        // 마지막 표본 뒤에는 구간 끝까지 이어 가고, 앞에는 출발역부터 온다.
        let tail = try at(29.99)
        XCTAssertEqual(tail.longitude, try XCTUnwrap(points.last).longitude, accuracy: 0.01)
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.car, at: start.addingTimeInterval(60), travel: [segment]), .subway)
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.walking, at: start.addingTimeInterval(60), travel: [segment]), .walking)
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.car, at: start.addingTimeInterval(3600), travel: [segment]), .car)
        // 버스 구간 안의 자동차 모션은 버스로 재생한다(BSV1113A01).
        var bus = segment
        bus.mode = .bus
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.car, at: start.addingTimeInterval(60), travel: [bus]), .bus)
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.walking, at: start.addingTimeInterval(60), travel: [bus]), .walking)
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.car, at: start.addingTimeInterval(3600), travel: [bus]), .car)
        // 기차·배·비행기 구간도 그 수단으로, 자전거 구간은 걷기·자동차 모션도 자전거로.
        for mode in [TravelMode.train, .ship, .airplane] {
            var ride = segment
            ride.mode = mode
            XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.car, at: start.addingTimeInterval(60), travel: [ride]), mode)
            XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.walking, at: start.addingTimeInterval(60), travel: [ride]), .walking)
        }
        var bike = segment
        bike.mode = .cycling
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.car, at: start.addingTimeInterval(60), travel: [bike]), .cycling)
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(.walking, at: start.addingTimeInterval(60), travel: [bike]), .cycling)
        XCTAssertEqual(MapHomePlaybackLocation.ridingMode(nil, at: start.addingTimeInterval(60), travel: [bike]), .cycling)
    }

    /// GPS가 끊긴 구간은 앞뒤 표본으로 수단과 위치를 잇는다: 비행기, 지하차도의 차, 제자리는 수단 없음.
    func testSensorGapInfersModeAndKeepsMoving() throws {
        let start = date(420)
        func sample(_ latitude: Double, _ minutes: Double, _ motion: MotionKind) -> SensorReading {
            var value = SensorReading(timestamp: start.addingTimeInterval(minutes * 60),
                point: GeoPoint(latitude: latitude, longitude: 127, altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10), motion: motion)
            value.gpsAvailable = true
            return value
        }
        func mode(_ readings: [SensorReading]) -> TravelMode? {
            MapHomePlaybackLocation.gapMode(at: start.addingTimeInterval(30 * 60), travel: [], readings: readings)
        }
        let flight = [sample(37, 0, .walking), sample(33, 60, .walking)] // 약 445km, 60분
        XCTAssertEqual(mode(flight), .airplane)
        let underpass = [sample(37, 0, .automotive), sample(37.02, 60, .automotive)] // 2.2km, 느려도 자동차
        XCTAssertEqual(mode(underpass), .car)
        let fastAfterWalk = [sample(37, 0, .walking), sample(37.1, 30, .walking)] // 11km, 30분: 걸을 수 없다
        XCTAssertEqual(MapHomePlaybackLocation.gapMode(at: start.addingTimeInterval(15 * 60), travel: [], readings: fastAfterWalk), .car)
        var port = [sample(37, 0, .stationary), sample(37.2, 60, .stationary)]
        port[0].nearPort = true
        port[1].nearPort = true
        XCTAssertEqual(mode(port), .ship)
        let stay = [sample(37, 0, .stationary), sample(37.0001, 60, .stationary)]
        XCTAssertNil(mode(stay))
        let middle = try XCTUnwrap(MapHomePlaybackLocation.sensorGapCoordinate(at: start.addingTimeInterval(30 * 60), readings: flight))
        XCTAssertEqual(middle.latitude, 35, accuracy: 0.001)
        // 남쪽으로 날아가면 화살표도 남쪽이다.
        let heading = try XCTUnwrap(MapHomePlaybackLocation.gapHeading(at: start.addingTimeInterval(30 * 60), travel: [], readings: flight))
        XCTAssertEqual(heading, 180, accuracy: 1)
        // 저장된 구간이 있으면 그 수단이 먼저다.
        let segment = TravelSegment(mode: .subway, span: TimeSpan(start: start, end: start.addingTimeInterval(3600)),
            distanceMeters: 0, confidence: .high, evidence: [], isConfirmed: false)
        XCTAssertEqual(MapHomePlaybackLocation.gapMode(at: start.addingTimeInterval(30 * 60), travel: [segment], readings: flight), .subway)
    }

    func testStationNameFollowsAppLanguage() throws {
        let point = try XCTUnwrap(SubwayStationCatalog.stations.first { $0.stationName == "가정" }?.coordinate)
        XCTAssertEqual(TransitPlaceName.display("Gajeong Station", kind: .subwayStation, point: point, language: .korean), "가정")
        XCTAssertEqual(TransitPlaceName.display("가정역", kind: .subwayStation, point: point, language: .english), "Gajeong Station")
        XCTAssertEqual(TransitPlaceName.display("Gajeong Station", kind: .subwayStation, point: point, language: .english), "Gajeong Station")
        XCTAssertEqual(TransitPlaceName.display("검암", kind: .subwayStation, point: point, language: .korean), "검암")
        XCTAssertEqual(TransitPlaceName.romanized("검암"), "Geomam")
        XCTAssertEqual(TransitPlaceName.romanized("마곡나루"), "Magoknaru")
    }

    /// 자동 판정 지하철의 예상 경로는 표본이 끊긴 구간에만 그린다(PLB1103A01).
    func testAutomaticSubwayDrawsOnlyGapRoutes() throws {
        let route = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정역", "마곡나루역"]))
        let start = date(420)
        let segment = TravelSegment(mode: .subway, span: TimeSpan(start: start, end: start.addingTimeInterval(1800)),
            distanceMeters: 18_000, confidence: .high, evidence: ["지하철 노선 후보 확정"], isConfirmed: false, subwayRoute: route)
        let points = route.coordinates
        func sample(_ index: Int, _ minutes: Double) -> SensorReading {
            var value = SensorReading(timestamp: start.addingTimeInterval(minutes * 60), point: points[index], motion: .automotive)
            value.gpsAvailable = true
            return value
        }
        // 0~10분은 표본이 이어지고, 10~25분이 끊겼고, 25~30분은 다시 이어진다.
        var readings = stride(from: 0.5, through: 10, by: 0.5).map { sample(min(points.count / 4, Int($0)), $0) }
        readings += stride(from: 25.0, through: 29.5, by: 0.5).map { sample(points.count * 3 / 4, $0) }
        let slices = MapHomePlaybackLocation.subwayGapRoutes(segment: segment, readings: readings, through: segment.span.end)
        XCTAssertEqual(slices.count, 1)
        XCTAssertEqual(try XCTUnwrap(slices.first?.first).latitude, points[points.count / 4].latitude, accuracy: 0.002)
        XCTAssertEqual(try XCTUnwrap(slices.first?.last).latitude, points[points.count * 3 / 4].latitude, accuracy: 0.002)
        // 노선 전체의 예상 경로 발자국은 빼고, 끊긴 조각 발자국이 그 구간을 가리킨다(MAP1106A01).
        XCTAssertEqual(MapHomeUnconfirmedPaws.gapDrawnTravelIDs([segment]), [segment.id])
        let paws = MapHomeUnconfirmedPaws.subwayGapPoints(travel: [segment], readings: readings, through: segment.span.end, limit: 100)
        XCTAssertFalse(paws.isEmpty)
        XCTAssertTrue(paws.allSatisfy { $0.travelID == segment.id })
        let walking = TravelSegment(mode: .walking, span: segment.span, distanceMeters: 500, confidence: .high, evidence: [], isConfirmed: false)
        XCTAssertTrue(MapHomeUnconfirmedPaws.gapDrawnTravelIDs([walking]).isEmpty)
    }

    /// 노선 전체 발자국은 지하철 rail 경로에서 빠지고, 끊긴 조각은 미확정·미결정 구간만 남는다(MAP1106A01).
    func testSubwayPawPlanDrawsGapsOnlyForUndecidedRides() throws {
        let route = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정역", "마곡나루역"]))
        let start = date(420), span = TimeSpan(start: start, end: start.addingTimeInterval(1800))
        let ride = TravelSegment(mode: .subway, span: span, distanceMeters: 18_000, confidence: .high,
            evidence: [], isConfirmed: false, subwayRoute: route)
        var boarded = ride; boarded.id = UUID(); boarded.isConfirmed = true
        var deleted = ride; deleted.id = UUID()
        func rail(_ travel: TravelSegment, source: String = "rail") -> MapPredictedRoute {
            MapPredictedRoute(source: source, travelID: travel.id, mode: .subway, span: travel.span, coordinates: route.coordinates)
        }
        // 탑승 밖의 GPS 공백만 남는다. 탑승 안의 공백 직선은 SUB1108A01에서 뺀다.
        let walk = MapPredictedRoute(source: "gps-gap", travelID: nil, mode: .walking,
            span: TimeSpan(start: span.end.addingTimeInterval(60), end: span.end.addingTimeInterval(240)), coordinates: Array(route.coordinates.prefix(2)))
        let plan = MapHomeUnconfirmedPaws.plan(
            predicted: [rail(ride), rail(boarded), walk], confirmed: [rail(deleted)],
            decidedTravelIDs: [deleted.id], travel: [ride, boarded, deleted])
        XCTAssertEqual(plan.predicted, [walk])
        XCTAssertTrue(plan.confirmed.isEmpty, "확정한 지하철 경로도 역 직선 발자국을 찍지 않는다")
        XCTAssertEqual(plan.gapTravel.map(\.id), [ride.id], "탑승 확정·경로 결정(삭제 포함) 구간은 회색 조각이 없다")
        XCTAssertEqual(plan.gapRoutes[ride.id], rail(ride))
    }

    /// 철도 구간에서는 부정확한 위치를 발자국으로 놓지 않는다(MAP1106A01).
    func testPawprintLedgerSkipsLooseFixesOnRail() {
        let start = date(420)
        func reading(_ second: Double, lat: Double, accuracy: Double, quality: LocationFixQuality = .precise) -> SensorReading {
            var value = SensorReading(timestamp: start.addingTimeInterval(second),
                point: GeoPoint(latitude: lat, longitude: 127, altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 10))
            value.locationFixQuality = quality
            return value
        }
        let readings = [reading(0, lat: 37.000, accuracy: 10), reading(60, lat: 37.010, accuracy: 120),
                        reading(120, lat: 37.020, accuracy: 20, quality: .approximate), reading(180, lat: 37.030, accuracy: 10)]
        XCTAssertEqual(MapHomePawprintLedger.entries(readings: readings).count, 4)
        let rail = [TimeSpan(start: start, end: start.addingTimeInterval(200))]
        XCTAssertEqual(MapHomePawprintLedger.entries(readings: readings, railSpans: rail).map(\.timestamp),
                       [start, start.addingTimeInterval(180)])
    }

    func testSeasonColorsHoldTwoMonthsThenBlendInTheLastMonth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        func day(_ year: Int, _ month: Int, _ value: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: value)))
        }
        func colors(_ date: Date) -> TaptionSeason.Colors { TaptionSeason.colors(on: date, calendar: calendar) }
        XCTAssertEqual(colors(try day(2026, 3, 1)), TaptionSeason.spring.colors)
        XCTAssertEqual(colors(try day(2026, 4, 30)), TaptionSeason.spring.colors)
        XCTAssertEqual(colors(try day(2026, 5, 1)), TaptionSeason.spring.colors)
        let may = colors(try day(2026, 5, 16))
        XCTAssertNotEqual(may, TaptionSeason.spring.colors)
        XCTAssertNotEqual(may, TaptionSeason.summer.colors)
        XCTAssertEqual(colors(try day(2026, 6, 1)), TaptionSeason.summer.colors)
        XCTAssertEqual(colors(try day(2026, 9, 1)), TaptionSeason.autumn.colors)
        XCTAssertEqual(colors(try day(2026, 12, 1)), TaptionSeason.winter.colors)
        XCTAssertEqual(colors(try day(2027, 1, 31)), TaptionSeason.winter.colors)
        XCTAssertEqual(TaptionSeason.position(on: try day(2027, 2, 15), calendar: calendar).season, .winter)
        XCTAssertEqual(colors(try day(2027, 3, 1)), TaptionSeason.spring.colors)
    }

    func testDeveloperZipIsReadable() throws {
        let body = Data(String(repeating: "화랑이 ", count: 2_000).utf8)
        let zip = try MapHomeZipArchive.zip(body, named: "log.json")
        XCTAssertEqual(zip.prefix(4), Data([0x50, 0x4B, 0x03, 0x04]))
        XCTAssertLessThan(zip.count, body.count)
        // 표준 검사값: "123456789"의 CRC-32
        XCTAssertEqual(MapHomeZipArchive.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testRecognizedSubwayDrawsRouteWithoutUserConfirmation() throws {
        var (segment, _) = confirmedSubwayFixture()
        segment.subwayRoute = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정역", "마곡나루역"]))
        segment.isConfirmed = false
        segment.confidence = .high
        segment.evidence = ["지하철 노선 후보 확정"]
        XCTAssertTrue(RouteConfirmedSubwayIntervalIndex.isConfirmedSubway(segment))
        segment.evidence = ["Core Motion 자동차 후보"]
        XCTAssertFalse(RouteConfirmedSubwayIntervalIndex.isConfirmedSubway(segment), "근거 없는 지하철은 노선을 그리지 않는다")
    }

    func testPlaybackRidesSubwayRouteEvenWhenNotConfirmed() throws {
        let (fixture, _) = confirmedSubwayFixture()
        var confirmed = fixture
        confirmed.subwayRoute = try XCTUnwrap(
            SubwayStationCatalog.route(for: ["가정역", "마곡나루역"])
        )
        var estimated = confirmed
        estimated.isConfirmed = false
        let first = try XCTUnwrap(confirmed.subwayRoute?.coordinates.first)

        let confirmedLocation = try XCTUnwrap(MapHomePlaybackLocation.resolve(
            at: date(425), frame: nil, normalizedReadings: [],
            confirmedTravel: [confirmed], calendar: calendar
        ))
        let estimatedLocation = try XCTUnwrap(MapHomePlaybackLocation.resolve(
            at: date(425), frame: nil, normalizedReadings: [],
            confirmedTravel: [estimated], calendar: calendar
        ))
        XCTAssertEqual(estimatedLocation.coordinate, confirmedLocation.coordinate)
        XCTAssertNotEqual(estimatedLocation.coordinate, first, "출발역에 붙어 있으면 안 된다")

        // 지하철 구간이 아예 없을 때는 예전처럼 아무것도 지어내지 않는다.
        XCTAssertNil(MapHomePlaybackLocation.resolve(
            at: date(425), frame: nil, normalizedReadings: [],
            confirmedTravel: [], calendar: calendar
        ))
    }

    func testPlaybackForecastUsesOneLocationForMarkerAndCamera() throws {
        let oldGPS = reading(30, latitude: 37)
        let forecast = try XCTUnwrap(reading(600, latitude: 37.1).point)
        let location = try XCTUnwrap(MapHomePlaybackLocation.resolve(at: date(600),
            frame: nil, normalizedReadings: [oldGPS], expectedCoordinate: forecast,
            calendar: calendar))
        XCTAssertEqual(location.coordinate, forecast)
        XCTAssertEqual(location.cameraCoordinate, forecast)
    }

    func testGPSGapFootprintsUsePlaybackCutoffInsteadOfWholeDay() {
        let readings = [reading(60, latitude: 37), reading(62, latitude: 37.0015),
            reading(120, latitude: 37.002), reading(122, latitude: 37.0035)]
        XCTAssertTrue(MapHomeGPSGapPredictionPolicy.predictedCoordinates(from: readings,
            through: date(0), calendar: calendar).isEmpty)
        XCTAssertTrue(MapHomeGPSGapPredictionPolicy.predictedCoordinates(from: readings,
            through: date(61), calendar: calendar).isEmpty)
        let first = MapHomeGPSGapPredictionPolicy.predictedCoordinates(from: readings,
            through: date(62), calendar: calendar)
        XCTAssertEqual(first.count, 1)
        XCTAssertTrue(first.flatMap { $0 }.allSatisfy { $0.latitude < 37.0015 })
        XCTAssertEqual(MapHomeGPSGapPredictionPolicy.predictedCoordinates(from: readings,
            through: date(123), calendar: calendar).count, 2)
    }

    func testRailFootprintsAtMidnightHideFutureAndPreviousDayGeometry() throws {
        var (segment, readings) = confirmedSubwayFixture()
        segment.subwayRoute = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정역", "마곡나루역"]))
        let day = TimeSpan(start: date(0), end: date(1440))
        XCTAssertTrue(MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: readings,
            day: day, through: day.start).isEmpty)
        segment.span = TimeSpan(start: date(-30), end: date(30))
        readings = []
        XCTAssertTrue(MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: readings,
            day: day, through: day.start).isEmpty)
        let after = MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: [],
            day: day, through: date(15))
        let start = try XCTUnwrap(after.first?.coordinates.first)
        let midnight = try XCTUnwrap(RouteTimelineDataEngine.confirmedSubwayCoordinates(for: segment,
            through: day.start).last)
        XCTAssertEqual(start.latitude, midnight.latitude, accuracy: 0.000001)
        XCTAssertEqual(start.longitude, midnight.longitude, accuracy: 0.000001)
    }

    func testUserConfirmedSleepBeatsOldSensorLabelAndCategoryCache() throws {
        var actual = ActualRecord(planID: nil, title: "수면", categoryID: "sleep",
            startedAt: date(0), endedAt: date(60), source: .location,
            behavior: StationaryContextKind.homeRest.rawValue)
        XCTAssertEqual(RecordAnalysisCategoryPolicy.categoryID(for: actual), "activity")
        actual.manuallyCorrected = true
        XCTAssertEqual(RecordAnalysisCategoryPolicy.categoryID(for: actual), "sleep")
        let restored = try JSONDecoder().decode(ActualRecord.self, from: JSONEncoder().encode(actual))
        let rails = MapHomeTimeRailSegmentEngine.segments(from: [restored], on: date(0),
            asOf: date(1440), calendar: calendar)
        XCTAssertEqual(MapHomeTimeRailSegmentEngine.segment(at: 30, in: rails)?.categoryID, "sleep")
        actual.source = .manual
        actual.manuallyCorrected = false
        XCTAssertEqual(RecordAnalysisCategoryPolicy.categoryID(for: actual), "sleep")
    }

    func testRebasedDayPreviewKeepsNewSleepOverOldActivity() {
        var source = TaptionDataSnapshot.empty
        source.actuals = [ActualRecord(planID: nil, title: "활동", categoryID: "activity",
            startedAt: date(0), endedAt: date(60), source: .location)]
        let raw = SensorReadingsLoadResult(readings: [reading(0, latitude: 37)], isComplete: true)
        let old = PlanDayDataSnapshot.make(date: date(0), sourceRevision: 1, source: source,
            sensorResult: raw, calendar: calendar)
        source.actuals = TaptionActivityEngineAdapter.applyingConfirmedSleepSpans(
            [TimeSpan(start: date(0), end: date(60))], to: source.actuals)
        let fresh = PlanDayDataSnapshot.make(date: date(0), sourceRevision: 2, source: source,
            sensorResult: raw, calendar: calendar)
        XCTAssertFalse(old.matchesCurrentSource(revision: 2, fingerprint: fresh.sourceFingerprint))
        let rails = MapHomeTimeRailSegmentEngine.segments(from: fresh.actuals, on: date(0),
            asOf: date(1440), calendar: calendar)
        XCTAssertEqual(MapHomeTimeRailSegmentEngine.segment(at: 30, in: rails)?.categoryID, "sleep")
        XCTAssertEqual(fresh.readings, old.readings)
    }
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func date(_ minute: Int) -> Date {
        calendar.date(
            byAdding: .minute,
            value: minute,
            to: calendar.startOfDay(for: Date(timeIntervalSince1970: 1_755_206_400))
        )!
    }

    private func reading(
        _ minute: Int,
        latitude: Double,
        id: UUID = UUID(),
        accuracy: Double = 5
    ) -> SensorReading {
        SensorReading(
            id: id,
            timestamp: date(minute),
            point: GeoPoint(
                latitude: latitude,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: accuracy,
                verticalAccuracy: 5
            )
        )
    }

    func testCompanyWorkSurvivesRepeatedPlaceRefreshAndUnconfirmedOverlap() throws {
        let span = TimeSpan(start: date(10), end: date(40))
        let stay = PlaceStay(placeKey: "company", displayName: "회사", span: span,
            confidence: .high, point: reading(10, latitude: 37).point)
        let work = try XCTUnwrap(TaptionActivityEngineAdapter.placeActivityActual(
            for: stay, registeredKind: .company, inside: span))
        let unknown = ActualRecord(planID: nil, title: "미확인", categoryID: "unconfirmed",
            startedAt: span.start, endedAt: span.end, source: .location)
        let first = PlaceActivityRefreshEngine.merge(existing: [unknown], candidates: [work], inside: span)
        let second = PlaceActivityRefreshEngine.merge(existing: first, candidates: [work], inside: span)
        XCTAssertEqual(second.filter { $0.categoryID == "work" }.map(\.id), [work.id])
        XCTAssertTrue(second.contains { $0.id == unknown.id })
    }

    func testPlaceRefreshPreservesManualCorrectionAndSuppression() throws {
        let span = TimeSpan(start: date(10), end: date(40))
        let stay = PlaceStay(placeKey: "company", displayName: "회사", span: span,
            confidence: .high, point: reading(10, latitude: 37).point)
        let candidate = try XCTUnwrap(TaptionActivityEngineAdapter.placeActivityActual(
            for: stay, registeredKind: .company, inside: span))
        var corrected = candidate
        corrected.manuallyCorrected = true
        corrected.categoryID = "meal"
        let merged = PlaceActivityRefreshEngine.merge(existing: [corrected], candidates: [candidate], inside: span)
        XCTAssertEqual(merged.map(\.categoryID), ["meal"])
        XCTAssertTrue(PlaceActivityRefreshEngine.merge(existing: [], candidates: [candidate],
            inside: span, suppressedIDs: [candidate.id]).isEmpty)
    }

    func testTodayRawExportFiltersDayWithoutChangingSensorOriginals() {
        let source = [reading(-1, latitude: 37), reading(0, latitude: 37.1),
            reading(1439, latitude: 37.2), reading(1440, latitude: 37.3)]
        let exported = TodaySensorRawExport.readings(source, on: date(500), calendar: calendar)
        XCTAssertEqual(exported, Array(source[1...2]))
        XCTAssertEqual(source.count, 4)
        XCTAssertEqual(source[0].timestamp, date(-1))
    }

    func testMapRouteRefreshDoesNotEraseSameDayCachedReadingsOnEmptyLoad() {
        let cached = [reading(10, latitude: 37)]
        let day = TimeSpan(start: date(0), end: date(1_439))

        XCTAssertEqual(
            MapHomeRouteReadingsPolicy.merging(
                existing: cached,
                loaded: [],
                in: day
            ),
            cached
        )
    }

    func testMapRouteRefreshDropsReadingsFromAnotherDay() {
        let previousDay = reading(-10, latitude: 36)
        let currentDay = reading(10, latitude: 37)
        let day = TimeSpan(start: date(0), end: date(1_439))

        XCTAssertEqual(
            MapHomeRouteReadingsPolicy.merging(
                existing: [previousDay],
                loaded: [currentDay],
                in: day
            ),
            [currentDay]
        )
    }

    /// 들어온 순서를 지키는 합치기가 예전 사전 방식과 같은 결과를 내는지(PRF1213A06).
    /// 같은 id는 나중 것, 같은 시각은 id 순, 하루 밖·잘못된 시각은 뺀다. 정렬된 입력과 뒤섞인 입력을 모두 본다.
    func testMapRouteMergeMatchesDictionaryMergeOnDuplicatesTiesAndShuffles() {
        let day = TimeSpan(start: date(0), end: date(1_439))
        let ids = (0..<40).map { _ in UUID() }
        for round in 0..<60 {
            var rng = RouteMergeSeededGenerator(state: UInt64(round) &* 0x9E37_79B9_7F4A_7C15 &+ 1)
            func make(_ count: Int) -> [SensorReading] {
                var values = (0..<count).map { _ in
                    reading(Int.random(in: -30...1_470, using: &rng), latitude: Double.random(in: 36...38, using: &rng),
                            id: ids.randomElement(using: &rng)!)
                }
                if round.isMultiple(of: 2) { values.sort { $0.timestamp < $1.timestamp } } else { values.shuffle(using: &rng) }
                return values
            }
            var existing = make(Int.random(in: 0...60, using: &rng))
            if round.isMultiple(of: 5), !existing.isEmpty { existing[0].timestamp = Date(timeIntervalSince1970: -1) }
            let loaded = make(Int.random(in: 0...60, using: &rng))
            XCTAssertEqual(
                MapHomeRouteReadingsPolicy.merging(existing: existing, loaded: loaded, in: day),
                dictionaryMerge(existing: existing, loaded: loaded, in: day),
                "round \(round)"
            )
        }
    }

    /// PRF1213A06 전의 합치기(사전에 넣었다 꺼내 처음부터 정렬). 결과 비교용.
    private func dictionaryMerge(existing: [SensorReading], loaded: [SensorReading], in span: TimeSpan) -> [SensorReading] {
        var readingsByID: [UUID: SensorReading] = [:]
        for reading in existing + loaded where RouteTimelineTimestamp.isValid(reading.timestamp) && span.contains(reading.timestamp) {
            readingsByID[reading.id] = reading
        }
        return readingsByID.values.sorted {
            $0.timestamp == $1.timestamp ? $0.id.uuidString < $1.id.uuidString : $0.timestamp < $1.timestamp
        }
    }

    func testMapRouteTaskUsesCalendarDayKey() {
        let first = date(30)
        let second = date(1_200)

        XCTAssertEqual(
            MapHomeRouteReadingsPolicy.dayKey(for: first, calendar: calendar),
            MapHomeRouteReadingsPolicy.dayKey(for: second, calendar: calendar)
        )
    }

    func testMapRouteReadingsPreparationPreservesSourceCountsAndDayFilter() throws {
        let inDay = reading(10, latitude: 37)
        var outsideDay = reading(1_450, latitude: 37.1)
        outsideDay.sourceDevice = .appleWatch

        let prepared = try MapHomeRouteReadingsPreparation.prepare(
            routeReadings: [inDay],
            liveReadings: [outsideDay],
            latestReading: nil,
            dayStart: date(0),
            dayEnd: date(1_440),
            cancellationCheck: {}
        )

        XCTAssertEqual(prepared.sourceCount, 2)
        XCTAssertEqual(prepared.watchSourceCount, 1)
        XCTAssertEqual(prepared.filteredCount, prepared.normalized.count)
    }

    func testRouteReadingsPreparationSignatureChangesWhenLatestCoordinateChanges() {
        let id = UUID()
        let first = reading(10, latitude: 37, id: id)
        let moved = reading(10, latitude: 37.1, id: id)

        XCTAssertEqual(first.id, moved.id)
        XCTAssertEqual(first.timestamp, moved.timestamp)
        XCTAssertNotEqual(
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(first),
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(moved)
        )
    }

    func testGPSGapPredictionAddsOnlyBoundedDisplayCoordinates() {
        let start = reading(0, latitude: 37)
        let end = reading(2, latitude: 37.0015)
        let originals = [start, end]

        let predictions = MapHomeGPSGapPredictionPolicy.predictedCoordinates(
            from: originals,
            calendar: calendar
        )

        XCTAssertEqual(predictions.count, 1)
        XCTAssertFalse(predictions[0].isEmpty)
        XCTAssertGreaterThan(predictions[0].first?.latitude ?? 0, 37)
        XCTAssertLessThan(predictions[0].last?.latitude ?? 90, 37.0015)
        XCTAssertEqual(originals, [start, end], "prediction must not mutate sensor source readings")
    }

    func testGPSGapPredictionBridgesMissingFixWithoutCrossingSessionEnd() {
        let start = reading(0, latitude: 37)
        var missing = reading(1, latitude: 37)
        missing.point = nil
        missing.gpsAvailable = false
        let end = reading(2, latitude: 37.0015)
        XCTAssertEqual(MapHomeGPSGapPredictionPolicy.predictedCoordinates(
            from: [start, missing, end], calendar: calendar).count, 1)
        missing.trackingSessionEnded = true
        XCTAssertTrue(MapHomeGPSGapPredictionPolicy.predictedCoordinates(
            from: [start, missing, end], calendar: calendar).isEmpty)
    }

    func testPredictedRailFootprintsFollowLongBentRouteAndStayBounded() {
        let route = [
            CLLocationCoordinate2D(latitude: 37, longitude: 127),
            CLLocationCoordinate2D(latitude: 37.02, longitude: 127),
            CLLocationCoordinate2D(latitude: 37.02, longitude: 127.02),
        ]
        let points = MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(along: route)
        XCTAssertEqual(points.count, MapHomeGPSGapPredictionPolicy.maximumSamplesPerGap)
        XCTAssertEqual(points.first?.latitude, 37)
        XCTAssertEqual(points.last?.longitude, 127.02)
        XCTAssertTrue(points.dropFirst().dropLast().allSatisfy {
            abs($0.longitude - 127) < 0.000001 || abs($0.latitude - 37.02) < 0.000001
        }, "footprints follow the vetted rail polyline, not a direct chord")
        XCTAssertTrue(MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(along: []).isEmpty)
        XCTAssertTrue(MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(along: [
            route[0], CLLocationCoordinate2D(latitude: 100, longitude: 127)
        ]).isEmpty)
    }

    private func confirmedSubwayFixture() -> (TravelSegment, [SensorReading]) {
        let start = date(420)
        let readings = [(37.5248, 126.6744), (37.5667, 126.8273)].enumerated().map { index, point in
            SensorReading(timestamp: start.addingTimeInterval(Double(index) * 15 * 60),
                point: GeoPoint(latitude: point.0, longitude: point.1, altitude: 0,
                    horizontalAccuracy: 10, verticalAccuracy: 10), locationFixQuality: .precise)
        }
        let segment = TravelSegment(mode: .subway,
            span: TimeSpan(start: start, end: start.addingTimeInterval(15 * 60)),
            distanceMeters: 12_000, confidence: .high, evidence: ["사용자 확인"], isConfirmed: true)
        return (segment, readings)
    }

    func testDateSwitchDoesNotProjectPreviousDayReadings() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = Date(timeIntervalSince1970: 86400 * 10)
        let yesterday = today.addingTimeInterval(-1)
        func allowed(_ day: Date, _ source: Date?) -> Bool {
            MapHomeRouteReadingsPolicy.canProjectReadings(
                selected: day, snapshotDay: source, now: today, calendar: calendar
            )
        }
        XCTAssertFalse(allowed(yesterday, nil))
        XCTAssertFalse(allowed(yesterday, today))
        XCTAssertTrue(allowed(yesterday, yesterday.addingTimeInterval(-3600)))
        XCTAssertTrue(allowed(today, nil))
    }

    func testPreparedReadingsBelongOnlyToTheirSelectedDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = Date(timeIntervalSince1970: 86_400 * 10)
        let sameDay = day.addingTimeInterval(3_600)
        let anotherDay = day.addingTimeInterval(86_400)
        let states: [MapHomeRouteReadingsLoadState] = [.loading(day), .loaded(day), .failed(day)]
        XCTAssertFalse(MapHomeRouteReadingsLoadState.idle.belongs(to: day, calendar: calendar))
        for state in states {
            XCTAssertTrue(state.belongs(to: sameDay, calendar: calendar))
            XCTAssertFalse(state.belongs(to: anotherDay, calendar: calendar))
        }
    }

    func testConfirmedBoardingRecoversSparseCatalogRouteAndGrayFootprints() throws {
        let (segment, readings) = confirmedSubwayFixture()
        let overlays = MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: readings,
            day: TimeSpan(start: date(0), end: date(1440)), through: segment.span.end)
        let overlay = try XCTUnwrap(overlays.first)
        XCTAssertEqual(overlays.count, 1)
        XCTAssertFalse(overlay.estimated, "mode is confirmed; geometry is still inferred")
        let footprints = MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(from: overlays)
        XCTAssertEqual(footprints.count, 1, "confirmed overlays must remain gray paw inputs")
        XCTAssertGreaterThan(footprints[0].count, 1)
        XCTAssertNil(segment.subwayRoute, "projection must not rewrite the user's record")
        let recovered = try XCTUnwrap(SubwayTravelSegmentEngine.confirmedRoute(for: segment,
            readingIndex: SensorEvidenceTimeIndex(readings: readings)))
        XCTAssertEqual(recovered.id, segment.id)
        XCTAssertTrue(recovered.isConfirmed)
        XCTAssertTrue(SubwayStationCatalog.isValid(try XCTUnwrap(recovered.subwayRoute)))
    }

    func testConfirmedBoardingDoesNotInventRouteWithoutArrivalOrAfterCutoff() {
        let (segment, readings) = confirmedSubwayFixture()
        let day = TimeSpan(start: date(0), end: date(1440))
        XCTAssertTrue(MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: [],
            day: day, through: segment.span.end).isEmpty)
        XCTAssertTrue(MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: readings,
            day: day, through: segment.span.start.addingTimeInterval(5 * 60)).isEmpty)
        var unconfirmed = segment
        unconfirmed.isConfirmed = false
        XCTAssertTrue(MapHomeSubwayRouteOverlayEngine.overlays(travel: [unconfirmed], readings: readings,
            day: day, through: segment.span.end).isEmpty)
    }

    func testConfirmedBoardingCannotBridgeSessionEndOrLongUnobservedGap() {
        var (segment, readings) = confirmedSubwayFixture()
        var marker = SensorReading(timestamp: segment.span.start.addingTimeInterval(5 * 60),
            gpsAvailable: false)
        marker.trackingSessionEnded = true
        XCTAssertNil(SubwayTravelSegmentEngine.confirmedRoute(for: segment,
            readingIndex: SensorEvidenceTimeIndex(readings: readings + [marker])))
        readings[0].trackingSessionID = UUID()
        readings[1].trackingSessionID = UUID()
        readings[0].matchesRailRoute = true
        readings[1].matchesRailRoute = true
        readings[0].speedMetersPerSecond = 12
        readings[1].speedMetersPerSecond = 12
        XCTAssertTrue(MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: readings,
            day: TimeSpan(start: date(0), end: date(1440)), through: segment.span.end).isEmpty)
        readings[0].trackingSessionID = nil
        readings[1].trackingSessionID = nil
        readings[1].timestamp = readings[0].timestamp.addingTimeInterval(40 * 60)
        segment.span.end = readings[1].timestamp
        XCTAssertNil(SubwayTravelSegmentEngine.confirmedRoute(for: segment,
            readingIndex: SensorEvidenceTimeIndex(readings: readings)))
    }

    func testConfirmedStoredRouteKeepsPawsAndClipsPlayback() throws {
        var (segment, _) = confirmedSubwayFixture()
        segment.subwayRoute = try XCTUnwrap(SubwayStationCatalog.route(for: ["가정역", "마곡나루역"]))
        let halfway = segment.span.start.addingTimeInterval(segment.span.duration / 2)
        let overlays = MapHomeSubwayRouteOverlayEngine.overlays(travel: [segment], readings: [],
            day: TimeSpan(start: date(0), end: date(1440)), through: halfway)
        XCTAssertEqual(overlays.count, 1)
        XCTAssertFalse(MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(from: overlays).isEmpty)
        let endpoint = try XCTUnwrap(overlays.first?.coordinates.last)
        let destination = try XCTUnwrap(segment.subwayRoute?.coordinates.last)
        XCTAssertGreaterThan(CLLocation(latitude: endpoint.latitude, longitude: endpoint.longitude)
            .distance(from: CLLocation(latitude: destination.latitude, longitude: destination.longitude)), 100)
    }

    func testFragmentedTrainIntervalsDoNotExhaustPawBudgetWithDuplicateRoute() {
        let (segment, endpoints) = confirmedSubwayFixture()
        var readings = endpoints
        for index in readings.indices {
            readings[index].matchesRailRoute = true
            readings[index].nearbyStation = true
            readings[index].speedMetersPerSecond = 12
        }
        var trains = [TravelSegment]()
        for minute in [0, 3, 6, 9, 12] {
            trains.append(TravelSegment(mode: .train,
                span: TimeSpan(start: segment.span.start.addingTimeInterval(Double(minute) * 60),
                    end: segment.span.start.addingTimeInterval(Double(minute + 3) * 60)),
                distanceMeters: 2_000, confidence: .medium, evidence: ["철도 신호"]))
        }
        let overlays = MapHomeSubwayRouteOverlayEngine.overlays(travel: trains, readings: readings,
            day: TimeSpan(start: date(0), end: date(1440)), through: segment.span.end)
        XCTAssertEqual(overlays.count, 1, "multiple movement fragments share one inferred rail geometry")
        XCTAssertTrue(overlays.first?.estimated == true)
        XCTAssertLessThanOrEqual(MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(from: overlays)
            .reduce(0) { $0 + $1.count }, MapHomeGPSGapPredictionPolicy.maximumSamplesPerGap)
    }

    func testShortConfirmedSubwayFragmentDoesNotHideLongerInferredJourney() throws {
        let (segment, endpoints) = confirmedSubwayFixture()
        var readings = endpoints
        for index in readings.indices {
            readings[index].matchesRailRoute = true
            readings[index].nearbyStation = true
            readings[index].speedMetersPerSecond = 12
        }
        var train = segment
        train.mode = .train
        train.isConfirmed = false
        var fragment = segment
        fragment.id = UUID()
        fragment.span.end = fragment.span.start.addingTimeInterval(3 * 60)
        let overlays = MapHomeSubwayRouteOverlayEngine.overlays(travel: [train, fragment], readings: readings,
            day: TimeSpan(start: date(0), end: date(1440)), through: segment.span.end)
        XCTAssertEqual(overlays.count, 1)
        let endpoint = try XCTUnwrap(overlays.first?.coordinates.last)
        let arrival = try XCTUnwrap(readings.last?.point)
        XCTAssertLessThan(CLLocation(latitude: endpoint.latitude, longitude: endpoint.longitude)
            .distance(from: CLLocation(latitude: arrival.latitude, longitude: arrival.longitude)), 50)

        fragment.span = segment.span
        let confirmedOnly = MapHomeSubwayRouteOverlayEngine.overlays(travel: [fragment], readings: readings,
            day: TimeSpan(start: date(0), end: date(1440)), through: segment.span.end)
        XCTAssertEqual(confirmedOnly.count, 1, "the recovered confirmed route replaces its identical estimate")
        XCTAssertFalse(MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(from: confirmedOnly).isEmpty)
    }

    func testRailPawBudgetKeepsEveryJourneyInsteadOfDroppingLastRoute() {
        let overlays = (0..<5).map { index in
            MapHomeSubwayRouteOverlay(id: UUID(), coordinates: [
                CLLocationCoordinate2D(latitude: 37 + Double(index) * 0.01, longitude: 127),
                CLLocationCoordinate2D(latitude: 37 + Double(index) * 0.01, longitude: 127.1),
            ], estimated: index != 0)
        }
        let paths = MapHomeGPSGapPredictionPolicy.predictedRailCoordinates(from: overlays)
        XCTAssertEqual(paths.count, 5)
        XCTAssertEqual(paths.reduce(0) { $0 + $1.count }, 96)
        for (overlay, path) in zip(overlays, paths) {
            XCTAssertEqual(path.first?.latitude, overlay.coordinates.first?.latitude)
            XCTAssertEqual(path.last?.longitude, overlay.coordinates.last?.longitude)
            XCTAssertGreaterThan(path.count, 1)
        }
    }

    func testGPSGapPredictionRejectsLongInaccurateAndWatchGaps() {
        let first = reading(0, latitude: 37)
        let longGap = reading(8, latitude: 37.0015)
        var inaccurate = reading(2, latitude: 37.0015, accuracy: 80)
        var watch = reading(2, latitude: 37.0015)
        watch.sourceDevice = .appleWatch

        XCTAssertTrue(
            MapHomeGPSGapPredictionPolicy.predictedCoordinates(
                from: [first, longGap],
                calendar: calendar
            ).isEmpty
        )
        XCTAssertTrue(
            MapHomeGPSGapPredictionPolicy.predictedCoordinates(
                from: [first, inaccurate],
                calendar: calendar
            ).isEmpty
        )
        XCTAssertTrue(
            MapHomeGPSGapPredictionPolicy.predictedCoordinates(
                from: [first, watch],
                calendar: calendar
            ).isEmpty
        )

        inaccurate.trackingSessionEnded = true
        XCTAssertTrue(
            MapHomeGPSGapPredictionPolicy.predictedCoordinates(
                from: [first, inaccurate],
                calendar: calendar
            ).isEmpty
        )
    }

    func testRouteReadingsPreparationSignatureTracksSessionEnd() {
        let id = UUID()
        var active = reading(10, latitude: 37, id: id)
        var ended = active
        ended.trackingSessionEnded = true

        XCTAssertNotEqual(
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(active),
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(ended)
        )
        active.trackingSessionEnded = false
        XCTAssertEqual(
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(active),
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(
                reading(10, latitude: 37, id: id)
            )
        )
    }

    func testRouteReadingsPreparationSignatureTracksApproximateAccuracyBoundary()
        throws {
        let id = UUID()
        let timestamp = date(10)
        let accepted = SensorReading(
            id: id,
            timestamp: timestamp,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 999,
                verticalAccuracy: 5
            ),
            locationFixQuality: .approximate,
            gpsAvailable: false
        )
        let rejected = SensorReading(
            id: id,
            timestamp: timestamp,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 1_001,
                verticalAccuracy: 5
            ),
            locationFixQuality: .approximate,
            gpsAvailable: false
        )
        XCTAssertNotEqual(
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(accepted),
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(rejected)
        )
        var precise = accepted
        precise.gpsAvailable = true
        precise.locationFixQuality = .precise
        XCTAssertNotEqual(
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(accepted),
            MapHomeRouteReadingsPreparation.latestRouteInputSignature(precise)
        )

        let acceptedPreparation = try MapHomeRouteReadingsPreparation.prepare(
            routeReadings: [],
            liveReadings: [],
            latestReading: accepted,
            dayStart: date(0),
            dayEnd: date(1_440),
            cancellationCheck: {}
        )
        let rejectedPreparation = try MapHomeRouteReadingsPreparation.prepare(
            routeReadings: [],
            liveReadings: [],
            latestReading: rejected,
            dayStart: date(0),
            dayEnd: date(1_440),
            cancellationCheck: {}
        )
        XCTAssertEqual(acceptedPreparation.normalized.map(\.id), [id])
        XCTAssertTrue(rejectedPreparation.normalized.isEmpty)
    }

    func testMapRouteReadingsPreparationPropagatesCancellation() {
        let readings = (0..<1_024).map {
            reading($0, latitude: 37 + Double($0) * 0.00001)
        }
        var checks = 0

        XCTAssertThrowsError(
            try MapHomeRouteReadingsPreparation.prepare(
                routeReadings: readings,
                liveReadings: [],
                latestReading: nil,
                dayStart: date(0),
                dayEnd: date(1_440),
                cancellationCheck: {
                    checks += 1
                    if checks == 5 { throw CancellationError() }
                }
            )
        ) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(checks, 5)
    }

    func testRouteTimelineCancellableSortChecksCancellationDuringMerge() {
        var checks = 0

        XCTAssertThrowsError(
            try RouteTimelineCancellableSort.sorted(
                Array((0..<4_096).reversed()),
                by: { $0 < $1 },
                cancellationCheck: {
                    checks += 1
                    if checks == 4 { throw CancellationError() }
                }
            )
        ) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(checks, 4)
    }

    func testRouteTimelineCancellableSortKeepsStableOrder() {
        let values = [
            (key: 2, order: 0),
            (key: 1, order: 1),
            (key: 2, order: 2),
            (key: 1, order: 3),
        ]
        let sorted = RouteTimelineCancellableSort.sorted(
            values,
            by: { $0.key < $1.key },
            cancellationCheck: {}
        )

        XCTAssertEqual(sorted.map { $0.order }, [1, 3, 0, 2])
    }

    func testDateResetRejectsPreparedReadingsFromPreviousGeneration() async throws {
        var generation = MapHomeRouteReadingsPreparationGeneration()
        let previousGeneration = generation.advance()
        let activeGeneration = generation.advance()
        let latest = reading(10, latitude: 37)
        let dayStart = date(0)
        let dayEnd = date(1_440)
        let worker = Task.detached(priority: .utility) {
            try await Task.sleep(nanoseconds: 20_000_000)
            return try MapHomeRouteReadingsPreparation.prepare(
                routeReadings: [latest],
                liveReadings: [],
                latestReading: nil,
                dayStart: dayStart,
                dayEnd: dayEnd,
                cancellationCheck: { try Task.checkCancellation() }
            )
        }

        let prepared = try await worker.value

        XCTAssertEqual(prepared.normalized.map(\.id), [latest.id])
        XCTAssertFalse(generation.accepts(previousGeneration))
        XCTAssertTrue(generation.accepts(activeGeneration))
    }

    func testRouteNormalizationRejectsNonFiniteTimestampsBeforeGrouping() {
        let valid = reading(5, latitude: 37)
        let invalid = SensorReading(
            timestamp: Date(timeIntervalSince1970: .nan),
            point: valid.point
        )

        let normalized = RouteTimelineDataEngine.normalizedDisplayReadings([
            invalid,
            valid,
        ])

        XCTAssertEqual(normalized.map(\.id), [valid.id])
    }

    func testRoutePlaybackInterpolationUsesShortestLongitudeAcrossDateline() throws {
        let start = date(0)
        let first = SensorReading(
            timestamp: start,
            point: GeoPoint(
                latitude: 10,
                longitude: 179.9,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let last = SensorReading(
            timestamp: start.addingTimeInterval(10 * 60),
            point: GeoPoint(
                latitude: 10,
                longitude: -179.9,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let readings = RouteTimelineDataEngine.normalizedReadings([first, last])

        let marker = try XCTUnwrap(
            RouteTimelineDataEngine.playbackCoordinate(
                at: start.addingTimeInterval(5 * 60),
                inNormalizedReadings: readings
            )
        )
        let segment = RouteTimelineSegment(
            id: "dateline",
            start: start,
            end: last.timestamp,
            category: .movement,
            colorHex: RouteTimelineCategory.movement.colorHex,
            opacity: 1,
            coordinates: [first.point!, last.point!],
            speedMetersPerSecond: nil,
            confirmedSubwayTravelID: nil
        )
        let routeMarker = try XCTUnwrap(
            MapHomeRouteTimelinePlaybackMath.coordinate(
                at: start.addingTimeInterval(5 * 60),
                in: [segment]
            )
        )

        XCTAssertLessThan(abs(abs(marker.longitude) - 180), 0.001)
        XCTAssertLessThan(abs(abs(routeMarker.longitude) - 180), 0.001)
    }

    func testDisplayReadingsKeepsSharpDeviationUnderMaximumCount() {
        let deviationIndex = 1_234
        let start = date(0)
        let readings = (0..<10_000).map { index in
            SensorReading(
                timestamp: start.addingTimeInterval(TimeInterval(index)),
                point: GeoPoint(
                    latitude: index == deviationIndex ? 0.02 : 0,
                    longitude: 127 + Double(index) * 0.00001,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            )
        }

        let displayed = RouteTimelineDataEngine.displayReadings(
            from: readings,
            maximumCount: 8
        )

        XCTAssertLessThanOrEqual(displayed.count, 8)
        XCTAssertTrue(displayed.contains { $0.id == readings[deviationIndex].id })
    }

    func testDisplayReadingsPropagatesCancellationDuringRDP() {
        let start = date(0)
        let readings = (0..<10_000).map { index in
            SensorReading(
                timestamp: start.addingTimeInterval(TimeInterval(index)),
                point: GeoPoint(
                    latitude: Double(index % 2) * 0.0001,
                    longitude: 127 + Double(index) * 0.00001,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            )
        }
        var checks = 0

        XCTAssertThrowsError(
            try RouteTimelineDataEngine.displayReadings(
                from: readings,
                maximumCount: 8,
                cancellationCheck: {
                    checks += 1
                    if checks == 123 { throw CancellationError() }
                }
            )
        ) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(checks, 123)
    }

    func testTransitBoardingRefreshPolicyLimitsLiveUpdatesAndBucketsCutoff() {
        let start = date(60)

        XCTAssertTrue(
            MapHomeTransitBoardingRefreshPolicy.shouldRefresh(
                lastRefresh: nil,
                at: start
            )
        )
        XCTAssertFalse(
            MapHomeTransitBoardingRefreshPolicy.shouldRefresh(
                lastRefresh: start,
                at: start.addingTimeInterval(29)
            )
        )
        XCTAssertTrue(
            MapHomeTransitBoardingRefreshPolicy.shouldRefresh(
                lastRefresh: start,
                at: start.addingTimeInterval(30)
            )
        )
        XCTAssertTrue(
            MapHomeTransitBoardingRefreshPolicy.shouldRefresh(
                lastRefresh: start,
                at: start.addingTimeInterval(-1)
            )
        )
        XCTAssertEqual(
            MapHomeTransitBoardingRefreshPolicy.cutoffBucket(
                start.addingTimeInterval(29)
            ),
            MapHomeTransitBoardingRefreshPolicy.cutoffBucket(start)
        )
        XCTAssertNotEqual(
            MapHomeTransitBoardingRefreshPolicy.cutoffBucket(
                start.addingTimeInterval(30)
            ),
            MapHomeTransitBoardingRefreshPolicy.cutoffBucket(start)
        )
    }

    func testPastDayFullCutoffKeepsRouteVisible() throws {
        let dayEnd = calendar.date(
            byAdding: .day,
            value: 1,
            to: calendar.startOfDay(for: date(0))
        )!
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            through: dayEnd,
            actuals: [],
            readings: [
                reading(0, latitude: 37),
                reading(10, latitude: 38),
            ],
            calendar: calendar
        )

        XCTAssertEqual(projection.cutoff, dayEnd)
        XCTAssertFalse(projection.segments.isEmpty)
        XCTAssertEqual(projection.segments.first?.coordinates.count, 2)
    }

    func testProjectClipsAtTimelineAndDimsPastCategory() throws {
        let activity = ActualRecord(
            planID: nil,
            title: "활동",
            categoryID: "activity",
            startedAt: date(0),
            endedAt: date(10),
            source: .motion
        )
        let work = ActualRecord(
            planID: nil,
            title: "업무",
            categoryID: "work",
            startedAt: date(10),
            endedAt: date(20),
            source: .location
        )
        let originalActuals = [activity, work]
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 15,
            actuals: originalActuals,
            readings: [
                reading(0, latitude: 37),
                reading(10, latitude: 38),
                reading(20, latitude: 39),
            ],
            calendar: calendar
        )

        XCTAssertEqual(projection.selectedCategory, .work)
        XCTAssertEqual(projection.cutoff, date(15))
        XCTAssertEqual(projection.segments.map(\.category), [.activity, .work])
        XCTAssertEqual(projection.segments.map(\.opacity), [0.5, 1.0])
        XCTAssertTrue(projection.segments.allSatisfy { $0.end <= date(15) })
        XCTAssertEqual(
            try XCTUnwrap(projection.coordinateAtCutoff).latitude,
            38.5,
            accuracy: 0.0001
        )
        XCTAssertEqual(originalActuals, [activity, work])
    }

    func testProjectScopesCategoryIndexToSelectedDay() {
        let previousDay = (0..<1_000).map { offset in
            let start = -1_440 + offset
            return ActualRecord(
                planID: nil,
                title: "이전 기록",
                categoryID: "sleep",
                startedAt: date(start),
                endedAt: date(start + 1),
                source: .motion
            )
        }
        let activity = ActualRecord(
            planID: nil,
            title: "활동",
            categoryID: "activity",
            startedAt: date(0),
            endedAt: date(10),
            source: .motion
        )
        let work = ActualRecord(
            planID: nil,
            title: "업무",
            categoryID: "work",
            startedAt: date(10),
            endedAt: date(20),
            source: .location
        )

        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 20,
            actuals: previousDay + [work, activity],
            readings: [
                reading(0, latitude: 37),
                reading(10, latitude: 38),
                reading(20, latitude: 39),
            ],
            calendar: calendar
        )

        XCTAssertEqual(projection.segments.map(\.category), [.activity, .work])
    }

    func testNormalizedReadingsRemoveDuplicateTimestampAndPreferAccuratePoint() throws {
        let id = UUID()
        let duplicate = reading(5, latitude: 37, id: id, accuracy: 20)
        let accurate = reading(5, latitude: 37.1, id: UUID(), accuracy: 2)
        let values = RouteTimelineDataEngine.normalizedReadings([
            duplicate, accurate, duplicate,
        ])

        XCTAssertEqual(values.count, 1)
        XCTAssertEqual(
            try XCTUnwrap(try XCTUnwrap(values.first).point).latitude,
            37.1,
            accuracy: 0.0001
        )
    }

    func testMapDisplayUsesBoundedApproximateLocationsWithoutChangingInferenceInput() {
        let approximate = SensorReading(
            timestamp: date(5),
            point: GeoPoint(
                latitude: 37.5,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 250,
                verticalAccuracy: 100
            ),
            locationFixQuality: .approximate,
            gpsAvailable: false
        )

        XCTAssertTrue(
            RouteTimelineDataEngine.normalizedReadings([approximate]).isEmpty
        )
        XCTAssertEqual(
            RouteTimelineDataEngine.normalizedDisplayReadings([approximate]),
            [approximate]
        )
    }

    func testHistoricalDisplayKeepsLegacyLocationBackfillWithoutUsingItForRouteInference() {
        let locationBackfill = SensorReading(
            timestamp: date(5),
            point: GeoPoint(
                latitude: 37.5,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 250,
                verticalAccuracy: 100
            ),
            gpsAvailable: false,
            watchWorkoutKind: "사진 위치"
        )

        XCTAssertTrue(
            RouteTimelineDataEngine.normalizedReadings([locationBackfill])
                .isEmpty
        )
        XCTAssertEqual(
            RouteTimelineDataEngine.normalizedDisplayReadings([locationBackfill]),
            [locationBackfill]
        )
    }

    func testMapDisplayRejectsUnboundedApproximateLocation() {
        let approximate = SensorReading(
            timestamp: date(5),
            point: GeoPoint(
                latitude: 37.5,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy:
                    RouteTimelineDataEngine.maximumApproximateDisplayAccuracy + 1,
                verticalAccuracy: 100
            ),
            locationFixQuality: .approximate,
            gpsAvailable: false
        )

        XCTAssertTrue(
            RouteTimelineDataEngine
                .normalizedDisplayReadings([approximate]).isEmpty
        )
    }

    func testMapProjectionDrawsBoundedApproximateRoute() {
        let readings = [
            SensorReading(
                timestamp: date(0),
                point: GeoPoint(
                    latitude: 37.5,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 250,
                    verticalAccuracy: 100
                ),
                locationFixQuality: .approximate,
                gpsAvailable: false
            ),
            SensorReading(
                timestamp: date(10),
                point: GeoPoint(
                    latitude: 37.51,
                    longitude: 127.01,
                    altitude: 0,
                    horizontalAccuracy: 300,
                    verticalAccuracy: 100
                ),
                locationFixQuality: .approximate,
                gpsAvailable: false
            ),
        ]
        let normalized = RouteTimelineDataEngine.normalizedDisplayReadings(
            readings
        )
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 10,
            actuals: [],
            readings: normalized,
            readingsAreNormalized: true,
            calendar: calendar
        )

        XCTAssertEqual(projection.samples.count, 2)
        XCTAssertEqual(projection.segments.count, 1)
    }

    func testSelectedTimelineSpanDoesNotBrightenEarlierMatchingCategory() {
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 25,
            selectedSpan: TimeSpan(start: date(20), end: date(30)),
            actuals: [
                ActualRecord(
                    planID: nil,
                    title: "첫 활동",
                    categoryID: "activity",
                    startedAt: date(0),
                    endedAt: date(10),
                    source: .motion
                ),
                ActualRecord(
                    planID: nil,
                    title: "업무",
                    categoryID: "work",
                    startedAt: date(10),
                    endedAt: date(20),
                    source: .location
                ),
                ActualRecord(
                    planID: nil,
                    title: "선택 활동",
                    categoryID: "activity",
                    startedAt: date(20),
                    endedAt: date(30),
                    source: .motion
                ),
            ],
            readings: [
                reading(0, latitude: 37),
                reading(10, latitude: 38),
                reading(20, latitude: 39),
                reading(30, latitude: 40),
            ],
            calendar: calendar
        )

        XCTAssertEqual(projection.segments.map(\.category), [.activity, .work, .activity])
        XCTAssertEqual(projection.segments.map(\.opacity), [0.5, 0.5, 1.0])
    }

    func testExactSampleAndLongGPSGapHoldsLastObservedPoint() throws {
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 10,
            actuals: [],
            readings: [
                reading(0, latitude: 37),
                reading(30, latitude: 40),
            ],
            calendar: calendar
        )

        XCTAssertEqual(
            try XCTUnwrap(projection.coordinateAtCutoff).latitude,
            37,
            accuracy: 0.0001
        )
        XCTAssertTrue(projection.segments.isEmpty)

        let exactSample = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 30,
            actuals: [],
            readings: [
                reading(0, latitude: 37),
                reading(30, latitude: 40),
            ],
            calendar: calendar
        )

        XCTAssertEqual(
            try XCTUnwrap(exactSample.coordinateAtCutoff).latitude,
            40,
            accuracy: 0.0001
        )
        XCTAssertTrue(exactSample.segments.isEmpty)
    }

    func testPlaybackBeforeFirstSampleHoldsEarliestArchivePointAndAfterLastHoldsLastPoint() throws {
        let beforeFirst = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 5,
            actuals: [],
            readings: [reading(10, latitude: 37)],
            calendar: calendar
        )
        XCTAssertEqual(
            try XCTUnwrap(beforeFirst.coordinateAtCutoff).latitude,
            37,
            accuracy: 0.0001
        )

        let afterLast = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 30,
            actuals: [],
            readings: [
                reading(0, latitude: 37),
                reading(10, latitude: 38),
            ],
            calendar: calendar
        )
        XCTAssertEqual(
            try XCTUnwrap(afterLast.coordinateAtCutoff).latitude,
            38,
            accuracy: 0.0001
        )
    }

    func testHistoricalPlaybackKeepsMarkerWhenArchiveStartsAfterOldTimelineTime() throws {
        let archive = [reading(1_420, latitude: 37.4)]
        let live = [reading(1_435, latitude: 37.5)]
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 900,
            actuals: [],
            readings: archive,
            liveReadings: live,
            calendar: calendar
        )

        XCTAssertEqual(
            try XCTUnwrap(projection.coordinateAtCutoff).latitude,
            37.4,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try XCTUnwrap(
                RouteTimelineDataEngine.playbackCoordinate(
                    at: date(900),
                    inNormalizedReadings: RouteTimelineDataEngine.normalizedReadings(
                        archive + live
                    )
                )
            ).latitude,
            37.4,
            accuracy: 0.0001
        )
    }

    func testPlaybackDoesNotInterpolateAcrossMidnight() throws {
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 1_440,
            actuals: [],
            readings: [
                reading(0, latitude: 37),
                reading(1_430, latitude: 38),
                reading(1_445, latitude: 50),
            ],
            calendar: calendar
        )

        XCTAssertEqual(
            try XCTUnwrap(projection.coordinateAtCutoff).latitude,
            38,
            accuracy: 0.0001
        )
    }

    func testRouteSegmentsRemainSplitAcrossGPSGapLongerThan15Minutes() {
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 40,
            actuals: [],
            readings: [
                reading(0, latitude: 37),
                reading(10, latitude: 38),
                reading(30, latitude: 40),
                reading(40, latitude: 41),
            ],
            calendar: calendar
        )

        XCTAssertEqual(projection.segments.count, 2)
        XCTAssertEqual(projection.segments.map(\.start), [date(0), date(30)])
        XCTAssertEqual(projection.segments.map(\.end), [date(10), date(40)])
    }

    func testBackgroundWakePatternStillDrawsRecordedTravelCluster() {
        let readings = [
            reading(19 * 60 + 14, latitude: 37.56228),
            reading(19 * 60 + 20, latitude: 37.56434),
            reading(19 * 60 + 24, latitude: 37.56508),
            reading(19 * 60 + 36, latitude: 37.57165),
            reading(19 * 60 + 38, latitude: 37.57025),
            reading(19 * 60 + 40, latitude: 37.56919),
            reading(19 * 60 + 54, latitude: 37.55173),
            reading(20 * 60 + 38, latitude: 37.52400),
        ]
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 20 * 60 + 40,
            actuals: [],
            readings: readings,
            calendar: calendar
        )

        XCTAssertEqual(projection.samples.count, readings.count)
        XCTAssertEqual(projection.segments.count, 1)
        XCTAssertGreaterThanOrEqual(
            projection.segments.flatMap(\.coordinates).count,
            7
        )
    }

    func testSparseGPSFilterKeepsPlaybackPointButDropsLongStraightLine() throws {
        let readings = [
            reading(0, latitude: 37),
            reading(10, latitude: 37.02),
        ]
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 10,
            actuals: [],
            readings: readings,
            filtersSparseRouteConnections: true,
            calendar: calendar
        )

        XCTAssertTrue(projection.segments.isEmpty)
        XCTAssertEqual(
            try XCTUnwrap(projection.coordinateAtCutoff).latitude,
            37.02,
            accuracy: 0.0001
        )
    }

    func testConfirmedSubwayUsesStoredRouteForLineAndPlayback() throws {
        let route = SubwayRoutePath(
            stops: [
                SubwayRouteStop(
                    lineName: "공항철도",
                    order: 0,
                    stationName: "출발",
                    latitude: 37,
                    longitude: 127
                ),
                SubwayRouteStop(
                    lineName: "공항철도",
                    order: 1,
                    stationName: "중간",
                    latitude: 37.01,
                    longitude: 127
                ),
                SubwayRouteStop(
                    lineName: "공항철도",
                    order: 2,
                    stationName: "도착",
                    latitude: 37.02,
                    longitude: 127
                ),
            ],
            lineNames: ["공항철도"],
            transferStationNames: []
        )
        let travel = TravelSegment(
            mode: .subway,
            span: TimeSpan(start: date(0), end: date(30)),
            distanceMeters: 2_200,
            confidence: .high,
            evidence: ["사용자 확인"],
            isConfirmed: true,
            subwayRoute: route
        )
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 15,
            actuals: [],
            travel: [travel],
            readings: [
                reading(0, latitude: 36.5),
                reading(10, latitude: 36.6),
                reading(20, latitude: 36.7),
            ],
            calendar: calendar
        )

        XCTAssertEqual(
            try XCTUnwrap(projection.coordinateAtCutoff).latitude,
            37.01,
            accuracy: 0.0001
        )
        XCTAssertTrue(
            projection.segments.allSatisfy {
                $0.confirmedSubwayTravelID == travel.id
            }
        )
        XCTAssertEqual(
            try XCTUnwrap(
                RouteTimelineDataEngine.confirmedSubwayCoordinates(
                    for: travel,
                    through: date(15)
                ).last
            ).latitude,
            37.01,
            accuracy: 0.0001
        )
    }

    func testConfirmedSubwayIntervalIndexPreservesPrecedenceWithBoundedLookups() {
        let route = SubwayRoutePath(
            stops: [
                SubwayRouteStop(
                    lineName: "공항철도",
                    order: 0,
                    stationName: "출발",
                    latitude: 37,
                    longitude: 127
                ),
                SubwayRouteStop(
                    lineName: "공항철도",
                    order: 1,
                    stationName: "도착",
                    latitude: 37.01,
                    longitude: 127
                ),
            ],
            lineNames: ["공항철도"],
            transferStationNames: []
        )
        var travel = (0..<512).map { index in
            TravelSegment(
                mode: .subway,
                span: TimeSpan(start: date(index), end: date(index + 600)),
                distanceMeters: 1_000,
                confidence: .high,
                evidence: [],
                isConfirmed: true,
                subwayRoute: route
            )
        }
        let firstTie = TravelSegment(
            mode: .subway,
            span: TimeSpan(start: date(1_000), end: date(1_800)),
            distanceMeters: 1_000,
            confidence: .high,
            evidence: [],
            isConfirmed: true,
            subwayRoute: route
        )
        let secondTie = TravelSegment(
            mode: .subway,
            span: firstTie.span,
            distanceMeters: 1_000,
            confidence: .high,
            evidence: [],
            isConfirmed: true,
            subwayRoute: route
        )
        travel.append(contentsOf: [firstTie, secondTie])
        let index = RouteConfirmedSubwayIntervalIndex(travel: travel)

        for minute in [0, 200, 500, 700, 1_000, 1_200, 1_500, 1_800, 2_000] {
            let instant = date(minute)
            let expected = travel
                .filter { RouteConfirmedSubwayIntervalIndex.isConfirmedSubway($0) }
                .filter { $0.span.contains(instant) }
                .max { $0.span.start < $1.span.start }
            XCTAssertEqual(
                index.segment(at: instant)?.id,
                expected?.id,
                "minute \(minute)"
            )
        }
        XCTAssertEqual(index.segment(at: date(1_200))?.id, firstTie.id)

        var operationCount = 0
        for minute in 0..<1_800 {
            _ = index.segment(
                at: date(minute),
                operationCount: &operationCount
            )
        }
        XCTAssertLessThan(operationCount, 1_800 * 30)
    }

    func testUnconfirmedSubwayKeepsGPSRoute() {
        let route = SubwayRoutePath(
            stops: [
                SubwayRouteStop(
                    lineName: "1호선",
                    order: 0,
                    stationName: "출발",
                    latitude: 37,
                    longitude: 127
                ),
                SubwayRouteStop(
                    lineName: "1호선",
                    order: 1,
                    stationName: "도착",
                    latitude: 37.01,
                    longitude: 127
                ),
            ],
            lineNames: ["1호선"],
            transferStationNames: []
        )
        let travel = TravelSegment(
            mode: .subway,
            span: TimeSpan(start: date(0), end: date(10)),
            distanceMeters: 1_100,
            confidence: .medium,
            evidence: [],
            isConfirmed: false,
            subwayRoute: route
        )
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 10,
            actuals: [],
            travel: [travel],
            readings: [
                reading(0, latitude: 36.5),
                reading(10, latitude: 36.6),
            ],
            calendar: calendar
        )

        XCTAssertFalse(projection.segments.isEmpty)
        XCTAssertTrue(
            projection.segments.allSatisfy {
                $0.confirmedSubwayTravelID == nil
            }
        )
        XCTAssertEqual(projection.coordinateAtCutoff?.latitude, 36.6)
    }

    func testCategoryAtExactCutoffAndOngoingMidnightRecordAreIncluded() {
        let exactStart = ActualRecord(
            planID: nil,
            title: "업무",
            categoryID: "work",
            startedAt: date(10),
            endedAt: date(20),
            source: .location
        )
        let exactProjection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 10,
            actuals: [exactStart],
            readings: [],
            calendar: calendar
        )
        XCTAssertEqual(exactProjection.selectedCategory, .work)

        let ongoing = ActualRecord(
            planID: nil,
            title: "수면",
            categoryID: "sleep",
            startedAt: date(-30),
            endedAt: nil,
            source: .healthKit
        )
        let midnightProjection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 0,
            actuals: [ongoing],
            readings: [],
            calendar: calendar
        )
        XCTAssertEqual(midnightProjection.selectedCategory, .sleep)
    }

    func testFullDayCutoffUsesCalendarDayEndAcrossDSTFallback() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let selectedDate = try XCTUnwrap(
            newYork.date(from: DateComponents(year: 2026, month: 11, day: 1))
        )
        let dayStart = newYork.startOfDay(for: selectedDate)
        let dayEnd = try XCTUnwrap(
            newYork.date(byAdding: .day, value: 1, to: dayStart)
        )

        let cutoff = RouteTimelineDataEngine.timelineDate(
            selectedDate: selectedDate,
            minute: 1_440,
            calendar: newYork
        )

        XCTAssertEqual(cutoff, dayEnd)
        XCTAssertEqual(cutoff.timeIntervalSince(dayStart), 25 * 60 * 60)
    }

    func testInvalidAccuracyLosesDuplicatePreferenceAndInterpolationStaysFinite() throws {
        let invalid = reading(5, latitude: 40, accuracy: .nan)
        let accurate = reading(5, latitude: 37, accuracy: 4)
        let normalized = RouteTimelineDataEngine.normalizedReadings([
            invalid,
            accurate,
        ])

        XCTAssertEqual(
            try XCTUnwrap(try XCTUnwrap(normalized.first).point).latitude,
            37,
            accuracy: 0.0001
        )

        let nonFiniteMetadata = SensorReading(
            timestamp: date(0),
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: .nan,
                horizontalAccuracy: .nan,
                verticalAccuracy: .infinity
            )
        )
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 5,
            actuals: [],
            readings: [
                nonFiniteMetadata,
                reading(10, latitude: 38, accuracy: 5),
            ],
            calendar: calendar
        )
        let point = try XCTUnwrap(projection.coordinateAtCutoff)
        XCTAssertTrue(point.altitude.isFinite)
        XCTAssertTrue(point.horizontalAccuracy.isFinite)
        XCTAssertTrue(point.verticalAccuracy.isFinite)
    }

    func testRouteTimelineDoesNotPromoteApproximateQualityToPreciseGPS() {
        let approximate = SensorReading(
            timestamp: date(0),
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            ),
            locationFixQuality: .approximate,
            gpsAvailable: true
        )
        let precise = SensorReading(
            timestamp: date(0),
            point: GeoPoint(
                latitude: 38,
                longitude: 128,
                altitude: 0,
                horizontalAccuracy: 20,
                verticalAccuracy: 5
            ),
            locationFixQuality: .precise,
            gpsAvailable: true
        )

        XCTAssertTrue(
            RouteTimelineDataEngine.normalizedReadings([approximate]).isEmpty
        )
        XCTAssertEqual(
            RouteTimelineDataEngine.normalizedDisplayReadings([approximate]).count,
            1
        )
        XCTAssertEqual(
            RouteTimelineDataEngine.normalizedDisplayReadings([
                approximate,
                precise,
            ]).first?.id,
            precise.id
        )
    }

    func testDenseRealtimeRouteProjectionStaysLinearAndMerged() {
        let start = date(0)
        let readings = (0..<10_000).map { index in
            SensorReading(
                timestamp: start.addingTimeInterval(TimeInterval(index)),
                point: GeoPoint(
                    latitude: 37 + Double(index) / 1_000_000,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            )
        }
        let startedAt = ProcessInfo.processInfo.systemUptime
        let projection = RouteTimelineDataEngine.project(
            selectedDate: start,
            through: start.addingTimeInterval(9_999),
            actuals: [],
            readings: readings,
            readingsAreNormalized: true,
            calendar: calendar
        )
        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt

        XCTAssertEqual(projection.segments.count, 1)
        XCTAssertEqual(projection.segments.first?.coordinates.count, 10_000)
        XCTAssertLessThan(elapsed, 3)

        let displayReadings = RouteTimelineDataEngine.displayReadings(
            from: readings
        )
        XCTAssertEqual(
            displayReadings.count,
            RouteTimelineDataEngine.maximumDisplayReadingCount
        )
        XCTAssertEqual(displayReadings.first?.timestamp, readings.first?.timestamp)
        XCTAssertEqual(displayReadings.last?.timestamp, readings.last?.timestamp)
        XCTAssertEqual(
            Set(displayReadings.map(\.timestamp)).count,
            displayReadings.count
        )

        let markerStartedAt = ProcessInfo.processInfo.systemUptime
        var marker: GeoPoint?
        for index in 0..<1_000 {
            marker = RouteTimelineDataEngine.playbackCoordinate(
                at: start.addingTimeInterval(TimeInterval(index * 9)),
                inNormalizedReadings: readings
            )
        }
        let markerElapsed = ProcessInfo.processInfo.systemUptime
            - markerStartedAt
        XCTAssertNotNil(marker)
        XCTAssertLessThan(markerElapsed, 0.2)
    }

    func testMPR0921C01PlaybackActualIndexP95StaysWithinRefreshBudget() {
        let start = date(0)
        let actuals = (0..<10_000).map { index in
            let minute = index % 1_440
            let offset = Double(index / 1_440) / 100
            let startedAt = start.addingTimeInterval(
                Double(minute * 60) + offset
            )
            return ActualRecord(
                planID: nil,
                title: "자동 기록",
                categoryID: index.isMultiple(of: 2) ? "work" : "activity",
                startedAt: startedAt,
                endedAt: startedAt.addingTimeInterval(15 * 60),
                source: .motion,
                confidence: .high
            )
        }
        let actualIndex = RouteTimelineDataEngine.actualIndex(
            selectedDate: start,
            actuals: actuals,
            calendar: calendar
        )
        var durations: [Double] = []
        durations.reserveCapacity(40)
        var resolved = 0

        for iteration in 0..<41 {
            let cutoff = start.addingTimeInterval(
                Double((720 + iteration) * 60)
            )
            let startedAt = ProcessInfo.processInfo.systemUptime
            let projection = RouteTimelineDataEngine.project(
                selectedDate: start,
                through: cutoff,
                actuals: actuals,
                actualIndex: actualIndex,
                readings: [],
                readingsAreNormalized: true,
                calendar: calendar
            )
            let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
            if iteration > 0 { durations.append(elapsed) }
            if projection.selectedCategory != nil { resolved += 1 }
        }

        let sorted = durations.sorted()
        let p95 = sorted[Int(Double(sorted.count - 1) * 0.95)]
        print(
            "MPR0921C01 actual-index p95 ms: "
                + String(format: "%.3f", p95 * 1_000)
        )
        XCTAssertEqual(resolved, 41)
        XCTAssertLessThan(
            p95,
            MapHomeDayPlaybackMath.routeProjectionInterval
        )

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        var measuredResolved = 0
        measure(metrics: [XCTCPUMetric()], options: options) {
            measuredResolved = 0
            for iteration in 0..<4 {
                let projection = RouteTimelineDataEngine.project(
                    selectedDate: start,
                    through: start.addingTimeInterval(
                        Double((780 + iteration) * 60)
                    ),
                    actuals: actuals,
                    actualIndex: actualIndex,
                    readings: [],
                    readingsAreNormalized: true,
                    calendar: calendar
                )
                if projection.selectedCategory != nil {
                    measuredResolved += 1
                }
            }
        }
        XCTAssertEqual(measuredResolved, 4)
    }

    func testMPR0921C01CachedActualIndexMatchesDirectProjection() {
        let start = date(0)
        let actuals = [
            ActualRecord(
                planID: nil,
                title: "활동",
                categoryID: "activity",
                startedAt: date(-10),
                endedAt: date(15),
                source: .motion
            ),
            ActualRecord(
                planID: nil,
                title: "업무",
                categoryID: "work",
                startedAt: date(15),
                endedAt: date(45),
                source: .location
            ),
            ActualRecord(
                planID: nil,
                title: "운동",
                categoryID: "exercise",
                startedAt: date(45),
                endedAt: nil,
                source: .healthKit
            ),
        ]
        let readings = [
            reading(0, latitude: 37),
            reading(20, latitude: 37.01),
            reading(50, latitude: 37.02),
        ]
        let actualIndex = RouteTimelineDataEngine.actualIndex(
            selectedDate: start,
            actuals: actuals,
            calendar: calendar
        )

        for minute in [0, 10, 15, 30, 45, 60, 1_440] {
            let direct = RouteTimelineDataEngine.project(
                selectedDate: start,
                throughMinute: minute,
                actuals: actuals,
                readings: readings,
                calendar: calendar
            )
            let cached = RouteTimelineDataEngine.project(
                selectedDate: start,
                throughMinute: minute,
                actuals: actuals,
                actualIndex: actualIndex,
                readings: readings,
                calendar: calendar
            )
            XCTAssertEqual(cached, direct, "minute \(minute)")
        }
    }

    func testFilteredRouteReadingsKeepStationaryEndAndRejectJumpWithoutMutatingRawReadings() {
        let start = date(0)
        func sample(
            _ seconds: TimeInterval,
            latitude: Double,
            id: String,
            accuracy: Double = 5,
            motion: MotionKind = .unknown
        ) -> SensorReading {
            SensorReading(
                id: UUID(uuidString: id)!,
                timestamp: start.addingTimeInterval(seconds),
                point: GeoPoint(
                    latitude: latitude,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: accuracy,
                    verticalAccuracy: 5
                ),
                motion: motion
            )
        }

        let readings = [
            sample(0, latitude: 37, id: "00000000-0000-0000-0000-000000000001"),
            sample(1, latitude: 37.000005, id: "00000000-0000-0000-0000-000000000002"),
            sample(5, latitude: 37.0001, id: "00000000-0000-0000-0000-000000000003"),
            sample(6, latitude: 37.005, id: "00000000-0000-0000-0000-000000000004"),
            sample(10, latitude: 37.0002, id: "00000000-0000-0000-0000-000000000005"),
        ]
        let original = readings

        let filtered = TaptionRouteEngineAdapter.filteredReadings(from: readings)

        XCTAssertEqual(readings, original)
        XCTAssertEqual(
            filtered.map(\.id.uuidString),
            [
                "00000000-0000-0000-0000-000000000001",
                "00000000-0000-0000-0000-000000000002",
                "00000000-0000-0000-0000-000000000003",
                "00000000-0000-0000-0000-000000000005",
            ]
        )
        XCTAssertEqual(filtered.count, 4)
        XCTAssertEqual(filtered[1].timestamp, readings[1].timestamp)
        XCTAssertEqual(filtered[1].point, readings[0].point)
        XCTAssertTrue(filtered[2].trackingSessionEnded == true)
    }

    func testNormalizedReadingsPreserveSessionEndAcrossEqualTimestampOrders() {
        let timestamp = date(10)
        let open = reading(
            10,
            latitude: 37,
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        )
        var ended = reading(
            10,
            latitude: 37.1,
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        )
        ended.trackingSessionEnded = true
        XCTAssertEqual(open.timestamp, timestamp)
        XCTAssertEqual(ended.timestamp, timestamp)

        let firstOrder = RouteTimelineDataEngine.normalizedDisplayReadings(
            [open, ended],
            cancellationCheck: {}
        )
        let reversedOrder = RouteTimelineDataEngine.normalizedDisplayReadings(
            [ended, open],
            cancellationCheck: {}
        )

        XCTAssertEqual(firstOrder.count, 1)
        XCTAssertEqual(reversedOrder.count, 1)
        XCTAssertTrue(firstOrder[0].trackingSessionEnded == true)
        XCTAssertTrue(reversedOrder[0].trackingSessionEnded == true)
        XCTAssertEqual(firstOrder[0].id, reversedOrder[0].id)
        XCTAssertEqual(firstOrder[0].point, reversedOrder[0].point)
    }

    func testEqualTimestampSessionEndPreventsProjectionSegmentAcrossNextGPS() {
        var ended = reading(10, latitude: 37)
        ended.trackingSessionEnded = true
        let next = reading(20, latitude: 37.1)

        for readings in [[ended, next], [next, ended]] {
            let projection = RouteTimelineDataEngine.project(
                selectedDate: date(0),
                through: date(30),
                actuals: [],
                readings: readings,
                calendar: calendar
            )

            XCTAssertTrue(
                projection.segments.isEmpty,
                "ended route reading must prevent interpolation to the next GPS"
            )
        }
    }

    func testFilteredRouteReadingsBoundAccuracyAndAreDeterministic() {
        let start = date(0)
        func sample(
            _ seconds: TimeInterval,
            latitude: Double,
            id: String,
            accuracy: Double
        ) -> SensorReading {
            SensorReading(
                id: UUID(uuidString: id)!,
                timestamp: start.addingTimeInterval(seconds),
                point: GeoPoint(
                    latitude: latitude,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: accuracy,
                    verticalAccuracy: 5
                ),
                locationFixQuality: .approximate,
                gpsAvailable: false
            )
        }

        let readings = [
            sample(
                0,
                latitude: 37,
                id: "00000000-0000-0000-0000-000000000011",
                accuracy: 500
            ),
            sample(
                10,
                latitude: 37.0001,
                id: "00000000-0000-0000-0000-000000000012",
                accuracy: 500
            ),
            sample(
                20,
                latitude: 37.0002,
                id: "00000000-0000-0000-0000-000000000013",
                accuracy: 1_001
            ),
        ]

        let first = TaptionRouteEngineAdapter.filteredReadings(from: readings)
        let second = TaptionRouteEngineAdapter.filteredReadings(from: readings)

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.map(\.id.uuidString), [
            "00000000-0000-0000-0000-000000000011",
            "00000000-0000-0000-0000-000000000012",
        ])
        XCTAssertTrue(first.allSatisfy { $0.point?.horizontalAccuracy ?? .infinity <= 1_000 })
    }

    func testFilteredRouteReadingsStartNewSegmentAfterLongGap() {
        let start = date(0)
        let readings = [
            SensorReading(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000021")!,
                timestamp: start,
                point: GeoPoint(
                    latitude: 37,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            ),
            SensorReading(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000022")!,
                timestamp: start.addingTimeInterval(16 * 60),
                point: GeoPoint(
                    latitude: 38,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            ),
        ]

        XCTAssertEqual(
            TaptionRouteEngineAdapter.filteredReadings(from: readings).map(\.id),
            readings.map(\.id)
        )
    }

    func testFilteredRouteReadingsKeepOnlyLowConfidenceRunBoundaries() {
        let start = date(0)
        func sample(
            _ seconds: TimeInterval,
            latitude: Double,
            id: String,
            accuracy: Double
        ) -> SensorReading {
            SensorReading(
                id: UUID(uuidString: id)!,
                timestamp: start.addingTimeInterval(seconds),
                point: GeoPoint(
                    latitude: latitude,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: accuracy,
                    verticalAccuracy: 5
                ),
                gpsAvailable: accuracy <= 150
            )
        }

        let readings = [
            sample(
                0,
                latitude: 37,
                id: "00000000-0000-0000-0000-000000000031",
                accuracy: 5
            ),
            sample(
                1,
                latitude: 37.0002,
                id: "00000000-0000-0000-0000-000000000032",
                accuracy: 500
            ),
            sample(
                2,
                latitude: 37.0003,
                id: "00000000-0000-0000-0000-000000000033",
                accuracy: 500
            ),
            sample(
                3,
                latitude: 37.0004,
                id: "00000000-0000-0000-0000-000000000034",
                accuracy: 500
            ),
            sample(
                4,
                latitude: 37.0005,
                id: "00000000-0000-0000-0000-000000000035",
                accuracy: 5
            ),
        ]

        let filtered = TaptionRouteEngineAdapter.filteredReadings(from: readings)

        XCTAssertTrue(filtered.contains { $0.id == readings[1].id })
        XCTAssertTrue(filtered.contains { $0.id == readings[3].id })
        XCTAssertFalse(filtered.contains { $0.id == readings[2].id })
    }

    func testDisplayReadingsKeepsCornersAndGapSegmentBoundaries() {
        let start = date(0)
        let readings = (0..<200).map { index in
            let timestampOffset = index >= 120
                ? Double(index) + 16 * 60
                : Double(index)
            let latitude = index <= 50
                ? 37 + Double(index) / 1_000_000
                : 37.00005
            let longitude = index <= 50
                ? 127
                : 127 + Double(index - 50) / 1_000_000
            return SensorReading(
                timestamp: start.addingTimeInterval(timestampOffset),
                point: GeoPoint(
                    latitude: latitude,
                    longitude: longitude,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            )
        }

        let displayed = RouteTimelineDataEngine.displayReadings(
            from: readings,
            maximumCount: 20
        )
        let timestamps = Set(displayed.map(\.timestamp))

        XCTAssertEqual(displayed.count, 20)
        XCTAssertEqual(displayed.first?.timestamp, readings.first?.timestamp)
        XCTAssertEqual(displayed.last?.timestamp, readings.last?.timestamp)
        XCTAssertTrue(timestamps.contains(readings[50].timestamp))
        XCTAssertTrue(timestamps.contains(readings[119].timestamp))
        XCTAssertTrue(timestamps.contains(readings[120].timestamp))
    }

    func testConfirmedRoadRouteDoesNotCreateDottedOverlayOrMutateTravel() {
        let from = PlaceStay(
            placeKey: "home",
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.50,
                longitude: 126.90,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let to = PlaceStay(
            placeKey: "work",
            displayName: "회사",
            span: TimeSpan(start: date(60), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.60,
                longitude: 127.00,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: from.id,
            toPlaceID: to.id,
            mode: .bus,
            span: TimeSpan(start: date(10), end: date(60)),
            distanceMeters: 10_000,
            confidence: .high,
            evidence: ["버스"],
            isConfirmed: true
        )
        let original = travel

        XCTAssertTrue(
            ExpectedRouteRequestEngine.requests(
                travel: [travel],
                places: [from, to],
                readings: [],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440)
            ).isEmpty
        )
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [from, to],
            travel: [travel],
            readings: [],
            calendar: calendar
        )
        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
        XCTAssertEqual(travel, original)
    }

    func testConfirmedSubwayRouteDoesNotCreateDottedOverlay() {
        let from = PlaceStay(
            placeKey: "home",
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.50,
                longitude: 126.90,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let to = PlaceStay(
            placeKey: "work",
            displayName: "회사",
            span: TimeSpan(start: date(60), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.60,
                longitude: 127.00,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: from.id,
            toPlaceID: to.id,
            mode: .subway,
            span: TimeSpan(start: date(10), end: date(60)),
            distanceMeters: 10_000,
            confidence: .high,
            evidence: ["지하철"],
            isConfirmed: true,
            subwayRoute: SubwayRoutePath(
                stops: [
                    SubwayRouteStop(
                        lineName: "1호선",
                        order: 0,
                        stationName: "A",
                        latitude: 37.50,
                        longitude: 126.90
                    ),
                    SubwayRouteStop(
                        lineName: "1호선",
                        order: 1,
                        stationName: "B",
                        latitude: 37.60,
                        longitude: 127.00
                    ),
                ],
                lineNames: ["1호선"],
                transferStationNames: []
            )
        )

        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [from, to],
            travel: [travel],
            readings: [],
            resolvedRoutes: [
                MapHomeWBSResolvedRoute(
                    legID: "movement-\(travel.id.uuidString)",
                    coordinates: travel.subwayRoute!.coordinates
                )
            ],
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
    }

    func testExpectedSubwayRouteRequiresBoundedGPSGap() {
        let home = FrequentPlace(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            kind: .home,
            point: GeoPoint(
                latitude: 37.50,
                longitude: 126.90,
                altitude: 0,
                horizontalAccuracy: 10,
                verticalAccuracy: 10
            )
        )
        let company = FrequentPlace(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
            kind: .company,
            point: GeoPoint(
                latitude: 37.60,
                longitude: 127.00,
                altitude: 0,
                horizontalAccuracy: 10,
                verticalAccuracy: 10
            )
        )
        let from = PlaceStay(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000003")!,
            placeKey: home.stablePlaceKey,
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: nil,
            isConfirmed: true
        )
        let to = PlaceStay(
            id: UUID(uuidString: "40000000-0000-0000-0000-000000000004")!,
            placeKey: company.stablePlaceKey,
            displayName: "회사",
            span: TimeSpan(start: date(100), end: date(140)),
            confidence: .high,
            point: nil,
            isConfirmed: true
        )
        let segmentIDs = [
            "50000000-0000-0000-0000-000000000005",
            "60000000-0000-0000-0000-000000000006",
            "70000000-0000-0000-0000-000000000007",
        ].map { UUID(uuidString: $0)! }
        let spans = [(10, 20), (30, 40), (19, 31)]
        let travel = segmentIDs.enumerated().map { index, id in
            TravelSegment(
                id: id,
                fromPlaceID: from.id,
                toPlaceID: to.id,
                mode: .subway,
                span: TimeSpan(
                    start: date(spans[index].0),
                    end: date(spans[index].1)
                ),
                distanceMeters: 19_000,
                confidence: index == 0 ? .medium : .low,
                evidence: index == 0 ? ["자동 추정"] : [],
                isConfirmed: false,
                subwayRoute: nil,
                isClassificationLocked: true
            )
        }
        let requests = ExpectedRouteRequestEngine.requests(
            travel: travel,
            places: [from, to],
            readings: [],
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440),
            frequentPlaces: [home, company]
        )

        XCTAssertTrue(requests.isEmpty)
    }

    func testExpectedRouteRejectsUnconfirmedSegmentWithoutBothRegisteredEndpoints() {
        let home = FrequentPlace(
            kind: .home,
            point: GeoPoint(
                latitude: 37.50,
                longitude: 126.90,
                altitude: 0,
                horizontalAccuracy: 10,
                verticalAccuracy: 10
            )
        )
        let from = PlaceStay(
            placeKey: home.stablePlaceKey,
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: nil,
            isConfirmed: true
        )
        let to = PlaceStay(
            placeKey: "missing-company",
            displayName: "회사",
            span: TimeSpan(start: date(100), end: date(140)),
            confidence: .high,
            point: nil,
            isConfirmed: true
        )
        let travel = TravelSegment(
            fromPlaceID: from.id,
            toPlaceID: to.id,
            mode: .subway,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 19_000,
            confidence: .low,
            evidence: [],
            isConfirmed: false,
            isClassificationLocked: true
        )

        XCTAssertTrue(
            ExpectedRouteRequestEngine.requests(
                travel: [travel],
                places: [from, to],
                readings: [],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440),
                frequentPlaces: [home]
            ).isEmpty
        )
    }

    func testExpectedRouteDoesNotUseRegisteredEndpointsWithoutGPS() {
        let home = FrequentPlace(
            kind: .home,
            point: GeoPoint(
                latitude: 37.50,
                longitude: 126.90,
                altitude: 0,
                horizontalAccuracy: 10,
                verticalAccuracy: 10
            )
        )
        let company = FrequentPlace(
            kind: .company,
            point: GeoPoint(
                latitude: 37.60,
                longitude: 127.00,
                altitude: 0,
                horizontalAccuracy: 10,
                verticalAccuracy: 10
            )
        )
        let from = PlaceStay(
            placeKey: home.stablePlaceKey,
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high
        )
        let to = PlaceStay(
            placeKey: company.stablePlaceKey,
            displayName: "회사",
            span: TimeSpan(start: date(100), end: date(140)),
            confidence: .high
        )
        let travel = TravelSegment(
            fromPlaceID: from.id,
            toPlaceID: to.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 19_000,
            confidence: .low,
            evidence: [],
            isClassificationLocked: true
        )

        XCTAssertTrue(
            ExpectedRouteRequestEngine.requests(
                travel: [travel],
                places: [from, to],
                readings: [],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440),
                frequentPlaces: [home, company]
            ).isEmpty
        )
    }

    func testExpectedRouteSkipsStoredSubwayAndUsesTransitForTrain() throws {
        let subway = TravelSegment(
            mode: .subway,
            span: TimeSpan(start: date(10), end: date(30)),
            distanceMeters: 4_000,
            confidence: .high,
            evidence: ["지하철"],
            isConfirmed: true,
            subwayRoute: SubwayRoutePath(
                stops: [
                    SubwayRouteStop(
                        lineName: "1호선",
                        order: 0,
                        stationName: "A",
                        latitude: 37.5,
                        longitude: 126.9
                    ),
                    SubwayRouteStop(
                        lineName: "1호선",
                        order: 1,
                        stationName: "B",
                        latitude: 37.6,
                        longitude: 127.0
                    ),
                ],
                lineNames: ["1호선"],
                transferStationNames: []
            )
        )
        let train = TravelSegment(
            mode: .train,
            span: TimeSpan(start: date(40), end: date(80)),
            distanceMeters: 20_000,
            confidence: .high,
            evidence: ["기차"]
        )
        let requests = ExpectedRouteRequestEngine.requests(
            travel: [subway, train],
            places: [],
            readings: [
                reading(40, latitude: 37.1),
                reading(80, latitude: 37.3),
            ],
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        )

        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.segmentID, train.id)
        XCTAssertEqual(requests.first?.transport, .transit)
    }

    func testExpectedBusRouteUsesTransitAndKeepsInferenceProvenance() throws {
        let bus = TravelSegment(
            mode: .bus,
            span: TimeSpan(start: date(10), end: date(40)),
            distanceMeters: 8_000,
            confidence: .medium,
            evidence: ["버스"]
        )
        let requests = ExpectedRouteRequestEngine.requests(
            travel: [bus],
            places: [],
            readings: [
                reading(10, latitude: 37.10),
                reading(40, latitude: 37.16),
            ],
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        )

        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.transport, .transit)
        XCTAssertEqual(request.provenance, "explicit-travel-mode")
        XCTAssertEqual(request.confidence, 1)
    }

    func testExpectedRouteSkipsNormalGPSContinuity() {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(40)),
            distanceMeters: 3_000,
            confidence: .medium,
            evidence: ["자동차"]
        )
        let readings = [10, 15, 20, 25, 30, 35, 40].map {
            reading($0, latitude: 37 + Double($0) / 1_000)
        }

        XCTAssertTrue(
            ExpectedRouteRequestEngine.requests(
                travel: [segment],
                places: [],
                readings: readings,
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440)
            ).isEmpty
        )
    }

    func testExpectedRouteUsesLateGPSToBoundOnlyTheMissingGap() throws {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 9_000,
            confidence: .medium,
            evidence: ["자동차"]
        )
        let startOfGap = reading(40, latitude: 37.04)
        let endOfGap = reading(100, latitude: 37.10)
        let continuous = (10..<40).map {
            reading($0, latitude: 37 + Double($0) / 1_000)
        }
        let request = try XCTUnwrap(
            ExpectedRouteRequestEngine.requests(
                travel: [segment],
                places: [],
                readings: continuous + [startOfGap, endOfGap],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440)
            ).first
        )

        XCTAssertEqual(request.departureDate, date(40))
        XCTAssertEqual(request.arrivalDate, date(100))
        XCTAssertEqual(request.start, startOfGap.point)
        XCTAssertEqual(request.end, endOfGap.point)
        let filled = (40...100).map {
            reading($0, latitude: 37 + Double($0) / 1_000)
        }
        XCTAssertTrue(ExpectedRouteRequestEngine.requests(
            travel: [segment], places: [], readings: continuous + filled,
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        ).isEmpty)
    }

    func testExpectedRouteSkipsStationaryGPSGap() {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 1_000,
            confidence: .medium,
            evidence: ["자동차"]
        )
        let stationary = [
            reading(10, latitude: 37),
            reading(100, latitude: 37),
        ]

        XCTAssertTrue(
            ExpectedRouteRequestEngine.requests(
                travel: [segment],
                places: [],
                readings: stationary,
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440)
            ).isEmpty
        )
    }

    func testExpectedRouteRequestsEveryBoundedGPSGapWithStableDistinctIDs() {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 30_000,
            confidence: .medium,
            evidence: ["자동차"]
        )
        let readings = [
            reading(10, latitude: 37.00),
            reading(40, latitude: 37.05),
            reading(70, latitude: 37.10),
            reading(100, latitude: 37.15),
        ]
        let requests = ExpectedRouteRequestEngine.requests(
            travel: [segment],
            places: [],
            readings: readings,
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        ).sorted { $0.departureDate < $1.departureDate }
        let repeated = ExpectedRouteRequestEngine.requests(
            travel: [segment],
            places: [],
            readings: readings,
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        ).sorted { $0.departureDate < $1.departureDate }

        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(requests.map(\.departureDate), [date(10), date(40), date(70)])
        XCTAssertEqual(requests.map(\.arrivalDate), [date(40), date(70), date(100)])
        XCTAssertEqual(requests.map(\.id), repeated.map(\.id))
        XCTAssertEqual(Set(requests.map(\.id)).count, requests.count)
        XCTAssertTrue(requests.allSatisfy { $0.id != segment.id })
    }

    func testExpectedRouteRequestWorkDoesNotRescanAllReadingsPerTravelSegment() {
        var travel: [TravelSegment] = []
        var readings: [SensorReading] = (0..<8_000).map { _ in
            SensorReading(timestamp: date(25))
        }
        for index in 0..<40 {
            let startMinute = index * 30
            let latitude = 37 + Double(index) * 0.01
            travel.append(TravelSegment(
                mode: .car,
                span: TimeSpan(
                    start: date(startMinute),
                    end: date(startMinute + 20)
                ),
                distanceMeters: 1_000,
                confidence: .medium,
                evidence: []
            ))
            readings.append(reading(startMinute, latitude: latitude))
            readings.append(reading(startMinute + 20, latitude: latitude + 0.005))
        }
        for index in 0..<400 {
            let startMinute = (index / 10) * 30 + 20
            let start = date(startMinute).addingTimeInterval(
                TimeInterval(1 + (index % 10) * 2)
            )
            travel.append(TravelSegment(
                mode: .train,
                span: TimeSpan(start: start, end: start.addingTimeInterval(1)),
                distanceMeters: 500,
                confidence: .high,
                evidence: [],
                isConfirmed: true
            ))
        }

        var operationCount = 0
        let requests = ExpectedRouteRequestEngine.requests(
            travel: travel,
            places: [],
            readings: readings,
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440),
            frequentPlaces: [],
            operationCount: &operationCount
        )

        XCTAssertEqual(requests.count, 40)
        XCTAssertLessThan(
            operationCount,
            readings.count * 3 + travel.count * 3
        )
    }

    func testExpectedRouteRequestCancellationStopsReadingSortBeforeIndexBuild() {
        let dayStart = date(0)
        let readings = (0..<8_192).reversed().map { index in
            SensorReading(
                timestamp: dayStart.addingTimeInterval(Double(index) / 10)
            )
        }
        var cancellationChecks = 0
        var operationCount = 0

        XCTAssertThrowsError(
            try ExpectedRouteRequestEngine.requests(
                travel: [],
                places: [],
                readings: readings,
                in: TimeSpan(start: dayStart, end: date(1_440)),
                through: date(1_440),
                frequentPlaces: [],
                operationCount: &operationCount,
                cancellationCheck: {
                    cancellationChecks += 1
                    if cancellationChecks == 110 { throw CancellationError() }
                }
            )
        ) { error in
            XCTAssertTrue(error is CancellationError)
        }

        XCTAssertEqual(cancellationChecks, 110)
        XCTAssertEqual(operationCount, readings.count)
    }

    func testWBSProjectionUsesProvidedExpectedRouteRequests() throws {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 10_000,
            confidence: .medium,
            evidence: []
        )
        let readings = [
            reading(10, latitude: 37),
            reading(100, latitude: 37.1),
        ]
        let generatedRequests = ExpectedRouteRequestEngine.requests(
            travel: [segment],
            places: [],
            readings: readings,
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        )
        let generatedRequest = try XCTUnwrap(generatedRequests.first)
        let withoutRequests = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [],
            travel: [segment],
            readings: readings,
            expectedRouteRequests: [],
            calendar: calendar
        )
        let computedProjection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [],
            travel: [segment],
            readings: readings,
            calendar: calendar
        )
        let withRequests = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [],
            travel: [segment],
            readings: readings,
            expectedRouteRequests: generatedRequests,
            calendar: calendar
        )

        XCTAssertFalse(withoutRequests.legs.contains {
            $0.routePhase == .forecast && $0.activity == .movement
        })
        XCTAssertTrue(withRequests.legs.contains {
            $0.id == "movement-\(generatedRequest.id.uuidString)"
        })
        XCTAssertEqual(withRequests, computedProjection)
    }

    func testExpectedRouteGapIDSurvivesPersistedDateRoundTrip() throws {
        let dates = [
            Date(timeIntervalSinceReferenceDate: 811012345.000002),
            Date(timeIntervalSinceReferenceDate: 811014145.000002),
        ]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let restored = try decoder.decode([Date].self, from: encoder.encode(dates))
        XCTAssertNotEqual(dates[0], restored[0])
        let segmentID = UUID()
        let point = try XCTUnwrap(reading(10, latitude: 37).point)
        let original = ExpectedRouteRequest(
            segmentID: segmentID, mode: .car, transport: .automobile,
            start: point, end: point,
            departureDate: dates[0], arrivalDate: dates[1]
        )
        let decoded = ExpectedRouteRequest(
            segmentID: segmentID, mode: .car, transport: .automobile,
            start: point, end: point,
            departureDate: restored[0], arrivalDate: restored[1]
        )
        XCTAssertEqual(original.id, decoded.id)
    }

    func testExpectedRouteDoesNotUseLeadingOrTrailingPlaceFallback() {
        let from = PlaceStay(
            placeKey: "bounded-from",
            displayName: "출발",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let to = PlaceStay(
            placeKey: "bounded-to",
            displayName: "도착",
            span: TimeSpan(start: date(100), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.2,
                longitude: 127.2,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let segment = TravelSegment(
            fromPlaceID: from.id,
            toPlaceID: to.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 30_000,
            confidence: .medium,
            evidence: ["자동차"]
        )

        XCTAssertTrue(
            ExpectedRouteRequestEngine.requests(
                travel: [segment],
                places: [from, to],
                readings: [reading(40, latitude: 37.1)],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440)
            ).isEmpty
        )
    }

    func testExpectedRouteDoesNotTreatEndedTrackingSessionAsGPSFailure() {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 12_000,
            confidence: .medium,
            evidence: ["자동차"]
        )
        var endedSession = reading(10, latitude: 37)
        endedSession.trackingSessionEnded = true

        XCTAssertTrue(
            ExpectedRouteRequestEngine.requests(
                travel: [segment],
                places: [],
                readings: [endedSession, reading(100, latitude: 37.1)],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440)
            ).isEmpty
        )
    }

    func testExpectedRouteRejectsStopMarkerWithoutGPS() {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 12_000,
            confidence: .medium,
            evidence: []
        )
        var stopped = SensorReading(timestamp: date(40))
        stopped.trackingSessionEnded = true
        XCTAssertTrue(ExpectedRouteRequestEngine.requests(
            travel: [segment],
            places: [],
            readings: [reading(10, latitude: 37), stopped, reading(100, latitude: 37.1)],
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        ).isEmpty)
    }

    func testExpectedRouteDoesNotOverlapConfirmedTravel() {
        let span = TimeSpan(start: date(10), end: date(100))
        let candidate = TravelSegment(
            mode: .car, span: span, distanceMeters: 12_000,
            confidence: .medium, evidence: []
        )
        let confirmed = TravelSegment(
            mode: .train, span: span, distanceMeters: 12_000,
            confidence: .high, evidence: [], isConfirmed: true
        )
        XCTAssertTrue(ExpectedRouteRequestEngine.requests(
            travel: [candidate, confirmed], places: [],
            readings: [reading(10, latitude: 37), reading(100, latitude: 37.1)],
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        ).isEmpty)
    }

    // EXP1029A01: 틈은 거리와 상관없이 GPS 로깅 주기의 3배 이상일 때만 임시 경로가 된다.
    // 10분 틈은 기본 주기(5분)에서는 15분에 못 미치고, 주기를 3분으로 두면 9분을 넘어 만들어진다.
    func testExpectedRouteGapNeedsThreeLoggingIntervals() {
        let segment = TravelSegment(
            mode: .car, span: TimeSpan(start: date(10), end: date(30)), distanceMeters: 2_500,
            confidence: .medium, evidence: ["자동차"]
        )
        let readings = [reading(10, latitude: 37.00), reading(20, latitude: 37.02)]
        let day = TimeSpan(start: date(0), end: date(1_440))

        XCTAssertTrue(ExpectedRouteRequestEngine.requests(
            travel: [segment], places: [], readings: readings, in: day, through: date(1_440)
        ).isEmpty)
        XCTAssertEqual(ExpectedRouteRequestEngine.requests(
            travel: [segment], places: [], readings: readings, in: day, through: date(1_440),
            gpsLoggingInterval: 180
        ).count, 1)
    }

    func testExpectedRouteCoversSparseLongDistanceGPSGap() throws {
        let segment = TravelSegment(
            mode: .car,
            span: TimeSpan(start: date(10), end: date(30)),
            distanceMeters: 2_500,
            confidence: .medium,
            evidence: ["자동차"]
        )
        let startOfGap = reading(10, latitude: 37.00)
        let endOfGap = reading(20, latitude: 37.02)
        let request = try XCTUnwrap(
            ExpectedRouteRequestEngine.requests(
                travel: [segment],
                places: [],
                readings: [
                    startOfGap,
                    endOfGap,
                    reading(30, latitude: 37.021),
                ],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(1_440),
                gpsLoggingInterval: 180
            ).first
        )

        XCTAssertEqual(request.departureDate, date(10))
        XCTAssertEqual(request.arrivalDate, date(20))
        XCTAssertEqual(request.start, startOfGap.point)
        XCTAssertEqual(request.end, endOfGap.point)
    }

    func testExpectedAirAndShipRoutesUseDirectExpectedPath() throws {
        let airplane = TravelSegment(
            mode: .airplane,
            span: TimeSpan(start: date(10), end: date(70)),
            distanceMeters: 50_000,
            confidence: .high,
            evidence: ["비행기"]
        )
        let ship = TravelSegment(
            mode: .ship,
            span: TimeSpan(start: date(80), end: date(140)),
            distanceMeters: 12_000,
            confidence: .high,
            evidence: ["배"]
        )
        let requests = ExpectedRouteRequestEngine.requests(
            travel: [airplane, ship],
            places: [],
            readings: [
                reading(10, latitude: 37.10),
                reading(70, latitude: 37.55),
                reading(80, latitude: 37.60),
                reading(140, latitude: 37.70),
            ],
            in: TimeSpan(start: date(0), end: date(1_440)),
            through: date(1_440)
        )

        XCTAssertEqual(requests.map(\.transport), [.direct, .direct])
        XCTAssertEqual(requests.map(\.provenance), ["explicit-travel-mode", "explicit-travel-mode"])
    }

    func testExpectedRouteAtPartialCutoffUsesLatestObservedEndpoint() throws {
        let destination = PlaceStay(
            placeKey: "destination",
            displayName: "도착지",
            span: TimeSpan(start: date(60), end: date(90)),
            confidence: .high,
            point: GeoPoint(
                latitude: 38,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let segment = TravelSegment(
            toPlaceID: destination.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(60)),
            distanceMeters: 10_000,
            confidence: .medium,
            evidence: ["자동차"]
        )
        let observed = reading(30, latitude: 37.4)
        let request = try XCTUnwrap(
            ExpectedRouteRequestEngine.requests(
                travel: [segment],
                places: [destination],
                readings: [reading(10, latitude: 37.1), observed],
                in: TimeSpan(start: date(0), end: date(1_440)),
                through: date(30)
            ).first
        )

        XCTAssertEqual(request.end, observed.point)
        XCTAssertNotEqual(request.end, destination.point)
        XCTAssertEqual(request.arrivalDate, date(30))
    }

    func testObservedRouteSegmentsDeriveSpeedFromEndpointTimestamps() throws {
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 20,
            actuals: [],
            readings: [
                reading(0, latitude: 37),
                reading(10, latitude: 37.01),
                reading(20, latitude: 37.03),
            ],
            calendar: calendar
        )

        let speeds = try XCTUnwrap(
            projection.segments.map(\.speedMetersPerSecond)
                .compactMap { $0 }
        )
        XCTAssertEqual(speeds.count, 2)
        XCTAssertGreaterThan(speeds[0], 0)
        XCTAssertGreaterThan(speeds[1], speeds[0])
    }

    func testAppleRouteFallbackKeepsPreferredTransportFirst() {
        XCTAssertEqual(
            MapHomeAppleRouteFallbackPolicy.transports(for: .automobile),
            [.automobile, .walking]
        )
        XCTAssertEqual(
            MapHomeAppleRouteFallbackPolicy.transports(for: .transit),
            [.transit, .automobile, .walking]
        )
        XCTAssertEqual(
            MapHomeAppleRouteFallbackPolicy.transports(for: .walking),
            [.walking, .automobile]
        )
        XCTAssertEqual(
            MapHomeAppleRouteFallbackPolicy.transports(for: .direct),
            [.direct]
        )
    }

    func testApplePlaybackHeadingUsesLookAheadAtRouteBend() {
        let heading = MapHomeApplePlaybackMath.heading(
            at: date(5),
            departureDate: date(0),
            arrivalDate: date(10),
            coordinates: [
                CLLocationCoordinate2D(latitude: 37, longitude: 127),
                CLLocationCoordinate2D(latitude: 37, longitude: 127.01),
                CLLocationCoordinate2D(latitude: 37.008, longitude: 127.01),
            ]
        )

        XCTAssertEqual(heading, 0, accuracy: 0.5)
    }

    func testApplePlaybackHeadingIsQuantizedForStableAnnotationRotation() {
        XCTAssertEqual(MapHomeApplePlaybackMath.stableHeading(359), 0)
        XCTAssertEqual(MapHomeApplePlaybackMath.stableHeading(1), 0)
        XCTAssertEqual(MapHomeApplePlaybackMath.stableHeading(89), 90)
    }

    func testMapHomeTimelinePlaybackUsesRouteDistanceForRatio() {
        let segment = RouteTimelineSegment(
            id: "route",
            start: date(0),
            end: date(100),
            category: .movement,
            colorHex: RouteTimelineCategory.movement.colorHex,
            opacity: 1,
            coordinates: [
                GeoPoint(latitude: 37, longitude: 127, altitude: 0, horizontalAccuracy: 0, verticalAccuracy: 0),
                GeoPoint(latitude: 37, longitude: 127.0001, altitude: 0, horizontalAccuracy: 0, verticalAccuracy: 0),
                GeoPoint(latitude: 37, longitude: 127.001, altitude: 0, horizontalAccuracy: 0, verticalAccuracy: 0),
            ],
            speedMetersPerSecond: 1,
            confirmedSubwayTravelID: nil
        )

        let point = MapHomeRouteTimelinePlaybackMath.coordinate(
            at: date(50),
            in: [segment]
        )

        XCTAssertNotNil(point)
        XCTAssertEqual(point?.longitude ?? 0, 127.0005, accuracy: 0.00002)
    }

    func testWBSPlaybackDoesNotUseResolvedRoadDistanceWithoutGPSBoundedGap() {
        let home = PlaceStay(
            placeKey: "home",
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let office = PlaceStay(
            placeKey: "office",
            displayName: "회사",
            span: TimeSpan(start: date(100), end: date(180)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127.001,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .bus,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 100,
            confidence: .high,
            evidence: ["버스"]
        )
        let overlappingDuplicate = TravelSegment(
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .bus,
            span: TimeSpan(start: date(20), end: date(90)),
            distanceMeters: 100,
            confidence: .medium,
            evidence: []
        )
        let legID = "movement-\(travel.id.uuidString)"
        let roadCoordinates = [
            home.point!,
            GeoPoint(
                latitude: 37,
                longitude: 127.0001,
                altitude: 0,
                horizontalAccuracy: -1,
                verticalAccuracy: -1
            ),
            office.point!,
        ]
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [home, office],
            travel: [travel, overlappingDuplicate],
            readings: [],
            resolvedRoutes: [
                MapHomeWBSResolvedRoute(
                    legID: legID,
                    coordinates: roadCoordinates
                )
            ],
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
    }

    func testWBSPlaybackDoesNotForecastOverlappingTravelWithoutGPS() {
        let home = PlaceStay(
            placeKey: "home",
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let office = PlaceStay(
            placeKey: "office",
            displayName: "회사",
            span: TimeSpan(start: date(40), end: date(60)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127.01,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let first = TravelSegment(
            id: UUID(uuidString: "91000000-0000-0000-0000-000000000001")!,
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(20)),
            distanceMeters: 1_000,
            confidence: .medium,
            evidence: ["자동 추정"]
        )
        let second = TravelSegment(
            id: UUID(uuidString: "92000000-0000-0000-0000-000000000002")!,
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .car,
            span: TimeSpan(start: date(30), end: date(40)),
            distanceMeters: 1_000,
            confidence: .low,
            evidence: []
        )
        let bridge = TravelSegment(
            id: UUID(uuidString: "93000000-0000-0000-0000-000000000003")!,
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .car,
            span: TimeSpan(start: date(19), end: date(31)),
            distanceMeters: 1_000,
            confidence: .low,
            evidence: []
        )
        let firstLegID = "movement-\(first.id.uuidString)"
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [home, office],
            travel: [first, second, bridge],
            readings: [],
            resolvedRoutes: [
                MapHomeWBSResolvedRoute(
                    legID: firstLegID,
                    coordinates: [
                        home.point!,
                        GeoPoint(
                            latitude: 37.001,
                            longitude: 127.005,
                            altitude: 0,
                            horizontalAccuracy: -1,
                            verticalAccuracy: -1
                        ),
                        office.point!,
                    ]
                ),
            ],
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
    }

    func testWBSPlaybackDoesNotForecastSubwayGapWithoutReliableGPS() throws {
        let firstPoint = GeoPoint(
            latitude: 37,
            longitude: 127,
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5
        )
        let secondPoint = GeoPoint(
            latitude: 37.001,
            longitude: 127.001,
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5
        )
        let first = PlaceStay(
            placeKey: "first",
            displayName: "첫 장소",
            span: TimeSpan(start: date(0), end: date(20)),
            confidence: .high,
            point: firstPoint
        )
        let second = PlaceStay(
            placeKey: "second",
            displayName: "둘째 장소",
            span: TimeSpan(start: date(80), end: date(120)),
            confidence: .high,
            point: secondPoint
        )
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [first, second],
            travel: [],
            readings: [
                SensorReading(
                    timestamp: date(50),
                    point: GeoPoint(
                        latitude: 37.0005,
                        longitude: 127.0005,
                        altitude: 0,
                        horizontalAccuracy: 100,
                        verticalAccuracy: 20
                    ),
                    locationFixQuality: .approximate,
                    gpsAvailable: false,
                    nearbyStation: true,
                    nearbyStationName: "검암",
                    matchesRailRoute: true
                )
            ],
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
        let stay = try XCTUnwrap(projection.frame(at: date(10)))
        XCTAssertEqual(stay.activity, .stay)
        XCTAssertEqual(stay.cameraCoordinate, firstPoint)
        XCTAssertEqual(
            distanceMeters(
                stay.coordinate,
                stay.cameraCoordinate
            ),
            0,
            accuracy: 0.5
        )
    }

    func testWBSPlaybackCreatesOnlyGPSBoundedSubwayForecastGap() throws {
        let first = PlaceStay(
            placeKey: "gps-subway-first",
            displayName: "출발",
            span: TimeSpan(start: date(0), end: date(20)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let second = PlaceStay(
            placeKey: "gps-subway-second",
            displayName: "도착",
            span: TimeSpan(start: date(80), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.2,
                longitude: 127.2,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: first.id,
            toPlaceID: second.id,
            mode: .subway,
            span: TimeSpan(start: date(20), end: date(80)),
            distanceMeters: 30_000,
            confidence: .medium,
            evidence: ["지하철"],
            isConfirmed: false,
            isClassificationLocked: true
        )
        let startGPS = reading(20, latitude: 37.05)
        let endGPS = reading(80, latitude: 37.15)
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [first, second],
            travel: [travel],
            readings: [startGPS, endGPS],
            calendar: calendar
        )

        let forecast = projection.legs.filter {
            $0.routePhase == .forecast && $0.activity == .movement
        }
        XCTAssertEqual(forecast.count, 1)
        let movement = try XCTUnwrap(forecast.first)
        XCTAssertEqual(movement.startDate, date(20))
        XCTAssertEqual(movement.endDate, date(80))
        XCTAssertEqual(movement.mode, .subway)
        XCTAssertEqual(movement.coordinates.first, startGPS.point)
        XCTAssertEqual(movement.coordinates.last, endGPS.point)
    }

    func testMPR905H001RecordedRouteRemovesGeneratedForecastGap() {
        let first = PlaceStay(
            placeKey: "first-recorded",
            displayName: "첫 장소",
            span: TimeSpan(start: date(0), end: date(20)),
            confidence: .high,
            point: reading(20, latitude: 37).point
        )
        let second = PlaceStay(
            placeKey: "second-recorded",
            displayName: "둘째 장소",
            span: TimeSpan(start: date(80), end: date(120)),
            confidence: .high,
            point: reading(80, latitude: 37.01).point
        )
        let readings = stride(from: 20, through: 80, by: 10).map {
            reading($0, latitude: 37 + Double($0 - 20) / 6_000)
        }

        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [first, second],
            travel: [],
            readings: readings,
            calendar: calendar
        )

        XCTAssertFalse(projection.legs.contains {
            $0.id.hasPrefix("movement-gap-")
        })
        XCTAssertTrue(projection.legs.contains {
            $0.routePhase == .actual && $0.activity == .movement
        })
    }

    func testSLP902A001ConfirmedSleepPinsPlaybackAndCameraWhilePreservingAdjacentMovementAndReadings() throws {
        let sleepAnchor = GeoPoint(
            latitude: 37.01,
            longitude: 127,
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5
        )
        let confirmedSleep = SleepSession(
            id: UUID(uuidString: "A902A001-0000-0000-0000-000000000001")!,
            span: TimeSpan(start: date(20), end: date(40)),
            asleepDuration: 20 * 60,
            awakeDuration: 0,
            inBedDuration: 20 * 60,
            stageDurations: [.asleepUnspecified: 20 * 60],
            sourceNames: ["Apple Watch"],
            segments: []
        )
        XCTAssertTrue(confirmedSleep.isAppleWatchConfirmed)
        let readings = [
            reading(0, latitude: 37),
            reading(10, latitude: 37.001),
            reading(20, latitude: sleepAnchor.latitude),
            reading(30, latitude: 37.02),
            reading(40, latitude: 37.03),
            reading(50, latitude: 37.038),
        ]
        let originalReadings = readings
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [],
            travel: [],
            readings: readings,
            confirmedSleepSpans: [confirmedSleep.span],
            calendar: calendar
        )

        let beforeSleep = try XCTUnwrap(projection.frame(at: date(5)))
        XCTAssertEqual(beforeSleep.activity, .movement)
        XCTAssertEqual(beforeSleep.routePhase, .actual)
        XCTAssertEqual(beforeSleep.coordinate.latitude, 37.0005, accuracy: 0.0001)

        let duringSleep = try XCTUnwrap(projection.frame(at: date(25)))
        let laterDuringSleep = try XCTUnwrap(projection.frame(at: date(35)))
        for frame in [duringSleep, laterDuringSleep] {
            XCTAssertEqual(frame.activity, .stay)
            XCTAssertEqual(frame.coordinate.latitude, sleepAnchor.latitude, accuracy: 0.0001)
            XCTAssertEqual(frame.coordinate.longitude, sleepAnchor.longitude, accuracy: 0.0001)
            XCTAssertEqual(frame.cameraCoordinate, sleepAnchor)
        }

        let afterSleep = try XCTUnwrap(projection.frame(at: date(45)))
        XCTAssertEqual(afterSleep.activity, .movement)
        XCTAssertEqual(afterSleep.routePhase, .actual)
        XCTAssertEqual(afterSleep.coordinate.latitude, 37.034, accuracy: 0.0001)
        XCTAssertEqual(readings, originalReadings)
    }

    func testSLP902A001RouteTimelinePinsSleepCutoffAndOmitsSleepMovementWhilePreservingReadings() throws {
        let confirmedSleep = SleepSession(
            id: UUID(uuidString: "A902A001-0000-0000-0000-000000000002")!,
            span: TimeSpan(start: date(20), end: date(40)),
            asleepDuration: 20 * 60,
            awakeDuration: 0,
            inBedDuration: 20 * 60,
            stageDurations: [.asleepUnspecified: 20 * 60],
            sourceNames: ["Apple Watch"],
            segments: []
        )
        let readings = [
            reading(0, latitude: 37),
            reading(20, latitude: 37.01),
            reading(30, latitude: 37.02),
            reading(40, latitude: 37.03),
            reading(50, latitude: 37.04),
        ]
        let originalReadings = readings
        let sleepAnchor = try XCTUnwrap(readings[1].point)
        let projection = RouteTimelineDataEngine.project(
            selectedDate: date(0),
            throughMinute: 35,
            actuals: [],
            readings: readings,
            sleepSessions: [confirmedSleep],
            calendar: calendar
        )

        XCTAssertEqual(
            try XCTUnwrap(projection.coordinateAtCutoff),
            sleepAnchor
        )
        XCTAssertTrue(
            projection.segments.allSatisfy {
                $0.end <= confirmedSleep.span.start || $0.start >= date(35)
            }
        )
        XCTAssertEqual(readings, originalReadings)
    }

    func testWBSPlaybackDoesNotInventGapWithoutMovementEvidence() {
        let first = PlaceStay(
            placeKey: "first-no-evidence",
            displayName: "첫 장소",
            span: TimeSpan(start: date(0), end: date(20)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let second = PlaceStay(
            placeKey: "second-no-evidence",
            displayName: "둘째 장소",
            span: TimeSpan(start: date(80), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.001,
                longitude: 127.001,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )

        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [first, second],
            travel: [],
            readings: [],
            calendar: calendar
        )

        XCTAssertTrue(projection.legs.filter { $0.activity == .movement }.isEmpty)
    }

    func testWBSPlaybackDoesNotForecastExplicitMovementWithoutGPS() {
        let first = PlaceStay(
            placeKey: "first",
            displayName: "첫 장소",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let middle = PlaceStay(
            placeKey: "middle",
            displayName: "중간 장소",
            span: TimeSpan(start: date(20), end: date(30)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.005,
                longitude: 127.005,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let last = PlaceStay(
            placeKey: "last",
            displayName: "마지막 장소",
            span: TimeSpan(start: date(40), end: date(50)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37.01,
                longitude: 127.01,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: first.id,
            toPlaceID: last.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(40)),
            distanceMeters: 1_500,
            confidence: .high,
            evidence: ["자동차"]
        )

        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [first, middle, last],
            travel: [travel],
            readings: [],
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
    }

    func testWBSPlaybackActualTraceWinsAndBreaksAfterFifteenMinutes() throws {
        let place = PlaceStay(
            placeKey: "place",
            displayName: "장소",
            span: TimeSpan(start: date(0), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [place],
            travel: [],
            readings: [
                reading(20, latitude: 37),
                reading(30, latitude: 37.001),
                reading(50, latitude: 37.002),
            ],
            calendar: calendar
        )

        let actual = projection.legs.filter { $0.routePhase == .actual }
        XCTAssertEqual(actual.count, 1)
        let frame = try XCTUnwrap(projection.frame(at: date(25)))
        XCTAssertEqual(frame.routePhase, .actual)
        XCTAssertEqual(frame.activity, .movement)
        XCTAssertTrue(frame.legID.hasPrefix("actual-"))
    }

    func testWBSPlaybackBreaksSparseActualRouteGap() {
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [],
            travel: [],
            readings: [
                reading(0, latitude: 37),
                SensorReading(
                    timestamp: date(6),
                    point: GeoPoint(
                        latitude: 37,
                        longitude: 127.03,
                        altitude: 0,
                        horizontalAccuracy: 5,
                        verticalAccuracy: 5
                    )
                ),
            ],
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .actual && $0.activity == .movement
            }.isEmpty
        )
        XCTAssertNil(projection.frame(at: date(3)))
    }

    func testWBSPlaybackDoesNotTreatApproximateGPSAsActualTrace() {
        let readings = [
            SensorReading(
                timestamp: date(20),
                point: GeoPoint(
                    latitude: 37,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                ),
                locationFixQuality: .approximate,
                gpsAvailable: false
            ),
            SensorReading(
                timestamp: date(30),
                point: GeoPoint(
                    latitude: 37.001,
                    longitude: 127.001,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                ),
                locationFixQuality: .approximate,
                gpsAvailable: false
            ),
        ]

        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [],
            travel: [],
            readings: readings,
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .actual && $0.activity == .movement
            }.isEmpty
        )
    }

    func testWBSPlaybackDoesNotAddForecastForContinuousRecordedCarRoute() {
        let home = PlaceStay(
            placeKey: "continuous-home",
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let office = PlaceStay(
            placeKey: "continuous-office",
            displayName: "회사",
            span: TimeSpan(start: date(100), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127.01,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 1_000,
            confidence: .high,
            evidence: ["자동차"]
        )
        let readings = stride(from: 10, through: 100, by: 10).map { minute in
            var value = reading(minute, latitude: 37, id: UUID(), accuracy: 5)
            value.point = GeoPoint(
                latitude: 37,
                longitude: 127 + Double(minute - 10) / 9_000,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
            return value
        }

        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [home, office],
            travel: [travel],
            readings: readings,
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
        XCTAssertTrue(
            projection.legs.contains {
                $0.routePhase == .actual && $0.activity == .movement
            }
        )
    }

    func testWBSPlaybackDoesNotUseHiddenForecastOrLastLegFallback() throws {
        let home = PlaceStay(
            placeKey: "hidden-forecast-home",
            displayName: "집",
            span: TimeSpan(start: date(0), end: date(60)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let office = PlaceStay(
            placeKey: "hidden-forecast-office",
            displayName: "회사",
            span: TimeSpan(start: date(100), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127.01,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(55)),
            distanceMeters: 1_000,
            confidence: .high,
            evidence: ["자동차"]
        )
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [home, office],
            travel: [travel],
            readings: [],
            calendar: calendar
        )

        let fallback = try XCTUnwrap(
            projection.frame(
                at: date(40),
                preferredForecastLegIDs: ["visible-other-forecast"]
            )
        )
        XCTAssertEqual(fallback.activity, .stay)
        XCTAssertNil(projection.frame(at: date(200)))
    }

    /// 미확정 경로만 있는 날(확정된 장소도 실측 위치도 없음)에도 화랑이는 사라지지
    /// 않아야 한다. 예전에는 숨은 예상 구간을 후보에서 빼고 나서 후보가 비어 frame이
    /// nil이 됐고, 지도에서 캐릭터가 통째로 사라졌다.
    func testWBSPlaybackKeepsForecastMovementWhenNothingElseIsActive() throws {
        let request = ExpectedRouteRequest(
            segmentID: UUID(),
            mode: .car,
            transport: .automobile,
            start: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            ),
            end: GeoPoint(
                latitude: 37.02,
                longitude: 127.02,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            ),
            departureDate: date(10),
            arrivalDate: date(50)
        )
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [],
            travel: [],
            readings: [],
            expectedRouteRequests: [request],
            calendar: calendar
        )
        XCTAssertEqual(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.count,
            1
        )

        let frame = try XCTUnwrap(projection.frame(at: date(30)))
        XCTAssertEqual(frame.activity, .movement)
        XCTAssertEqual(frame.legID, "movement-\(request.id.uuidString)")
        XCTAssertNil(projection.frame(at: date(80)))
    }

    func testWBSPlaybackDoesNotUseResolvedRouteWithoutGPSBoundedGap() {
        let home = PlaceStay(
            placeKey: "forecast-home",
            displayName: "출발",
            span: TimeSpan(start: date(0), end: date(10)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let office = PlaceStay(
            placeKey: "forecast-office",
            displayName: "도착",
            span: TimeSpan(start: date(100), end: date(120)),
            confidence: .high,
            point: GeoPoint(
                latitude: 37,
                longitude: 127.001,
                altitude: 0,
                horizontalAccuracy: 5,
                verticalAccuracy: 5
            )
        )
        let travel = TravelSegment(
            fromPlaceID: home.id,
            toPlaceID: office.id,
            mode: .car,
            span: TimeSpan(start: date(10), end: date(100)),
            distanceMeters: 100,
            confidence: .high,
            evidence: ["자동차"]
        )
        let legID = "movement-\(travel.id.uuidString)"
        let routeCoordinates = [home.point!, office.point!]
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: date(0),
            places: [home, office],
            travel: [travel],
            readings: [
                reading(20, latitude: 37),
                reading(30, latitude: 37.001),
            ],
            resolvedRoutes: [
                MapHomeWBSResolvedRoute(
                    legID: legID,
                    coordinates: routeCoordinates
                )
            ],
            calendar: calendar
        )

        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
    }

    func testThursdayWBSPlaybackDoesNotForecastWithoutGPS() throws {
        let thursday = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 8, day: 27))
        )
        let dayStart = calendar.startOfDay(for: thursday)
        let start = GeoPoint(
            latitude: 37,
            longitude: 127,
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5
        )
        let end = GeoPoint(
            latitude: 37,
            longitude: 127.01,
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5
        )
        let from = PlaceStay(
            placeKey: "thu-from",
            displayName: "출발",
            span: TimeSpan(
                start: dayStart,
                end: dayStart.addingTimeInterval(10 * 60)
            ),
            confidence: .high,
            point: start
        )
        let to = PlaceStay(
            placeKey: "thu-to",
            displayName: "도착",
            span: TimeSpan(
                start: dayStart.addingTimeInterval(70 * 60),
                end: dayStart.addingTimeInterval(100 * 60)
            ),
            confidence: .high,
            point: end
        )
        let travel = TravelSegment(
            fromPlaceID: from.id,
            toPlaceID: to.id,
            mode: .walking,
            span: TimeSpan(
                start: dayStart.addingTimeInterval(10 * 60),
                end: dayStart.addingTimeInterval(70 * 60)
            ),
            distanceMeters: 900,
            confidence: .high,
            evidence: ["걷기"]
        )
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: thursday,
            places: [from, to],
            travel: [travel],
            readings: [],
            calendar: calendar
        )
        XCTAssertTrue(
            projection.legs.filter {
                $0.routePhase == .forecast && $0.activity == .movement
            }.isEmpty
        )
    }

    func testMPR905H001DensePlaybackFrameLookup() {
        let start = date(0)
        let readings = (0...10_000).map { second in
            SensorReading(
                timestamp: start.addingTimeInterval(Double(second)),
                point: GeoPoint(
                    latitude: 37 + Double(second) * 0.000_002,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            )
        }
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: start,
            places: [],
            travel: [],
            readings: readings,
            calendar: calendar
        )
        XCTAssertEqual(
            projection.legs.filter { $0.activity == .movement }.count,
            10_000
        )

        measure {
            var resolved = 0
            for second in stride(from: 0, to: 10_000, by: 5) {
                if projection.frame(
                    at: start.addingTimeInterval(Double(second) + 0.5)
                ) != nil {
                    resolved += 1
                }
            }
            XCTAssertEqual(resolved, 2_000)
        }
    }

    func testMPR905H001FrameIndexHonorsExactMinuteBoundary() throws {
        let start = date(0)
        let readings = (0...2).map { minute in
            SensorReading(
                timestamp: start.addingTimeInterval(Double(minute) * 60),
                point: GeoPoint(
                    latitude: 37 + Double(minute) * 0.001,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            )
        }
        let projection = MapHomeWBSPlaybackProjection.make(
            selectedDate: start,
            places: [],
            travel: [],
            readings: readings,
            calendar: calendar
        )
        let legs = projection.legs.filter { $0.activity == .movement }
        XCTAssertEqual(legs.count, 2)

        XCTAssertEqual(
            try XCTUnwrap(projection.frame(at: start.addingTimeInterval(60))).legID,
            legs[1].id
        )
        XCTAssertNil(projection.frame(at: start.addingTimeInterval(120)))
    }

    func testMPR905H001FrameIndexHonorsDSTDayLength() throws {
        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = try XCTUnwrap(
            TimeZone(identifier: "America/Los_Angeles")
        )
        for components in [
            DateComponents(year: 2026, month: 3, day: 8),
            DateComponents(year: 2026, month: 11, day: 1),
        ] {
            let dayStart = try XCTUnwrap(localCalendar.date(from: components))
            let dayEnd = try XCTUnwrap(
                localCalendar.date(byAdding: .day, value: 1, to: dayStart)
            )
            let stay = PlaceStay(
                placeKey: "dst",
                displayName: "DST",
                span: TimeSpan(start: dayStart, end: dayEnd),
                confidence: .high,
                point: GeoPoint(
                    latitude: 37,
                    longitude: 127,
                    altitude: 0,
                    horizontalAccuracy: 5,
                    verticalAccuracy: 5
                )
            )
            let projection = MapHomeWBSPlaybackProjection.make(
                selectedDate: dayStart,
                places: [stay],
                travel: [],
                readings: [],
                calendar: localCalendar
            )

            XCTAssertNotNil(
                projection.frame(at: dayEnd.addingTimeInterval(-0.001))
            )
            XCTAssertNil(projection.frame(at: dayEnd))
        }
    }

    func testMapHomeWBSTripStyleMatchesWBSRouteTokens() {
        XCTAssertEqual(MapHomeWBSTripStyle.paperHex, "#FCF9F4")
        XCTAssertEqual(MapHomeWBSTripStyle.actualRouteHex, "#458B88")
        XCTAssertEqual(MapHomeWBSTripStyle.transitRouteHex, "#9A6A2D")
        XCTAssertEqual(MapHomeWBSTripStyle.forecastRouteHex, "#C65D4D")
        XCTAssertEqual(MapHomeWBSTripStyle.actualRouteLineWidth, 2.2)
        XCTAssertEqual(MapHomeWBSTripStyle.forecastRouteLineWidth, 1.8)
    }
}

final class MapHomePawprintInteractionTests: XCTestCase {
    func testGrayPawSelectsItsWholeRouteAndPinkWinsExactOverlap() {
        let gray = MapHomePawprintTapTarget(id: 10, point: CGPoint(x: 20, y: 10),
            timestamp: nil, isPredicted: true, routeID: "route-one",
            routeSpan: TimeSpan(start: time(0), end: time(120)))
        let pink = MapHomePawprintTapTarget(id: 11, point: .zero, timestamp: time(45), isPredicted: false)
        XCTAssertEqual(MapHomePawprintInteractionPolicy.nearestTarget(to: gray.point,
            targets: [pink, gray], selectedDate: day, calendar: calendar), 10)
        // Both are visible at the same coordinate; recorded paw precedes predictions in the renderer.
        let overlapping = MapHomePawprintTapTarget(id: 10, point: .zero,
            timestamp: nil, isPredicted: true, routeID: "route-one",
            routeSpan: TimeSpan(start: time(0), end: time(120)))
        XCTAssertEqual(MapHomePawprintInteractionPolicy.nearestTarget(to: .zero,
            targets: [pink, overlapping], selectedDate: day, calendar: calendar), 11)
        XCTAssertNil(MapHomePawprintInteractionPolicy.selection(timestamp: nil,
            isPredicted: true, selectedDate: day, calendar: calendar))
    }

    func testOldViewportGrayPawCannotSelectAnotherDayRoute() {
        let stale = MapHomePawprintTapTarget(id: 10, point: .zero,
            timestamp: nil, isPredicted: true, routeID: "old-day",
            routeSpan: TimeSpan(start: time(-120), end: time(-60)))
        XCTAssertNil(MapHomePawprintInteractionPolicy.nearestTarget(to: .zero,
            targets: [stale], selectedDate: day, calendar: calendar))
        let crossing = MapHomePawprintTapTarget(id: 11, point: .zero,
            timestamp: nil, isPredicted: true, routeID: "overnight",
            routeSpan: TimeSpan(start: time(-120), end: time(60)))
        XCTAssertEqual(MapHomePawprintInteractionPolicy.nearestTarget(to: .zero,
            targets: [crossing], selectedDate: day, calendar: calendar), 11)
    }

    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }
    private var day: Date { Date(timeIntervalSince1970: 1_791_244_800) }
    private func time(_ seconds: Double) -> Date { day.addingTimeInterval(seconds) }

    func testPawsKeepStartMiddleAndEndTraceTimes() {
        let coordinates = [0.0, 0.00001, 0.0004, 0.0008].map {
            CLLocationCoordinate2D(latitude: 37, longitude: 127 + $0)
        }
        let times = [0.0, 10, 41, 95].map(time)
        let indices = MapHomePawprintInteractionPolicy.sampleIndices(
            coordinates: coordinates, timestamps: times, limit: 220
        )
        XCTAssertEqual(indices, [0, 2, 3])
        XCTAssertEqual(indices.map { times[$0] }, [time(0), time(41), time(95)])
        XCTAssertEqual(MapHomePawprintInteractionPolicy.sampleIndices(
            coordinates: coordinates, timestamps: times, limit: 2
        ), [0, 3])
        XCTAssertEqual(MapHomePawprintInteractionPolicy.sampleIndices(
            coordinates: coordinates, timestamps: times, limit: 1
        ), [3])
    }

    private func trace(start: Double, count: Int, interval: Double = 1) -> MapHomePawprintTrace {
        MapHomePawprintTrace(
            coordinates: (0..<count).map { CLLocationCoordinate2D(latitude: 37, longitude: 127 + Double($0) * 0.0005) },
            timestamps: (0..<count).map { time(start + Double($0) * interval) }
        )
    }

    func testLongMorningTraceKeepsPawsAfter0944WithoutRaisingLimit() {
        let route = trace(start: 8 * 3600, count: 420, interval: 28.5)
        // The old prefix limit ended at 09:44:01.5 in this fixture.
        XCTAssertEqual(route.timestamps[219], time(9 * 3600 + 44 * 60 + 1.5))
        let indices = MapHomePawprintInteractionPolicy.sampleIndices(
            coordinates: route.coordinates, timestamps: route.timestamps, limit: 220)
        XCTAssertEqual(indices.count, 220)
        XCTAssertEqual(indices.first, 0)
        XCTAssertEqual(indices.last, 419)
        XCTAssertEqual(Set(indices).count, indices.count)
        XCTAssertTrue(zip(indices, indices.dropFirst()).allSatisfy { $0 < $1 })
        XCTAssertGreaterThan(indices.filter { route.timestamps[$0] > time(9 * 3600 + 44 * 60) }.count, 90)
    }

    func testDenseEarlyRouteDoesNotConsumeLateShortRouteBudget() {
        let routes = [trace(start: 8 * 3600, count: 500), trace(start: 10 * 3600, count: 3, interval: 60)]
        let indices = MapHomePawprintInteractionPolicy.sampleIndices(segments: routes, limit: 220)
        XCTAssertEqual(indices.map(\.count).reduce(0, +), 220)
        XCTAssertEqual(indices[0].first, 0)
        XCTAssertEqual(indices[0].last, 499)
        XCTAssertEqual(indices[1], [0, 1, 2])
        let selected = MapHomePawprintInteractionPolicy.selection(timestamp: routes[1].timestamps[indices[1].last!],
            isPredicted: false, selectedDate: day, calendar: calendar)
        XCTAssertEqual(selected?.timestamp, time(10 * 3600 + 120))
    }

    func testInferredPawsLeaveAllFifteenRecordedRoutesVisible() {
        let routes = (0..<15).map { trace(start: 8 * 3600 + Double($0) * 800, count: 120) }
        let budget = MapHomePawprintInteractionPolicy.recordedBudget(inferredDemand: 1_000)
        XCTAssertEqual(budget, 124)
        let indices = MapHomePawprintInteractionPolicy.sampleIndices(segments: routes, limit: budget)
        XCTAssertEqual(indices.map(\.count).reduce(0, +), 124)
        for samples in indices {
            XCTAssertGreaterThanOrEqual(samples.count, 2)
            XCTAssertEqual(samples.first, 0)
            XCTAssertEqual(samples.last, 119)
        }
        let inferred = MapHomePawprintInteractionPolicy.distributedCounts(sampleCounts: Array(repeating: 24, count: 20),
            latestTimestamps: (0..<20).map { time(Double($0)) }, limit: 220 - budget)
        XCTAssertEqual(inferred.reduce(0, +) + indices.map(\.count).reduce(0, +), 220)
        XCTAssertTrue(inferred.allSatisfy { $0 >= 2 })
    }

    func testLatestTraceWinsWhenOnlyOnePawFitsEvenIfInputIsUnordered() {
        let routes = [trace(start: 3600, count: 2), trace(start: 7200, count: 2), trace(start: 5400, count: 2)]
        XCTAssertEqual(MapHomePawprintInteractionPolicy.sampleIndices(segments: routes, limit: 1), [[], [1], []])
    }

    func testMoreRoutesThanPawsKeepNewestEndpoints() {
        let routes = (0..<300).map { trace(start: Double($0) * 60, count: 2) }
        let indices = MapHomePawprintInteractionPolicy.sampleIndices(segments: routes, limit: 220)
        XCTAssertTrue(indices.prefix(80).allSatisfy(\.isEmpty))
        XCTAssertTrue(indices.suffix(220).allSatisfy { $0 == [1] })
        XCTAssertEqual(indices.map(\.count).reduce(0, +), 220)
    }

    func testInvalidTailCannotBeHiddenBySmallPawBudget() {
        let coordinates = [CLLocationCoordinate2D(latitude: 37, longitude: 127),
                           CLLocationCoordinate2D(latitude: 37.001, longitude: 127),
                           CLLocationCoordinate2D(latitude: .nan, longitude: 127)]
        XCTAssertTrue(MapHomePawprintInteractionPolicy.sampleIndices(coordinates: coordinates,
            timestamps: [time(0), time(1), time(2)], limit: 1).isEmpty)
        let valid = trace(start: 60, count: 2)
        let invalid = MapHomePawprintTrace(coordinates: coordinates, timestamps: [time(0), time(1), time(2)])
        XCTAssertEqual(MapHomePawprintInteractionPolicy.sampleIndices(segments: [invalid, valid], limit: 2), [[], [0, 1]])
    }

    func testSamplingBudgetsDoNotInventPointsOrWasteRecordedCapacity() {
        XCTAssertEqual(MapHomePawprintInteractionPolicy.recordedBudget(inferredDemand: 0), 220)
        XCTAssertEqual(MapHomePawprintInteractionPolicy.recordedBudget(inferredDemand: 10), 210)
        XCTAssertEqual(MapHomePawprintInteractionPolicy.distributedCounts(sampleCounts: [2, 0, 3],
            latestTimestamps: [time(0), time(1), time(2)], limit: 220), [2, 0, 3])
        XCTAssertEqual(MapHomePawprintInteractionPolicy.spreadIndices(count: 24, limit: 2), [0, 23])
        XCTAssertEqual(MapHomePawprintInteractionPolicy.spreadIndices(count: 24, limit: 1), [23])
        XCTAssertTrue(MapHomePawprintInteractionPolicy.sampleIndices(segments: [trace(start: 0, count: 2)], limit: 0)[0].isEmpty)
    }

    func testPawsRejectMissingOrUnorderedTimes() {
        let coordinates = [CLLocationCoordinate2D(latitude: 37, longitude: 127),
                           CLLocationCoordinate2D(latitude: 37.001, longitude: 127)]
        for times in [[], [time(0)], [time(60), time(0)],
                      [time(0), Date(timeIntervalSinceReferenceDate: .nan)]] as [[Date]] {
            XCTAssertTrue(MapHomePawprintInteractionPolicy.sampleIndices(
                coordinates: coordinates, timestamps: times, limit: 220
            ).isEmpty)
        }
    }

    func testSelectionPreservesSecondsAndRejectsGrayPaws() throws {
        let selected = try XCTUnwrap(MapHomePawprintInteractionPolicy.selection(
            timestamp: time(73.5), isPredicted: false, selectedDate: day, calendar: calendar
        ))
        XCTAssertEqual(selected.minute, 1)
        XCTAssertEqual(selected.minuteOffset, 1.225, accuracy: 0.00001)
        XCTAssertEqual(selected.timestamp, time(73.5))
        XCTAssertNil(MapHomePawprintInteractionPolicy.selection(
            timestamp: time(73.5), isPredicted: true, selectedDate: day, calendar: calendar
        ))
        XCTAssertNil(MapHomePawprintInteractionPolicy.selection(
            timestamp: nil, isPredicted: false, selectedDate: day, calendar: calendar
        ))
    }

    func testSelectionStaysInsideSelectedDay() {
        XCTAssertNotNil(MapHomePawprintInteractionPolicy.selection(
            timestamp: time(0), isPredicted: false, selectedDate: day, calendar: calendar
        ))
        XCTAssertEqual(MapHomePawprintInteractionPolicy.selection(
            timestamp: time(86_399.5), isPredicted: false, selectedDate: day, calendar: calendar
        )?.minute, 1_439)
        for date in [time(-1), time(86_400)] {
            XCTAssertNil(MapHomePawprintInteractionPolicy.selection(
                timestamp: date, isPredicted: false, selectedDate: day, calendar: calendar
            ))
        }
    }

    func testOverlappingGrayPawDoesNotHidePinkTimeTarget() {
        let targets = [
            MapHomePawprintTapTarget(id: 0, point: .zero, timestamp: time(120), isPredicted: true),
            MapHomePawprintTapTarget(id: 1, point: .zero, timestamp: time(60), isPredicted: false),
            MapHomePawprintTapTarget(id: 2, point: .zero, timestamp: time(180), isPredicted: false),
        ]
        XCTAssertEqual(MapHomePawprintInteractionPolicy.nearestTarget(
            to: .zero, targets: targets, selectedDate: day, calendar: calendar
        ), 1)
        XCTAssertNil(MapHomePawprintInteractionPolicy.nearestTarget(
            to: CGPoint(x: 23, y: 0), targets: targets, selectedDate: day, calendar: calendar
        ))
        XCTAssertNil(MapHomePawprintInteractionPolicy.nearestTarget(
            to: .zero, targets: [targets[0]], selectedDate: day, calendar: calendar
        ))
    }

    func testTapChoosesNearestPinkPawAtCurrentViewportPosition() {
        let targets = [
            MapHomePawprintTapTarget(id: 1, point: CGPoint(x: 10, y: 10), timestamp: time(0), isPredicted: false),
            MapHomePawprintTapTarget(id: 2, point: CGPoint(x: 14, y: 10), timestamp: time(60), isPredicted: false),
        ]
        XCTAssertEqual(MapHomePawprintInteractionPolicy.nearestTarget(
            to: CGPoint(x: 13, y: 10), targets: targets, selectedDate: day, calendar: calendar
        ), 2)
    }

    func testProjectionCarriesTimesForEveryRenderedCoordinate() throws {
        let readings = [0.0, 10, 50].enumerated().map { index, seconds in
            SensorReading(timestamp: time(seconds), point: GeoPoint(
                latitude: 37, longitude: 127 + Double(index) * 0.0004,
                altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5
            ))
        }
        let projection = RouteTimelineDataEngine.project(
            selectedDate: day, throughMinute: 10, actuals: [], readings: readings,
            readingsAreNormalized: true, calendar: calendar
        )
        let segment = try XCTUnwrap(projection.segments.first)
        XCTAssertEqual(segment.coordinates.count, segment.coordinateTimestamps.count)
        XCTAssertEqual(segment.coordinateTimestamps, readings.map(\.timestamp))
        XCTAssertEqual(segment.coordinates, readings.compactMap(\.point))
    }

    func testTimeAxisRevealsTappedTimeWithoutChangingVisibleSelection() {
        XCTAssertEqual(MapHomeTimeSidebarMath.startMinuteRevealingSelection(
            selectedMinute: 600, visibleStartMinute: 0, durationMinutes: 120
        ), 540)
        XCTAssertEqual(MapHomeTimeSidebarMath.startMinuteRevealingSelection(
            selectedMinute: 600, visibleStartMinute: 570, durationMinutes: 120
        ), 570)
        XCTAssertEqual(MapHomeTimeSidebarMath.startMinuteRevealingSelection(
            selectedMinute: 1_439, visibleStartMinute: 0, durationMinutes: 60
        ), 1_380)
        XCTAssertEqual(MapHomeTimeSidebarMath.startMinuteRevealingSelection(
            selectedMinute: 600, visibleStartMinute: 0, durationMinutes: 1_440
        ), 0)
    }

    func testZoomedSidebarKeepsTheHandleOnTheSelectedMinuteNotTheMiddle() {
        // 60분 창(09:36–10:36)에서 선택이 10:30이면 손잡이는 가운데(0.5)가 아니라
        // 0.9 지점이다. 확대만 해도 손잡이를 가운데에 붙이던 때에는 손잡이의 시각과
        // 그 자리의 눈금이 어긋나, 지도는 선택 시각을 사이드바는 창의 가운데 시각을
        // 보여 주었다(대표 지적, 2026-10-27).
        XCTAssertEqual(MapHomeTimeSidebarHandleMath.y(
            minute: 630, window: 576...636, trackHeight: 200, verticalInset: 10,
            isViewportDragging: false
        ), 190, accuracy: 0.001)
        // 창을 세로로 끄는 동안에는 손가락 밑에 머물도록 가운데에 고정한다.
        XCTAssertEqual(MapHomeTimeSidebarHandleMath.y(
            minute: 630, window: 576...636, trackHeight: 200, verticalInset: 10,
            isViewportDragging: true
        ), 110, accuracy: 0.001)
        // 하루 전체를 볼 때는 예전과 같은 자리다.
        XCTAssertEqual(MapHomeTimeSidebarHandleMath.y(
            minute: 720, window: 0...1_440, trackHeight: 200, verticalInset: 10,
            isViewportDragging: false
        ), 110, accuracy: 0.001)
    }

    /// 진단 로그의 `handle_ratio`는 화면이 손잡이를 그리는 비율과 같은 값이어야 한다.
    /// 로그를 눈으로 본 위치와 맞춰 보는 판정이라, 두 값이 갈라지면 그 자체가 버그다.
    func testTimelineWindowRecordMatchesTheHandleRatio() {
        let zoomed = MapHomeTimelineWindowRecord.payload(
            source: "select", startMinute: 576, durationMinutes: 60, selectedMinute: 630
        )
        XCTAssertEqual(zoomed.metrics["handle_ratio"] ?? -1, 0.9, accuracy: 0.0001)
        XCTAssertEqual(zoomed.metrics["duration_minutes"], 60)
        XCTAssertEqual(zoomed.fields["window"], "576-636")
        XCTAssertEqual(zoomed.fields["selected"], "630")

        // 「현재 위치」로 선택을 지운 뒤에는 비율을 만들지 않는다(-1).
        let cleared = MapHomeTimelineWindowRecord.payload(
            source: "recenter_after", startMinute: 0, durationMinutes: 1_440, selectedMinute: nil
        )
        XCTAssertEqual(cleared.metrics["handle_ratio"], -1)
        XCTAssertEqual(cleared.fields["selected"], "none")
        XCTAssertEqual(cleared.fields["window"], "0-1440")
    }
}

private struct RouteMergeSeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

final class RestoredDayRouteDiagnosticsTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }
    private var day: Date { Date(timeIntervalSince1970: 1_791_244_800) }

    private func fix(
        _ seconds: TimeInterval,
        latitude: Double,
        longitude: Double = 127,
        accuracy: Double = 10,
        quality: LocationFixQuality? = .precise,
        gpsAvailable: Bool = true
    ) -> SensorReading {
        var reading = SensorReading(
            timestamp: day.addingTimeInterval(seconds),
            point: GeoPoint(
                latitude: latitude,
                longitude: longitude,
                altitude: 0,
                horizontalAccuracy: accuracy,
                verticalAccuracy: 5
            ),
            locationFixQuality: quality,
            motion: .walking
        )
        reading.gpsAvailable = gpsAvailable
        return reading
    }

    func testDiagnosticClassifiesSegmentGapAndSinglePointSegments() throws {
        let report = try RestoredDayRouteDiagnostics.analyze(
            readings: [fix(0, latitude: 37.0), fix(1_200, latitude: 37.001)],
            day: day,
            calendar: calendar
        )
        XCTAssertEqual(report.rawCount, 2)
        XCTAssertEqual(report.withPointCount, 2)
        XCTAssertEqual(report.preciseCandidateCount, 2)
        XCTAssertEqual(report.changedAdjacentPairCount, 1)
        XCTAssertEqual(report.changedPairGapSecondsSorted, [1_200])
        XCTAssertEqual(report.changedPairTimeGapBuckets["le3600s"], 1)
        XCTAssertEqual(report.accuracyBuckets["le20"], 2)
        XCTAssertEqual(report.filteredSegmentCount, 2)
        XCTAssertEqual(report.filteredSegmentPointCounts, [1, 1])
        XCTAssertEqual(report.segmentCount, 0)
        XCTAssertEqual(report.continuityRejectedPairCount, 1)
        XCTAssertEqual(report.continuityRejectionReasons["segmentGap"], 1)
        XCTAssertEqual(report.continuityRejectionReasons["trackingSessionEnded"], 1)
        XCTAssertEqual(report.continuityRejectionReasons["singlePointSegment"], 2)
    }

    func testDiagnosticClassifiesLowAccuracyAndApproximateSamples() throws {
        let report = try RestoredDayRouteDiagnostics.analyze(
            readings: [
                fix(0, latitude: 37.0, accuracy: 10, quality: .precise, gpsAvailable: true),
                fix(60, latitude: 37.001, accuracy: 300, quality: .approximate, gpsAvailable: false),
                fix(120, latitude: 37.002, accuracy: 300, quality: .precise, gpsAvailable: true),
            ],
            day: day,
            calendar: calendar
        )
        XCTAssertEqual(report.rawCount, 3)
        XCTAssertEqual(report.approximateCount, 1)
        XCTAssertEqual(report.preciseCandidateCount, 1)
        XCTAssertEqual(report.accuracyBuckets["le20"], 1)
        XCTAssertEqual(report.accuracyBuckets["le500"], 2)
        XCTAssertEqual(report.decisionCounts["acceptedPath"], 1)
        XCTAssertEqual(report.decisionCounts["lowConfidenceBoundary"], 2)
        XCTAssertEqual(report.continuityRejectionReasons["isPrecisePathSample_false"], 2)
    }

    func testDiagnosticClassifiesImpossibleSpeedAndSinglePointSegment() throws {
        let report = try RestoredDayRouteDiagnostics.analyze(
            readings: [fix(0, latitude: 37.0), fix(10, latitude: 37.1)],
            day: day,
            calendar: calendar
        )
        XCTAssertEqual(report.changedPairSpeedBuckets["gt40"], 1)
        XCTAssertEqual(report.decisionCounts["impossibleSpeed"], 1)
        XCTAssertEqual(report.filteredSegmentCount, 1)
        XCTAssertEqual(report.filteredSegmentPointCounts, [1])
        XCTAssertEqual(report.segmentCount, 0)
        XCTAssertEqual(report.continuityRejectionReasons["isPlausible_impossibleSpeed"], 1)
        XCTAssertEqual(report.continuityRejectionReasons["singlePointSegment"], 1)
    }

    func testDiagnosticClassifiesSparseGapAndPreservesContinuousRoute() throws {
        let sparse = try RestoredDayRouteDiagnostics.analyze(
            readings: [fix(0, latitude: 37.0), fix(400, latitude: 37.01)],
            day: day,
            calendar: calendar
        )
        XCTAssertEqual(sparse.filteredSegmentCount, 1)
        XCTAssertEqual(sparse.filteredSegmentPointCounts, [2])
        XCTAssertEqual(sparse.segmentCount, 0)
        XCTAssertEqual(sparse.continuityRejectedPairCount, 1)
        XCTAssertEqual(sparse.continuityRejectionReasons["sparseGapAndDistance"], 1)

        let continuous = try RestoredDayRouteDiagnostics.analyze(
            readings: [fix(0, latitude: 37.0), fix(60, latitude: 37.001), fix(120, latitude: 37.002)],
            day: day,
            calendar: calendar
        )
        XCTAssertEqual(continuous.continuityRejectedPairCount, 0)
        XCTAssertTrue(continuous.continuityRejectionReasons.isEmpty)
        XCTAssertEqual(continuous.segmentCount, 1)
        XCTAssertEqual(continuous.segmentPointCounts, [3])
    }
}
