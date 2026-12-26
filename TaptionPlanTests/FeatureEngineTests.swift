import XCTest
import UIKit
import CoreLocation
import StoreKit
import StoreKitTest
import TaptionPlanCore
@testable import TaptionPlan

final class FeatureEngineTests: XCTestCase, UTCDateFixture {
    let hour: TimeInterval = 3_600

    /// 지나간 날은 확정하면 다시 계산하지 않는다. 오늘은 언제나 다시 계산한다.
    func testSettledDaysAreNotRecalculatedOnceSealed() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today

        XCTAssertFalse(PlanDayRecalculationPolicy.isSettled(today, now: now, calendar: calendar))
        XCTAssertTrue(PlanDayRecalculationPolicy.isSettled(yesterday, now: now, calendar: calendar))

        // 오늘은 확정 여부와 무관하게 다시 계산한다.
        XCTAssertTrue(PlanDayRecalculationPolicy.allowsRecalculation(
            day: today, now: now, isSealed: true, calendar: calendar
        ))
        // 지나간 날 + 확정 = 다시 계산하지 않는다.
        XCTAssertFalse(PlanDayRecalculationPolicy.allowsRecalculation(
            day: yesterday, now: now, isSealed: true, calendar: calendar
        ))
        // 사용자가 그 날 기록을 고치면(force) 다시 계산한다.
        XCTAssertTrue(PlanDayRecalculationPolicy.allowsRecalculation(
            day: yesterday, now: now, isSealed: true, force: true, calendar: calendar
        ))
        // 아직 확정하지 않은 지나간 날은 한 번 계산해 확정한다.
        XCTAssertTrue(PlanDayRecalculationPolicy.allowsRecalculation(
            day: yesterday, now: now, isSealed: false, calendar: calendar
        ))

        XCTAssertFalse(PlanDayRecalculationPolicy.canSeal(
            day: today, now: now, isComplete: true, calendar: calendar
        ))
        XCTAssertFalse(PlanDayRecalculationPolicy.canSeal(
            day: yesterday, now: now, isComplete: false, calendar: calendar
        ))
        XCTAssertTrue(PlanDayRecalculationPolicy.canSeal(
            day: yesterday, now: now, isComplete: true, calendar: calendar
        ))
    }

    @MainActor
    func testInitialSceneDoesNotWaitForFullHistoryAndRejectsPartialWrites() async throws {
        let date = Date(timeIntervalSince1970: 1_791_250_000)
        var source = TaptionDataSnapshot.empty
        source.updatedAt = date
        source.settings.locationEnabled = false
        source.settings.healthEnabled = false
        source.settings.weatherEnabled = false
        source.actuals = [ActualRecord(planID: nil, title: "합성 활동", categoryID: "eating",
            startedAt: date, endedAt: date.addingTimeInterval(60), source: .motion,
            isClassificationLocked: true)]
        let repository = GatedStartupPlanRepository(snapshot: source)
        let model = AppModel(repository: repository, cloudSyncService: nil,
            registersHealthBackgroundHandler: false)
        let start = ProcessInfo.processInfo.systemUptime
        await model.sceneBecameActive()
        XCTAssertTrue(model.hasPreparedStartupSettings)
        XCTAssertFalse(model.isBootstrapped)
        XCTAssertTrue(model.snapshot.actuals.isEmpty)
        let plan = model.addPlan(title: "준비 중 편집", categoryID: "work", startAt: date, duration: 60)
        XCTAssertNil(plan)
        let savesBeforeHydration = await repository.saves
        XCTAssertEqual(savesBeforeHydration, 0)
        print("MAP1006G01 startup_settings_ms=\((ProcessInfo.processInfo.systemUptime - start) * 1000) history_pending=true")
        await repository.releaseHistory()
        await model.prepareLocalDataForDisplay()
        XCTAssertTrue(model.isBootstrapped)
        XCTAssertEqual(model.snapshot.actuals, source.actuals)
        await model.bootstrap()
        await model.sceneEnteredBackground()
    }

    func testInitialLaunchProgressAdvancesMonotonicallyToTarget() {
        var progress = 0.0
        let targets = [0.36, 0.78, 0.98, 1.0]

        for target in targets {
            var iterations = 0
            while progress < target {
                let next = AppShellInitialLaunchProgressMath.next(
                    current: progress,
                    target: target
                )
                XCTAssertGreaterThan(next, progress)
                XCTAssertLessThanOrEqual(next, target)
                progress = next
                iterations += 1
                XCTAssertLessThan(iterations, 500)
            }
            XCTAssertEqual(progress, target, accuracy: 0.000_001)
        }
        XCTAssertEqual(
            AppShellInitialLaunchProgressMath.next(
                current: 0.9,
                target: 0.4
            ),
            0.9,
            accuracy: 0.000_001
        )
    }

    func testInitialLaunchProgressClampsInvalidValues() {
        XCTAssertEqual(
            AppShellInitialLaunchProgressMath.next(
                current: -1,
                target: 0
            ),
            0,
            accuracy: 0.000_001
        )
        XCTAssertEqual(
            AppShellInitialLaunchProgressMath.next(
                current: 1,
                target: 2
            ),
            1,
            accuracy: 0.000_001
        )
    }

    func testDaySourceFingerprintIgnoresTimestampAndOtherDays() {
        let day = makeDate(2026, 8, 25)
        var first = TaptionDataSnapshot.empty
        first.updatedAt = day
        first.actuals = [
            ActualRecord(
                planID: nil,
                title: "업무",
                categoryID: "work",
                startedAt: day.addingTimeInterval(9 * 3_600),
                endedAt: day.addingTimeInterval(10 * 3_600),
                source: .manual
            ),
        ]
        var changedElsewhere = first
        changedElsewhere.updatedAt = day.addingTimeInterval(60)
        changedElsewhere.actuals.append(
            ActualRecord(
                planID: nil,
                title: "다른 날 업무",
                categoryID: "work",
                startedAt: day.addingTimeInterval(2 * 86_400),
                endedAt: day.addingTimeInterval(2 * 86_400 + 3_600),
                source: .manual
            )
        )

        XCTAssertEqual(
            PlanDayDataSnapshot.sourceFingerprint(
                date: day,
                source: first,
                calendar: utcCalendar
            ),
            PlanDayDataSnapshot.sourceFingerprint(
                date: day,
                source: changedElsewhere,
                calendar: utcCalendar
            )
        )

        changedElsewhere.actuals[0].title = "변경된 업무"
        XCTAssertNotEqual(
            PlanDayDataSnapshot.sourceFingerprint(
                date: day,
                source: first,
                calendar: utcCalendar
            ),
            PlanDayDataSnapshot.sourceFingerprint(
                date: day,
                source: changedElsewhere,
                calendar: utcCalendar
            )
        )
    }

    @MainActor
    func testSelectedDateDirectAssignmentRefreshesSelectedDayWhileActive()
        async {
        let model = await makeActiveIntegrationModel()
        let selectedDate = makeDate(2026, 8, 13, 12)
        defer { TaptionPlanDiagnosticsLogger.shared.clear() }

        model.selectedDate = selectedDate

        let starts = await waitForSelectedDateRefresh(
            model: model,
            selectedDate: selectedDate
        )
        XCTAssertEqual(starts.count, 1)
        XCTAssertTrue(
            starts.contains {
                $0.contains(
                    "\"day_start\":\"\(selectedDayStart(selectedDate))\""
                )
            }
        )

        await model.sceneEnteredBackground()
    }

    @MainActor
    func testPhotoLocationRefreshDiscardsPreviewAndKeepsSensorReadings() async throws {
        let model = await makeActiveIntegrationModel()
        let complete = await model.waitForFullHistory()
        XCTAssertTrue(complete)
        let day = Calendar.current.startOfDay(for: Date.now.addingTimeInterval(-864000))
        let span = model.daySpan(containing: day)
        let point = GeoPoint(latitude: 0, longitude: 0, altitude: 0, horizontalAccuracy: 1, verticalAccuracy: 1)
        var photo = PhotoMoment(id: "fixture", capturedAt: day.addingTimeInterval(1200), pixelWidth: 2,
                                pixelHeight: 2, isFavorite: false, isHiddenFromTimeline: false, location: point)
        model.snapshot.photos = [photo]
        let first = await model.planDayDataSnapshot(for: day, forceReload: false)
        XCTAssertTrue(first.isComplete)
        let original = try XCTUnwrap(first.readings.first { $0.watchWorkoutKind == "사진 위치" })
        var real = SensorReading(timestamp: day.addingTimeInterval(60))
        real.gpsAvailable = true
        real.point = point
        let replacement = try XCTUnwrap(model.photoBackfillReadings(in: span, existingReadings: [real]).first)
        let merged = MapHomeRouteReadingsPolicy.merging(existing: [real, original], loaded: [replacement],
                                                         in: span, replacingPhotoLocations: true)
        XCTAssertEqual(merged.map(\.id), [real.id, replacement.id])
        XCTAssertEqual(MapHomeRouteReadingsPolicy.merging(existing: [original], loaded: [real], in: span).count, 2)
        let revision = model.rawDataRevision(for: day)
        photo.isFavorite = true
        model.snapshot.photos = [photo]
        XCTAssertEqual(model.rawDataRevision(for: day), revision)
        let stillCached = await model.cachedPlanDayDataSnapshot(for: day)
        XCTAssertNotNil(stillCached)
        photo.isHiddenFromTimeline = true
        model.snapshot.photos = [photo]
        XCTAssertGreaterThan(model.rawDataRevision(for: day), revision)
        let cleared = await model.cachedPlanDayDataSnapshot(for: day)
        XCTAssertNil(cleared)
        let refreshed = await model.planDayDataSnapshot(for: day, forceReload: false)
        XCTAssertFalse(refreshed.readings.contains { $0.watchWorkoutKind == "사진 위치" })
        photo.isHiddenFromTimeline = false
        model.snapshot.photos = [photo]
        let beforeMove = model.rawDataRevision(for: day)
        let next = model.rawDataRevision(for: span.end)
        photo.capturedAt = span.end
        model.snapshot.photos = [photo]
        XCTAssertGreaterThan(model.rawDataRevision(for: day), beforeMove)
        XCTAssertGreaterThan(model.rawDataRevision(for: span.end), next)
        XCTAssertFalse(model.hasPhotoLocations(in: span))
        XCTAssertTrue(model.photoBackfillReadings(in: span, existingReadings: []).isEmpty)
        XCTAssertEqual(model.photoBackfillReadings(in: model.daySpan(containing: span.end), existingReadings: []).count, 1)
    }

    @MainActor
    func testHistoryRoundTripRestoresRailAndPlayback() async throws {
        let calendar = Calendar.current
        let day = try XCTUnwrap(calendar.date(byAdding: .day, value: -3, to: calendar.startOfDay(for: .now)))
        let other = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: day))
        let start = try XCTUnwrap(calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day))
        let samples = (0...10).map { index in
            SensorReading(timestamp: start.addingTimeInterval(Double(index * 60)),
                          point: GeoPoint(latitude: 1 + Double(index) * 0.0008, longitude: 2,
                                          altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5))
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let archive = try SensorReadingArchive(fileURL: directory.appendingPathComponent("readings.jsonl"))
        try await archive.append(samples)
        var stored = TaptionDataSnapshot.empty
        stored.settings.locationEnabled = false
        stored.settings.healthEnabled = false
        stored.settings.weatherEnabled = false
        let walk = ActualRecord(planID: nil, title: "시험 산책", categoryID: "exercise", startedAt: start,
                                endedAt: start.addingTimeInterval(600), source: .appleWatch, createdAt: start)
        stored.actuals = [walk]
        let model = AppModel(repository: InMemoryPlanRepository(snapshot: stored),
                             sensorService: AppleSensorDataService(archive: archive), cloudSyncService: nil,
                             registersHealthBackgroundHandler: false)
        await model.sceneBecameActive()
        await waitForInitialForegroundWorkToSettle(model)
        let ready = await model.waitForFullHistory()
        XCTAssertTrue(ready)
        defer { model.selectedDateRefreshTask?.cancel() }
        var firstRail: [MapHomeTimeRailSegment]?
        for selected in [day, other, day] {
            model.selectedDate = selected
            let result = await model.selectedHistorySnapshot(for: selected)
            let data = try XCTUnwrap(result)
            XCTAssertTrue(data.isComplete)
            XCTAssertEqual(data.day, selected)
            let rail = MapHomeTimeRailSegmentEngine.segments(from: data.actuals, travel: data.travel, on: selected)
            let projection = MapHomeWBSPlaybackProjection.make(selectedDate: selected, places: data.places,
                travel: data.travel, readings: data.readings, calendar: calendar)
            if selected == other {
                XCTAssertTrue(data.readings.isEmpty)
                XCTAssertFalse(rail.contains { $0.sourceIDs.contains(walk.id) })
                XCTAssertTrue(projection.legs.isEmpty)
            } else {
                XCTAssertEqual(data.readings.map(\.id), samples.map(\.id))
                XCTAssertTrue(rail.contains { $0.sourceIDs.contains(walk.id) && $0.startMinute == 600 && $0.endMinute == 610 })
                XCTAssertNotNil(projection.frame(at: start.addingTimeInterval(150)))
                if let firstRail { XCTAssertEqual(rail, firstRail) } else { firstRail = rail }
            }
        }
        // 화면 무효화 신호가 없어도 실제 DB가 바뀌면 직전 하루를 재사용하지 않는다.
        let extra = SensorReading(timestamp: start.addingTimeInterval(660), point: samples.last?.point)
        try await archive.append([extra])
        let expected = (samples + [extra]).map(\.id)
        var durations: [Double] = []
        for attempt in 0...30 {
            let began = ProcessInfo.processInfo.systemUptime
            let refreshed = await model.planDayDataSnapshot(for: day, forceReload: false,
                                                            reuseVerifiedHistory: true, refreshRawReadings: true)
            let elapsed = (ProcessInfo.processInfo.systemUptime - began) * 1000
            XCTAssertTrue(refreshed.isComplete)
            XCTAssertEqual(refreshed.readings.map(\.id), expected)
            if attempt > 0 { durations.append(elapsed) }
        }
        print("HISTORY_VERIFIED_12_ROWS_30_READS_P95_MS=\(durations.sorted()[28])")
    }

    @MainActor
    func testReadAheadRefreshesHistoryWithAnOlderPreview() async throws {
        let model = await makeActiveIntegrationModel()
        let ready = await model.waitForFullHistory()
        XCTAssertTrue(ready)
        let day = Calendar.current.startOfDay(for: Date.now.addingTimeInterval(-172800))
        let initial = await model.planDayDataSnapshot(for: day, forceReload: false)
        XCTAssertTrue(initial.isComplete)
        let previous = await model.cachedPlanDayDataSnapshot(for: day)
        XCTAssertNotNil(previous)
        model.dayProjectionRevision &+= 1
        model.selectedDate = day
        let read = try XCTUnwrap(model.historyReadAhead)
        let result = await read.task.value
        XCTAssertEqual(result?.day, day)
        XCTAssertEqual(result?.sourceRevision, model.dayProjectionRevision)
        XCTAssertEqual(result?.isComplete, true)
    }

    private actor IndexedReadCounter: PlanDataRepository {
        private(set) var count = 0
        func load() async throws -> TaptionDataSnapshot { .empty }
        func save(_ snapshot: TaptionDataSnapshot) async throws {}
        func actuals(in span: TimeSpan, matching source: [ActualRecord]) async throws -> [ActualRecord]? {
            count += 1
            return nil
        }
    }

    @MainActor
    func testMinuteHistoryPreviewFillsWithCompleteRawDay() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("minute-preview-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let archive = try SensorReadingArchive(fileURL: folder.appendingPathComponent("readings.jsonl"))
        let day = Calendar.current.startOfDay(for: Date.now.addingTimeInterval(-10 * 86_400))
        let start = day.addingTimeInterval(3_600)
        let point = GeoPoint(latitude: 0.01, longitude: 0.02, altitude: 0,
                             horizontalAccuracy: 5, verticalAccuracy: 5)
        let rows = (0..<1_020).map { index in
            SensorReading(timestamp: start.addingTimeInterval(Double(index * 15)), point: point,
                          speedMetersPerSecond: 1, stepCount: index)
        }
        try await archive.append(rows)
        let repository = IndexedReadCounter()
        let model = AppModel(repository: repository,
                             sensorService: AppleSensorDataService(archive: archive),
                             cloudSyncService: nil, registersHealthBackgroundHandler: false)
        model.isBootstrapped = true
        model.isSceneActive = true
        model.selectedDate = day
        let preview = await model.selectedMinuteHistoryPreview(for: day)
        XCTAssertEqual(preview?.readings.count, 255)
        XCTAssertEqual(preview?.isComplete, false)
        let complete = await model.selectedHistorySnapshot(for: day)
        XCTAssertEqual(complete?.readings.count, rows.count)
        XCTAssertEqual(complete?.isComplete, true)
        let expired = await model.selectedMinuteHistoryPreview(for: day)
        XCTAssertNil(expired)

        let coldReads = await repository.count
        XCTAssertEqual(coldReads, 1)
        model.selectedDate = .now
        model.selectedDate = day
        let revisit = await model.selectedHistorySnapshot(for: day)
        XCTAssertEqual(revisit?.readings.count, rows.count)
        let warmReads = await repository.count
        XCTAssertEqual(warmReads, coldReads)
    }

    @MainActor
    func testMinuteHistoryPreviewIsDeferredUntilRequestedAndCancelledOnSwitch() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("lazy-minute-preview-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            do {
                if FileManager.default.fileExists(atPath: folder.path) {
                    try FileManager.default.removeItem(at: folder)
                }
            } catch {
                XCTFail("\(error)")
            }
        }
        let archive = try SensorReadingArchive(fileURL: folder.appendingPathComponent("readings.jsonl"))
        let day = Calendar.current.startOfDay(for: Date.now.addingTimeInterval(-11 * 86_400))
        let other = day.addingTimeInterval(-86_400)
        let start = day.addingTimeInterval(3_600)
        let point = GeoPoint(latitude: 0.01, longitude: 0.02, altitude: 0,
                             horizontalAccuracy: 5, verticalAccuracy: 5)
        let rows = (0..<600).map { index in
            SensorReading(timestamp: start.addingTimeInterval(Double(index * 15)), point: point,
                          speedMetersPerSecond: 1, stepCount: index)
        }
        try await archive.append(rows)
        let repository = IndexedReadCounter()
        let model = AppModel(repository: repository,
                             sensorService: AppleSensorDataService(archive: archive),
                             cloudSyncService: nil, registersHealthBackgroundHandler: false)
        model.isBootstrapped = true
        model.isSceneActive = true

        model.selectedDate = day
        let initialRead = try XCTUnwrap(model.historyReadAhead)
        XCTAssertTrue(initialRead.allowsMinutePreview)
        XCTAssertNil(initialRead.minutePreview)

        // 본 조회가 미리보기 요청 전에 끝나면 분 단위 미리보기 작업은 시작되지 않는다.
        let complete = await model.selectedHistorySnapshot(for: day)
        XCTAssertEqual(complete?.readings.count, rows.count)
        XCTAssertNil(initialRead.minutePreview)

        // 재방문에서는 미리보기 캐시가 이미 있어 분 단위 미리보기를 허용하지 않는다.
        model.selectedDate = other
        let otherPreviewTask = Task { @MainActor in
            await model.selectedMinuteHistoryPreview(for: other)
        }
        await Task.yield()
        let abandoned = model.historyReadAhead?.minutePreview
        model.selectedDate = day
        if let abandoned { XCTAssertTrue(abandoned.isCancelled) }
        let cancelledPreview = await otherPreviewTask.value
        XCTAssertNil(cancelledPreview)

        let revisitRead = try XCTUnwrap(model.historyReadAhead)
        XCTAssertFalse(revisitRead.allowsMinutePreview)
        let nilPreview = await model.selectedMinuteHistoryPreview(for: day)
        XCTAssertNil(nilPreview)
        let coldReads = await repository.count
        let verified = await model.selectedHistorySnapshot(for: day)
        XCTAssertEqual(verified?.readings.count, rows.count)
        let warmReads = await repository.count
        XCTAssertEqual(warmReads, coldReads)
    }

    @MainActor
    func testFinishedReadAheadIsConsumedOnceAndInvalidatedOnChange() async throws {
        let model = await makeActiveIntegrationModel()
        let ready = await model.waitForFullHistory()
        XCTAssertTrue(ready)
        let day = Calendar.current.startOfDay(for: Date.now.addingTimeInterval(-172800))
        model.selectedDate = day
        let first = try XCTUnwrap(model.historyReadAhead)
        _ = await first.task.value
        let hit = await model.selectedHistorySnapshot(for: day)
        XCTAssertEqual(hit?.day, day)
        let duplicate = await model.selectedHistorySnapshot(for: day)
        XCTAssertNil(duplicate)
        let other = day.addingTimeInterval(-86400)
        model.selectedDate = other
        let second = try XCTUnwrap(model.historyReadAhead)
        _ = await second.task.value
        model.dayProjectionRevision &+= 1
        let stale = await model.selectedHistorySnapshot(for: other)
        XCTAssertNil(stale)
        model.selectedDate = day
        let last = try XCTUnwrap(model.historyReadAhead)
        _ = await last.task.value
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(model.historyReadAhead)
    }

    @MainActor
    func testHistoryReadAheadOnlyFollowsActiveSelection() async throws {
        let model = await makeActiveIntegrationModel()
        let today = Calendar.current.startOfDay(for: .now)
        let first = today.addingTimeInterval(-86400)
        let second = first.addingTimeInterval(-86400)
        let ready = await model.waitForFullHistory()
        XCTAssertTrue(ready)
        model.selectedDate = first
        let abandoned = try XCTUnwrap(model.historyReadAhead)
        model.selectedDate = second
        XCTAssertTrue(abandoned.task.isCancelled)
        let current = try XCTUnwrap(model.historyReadAhead)
        XCTAssertEqual(current.day, Calendar.current.startOfDay(for: second))
        let result = await model.selectedHistorySnapshot(for: second)
        XCTAssertEqual(result?.day, current.day)
        XCTAssertNil(model.historyReadAhead)
        model.selectedDate = today
        XCTAssertNil(model.historyReadAhead)
        model.selectedDate = first
        let invalidated = try XCTUnwrap(model.historyReadAhead)
        model.invalidateRawDays([second])
        XCTAssertFalse(invalidated.task.isCancelled)
        model.invalidateRawDays([first])
        XCTAssertTrue(invalidated.task.isCancelled)
        XCTAssertNil(model.historyReadAhead)
        model.selectedDate = second
        let pending = try XCTUnwrap(model.historyReadAhead)
        await model.sceneEnteredBackground()
        XCTAssertTrue(pending.task.isCancelled)
        XCTAssertNil(model.historyReadAhead)
        model.selectedDate = first
        XCTAssertNil(model.historyReadAhead)
    }

    @MainActor
    func testSelectedDateRapidAssignmentsCoalesceToFinalSelectedDay()
        async {
        let model = await makeActiveIntegrationModel()
        let dates = [
            makeDate(2026, 8, 14, 12),
            makeDate(2026, 8, 15, 12),
            makeDate(2026, 8, 16, 12),
        ]
        defer { TaptionPlanDiagnosticsLogger.shared.clear() }

        for date in dates {
            model.selectedDate = date
        }

        let starts = await waitForSelectedDateRefresh(
            model: model,
            selectedDate: dates[2]
        )
        XCTAssertEqual(starts.count, 1)
        XCTAssertTrue(
            starts.contains {
                $0.contains(
                    "\"day_start\":\"\(selectedDayStart(dates[2]))\""
                )
            }
        )

        await model.sceneEnteredBackground()
    }

    @MainActor
    func testCommerceLockStopsAndResumesModelMutations() async {
        let model = AppModel(
            repository: InMemoryPlanRepository(),
            cloudSyncService: nil,
            registersHealthBackgroundHandler: false,
            startsCommerceLocked: true
        )

        XCTAssertTrue(model.isCommerceLocked)
        await model.suspendForCommerceLock()

        XCTAssertTrue(model.isCommerceLocked)

        await model.sceneBecameActive()
        XCTAssertFalse(model.isCommerceLocked)
    }

    @MainActor
    func testPartialUnconfirmedEditPreservesSourceOutsideSelectedSpan() async throws {
        let day = makeDate(2026, 8, 12)
        let source = ActualRecord(
            planID: nil,
            title: "미확인",
            categoryID: "unconfirmed",
            startedAt: day.addingTimeInterval(9 * hour),
            endedAt: day.addingTimeInterval(12 * hour),
            source: .manual,
            behavior: "unconfirmed-gap",
            manuallyCorrected: true
        )
        var stored = TaptionDataSnapshot.empty
        stored.actuals = [source]
        stored.settings.locationEnabled = false
        stored.settings.weatherEnabled = false
        stored.settings.healthEnabled = false
        let repository = InMemoryPlanRepository(snapshot: stored)
        let model = AppModel(
            repository: repository,
            cloudSyncService: nil,
            registersHealthBackgroundHandler: false
        )
        await model.bootstrap()

        let selected = TimeSpan(
            start: day.addingTimeInterval(9 * hour),
            end: day.addingTimeInterval(10 * hour)
        )
        let result = await model.saveActivitySectionEdit(
            ActivitySectionEditRequest(
                sourceIDs: [source.id],
                originalSpan: selected,
                originalOption: phaseOption("unconfirmed", title: "미확인"),
                mode: .replace(
                    editedSpan: selected,
                    option: phaseOption("work", title: "업무")
                )
            )
        )
        XCTAssertNotNil(result)
        let saved = try await repository.load()
        XCTAssertTrue(saved.actuals.contains {
            $0.categoryID == "work" && $0.startedAt == selected.start
                && $0.endedAt == selected.end
        })
        XCTAssertTrue(saved.actuals.contains {
            $0.categoryID == "unconfirmed" && $0.startedAt == selected.end
                && $0.endedAt == source.endedAt
        })
    }

    /// 굽은 길을 1m 간격으로 찍은 뒤 GPS 흔들림을 얹은 경로.
    func makeWalkPolyline(pointCount: Int) -> [CLLocationCoordinate2D] {
        (0..<pointCount).map { index in
            let progress = Double(index) / Double(max(1, pointCount - 1))
            let jitter = sin(Double(index) * 1.7) * 0.000004
            return CLLocationCoordinate2D(
                latitude: 37.5 + progress * 0.004 + jitter,
                longitude: 127.0
                    + sin(progress * .pi * 2) * 0.002
                    + cos(Double(index) * 2.3) * 0.000004
            )
        }
    }

    func restSpans(
        _ actuals: [ActualRecord],
        asOf: Date
    ) -> [TimeSpan] {
        RestSleepDisplayEngine.visibleActuals(actuals, asOf: asOf)
            .filter(RestSleepDisplayEngine.isRest)
            .map { $0.span(asOf: asOf) }
            .sorted { $0.start < $1.start }
    }

    func routineSpans(
        _ actuals: [ActualRecord],
        asOf: Date
    ) -> [TimeSpan] {
        RestSleepDisplayEngine.visibleActuals(actuals, asOf: asOf)
            .filter {
                ActualRecordCategoryResolver.categoryID(for: $0) == "routine"
            }
            .map { $0.span(asOf: asOf) }
            .sorted { $0.start < $1.start }
    }

    func testIntervalSubtractionKeepsOnlyUncoveredParts() {
        let base = makeDate(2026, 8, 5)
        func span(_ from: Double, _ to: Double) -> TimeSpan {
            TimeSpan(
                start: base.addingTimeInterval(from * hour),
                end: base.addingTimeInterval(to * hour)
            )
        }

        XCTAssertEqual(
            ActualIntervalMergeEngine.subtracting(
                [span(2, 3), span(5, 6)],
                from: span(1, 8)
            ),
            [span(1, 2), span(3, 5), span(6, 8)]
        )
        XCTAssertEqual(
            ActualIntervalMergeEngine.subtracting(
                [span(0, 9)],
                from: span(1, 8)
            ),
            []
        )
        XCTAssertEqual(
            ActualIntervalMergeEngine.subtracting(
                [span(9, 10)],
                from: span(1, 8)
            ),
            [span(1, 8)]
        )
        // 맞닿기만 한 구간은 아무것도 덜어 내지 않는다.
        XCTAssertEqual(
            ActualIntervalMergeEngine.subtracting(
                [span(0, 1), span(8, 9)],
                from: span(1, 8)
            ),
            [span(1, 8)]
        )
    }

    func testHierarchySupportsUnlimitedDescendantsAndRollup() throws {
        let base = makeDate(2026, 1, 1)
        let year = PlanRecord(
            title: "출시",
            span: TimeSpan(start: base, end: base.addingTimeInterval(365 * 24 * hour)),
            categoryID: "project"
        )
        let month = PlanRecord(
            title: "기획",
            span: TimeSpan(start: base, end: base.addingTimeInterval(30 * 24 * hour)),
            categoryID: "project",
            parentID: year.id
        )
        let week = PlanRecord(
            title: "초안",
            span: TimeSpan(start: base, end: base.addingTimeInterval(7 * 24 * hour)),
            categoryID: "study",
            parentID: month.id
        )
        let day = PlanRecord(
            title: "작성",
            span: TimeSpan(start: base, end: base.addingTimeInterval(2 * hour)),
            categoryID: "study",
            parentID: week.id
        )
        let actual = ActualRecord(
            planID: day.id,
            title: day.title,
            categoryID: day.categoryID,
            startedAt: base,
            endedAt: base.addingTimeInterval(hour),
            source: .manual
        )
        let plans = [year, month, week, day]

        XCTAssertEqual(try PlanHierarchy.descendants(of: year.id, in: plans).count, 3)
        let rollup = try TimelineAggregationEngine(
            calendar: utcCalendar
        ).rollup(
            goalID: year.id,
            plans: plans,
            actuals: [actual],
            asOf: base.addingTimeInterval(hour)
        )
        XCTAssertEqual(rollup.descendantCount, 3)
        XCTAssertEqual(rollup.actualDuration, hour)
        XCTAssertEqual(rollup.plannedDuration, month.span.duration)
    }

    func testMoveToNextFreeTimeFindsGap() throws {
        let base = makeDate(2026, 7, 30, 9, 0)
        let plan = PlanRecord(
            title: "집중",
            span: TimeSpan(start: base, end: base.addingTimeInterval(hour)),
            categoryID: "project"
        )
        let occupied = [
            TimeSpan(start: base, end: base.addingTimeInterval(2 * hour)),
            TimeSpan(
                start: base.addingTimeInterval(3 * hour),
                end: base.addingTimeInterval(4 * hour)
            )
        ]
        let moved = try QuickActionEngine.moveToNextFreeTime(
            plan: plan,
            occupied: occupied,
            after: base
        )
        XCTAssertEqual(moved.span.start, base.addingTimeInterval(2 * hour))
    }

    func testChangingDailyDataRebuildsMonthAndYear() throws {
        let start = makeDate(2026, 2, 3, 9)
        let asOf = makeDate(2026, 2, 4)
        let id = UUID()
        var snapshot = TaptionDataSnapshot.empty
        snapshot.actuals = [
            ActualRecord(
                id: id,
                planID: nil,
                title: "업무",
                categoryID: "work",
                startedAt: start,
                endedAt: start.addingTimeInterval(hour),
                source: .manual
            )
        ]
        let original = try ReviewReportArchiveEngine.refreshed(
            snapshot: snapshot,
            asOf: asOf,
            calendar: utcCalendar
        )
        snapshot.yearlyReports = original
        snapshot.actuals[0].endedAt = start.addingTimeInterval(3 * hour)

        let updated = try ReviewReportArchiveEngine.refreshed(
            snapshot: snapshot,
            asOf: asOf,
            calendar: utcCalendar
        )
        let day = updated[0].days.first { $0.span.contains(start) }
        let month = updated[0].months[0].report.categories.first {
            $0.categoryID == "work"
        }
        let year = updated[0].report.categories.first {
            $0.categoryID == "work"
        }

        XCTAssertNotEqual(
            day?.sourceFingerprint,
            original[0].days.first { $0.span.contains(start) }?.sourceFingerprint
        )
        XCTAssertEqual(day?.groups.first { $0.id == "work" }?.duration, 3 * hour)
        XCTAssertEqual(month?.actual, 3 * hour)
        XCTAssertEqual(year?.actual, 3 * hour)
        XCTAssertEqual(day?.dayPhases?.reduce(0) { $0 + $1.actual }, 24 * hour)
        XCTAssertEqual(
            updated[0].months[0].dayPhases?.reduce(0) { $0 + $1.actual },
            24 * hour
        )
        XCTAssertEqual(
            updated[0].dayPhases?.reduce(0) { $0 + $1.actual },
            24 * hour
        )
    }

    // SUB1029A01: 역 좌표를 스치는 도로 주행은 고도 변화가 없으면 지하철이 아니다.
    func seoulDrive(pressure: (Int) -> Double?) -> [SensorReading] {
        let day = makeDate(2026, 8, 1, 9, 0)
        return stride(from: 0, through: 56, by: 2).map { minute in
            SensorReading(
                timestamp: day.addingTimeInterval(Double(minute) * 60),
                point: GeoPoint(latitude: 37.50 + Double(minute) / 600, longitude: 127, altitude: 0,
                                horizontalAccuracy: 10, verticalAccuracy: 10),
                speedMetersPerSecond: 15, motion: .automotive, motionConfidence: .high,
                pressureKilopascals: pressure(minute)
            )
        }
    }

    func testDepartureSpanKeepsUndergroundGapWithoutStillnessAtOrigin() {
        let day = makeDate(2026, 8, 1, 8, 0)
        let gap = TimeSpan(start: day, end: day.addingTimeInterval(80 * 60))
        // 지하에서 GPS만 끊긴 이동: 출발지에 머문 근거가 없으므로 처음부터 이동이다.
        let readings = [SensorReading(timestamp: day.addingTimeInterval(75 * 60), motion: .walking,
                                      motionConfidence: .high)]

        XCTAssertEqual(MovementRouteBuilder.departureSpan(gap, readings: readings, origin: nil), gap)
    }

    @MainActor
    func testAppleTransportEnrichmentDoesNotPromoteTwoRoadEndpoints() async {
        let base = makeDate(2026, 8, 18, 20, 22)
        let readings = [
            SensorReading(
                timestamp: base,
                point: GeoPoint(
                    latitude: 37.5667,
                    longitude: 126.8273,
                    altitude: 20,
                    horizontalAccuracy: 12,
                    verticalAccuracy: 8
                ),
                speedMetersPerSecond: 12,
                motion: .automotive,
                motionConfidence: .high
            ),
            SensorReading(
                timestamp: base.addingTimeInterval(25 * 60),
                point: GeoPoint(
                    latitude: 37.5248,
                    longitude: 126.6744,
                    altitude: 20,
                    horizontalAccuracy: 12,
                    verticalAccuracy: 8
                ),
                speedMetersPerSecond: 12,
                motion: .automotive,
                motionConfidence: .high
            ),
        ]

        let service = AppleTransportContextService()
        let enriched = await service.enriching(readings)

        XCTAssertFalse(enriched.contains(where: \.matchesRailRoute))
    }

    func testResolvingOverlapsKeepsOneSegmentPerMoment() {
        let base = makeDate(2026, 8, 4, 9, 24)
        let long = TravelSegment(
            mode: .car,
            span: TimeSpan(start: base, end: base.addingTimeInterval(40 * 60)),
            distanceMeters: 8_000,
            confidence: .high,
            evidence: ["GPS"]
        )
        let overlapping = TravelSegment(
            mode: .cycling,
            span: TimeSpan(
                start: base.addingTimeInterval(10 * 60),
                end: base.addingTimeInterval(20 * 60)
            ),
            distanceMeters: 900,
            confidence: .low,
            evidence: ["iPhone Core Motion 기록"]
        )

        let resolved = AppleDeviceGroundTruthEngine.resolvingOverlaps(
            [long, overlapping]
        )

        XCTAssertEqual(resolved.count, 1)
        XCTAssertEqual(resolved.first?.mode, .car)
        for pair in zip(resolved, resolved.dropFirst()) {
            XCTAssertNil(pair.0.span.intersection(with: pair.1.span))
        }
    }

    func testResolvingOverlapsTrimsTrailingRemainder() {
        let base = makeDate(2026, 8, 4, 9, 24)
        let first = TravelSegment(
            mode: .car,
            span: TimeSpan(start: base, end: base.addingTimeInterval(20 * 60)),
            distanceMeters: 6_000,
            confidence: .high,
            evidence: ["GPS"]
        )
        let second = TravelSegment(
            mode: .walking,
            span: TimeSpan(
                start: base.addingTimeInterval(18 * 60),
                end: base.addingTimeInterval(30 * 60)
            ),
            distanceMeters: 600,
            confidence: .medium,
            evidence: ["iPhone Core Motion 기록"]
        )

        let resolved = AppleDeviceGroundTruthEngine.resolvingOverlaps(
            [first, second]
        )

        XCTAssertEqual(resolved.count, 2)
        XCTAssertEqual(resolved[1].mode, .walking)
        XCTAssertEqual(resolved[1].span.start, first.span.end)
        XCTAssertNil(
            resolved[0].span.intersection(with: resolved[1].span)
        )
    }

    func testResolvingOverlapsRechecksAfterTrimmingChangesOrder() {
        let base = makeDate(2026, 8, 4, 10, 0)
        let first = TravelSegment(
            mode: .car,
            span: TimeSpan(
                start: base,
                end: base.addingTimeInterval(200)
            ),
            distanceMeters: 1_000,
            confidence: .high,
            evidence: ["GPS"]
        )
        let trimmed = TravelSegment(
            mode: .walking,
            span: TimeSpan(
                start: base.addingTimeInterval(20),
                end: base.addingTimeInterval(300)
            ),
            distanceMeters: 1_800,
            confidence: .low,
            evidence: ["Core Motion"]
        )
        let later = TravelSegment(
            mode: .cycling,
            span: TimeSpan(
                start: base.addingTimeInterval(100),
                end: base.addingTimeInterval(400)
            ),
            distanceMeters: 2_500,
            confidence: .high,
            evidence: ["GPS"]
        )

        let resolved = AppleDeviceGroundTruthEngine.resolvingOverlaps(
            [first, trimmed, later]
        )

        XCTAssertEqual(resolved.map(\.id), [first.id, later.id])
        XCTAssertEqual(
            resolved[0].span,
            TimeSpan(start: base, end: base.addingTimeInterval(100))
        )
        XCTAssertEqual(resolved[1].span, later.span)
        for pair in zip(resolved, resolved.dropFirst()) {
            XCTAssertNil(pair.0.span.intersection(with: pair.1.span))
        }
    }

    func testIPhoneOnlyNightIsMarkedProvisional() {
        let base = makeDate(2026, 9, 1, 23)
        let sessions = SleepAnalysisEngine().sessions(from: [
            SleepSegment(
                stage: .asleepUnspecified,
                span: TimeSpan(start: base, end: base.addingTimeInterval(7 * hour)),
                sourceName: "iPhone",
                sourceBundleIdentifier: "com.apple.Health"
            )
        ])

        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].sourceTier, .iPhone)
        XCTAssertTrue(sessions[0].isProvisional)
        XCTAssertFalse(sessions[0].isWatchAuthoritative)
    }

    func testTimeSpanValueIndexPreservesInputOrderAndStrictBoundaries() {
        let base = makeDate(2026, 8, 1, 9, 0)
        let first = TravelSegment(
            mode: .walking,
            span: TimeSpan(
                start: base.addingTimeInterval(10),
                end: base.addingTimeInterval(20)
            ),
            distanceMeters: 10,
            confidence: .high,
            evidence: ["first"]
        )
        let second = TravelSegment(
            mode: .walking,
            span: TimeSpan(
                start: base,
                end: base.addingTimeInterval(15)
            ),
            distanceMeters: 15,
            confidence: .high,
            evidence: ["second"]
        )
        let ending = TravelSegment(
            mode: .walking,
            span: TimeSpan(
                start: base,
                end: base.addingTimeInterval(12)
            ),
            distanceMeters: 12,
            confidence: .high,
            evidence: ["ending"]
        )
        let touching = TravelSegment(
            mode: .walking,
            span: TimeSpan(
                start: base.addingTimeInterval(20),
                end: base.addingTimeInterval(30)
            ),
            distanceMeters: 10,
            confidence: .high,
            evidence: ["touching"]
        )
        let index = TimeSpanValueIndex(
            [first, second, ending, touching]
        ) { $0.span }
        var inspectionCount: Int? = 0

        let values = index.values(
            overlapping: TimeSpan(
                start: base.addingTimeInterval(12),
                end: base.addingTimeInterval(20)
            ),
            inspectionCount: &inspectionCount
        )

        XCTAssertEqual(values, [first, second])
        XCTAssertFalse(values.contains(ending))
        XCTAssertFalse(values.contains(touching))
    }

    /// PRO1123A01: Pro 원타임 판매를 켰지만 앱은 잠그지 않는다(A안: 무료로 계속 쓰고 Pro는 서버 AI만 넓힘).
    func testCommercePolicySellsProOnceWithoutAdsOrAppGate() {
        XCTAssertFalse(TaptionCommercePolicy.isAdSupportedFreeMode)
        XCTAssertTrue(TaptionCommercePolicy.supportsPaidPurchase)
        XCTAssertFalse(TaptionCommercePolicy.gatesAppAccess)
        XCTAssertEqual(TaptionProServerSync.path, "/ai/plan/app-store")
        let pro = Data(#"{"plan":"pro","remaining":0}"#.utf8)
        XCTAssertEqual(TaptionProServerSync.proQuota(status: 200, data: pro)?.plan, "pro")
        XCTAssertNil(TaptionProServerSync.proQuota(status: 409, data: pro))
        XCTAssertNil(TaptionProServerSync.proQuota(status: 422, data: pro))
        XCTAssertNil(TaptionProServerSync.proQuota(status: 200, data: Data(#"{"plan":"free","remaining":5}"#.utf8)))
        XCTAssertNil(TaptionProServerSync.proQuota(status: 200, data: Data()))
        let body = try? JSONSerialization.jsonObject(with: TaptionProServerSync.body(jws: "a.b.c") ?? Data()) as? [String: String]
        XCTAssertEqual(body, ["signedTransaction": "a.b.c"])
        XCTAssertEqual(
            TaptionCommercePolicy.proProductID,
            "com.taption.plan.pro"
        )
        XCTAssertEqual(
            TaptionCommercePolicy.trialDuration,
            14 * 24 * 60 * 60
        )
    }

#if DEBUG
    @MainActor
    func testDeveloperTrialResetStartsFreshFourteenDays() throws {
        let suiteName = "TaptionPlanTests.proTrialReset.\(UUID().uuidString)"
        let localStore = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        localStore.removePersistentDomain(forName: suiteName)
        defer { localStore.removePersistentDomain(forName: suiteName) }

        let persistence = TaptionProTrialPersistence(
            cloudStore: nil,
            localStore: localStore,
            keychainService: nil
        )
        let expiredStart = makeDate(2026, 8, 1, 12)
        _ = persistence.startTrial(at: expiredStart)

        let resetAt = makeDate(2026, 9, 7, 12)
        let reset = try persistence.resetTrial(at: resetAt)

        XCTAssertEqual(reset.startedAt, resetAt)
        XCTAssertEqual(
            TaptionProTrialPolicy.state(record: reset, now: resetAt),
            .trial(
                expiresAt: resetAt.addingTimeInterval(14 * 86_400),
                remainingDays: 14
            )
        )
    }
#endif

    func testProTrialMergeKeepsEarliestStartAndLatestObservedDate() {
        let start = makeDate(2026, 8, 23, 12)
        let merged = TaptionProTrialPolicy.merged([
            TaptionProTrialRecord(
                startedAt: start.addingTimeInterval(86_400),
                lastObservedAt: start.addingTimeInterval(2 * 86_400)
            ),
            TaptionProTrialRecord(
                startedAt: start,
                lastObservedAt: start.addingTimeInterval(4 * 86_400)
            ),
        ])

        XCTAssertEqual(merged?.startedAt, start)
        XCTAssertEqual(
            merged?.lastObservedAt,
            start.addingTimeInterval(4 * 86_400)
        )
    }

    func testProTrialLastObservedDateBlocksClockRollback() {
        let start = makeDate(2026, 8, 23, 12)
        let record = TaptionProTrialRecord(
            startedAt: start,
            lastObservedAt: start.addingTimeInterval(15 * 86_400)
        )

        XCTAssertEqual(
            TaptionProTrialPolicy.state(
                record: record,
                now: start.addingTimeInterval(86_400)
            ),
            .expired(
                expiresAt: start.addingTimeInterval(14 * 86_400)
            )
        )
    }

    func testProEntitlementRejectsOtherOrRevokedProducts() {
        XCTAssertTrue(
            TaptionCommercePolicy.grantsProAccess(
                productID: TaptionCommercePolicy.proProductID,
                revocationDate: nil
            )
        )
        XCTAssertFalse(
            TaptionCommercePolicy.grantsProAccess(
                productID: "com.taption.plan.other",
                revocationDate: nil
            )
        )
        XCTAssertFalse(
            TaptionCommercePolicy.grantsProAccess(
                productID: TaptionCommercePolicy.proProductID,
                revocationDate: .now
            )
        )
    }

    func testProEntitlementRequiresNonConsumableProductType() {
        XCTAssertTrue(
            TaptionCommercePolicy.grantsProAccess(
                productID: TaptionCommercePolicy.proProductID,
                productType: .nonConsumable,
                revocationDate: nil
            )
        )
        for unsupportedType in [
            Product.ProductType.consumable,
            .autoRenewable,
            .nonRenewable,
        ] {
            XCTAssertFalse(
                TaptionCommercePolicy.grantsProAccess(
                    productID: TaptionCommercePolicy.proProductID,
                    productType: unsupportedType,
                    revocationDate: nil
                )
            )
        }
    }

    func testActualIntervalMergeDoesNotDoubleCountOverlaps() {
        let start = makeDate(2026, 8, 3, 9)
        let spans = [
            TimeSpan(start: start, end: start.addingTimeInterval(60 * 60)),
            TimeSpan(
                start: start.addingTimeInterval(30 * 60),
                end: start.addingTimeInterval(90 * 60)
            ),
            TimeSpan(
                start: start.addingTimeInterval(3 * 60 * 60),
                end: start.addingTimeInterval(4 * 60 * 60)
            ),
        ]

        XCTAssertEqual(
            ActualIntervalMergeEngine.duration(of: spans),
            2.5 * hour,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ActualIntervalMergeEngine.union(spans).count,
            2
        )
    }

    func testPeriodNavigationAllowsEmptyAdjacentPeriodForEveryScale() throws {
        let date = makeDate(2026, 7, 31, 12)
        let engine = TimelinePeriodNavigationEngine(calendar: utcCalendar)

        // 기록이 없는 날짜도 고를 수 있어야 한다. 빈 구간이라는 사실
        // 자체를 확인하려면 일단 넘어갈 수 있어야 하기 때문이다.
        for level in TimelineLevel.allCases {
            for direction in [-1, 1] {
                XCTAssertTrue(
                    engine.canNavigate(
                        from: date,
                        level: level,
                        direction: direction,
                        snapshot: .empty
                    ),
                    "\(level.rawValue) should stay enabled without data"
                )
            }
        }
    }

    func testPeriodNavigationStillRejectsZeroDirection() {
        let date = makeDate(2026, 7, 31, 12)
        let engine = TimelinePeriodNavigationEngine(calendar: utcCalendar)

        for level in TimelineLevel.allCases {
            XCTAssertFalse(
                engine.canNavigate(
                    from: date,
                    level: level,
                    direction: 0,
                    snapshot: .empty
                )
            )
        }
    }

    func testScreenTimeUsageReplacesOnlyTheFetchedHours() {
        let start = makeDate(2026, 8, 3, 9)
        let span = TimeSpan(start: start, end: start.addingTimeInterval(hour))
        let fresh = ScreenTimeUsageRecordEngine.records(
            from: [
                ScreenTimeUsageSample(
                    key: "bundle:com.example.maps",
                    title: "어플 · 지도",
                    span: span,
                    duration: 20 * 60,
                    pickups: 1,
                    notifications: 2
                )
            ],
            suppressedIDs: []
        )
        let stale = ActualRecord(
            planID: nil,
            title: "어플 · 이전",
            categoryID: "appUsage",
            startedAt: start,
            endedAt: start.addingTimeInterval(5 * 60),
            source: .appUsage
        )
        let outside = ActualRecord(
            planID: nil,
            title: "어플 · 유지",
            categoryID: "appUsage",
            startedAt: start.addingTimeInterval(2 * hour),
            endedAt: start.addingTimeInterval(2 * hour + 5 * 60),
            source: .appUsage
        )

        let result = ScreenTimeUsageRecordEngine.replacing(
            existing: [stale, outside],
            with: fresh,
            inside: span
        )

        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.map(\.title), ["어플 · 지도", "어플 · 유지"])
        XCTAssertEqual(result[0].source, .appUsage)
        XCTAssertEqual(result[0].span().duration, 20 * 60)
        XCTAssertEqual(result[0].evidence, [
            "Screen Time 시간대 합계",
            "사용 20분",
            "앱 열기 1회",
            "알림 2회",
        ])
    }

    func testScreenTimeUsageDurationTextMatchesSettingsRow() {
        XCTAssertNil(ScreenTimeUsageRecordEngine.durationText(30))
        XCTAssertEqual(ScreenTimeUsageRecordEngine.durationText(14 * 60), "14분")
        XCTAssertEqual(
            ScreenTimeUsageRecordEngine.durationText(2 * hour),
            "2시간"
        )
        XCTAssertEqual(
            ScreenTimeUsageRecordEngine.durationText(2 * hour + 14 * 60),
            "2시간 14분"
        )
    }

    func testDiagnosticErrorFieldsRetainDomainCodeAndDescription() {
        let error = NSError(
            domain: "TaptionPlanTests",
            code: 47,
            userInfo: [NSLocalizedDescriptionKey: "diagnostic detail"]
        )
        let fields = TaptionDiagnosticError.fields(for: error)

        XCTAssertEqual(fields["error_domain"], "TaptionPlanTests")
        XCTAssertEqual(fields["error_code"], "47")
        XCTAssertEqual(fields["error_description"], "diagnostic detail")
    }

    func testBundleIdentifierDisplayNameDropsReverseDNSPrefix() {
        let name = AppBundleDisplayName.displayName(forBundleIdentifier:)
        XCTAssertEqual(name("com.burbn.instagram"), "Instagram")
        XCTAssertEqual(name("com.google.ios.youtube"), "Youtube")
        XCTAssertEqual(name("net.whatsapp.WhatsApp"), "WhatsApp")
        // "com."만 떼면 "burbn.instagram"이 남는다. 마지막 조각만 써야 한다.
        XCTAssertNotEqual(name("com.burbn.instagram"), "burbn.instagram")
    }

    func testBundleIdentifierDisplayNameStripsPlatformNoise() {
        let name = AppBundleDisplayName.displayName(forBundleIdentifier:)
        XCTAssertEqual(name("com.apple.mobilesafari"), "Safari")
        XCTAssertEqual(name("com.apple.mobilemail"), "Mail")
        XCTAssertEqual(name("com.apple.MobileSMS"), "SMS")
        XCTAssertEqual(name("com.atebits.Tweetie2"), "Tweetie")
        XCTAssertEqual(name("com.example.player.ios"), "Player")
    }

    func testBundleIdentifierDisplayNameUsesCuratedKoreanNames() {
        let name = AppBundleDisplayName.displayName(forBundleIdentifier:)
        XCTAssertEqual(name("com.kakao.talk"), "카카오톡")
        XCTAssertEqual(name("viva.republica.toss"), "토스")
        XCTAssertEqual(name("COM.KAKAO.TALK"), "카카오톡")
    }

    func testBundleIdentifierDisplayNameRejectsEmptyInput() {
        let name = AppBundleDisplayName.displayName(forBundleIdentifier:)
        XCTAssertNil(name(""))
        XCTAssertNil(name("   "))
        XCTAssertNil(name("123"))
    }

    func testScreenTimeUsageNamesBundleFallbackAsEstimate() {
        let start = makeDate(2026, 8, 3, 14)
        let span = TimeSpan(start: start, end: start.addingTimeInterval(hour))
        let records = ScreenTimeUsageRecordEngine.records(
            from: [
                ScreenTimeUsageSample(
                    key: "bundle:com.burbn.instagram",
                    title: "Instagram",
                    span: span,
                    duration: 12 * 60,
                    pickups: 0,
                    notifications: 0,
                    nameSource: .bundleIdentifier
                ),
            ],
            suppressedIDs: []
        )

        XCTAssertEqual(records.first?.title, "Instagram")
        XCTAssertEqual(
            records.first?.evidence,
            [
                "Screen Time 시간대 합계",
                "사용 12분",
                "앱 이름 대신 번들 ID에서 유추한 이름입니다",
            ]
        )
    }

    // MARK: - 기록 계층·차트

    func makeActual(
        _ title: String,
        _ categoryID: String,
        start: Date,
        minutes: Double,
        source: ActualSource = .motion,
        behavior: String? = nil
    ) -> ActualRecord {
        ActualRecord(
            planID: nil,
            title: title,
            categoryID: categoryID,
            startedAt: start,
            endedAt: start.addingTimeInterval(minutes * 60),
            source: source,
            behavior: behavior
        )
    }

    func testDurationTextMatchesTheScreenTimeWording() {
        XCTAssertEqual(DurationText.korean(0), "0분")
        XCTAssertEqual(DurationText.korean(38 * 60), "38분")
        XCTAssertEqual(DurationText.korean(2 * hour), "2시간")
        XCTAssertEqual(DurationText.korean(2 * hour + 14 * 60), "2시간 14분")
        XCTAssertEqual(DurationText.signedKorean(-90 * 60), "－1시간 30분")
    }

    /// 같은 앱 사용 기록이 시간표 상세에서는 "1분 미만", 기록 목록에서는
    /// "0분"으로 읽히던 자리. 두 화면이 같은 문구를 쓴다.
    func testSubMinuteAppUsageReadsTheSameOnBothSurfaces() {
        // 시간표 상세는 durationText 가 nil 이면 "1분 미만"을 적는다.
        XCTAssertNil(ScreenTimeUsageRecordEngine.durationText(45))
        XCTAssertEqual(DurationText.koreanAtLeastAMinute(45), "1분 미만")
        XCTAssertEqual(DurationText.koreanAtLeastAMinute(59), "1분 미만")
        // 아무 일도 없던 0초까지 부풀리지는 않는다.
        XCTAssertEqual(DurationText.koreanAtLeastAMinute(0), "0분")
        XCTAssertEqual(DurationText.koreanAtLeastAMinute(60), "1분")
        XCTAssertEqual(DurationText.koreanAtLeastAMinute(2 * hour), "2시간")
        XCTAssertEqual(
            DurationText.koreanAtLeastAMinute(2 * hour + 14 * 60),
            "2시간 14분"
        )
    }

    // MARK: - Stationary context

    var officeKey: String { "frequent-office" }

    func officePoint(_ metersNorth: Double) -> GeoPoint {
        GeoPoint(
            latitude: 37.5 + metersNorth / 111_320,
            longitude: 127,
            altitude: 40,
            horizontalAccuracy: 12,
            verticalAccuracy: 8
        )
    }

    func officeStay(
        start: Date,
        end: Date,
        floor: Int
    ) -> PlaceStay {
        PlaceStay(
            placeKey: officeKey,
            displayName: "회사",
            floor: floor,
            span: TimeSpan(start: start, end: end),
            confidence: .high,
            point: officePoint(0),
            isConfirmed: true,
            floorEvidence: FloorEvidence(
                measuredAt: start,
                relativeAltitudeMeters: Double(floor) * 3
            )
        )
    }

    func officeReadings(
        from start: Date,
        count: Int,
        metersFromAnchor: (Int) -> Double
    ) -> [SensorReading] {
        (0..<count).map { step in
            SensorReading(
                timestamp: start.addingTimeInterval(Double(step) * 600),
                point: officePoint(metersFromAnchor(step)),
                motion: .stationary,
                motionConfidence: .high,
                relativeAltitudeMeters: 0
            )
        }
    }

    func floorChanging(
        _ readings: [SensorReading],
        after index: Int
    ) -> [SensorReading] {
        readings.enumerated().map { offset, reading in
            var value = reading
            value.systemFloor = offset < index ? 20 : 2
            return value
        }
    }

    /// 사용자가 설정에서 맞춘 반경 120m·최소 체류 10분을 그대로 쓴다.
    func officeRecords(
        stays: [PlaceStay],
        readings: [SensorReading],
        inside: TimeSpan? = nil,
        stationarySpans: [TimeSpan] = []
    ) -> [ActualRecord] {
        let span = inside ?? TimeSpan(
            start: makeDate(2026, 8, 4, 0, 0),
            end: makeDate(2026, 8, 5, 0, 0)
        )
        return StationaryContextActualEngine.records(
            stays: stays,
            placeKinds: [officeKey: .company],
            placeAnchors: [
                officeKey: FrequentPlaceAnchor(
                    point: officePoint(0),
                    radiusMeters: 120
                )
            ],
            stationarySpans: stationarySpans,
            readings: readings,
            inside: span,
            calendar: utcCalendar,
            now: span.end
        )
    }

    func makeContextStay(
        start: Date,
        end: Date,
        placeKey: String = "frequent-context"
    ) -> PlaceStay {
        PlaceStay(
            placeKey: placeKey,
            displayName: "장소",
            span: TimeSpan(start: start, end: end),
            confidence: .medium
        )
    }

    func makeContextEvent(
        title: String,
        start: Date,
        end: Date,
        attendeeCount: Int? = nil
    ) -> CalendarRecord {
        CalendarRecord(
            id: title,
            calendarID: "calendar",
            title: title,
            span: TimeSpan(start: start, end: end),
            isAllDay: false,
            calendarTitle: "업무",
            attendeeCount: attendeeCount,
            isCancelled: false
        )
    }

    func makeContextActual(
        source: ActualSource,
        start: Date,
        end: Date
    ) -> ActualRecord {
        ActualRecord(
            planID: nil,
            title: "자동 기록",
            categoryID: "activity",
            startedAt: start,
            endedAt: end,
            source: source,
            confidence: .medium,
            createdAt: start
        )
    }

    func makeContextReading(
        at timestamp: Date,
        flat: Bool
    ) -> SensorReading {
        SensorReading(
            timestamp: timestamp,
            motion: .stationary,
            motionConfidence: .high,
            deviceMotion: DeviceMotionSnapshot(
                gravity: SensorVector3(
                    x: 0,
                    y: flat ? 0 : -0.99,
                    z: flat ? -0.99 : 0.02
                ),
                userAcceleration: SensorVector3(x: 0, y: 0, z: 0),
                rotationRate: SensorVector3(x: 0, y: 0, z: 0),
                attitudeRadians: SensorVector3(x: 0, y: 0, z: 0)
            ),
            deviceMotionSummary: DeviceMotionSummary(
                sampleCount: 100,
                meanUserAccelerationG: 0.001,
                userAccelerationStandardDeviationG: 0.001,
                peakUserAccelerationG: 0.004,
                meanRotationRateRadiansPerSecond: 0.001,
                rotationRateStandardDeviationRadiansPerSecond: 0.001,
                peakRotationRateRadiansPerSecond: 0.003
            )
        )
    }

    func makeWatchRawSamples(
        start: Date,
        values: [Double]
    ) -> [TaptionWatchAccelerationSample] {
        values.enumerated().map { index, value in
            TaptionWatchAccelerationSample(
                capturedAt: start.addingTimeInterval(Double(index) * 10),
                acceleration: TaptionWatchSensorVector3(
                    x: value,
                    y: 0,
                    z: 0
                ),
                sequence: index + 1,
                isAmbient: true
            )
        }
    }

    func makeWatchSummary(
        start: Date,
        duration: TimeInterval,
        sessionID: UUID,
        behavior: WatchBehaviorKind
    ) -> TaptionWatchSensorSummary {
        var summary = TaptionWatchSensorSummary(
            sessionID: sessionID,
            sequence: 1,
            workoutKind: .walking,
            linkedPlanID: nil,
            linkedPlanTitle: nil,
            linkedCategoryID: nil,
            startedAt: start,
            endedAt: start.addingTimeInterval(duration),
            isFinal: false,
            accelerometerSampleCount: 64,
            accelerometerAverageG: nil,
            peakAccelerationG: 1.1,
            gyroscopeSampleCount: 0,
            gyroscopeAverageRadiansPerSecond: nil,
            peakRotationRateRadiansPerSecond: nil,
            gravity: nil,
            userAccelerationG: nil,
            rotationRateRadiansPerSecond: nil,
            attitudeRadians: nil,
            relativeAltitudeMeters: nil,
            pressureKilopascals: nil,
            stepCount: 0,
            distanceMeters: 0,
            floorsAscended: nil,
            floorsDescended: nil,
            latestHeartRate: nil,
            averageHeartRate: nil,
            maximumHeartRate: nil,
            activeEnergyKilocalories: nil
        )
        summary.behavior = behavior
        summary.behaviorConfidenceScore = 0.8
        summary.behaviorEvidence = ["기존 Watch 판정"]
        summary.behaviorModelVersion = WatchBehaviorClassifier.rulesVersion
        summary.isAmbient = true
        return summary
    }

    func makeWatchRawSamples(
        start: Date,
        sessionID: UUID,
        count: Int
    ) -> [TaptionWatchAccelerationSample] {
        (0..<count).map { index in
            let sign = index.isMultiple(of: 2) ? 1.0 : -1.0
            return TaptionWatchAccelerationSample(
                capturedAt: start.addingTimeInterval(Double(index) * 0.25),
                acceleration: TaptionWatchSensorVector3(
                    x: 0,
                    y: 0,
                    z: 1 + sign * 0.08
                ),
                sessionID: sessionID,
                sequence: index + 1,
                isAmbient: true
            )
        }
    }

    /// The placeholder factory always produced exactly this plan.
    func makeMemoShellPlan(
        categoryID: String = "activity",
        categoryName: String = "활동",
        start: Date
    ) -> PlanRecord {
        PlanRecord(
            title: "메모 - \(categoryName)",
            span: TimeSpan(start: start, end: start.addingTimeInterval(60)),
            categoryID: categoryID,
            isImportant: false
        )
    }

    func makeSnapshot(
        plans: [PlanRecord] = [],
        actuals: [ActualRecord] = [],
        recordLinks: [RecordLink] = [],
        memos: [ActionMemo] = []
    ) -> TaptionDataSnapshot {
        var snapshot = TaptionDataSnapshot.empty
        snapshot.plans = plans
        snapshot.actuals = actuals
        snapshot.recordLinks = recordLinks
        snapshot.memos = memos
        return snapshot
    }

    @MainActor
    func makeActiveIntegrationModel(
        selectedDate: Date = .now
    ) async -> AppModel {
        TaptionPlanDiagnosticsLogger.shared.clear()
        var stored = TaptionDataSnapshot.empty
        stored.settings.locationEnabled = false
        stored.settings.healthEnabled = false
        stored.settings.weatherEnabled = false
        // 센서 보관소를 지정하지 않으면 AppModel이 앱의 실제 센서 저장소를 연다. 실기기에서는 그 안의 실제 기록을 분석하느라
        // 5초 안에 통합 새로고침이 끝나지 않았다. 시험은 늘 비어 있는 임시 보관소를 쓴다(대표 지시, ARC1030A04).
        let sensorDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("integration-model-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: sensorDirectory) }
        let sensorService = (try? SensorReadingArchive(
            fileURL: sensorDirectory.appendingPathComponent("readings.jsonl")
        )).map { AppleSensorDataService(archive: $0) }
        let model = AppModel(
            repository: InMemoryPlanRepository(snapshot: stored),
            sensorService: sensorService,
            cloudSyncService: nil,
            registersHealthBackgroundHandler: false
        )
        model.selectedDate = selectedDate
        await model.sceneBecameActive()
        await waitForInitialForegroundWorkToSettle(model)
        TaptionPlanDiagnosticsLogger.shared.clear()
        return model
    }

    @MainActor
    func waitForInitialForegroundWorkToSettle(
        _ model: AppModel
    ) async {
        let deadline = Date.now.addingTimeInterval(20)  // 전체 실행 부하
        while Date.now < deadline {
            let log = TaptionPlanDiagnosticsLogger.shared.combinedLog()
            // 앞 화면 갱신이 끝나도 그것이 부른 센서 갱신이 돌고 있으면, 뒤의 갱신 요청이 그것을 취소한다.
            if log.contains("integration_refresh_finished"),
               !model.isRefreshingIntegrations,
               model.sensorTimelineTask == nil {
                try? await Task.sleep(for: .milliseconds(50))
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("initial foreground integration refresh did not settle")
    }

    @MainActor
    private func waitForSelectedDateRefresh(
        model: AppModel,
        selectedDate: Date
    ) async -> [String] {
        let expectedDayStart = selectedDayStart(selectedDate)
        let deadline = Date.now.addingTimeInterval(5)
        while Date.now < deadline {
            let log = TaptionPlanDiagnosticsLogger.shared.combinedLog()
            let starts = integrationRefreshStartLines(in: log)
            if starts.contains(where: {
                $0.contains("\"day_start\":\"\(expectedDayStart)\"")
            }),
                log.contains("integration_refresh_finished"),
                !model.isRefreshingIntegrations {
                try? await Task.sleep(for: .milliseconds(100))
                return integrationRefreshStartLines()
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return integrationRefreshStartLines()
    }

    func integrationRefreshStartLines(
        in log: String = TaptionPlanDiagnosticsLogger.shared.combinedLog()
    ) -> [String] {
        log.split(whereSeparator: \.isNewline).compactMap { line in
            let value = String(line)
            return value.contains(
                "\"event\":\"integration_refresh_started\""
            ) ? value : nil
        }
    }

    func sensorTimelineRefreshStartLines(
        in log: String = TaptionPlanDiagnosticsLogger.shared.combinedLog()
    ) -> [String] {
        log.split(whereSeparator: \.isNewline).compactMap { line in
            let value = String(line)
            return value.contains(
                "\"event\":\"sensor_timeline_refresh_started\""
            ) ? value : nil
        }
    }

    @MainActor
    func waitForSensorAnalysisBatch() async -> [String] {
        let deadline = Date.now.addingTimeInterval(5)
        while Date.now < deadline {
            let starts = sensorAnalysisBatchStartLines()
            if !starts.isEmpty {
                try? await Task.sleep(for: .milliseconds(100))
                return sensorAnalysisBatchStartLines()
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return sensorAnalysisBatchStartLines()
    }

    func sensorAnalysisBatchStartLines(
        in log: String = TaptionPlanDiagnosticsLogger.shared.combinedLog()
    ) -> [String] {
        log.split(whereSeparator: \.isNewline).compactMap { line in
            let value = String(line)
            return value.contains(
                "\"event\":\"sensor_analysis_batch_started\""
            ) ? value : nil
        }
    }

    private func selectedDayStart(_ date: Date) -> String {
        String(
            Calendar.autoupdatingCurrent
                .startOfDay(for: date)
                .timeIntervalSince1970
        )
    }

    func memoFixture(at instant: Date) -> ActionMemo {
        ActionMemo(
            categoryID: MemoTimelineEngine.categoryID,
            occurredAt: instant,
            kind: .idea,
            text: "메모 \(instant.timeIntervalSinceReferenceDate)",
            createdAt: instant,
            updatedAt: instant
        )
    }

    // MARK: - 하루 눈금판 안쪽 띠

    func assertRingHasNoSlivers(
        _ ring: RecordClockDetailRing?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let ring else {
            XCTFail("띠가 없습니다.", file: file, line: line)
            return
        }
        var previousEnd = 0.0
        for arc in ring.arcs {
            XCTAssertGreaterThanOrEqual(
                arc.startFraction,
                previousEnd - 1e-9,
                "조각이 겹칩니다.",
                file: file,
                line: line
            )
            XCTAssertGreaterThanOrEqual(
                arc.endFraction - arc.startFraction,
                RecordClockDetailEngine.minimumArcFraction - 1e-9,
                "화소보다 얇은 조각이 남았습니다.",
                file: file,
                line: line
            )
            previousEnd = arc.endFraction
        }
        XCTAssertLessThanOrEqual(
            ring.arcs.count,
            RecordClockDetailEngine.maximumArcCount,
            file: file,
            line: line
        )
    }

    // MARK: - 하루 눈금판 바깥의 일과 고리

    /// 집을 나서 한 곳에 머물다 집으로 돌아오는 하루. 걷고 타는 두 다리가
    /// 한 번의 오감이 되는 것은 여느 날과 같다.
    func roundTripPhases(
        to kind: FrequentPlaceKind,
        staying context: StationaryContextKind?,
        registeringDestination: Bool = true
    ) -> [DayPhaseSpan] {
        let day = dayPhaseDay()
        let homeKey = "frequent-home"
        let awayKey = "frequent-away"
        return DayPhaseEngine.phases(
            actuals: [sleepActual(0, 7, on: day)]
                + (context.map { [stationaryContext($0, 8.75, 18, on: day)] }
                    ?? []),
            travel: [
                travelLeg(.walking, 8, 8.25, on: day),
                travelLeg(.subway, 8.25, 8.75, on: day),
                travelLeg(.subway, 18, 18.5, on: day),
                travelLeg(.walking, 18.5, 18.75, on: day),
            ],
            stays: [
                homeStay(0, 8, key: homeKey, on: day),
                PlaceStay(
                    placeKey: awayKey,
                    displayName: kind.defaultName,
                    span: TimeSpan(
                        start: day.start.addingTimeInterval(8.75 * hour),
                        end: day.start.addingTimeInterval(18 * hour)
                    ),
                    confidence: .high,
                    isConfirmed: true
                ),
                homeStay(18.75, 24, key: homeKey, on: day),
            ],
            placeKinds: registeringDestination
                ? [homeKey: .home, awayKey: kind]
                : [homeKey: .home],
            in: day,
            asOf: day.end
        )
    }

    func dayPhaseDay() -> TimeSpan {
        let start = makeDate(2026, 8, 4)
        return TimeSpan(start: start, end: start.addingTimeInterval(24 * hour))
    }

    func stationaryContext(
        _ kind: StationaryContextKind,
        _ from: Double,
        _ to: Double,
        on day: TimeSpan
    ) -> ActualRecord {
        ActualRecord(
            planID: nil,
            title: kind.title,
            categoryID: kind.categoryID,
            startedAt: day.start.addingTimeInterval(from * hour),
            endedAt: day.start.addingTimeInterval(to * hour),
            source: .location,
            confidence: .medium,
            behavior: kind.rawValue,
            modelVersion: StationaryContextClassifier.modelVersion
        )
    }

    func sleepActual(
        _ from: Double,
        _ to: Double,
        on day: TimeSpan
    ) -> ActualRecord {
        ActualRecord(
            planID: nil,
            title: "수면",
            categoryID: "sleep",
            startedAt: day.start.addingTimeInterval(from * hour),
            endedAt: day.start.addingTimeInterval(to * hour),
            source: .healthKit
        )
    }

    func travelLeg(
        _ mode: TravelMode,
        _ from: Double,
        _ to: Double,
        on day: TimeSpan
    ) -> TravelSegment {
        TravelSegment(
            mode: mode,
            span: TimeSpan(
                start: day.start.addingTimeInterval(from * hour),
                end: day.start.addingTimeInterval(to * hour)
            ),
            distanceMeters: 4_000,
            confidence: .medium,
            evidence: ["GPS"]
        )
    }

    func homeStay(
        _ from: Double,
        _ to: Double,
        key: String,
        on day: TimeSpan
    ) -> PlaceStay {
        PlaceStay(
            placeKey: key,
            displayName: "집",
            span: TimeSpan(
                start: day.start.addingTimeInterval(from * hour),
                end: day.start.addingTimeInterval(to * hour)
            ),
            confidence: .high,
            isConfirmed: true
        )
    }

    /// 이 고리는 겹칠 수 없는 한 줄이다. 조각은 시간 순서대로 놓이고, 서로
    /// 겹치지 않으며, 하루 밖으로 나가지 않는다.
    func assertPhasesPartitionTheDay(
        _ phases: [DayPhaseSpan],
        in day: TimeSpan,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var previousEnd = day.start
        for piece in phases {
            XCTAssertGreaterThanOrEqual(
                piece.span.start,
                previousEnd,
                "줄거리가 겹칩니다.",
                file: file,
                line: line
            )
            XCTAssertGreaterThan(piece.span.duration, 0, file: file, line: line)
            previousEnd = piece.span.end
        }
        XCTAssertGreaterThanOrEqual(
            phases.first?.span.start ?? day.start,
            day.start,
            file: file,
            line: line
        )
        XCTAssertLessThanOrEqual(
            previousEnd,
            day.end,
            file: file,
            line: line
        )
        XCTAssertLessThanOrEqual(
            phases.reduce(0) { $0 + $1.span.duration },
            day.duration,
            file: file,
            line: line
        )
    }

    /// 주어진 고도 차이를 만드는 기압. 층 높이 계산이 쓰는 기압 공식의 역함수다.
    func pressure(
        _ baseline: Double,
        risingBy meters: Double
    ) -> Double {
        baseline * pow(1 - meters / 44_330, 1 / 0.1903)
    }

    func makeAltitudeReading(
        at date: Date,
        latitude: Double = 37.5,
        longitude: Double = 127,
        altitude: Double = 82,
        pressureKilopascals: Double
    ) -> SensorReading {
        SensorReading(
            timestamp: date,
            point: GeoPoint(
                latitude: latitude,
                longitude: longitude,
                altitude: altitude,
                horizontalAccuracy: 8,
                verticalAccuracy: 6
            ),
            pressureKilopascals: pressureKilopascals,
            // 앱을 다시 켠 뒤라 상대고도 세션이 끊겼다. 실제 기기에서 가장
            // 흔한 경우이므로 기압차 경로를 그대로 태운다.
            altimeterSessionID: UUID()
        )
    }

    /// 새 기준점은 그 자리에서 바로 기준이 된다. 다음 센서 주기를 기다리면
    /// 사용자는 방금 고친 값이 반영되지 않았다고 본다.
    func testNewReferenceTakesEffectImmediately() throws {
        let base = makeDate(2026, 8, 5, 9, 0)
        let groundPressure = 101.0
        var place = FrequentPlace(kind: .company)
        place.calibrateCurrentFloor(
            to: 19,
            from: makeAltitudeReading(
                at: base,
                pressureKilopascals: groundPressure
            )
        )
        let here = makeAltitudeReading(
            at: base.addingTimeInterval(60),
            pressureKilopascals: pressure(groundPressure, risingBy: 0.2)
        )
        XCTAssertEqual(
            FloorCalibrationEngine().estimate(
                reading: here,
                calibration: try XCTUnwrap(place.floorCalibration)
            )?.floor,
            19
        )

        place.calibrateCurrentFloor(to: 2, from: here)

        XCTAssertEqual(
            FloorCalibrationEngine().estimate(
                reading: here,
                calibration: try XCTUnwrap(place.floorCalibration)
            )?.floor,
            2
        )
    }

    func legacyData(
        from value: some Encodable,
        without key: String
    ) throws -> Data {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
                as? [String: Any]
        )
        XCTAssertNotNil(object.removeValue(forKey: key))
        return try JSONSerialization.data(withJSONObject: object)
    }

    // MARK: - 고도 표본 묶음

    func burstSamples(
        _ values: [Double],
        session: UUID,
        from start: Date
    ) -> [AltitudeBurstSample] {
        values.enumerated().map { index, meters in
            AltitudeBurstSample(
                relativeAltitudeMeters: meters,
                pressureKilopascals: pressure(101.0, risingBy: meters),
                altimeterSessionID: session,
                timestamp: start.addingTimeInterval(Double(index))
            )
        }
    }

    func makeUsageSample(
        key: String,
        title: String,
        nameSource: ScreenTimeUsageNameSource,
        start: Date,
        minutes: Double = 12
    ) -> ScreenTimeUsageSample {
        let span = TimeSpan(start: start, end: start.addingTimeInterval(3_600))
        return ScreenTimeUsageSample(
            key: key,
            title: title,
            span: span,
            duration: minutes * 60,
            pickups: 2,
            notifications: 1,
            nameSource: nameSource
        )
    }

    /// 번들 ID가 없는 줄에는 이 규칙을 적용할 근거가 없다.
    func testHiddenSystemServiceRuleNeedsBothAppleBundleAndDerivedName() {
        let start = makeDate(2026, 8, 5, 9, 0)
        // 이름을 받은 애플 앱은 번들 ID가 애플이어도 남는다.
        XCTAssertFalse(
            ScreenTimeUsageRecordEngine.isHiddenSystemService(
                makeUsageSample(
                    key: "bundle:com.apple.MobileSMS",
                    title: "메시지",
                    nameSource: .application,
                    start: start
                )
            )
        )
        // 다른 회사 앱은 이름을 못 받아도 사용자가 직접 설치한 앱이다.
        XCTAssertFalse(
            ScreenTimeUsageRecordEngine.isHiddenSystemService(
                makeUsageSample(
                    key: "bundle:com.openai.chat",
                    title: "Chat",
                    nameSource: .bundleIdentifier,
                    start: start
                )
            )
        )
        // 토큰만 있는 줄은 번들 ID를 모르므로 판단하지 않는다.
        XCTAssertNil(
            ScreenTimeUsageRecordEngine.bundleIdentifier(
                of: makeUsageSample(
                    key: "token:abcd",
                    title: "Slideshow",
                    nameSource: .bundleIdentifier,
                    start: start
                )
            )
        )
    }

    // MARK: - 메모 이관이 메모를 잃지 않는지

    // MARK: - 등록하지 않은 자주 가는 곳

    func makeVisitStay(
        latitude: Double,
        longitude: Double,
        start: Date,
        minutes: Double = 60,
        displayName: String = "자동 감지 장소"
    ) -> PlaceStay {
        PlaceStay(
            // `PlaceDetectionEngine` 과 같은 방식의 좌표 키. 방문마다 GPS
            // 평균이 달라지므로 같은 자리라도 키가 갈린다.
            placeKey: String(format: "%.4f,%.4f", latitude, longitude),
            displayName: displayName,
            span: TimeSpan(
                start: start,
                end: start.addingTimeInterval(minutes * 60)
            ),
            confidence: .medium,
            point: GeoPoint(
                latitude: latitude,
                longitude: longitude,
                altitude: 30,
                horizontalAccuracy: 10,
                verticalAccuracy: 8
            )
        )
    }

    func makeCafeVisits(
        from base: Date,
        dayOffsets: [Double]
    ) -> [PlaceStay] {
        // 좌표를 조금씩 흔들어 방문마다 `placeKey` 가 달라지게 한다. 같은
        // 장소를 알아보는 것은 키가 아니라 거리여야 한다.
        dayOffsets.enumerated().map { index, offset in
            makeVisitStay(
                latitude: 37.5000 + Double(index % 3) * 0.0002,
                longitude: 127.0000 + Double(index % 2) * 0.0002,
                start: base.addingTimeInterval(offset * 86_400)
            )
        }
    }

    func transitReadings(
        at start: Date,
        point: GeoPoint,
        duration: TimeInterval,
        locationFixQuality: LocationFixQuality? = nil,
        sourceDevice: TrackingDevice? = nil
    ) -> [SensorReading] {
        [
            transitReading(
                at: start,
                point: point,
                locationFixQuality: locationFixQuality,
                sourceDevice: sourceDevice
            ),
            transitReading(
                at: start.addingTimeInterval(duration),
                point: point,
                locationFixQuality: locationFixQuality,
                sourceDevice: sourceDevice
            ),
        ]
    }

    func uncertainTransitTravel(at start: Date) -> TravelSegment {
        TravelSegment(
            mode: .car,
            span: TimeSpan(
                start: start.addingTimeInterval(3 * 60),
                end: start.addingTimeInterval(20 * 60)
            ),
            distanceMeters: 1_000,
            confidence: .low,
            evidence: ["자동 추정"]
        )
    }

    func transitReading(
        at date: Date,
        point: GeoPoint,
        locationFixQuality: LocationFixQuality? = nil,
        sourceDevice: TrackingDevice? = nil
    ) -> SensorReading {
        let observedPoint = GeoPoint(
            latitude: point.latitude,
            longitude: point.longitude,
            altitude: point.altitude,
            horizontalAccuracy: point.horizontalAccuracy < 0
                ? 10
                : point.horizontalAccuracy,
            verticalAccuracy: point.verticalAccuracy < 0
                ? 10
                : point.verticalAccuracy
        )
        return SensorReading(
            timestamp: date,
            point: observedPoint,
            locationFixQuality: locationFixQuality,
            gpsAvailable: true,
            sourceDevice: sourceDevice
        )
    }

    func phaseOption(
        _ categoryID: String,
        title: String
    ) -> ActivityCorrectionOption {
        ActivityCorrectionOption(
            id: "phase.\(categoryID)",
            title: title,
            behavior: categoryID == "unconfirmed" ? "unconfirmed-gap" : nil,
            categoryID: categoryID,
            systemImage: "circle.fill",
            isAutomatic: false,
            isCustom: false
        )
    }

}
