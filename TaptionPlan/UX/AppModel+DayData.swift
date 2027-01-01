import Foundation
import TaptionPlanCore

extension AppModel {
    func watchSensorTimelineData(
        in span: TimeSpan
    ) async -> WatchSensorTimelineData {
        await Self.watchSensorTimelineData(in: span, database: dayDatabase)
    }

    nonisolated private static func watchSensorTimelineData(
        in span: TimeSpan, database dayDatabase: PlanDayDatabase?
    ) async -> WatchSensorTimelineData {
        var summaries = [String: TaptionWatchSensorSummary]()
        var chunks = [UUID: TaptionWatchAccelerationChunk]()

        if let dayDatabase {
            async let databaseSummaries = try? dayDatabase.watchSummaries(
                in: span
            )
            async let databaseChunks = try? dayDatabase.watchAccelerationChunks(
                in: span
            )
            for summary in (await databaseSummaries) ?? [] {
                summaries["\(summary.sessionID.uuidString):\(summary.sequence)"] =
                    summary
            }
            for chunk in (await databaseChunks) ?? [] {
                chunks[chunk.id] = chunk
            }
        }

        let sourceSummaries = Array(summaries.values)
        let sourceChunks = Array(chunks.values)
        let worker = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let orderedSummaries = try RouteTimelineCancellableSort.sorted(sourceSummaries,
                by: { $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.sequence < $1.sequence },
                cancellationCheck: { try Task.checkCancellation() })
            let orderedChunks = try RouteTimelineCancellableSort.sorted(sourceChunks,
                by: { $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.sequence < $1.sequence },
                cancellationCheck: { try Task.checkCancellation() })
            let replayed = WatchActivityRawReplayEngine.replaying(summaries: orderedSummaries, chunks: orderedChunks)
            try Task.checkCancellation()
            return WatchSensorTimelineData(summaries: replayed, accelerationChunks: orderedChunks)
        }
        guard let prepared = try? await withTaskCancellationHandler(operation: { try await worker.value },
            onCancel: { worker.cancel() }) else {
            return WatchSensorTimelineData(summaries: [], accelerationChunks: [])
        }
        let replayed = prepared.summaries
        let orderedChunks = prepared.accelerationChunks
        let replayedCount = replayed.filter {
            $0.behaviorModelVersion
                == WatchActivityRawReplayEngine.modelVersion
        }.count
        TaptionDiagnosticsLog.record(
            "watch_day_raw_loaded",
            fields: [
                "span_start": String(span.start.timeIntervalSince1970),
                "span_end": String(span.end.timeIntervalSince1970),
                "summaries": String(replayed.count),
                "chunks": String(orderedChunks.count),
                "samples": String(orderedChunks.reduce(0) { $0 + $1.samples.count }),
                "replayed": String(replayedCount),
            ]
        )
        return WatchSensorTimelineData(
            summaries: replayed,
            accelerationChunks: orderedChunks
        )
    }

    func sensorReadingsLoadResult(
        in span: TimeSpan
    ) async -> SensorReadingsLoadResult {
        let result = await Self.mergedDayReadings(in: span, sensorService: sensorService,
                                                  database: dayDatabase, photos: snapshot.photos)
        guard hasCurrentDataGeneration, !Task.isCancelled else {
            return SensorReadingsLoadResult(readings: [], isComplete: false)
        }
        return result
    }

    @concurrent
    nonisolated private static func mergedDayReadings(
        in span: TimeSpan, sensorService: AppleSensorDataService?, database: PlanDayDatabase?, photos: [PhotoMoment]
    ) async -> SensorReadingsLoadResult {
        let started = ProcessInfo.processInfo.systemUptime
        async let watchDataTask = watchSensorTimelineData(in: span, database: database)
        let archived: [SensorReading]
        let isComplete: Bool
        if let sensorService {
            do {
                let result = try await sensorService
                    .archivedRouteReadingsLoadResult(
                    in: span
                )
                archived = result.readings
                isComplete = result.isComplete
            } catch {
                let cancellationReason = Task.isCancelled ? "caller_task_cancelled"
                    : "archive_read_failed"
                TaptionDiagnosticsLog.record(
                    "route_readings_load_failed",
                    level: .error,
                    fields: [
                        "error": String(describing: type(of: error)),
                        "reason": cancellationReason,
                        "start": String(span.start.timeIntervalSince1970),
                        "end": String(span.end.timeIntervalSince1970),
                    ]
                )
                archived = []
                isComplete = false
            }
        } else {
            archived = []
            isComplete = false
        }
        let archiveEnd = ProcessInfo.processInfo.systemUptime
        let watchData = await watchDataTask
        let watchEnd = ProcessInfo.processInfo.systemUptime
        defer {
            let finished = ProcessInfo.processInfo.systemUptime
            if finished - started >= 0.1 {
                TaptionDiagnosticsLog.record("sensor_load_slow", fields: [
                    "archive_ms": String(Int((archiveEnd - started) * 1000)),
                    "watch_remaining_ms": String(Int((watchEnd - archiveEnd) * 1000)),
                    "merge_ms": String(Int((finished - watchEnd) * 1000)),
                    "readings": String(archived.count)
                ])
            }
        }
        do {
            try Task.checkCancellation()
            let photoReadings = photoBackfillReadings(in: span, existingReadings: archived, photos: photos)
            let readings = try mergePhotoReadings(photoReadings, into: archived)
            try Task.checkCancellation()
            return SensorReadingsLoadResult(readings: readings, isComplete: isComplete,
                watchSummaries: watchData.summaries, watchAccelerationChunks: watchData.accelerationChunks)
        } catch {
            return SensorReadingsLoadResult(readings: [], isComplete: false)
        }
    }

    /// 원본 순서가 같으면 센서가 사진보다 먼저 온다. 같은 시각의 서로 다른 원본은 모두 보존한다.
    nonisolated static func mergePhotoReadings(
        _ photos: [SensorReading], into archived: [SensorReading],
        check: () throws -> Void = { try Task.checkCancellation() }
    ) throws -> [SensorReading] {
        try check()
        for i in archived.indices {
            if i.isMultiple(of: 256) { try check() }
            let stamp = archived[i].timestamp
            if !RouteTimelineTimestamp.isValid(stamp) || (i > 0 && stamp < archived[i - 1].timestamp) {
                return try RouteTimelineCancellableSort.sorted(
                    (archived + photos).filter { RouteTimelineTimestamp.isValid($0.timestamp) },
                    by: { $0.timestamp < $1.timestamp }, cancellationCheck: check)
            }
        }
        guard !photos.isEmpty else { return archived }
        let sorted = try RouteTimelineCancellableSort.sorted(
            photos.filter { RouteTimelineTimestamp.isValid($0.timestamp) },
            by: { $0.timestamp < $1.timestamp }, cancellationCheck: check)
        guard !sorted.isEmpty else { return archived }
        var result: [SensorReading] = []
        result.reserveCapacity(archived.count + sorted.count)
        var cursor = 0
        for photo in sorted {
            try check()
            let start = cursor
            while cursor < archived.count && archived[cursor].timestamp <= photo.timestamp {
                if cursor.isMultiple(of: 256) { try check() }
                cursor += 1
            }
            result.append(contentsOf: archived[start..<cursor])
            result.append(photo)
        }
        try check()
        result.append(contentsOf: archived[cursor...])
        return result
    }

    /// 여러 날 영상용 위치 읽기(PLR1104A02). 하루 읽기를 1년치 되풀이하므로 쓰지 않는 워치 가속도 묶음은 읽지 않는다.
    func routeReadingsForRange(in span: TimeSpan) async -> (readings: [SensorReading], isComplete: Bool) {
        guard let sensorService,
              let archived = try? await sensorService.archivedRouteReadingsLoadResult(in: span) else {
            return ([], false)
        }
        return (archived.readings + photoBackfillReadings(in: span, existingReadings: archived.readings), archived.isComplete)
    }

    /// 구간 영상의 걷기 판정용: 헬스킷이 걷기로 인식한 구간.
    /// 헬스킷이 꺼져 있거나 읽지 못하면(잠금 중 등) nil — 「걷기 없음」과 구분해 캐시에 굳히지 않게 한다.
    func healthWalkingSpansForRange(in span: TimeSpan) async -> [TimeSpan]? {
        guard settings.healthEnabled,
              let evidence = try? await healthService.movementEvidence(in: span) else { return nil }
        return MapHomeRangeTripPlan.healthWalkingSpans(from: evidence)
    }

    struct HistorySourceRead {
        let span: TimeSpan
        let revision: UInt64
        let zone: String
        let task: Task<(snapshot: TaptionDataSnapshot, fingerprint: String?), Never>

        var readings: Task<(PlanDayLoadCoordinator.ReadStamp?, SensorReadingsLoadResult?), Never>? = nil

        func matches(span: TimeSpan, revision: UInt64, zone: String) -> Bool {
            self.span == span && self.revision == revision && self.zone == zone
        }
    }

    struct HistoryStampRead {
        let revision: UInt64
        let zone: String
        let task: Task<PlanDayLoadCoordinator.ReadStamp?, Never>
        func matches(revision: UInt64, zone: String) -> Bool { self.revision == revision && self.zone == zone }
    }

    /// Loads the WBS-style day snapshot: one source snapshot plus one bounded
    /// sensor read. Every consumer receives derived arrays from that captured
    /// value, so an async load cannot mix two revisions or rewrite raw data.
    func planDayDataSnapshot(
        for date: Date, forceReload: Bool = true, reuseVerifiedHistory: Bool = false,
        refreshRawReadings: Bool = false, earlySource: HistorySourceRead? = nil, earlyStamp: HistoryStampRead? = nil
    ) async -> PlanDayDataSnapshot {
        let empty = {
            PlanDayDataSnapshot.make(date: date, sourceRevision: 0, source: .empty,
                sensorResult: SensorReadingsLoadResult(readings: [], isComplete: false))
        }
        guard acceptsDataMutation() else { return empty() }
        // 시작 때 먼저 읽은 구간보다 앞선 날은 옛 기록이 합쳐진 뒤에 만든다(PRF1210A02).
        if !isHistoryComplete, date < Self.startupHistoryWindowStart() {
            await waitForFullHistory()
            guard acceptsDataMutation() else { return empty() }
        }
        activeDataMutationCount += 1
        defer { activeDataMutationCount -= 1 }
        if forceReload {
            await refreshSensorTimeline(containing: date)
            guard acceptsDataMutation() else { return empty() }
        }
        let sourceRevision = dayProjectionRevision
        let earlyStampTask = earlyStamp?.matches(revision: sourceRevision, zone: TimeZone.current.identifier) == true
            ? earlyStamp?.task : nil
        if let dayLoadCoordinator {
            #if BENCH || (DEBUG && targetEnvironment(simulator))
            MapHomePerfBench.stage("snapshot_begin")
            #endif
            let span = daySpan(containing: date)
            let zone = TimeZone.current.identifier
            let cached = daySourceFingerprintCache.value(for: span)
            let verify = reuseVerifiedHistory && !forceReload && refreshRawReadings
                && date < Calendar.current.startOfDay(for: .now)
            let input = snapshot
            let fingerprintHint = cached?.revision == sourceRevision ? cached?.value : nil
            async let marker = Self.resolveHistoryStamp(verify ? sensorService : nil, database: dayDatabase,
                revision: sourceRevision, zone: zone, earlyStampTask: verify ? earlyStampTask : nil)
            // 캐시가 없으면 표식과 자료 조회를 겹친다. 불일치해도 아래에서 같은 표식을 사용한다.
            if verify, isBootstrapped, isHistoryComplete, let fingerprintHint,
               dayLoadCoordinator.hasHistoryCandidate(day: span.start, fingerprint: fingerprintHint,
                                                       revision: sourceRevision, zone: zone),
               let stamp = await marker, acceptsDataMutation(), sourceRevision == dayProjectionRevision,
               zone == TimeZone.current.identifier,
               let hit = dayLoadCoordinator.verifiedHistory(day: span.start, fingerprint: fingerprintHint, stamp: stamp) {
                #if BENCH
                MapHomePerfBench.stage("ahead_hit")
                #endif
                return hit
            }
            #if BENCH
            if verify { MapHomePerfBench.stage("ahead_miss") }
            #endif
            guard !Task.isCancelled, acceptsDataMutation(), zone == TimeZone.current.identifier else { return empty() }
            let earlySourceTask = earlySource?.matches(span: span, revision: sourceRevision, zone: zone) == true
                ? earlySource?.task : nil
            async let resolvedSource = Self.resolveDaySource(earlySourceTask: earlySourceTask, span: span,
                input: input, repository: repository, cachedFingerprint: fingerprintHint)
            let (source, stamp) = await (resolvedSource, marker)
            #if BENCH || (DEBUG && targetEnvironment(simulator))
            MapHomePerfBench.stage("snapshot_source_ready")
            MapHomePerfBench.stage("snapshot_stamp_ready")
            #endif
            let fingerprint = source.fingerprint
            guard !Task.isCancelled, acceptsDataMutation(), zone == TimeZone.current.identifier else { return empty() }
            if sourceRevision == dayProjectionRevision, cached?.revision != sourceRevision {
                daySourceFingerprintCache.insert((sourceRevision, fingerprint), for: span)
            }
            let loaded = await dayLoadCoordinator.load(
                day: date, source: source.snapshot, sourceRevision: sourceRevision, sourceFingerprint: fingerprint,
                sensorLoader: { [weak self] day in
                    guard let self else { return SensorReadingsLoadResult(readings: [], isComplete: false) }
                    if let stamp, let earlySource,
                       earlySource.matches(span: span, revision: sourceRevision, zone: zone),
                       let (before, readings) = await earlySource.readings?.value,
                       before == stamp, let readings, readings.isComplete,
                       self.hasCurrentDataGeneration, self.dayProjectionRevision == sourceRevision,
                       !Task.isCancelled, TimeZone.current.identifier == zone {
                        return readings
                    }
                    return await self.sensorReadingsLoadResult(in: self.daySpan(containing: day))
                },
                readStamp: stamp, forceReload: forceReload || refreshRawReadings
            )
            #if BENCH || (DEBUG && targetEnvironment(simulator))
            MapHomePerfBench.stage("snapshot_coordinator_ready")
            #endif
            return acceptsDataMutation() && PlanDayDataSnapshot.keepsLoadedSnapshot(
                loaded, currentRevision: dayProjectionRevision) ? loaded : empty()
        }
        let source = await indexedDaySource(snapshot, for: date)
        let result = await sensorReadingsLoadResult(
            in: daySpan(containing: date)
        )
        guard acceptsDataMutation() else { return empty() }
        let made = PlanDayDataSnapshot.make(date: date, sourceRevision: sourceRevision,
            source: source, sensorResult: result)
        return PlanDayDataSnapshot.keepsLoadedSnapshot(made, currentRevision: dayProjectionRevision)
            ? made : empty()
    }

    func rebasePlanDayDataSnapshot(
        from previous: PlanDayDataSnapshot,
        for date: Date
    ) async -> PlanDayDataSnapshot? {
        guard acceptsDataMutation() else { return nil }
        let deletionGeneration = dataDeletionGeneration
        let sourceRevision = dayProjectionRevision
        let source = await indexedDaySource(snapshot, for: date)
        let worker = Task.detached(priority: .utility) {
            try PlanDayDataSnapshot.rebase(
                from: previous,
                date: date,
                sourceRevision: sourceRevision,
                source: source,
                cancellationCheck: { try Task.checkCancellation() }
            )
        }
        do {
            let rebased = try await withTaskCancellationHandler(
                operation: { try await worker.value },
                onCancel: { worker.cancel() }
            )
            guard !Task.isCancelled,
                  deletionGeneration == dataDeletionGeneration,
                  sourceRevision == dayProjectionRevision, acceptsDataMutation() else { return nil }
            return rebased
        } catch {
            worker.cancel()
            return nil
        }
    }

    func planDaySourceSnapshot(for date: Date, reusing previous: PlanDayDataSnapshot?) async -> PlanDayDataSnapshot? {
        guard acceptsDataMutation() else { return nil }
        let generation = dataDeletionGeneration
        let revision = dayProjectionRevision
        let source = await indexedDaySource(snapshot, for: date)
        let worker = Task.detached(priority: .utility) {
            if let previous, Calendar.autoupdatingCurrent.isDate(previous.day, inSameDayAs: date) {
                return try PlanDayDataSnapshot.rebase(from: previous, date: date,
                    sourceRevision: revision, source: source,
                    cancellationCheck: { try Task.checkCancellation() })
            }
            return try PlanDayDataSnapshot.make(date: date, sourceRevision: revision,
                source: source, sensorResult: SensorReadingsLoadResult(readings: [], isComplete: false),
                cancellationCheck: { try Task.checkCancellation() })
        }
        let value = try? await withTaskCancellationHandler(operation: { try await worker.value },
            onCancel: { worker.cancel() })
        guard !Task.isCancelled, generation == dataDeletionGeneration,
              revision == dayProjectionRevision, acceptsDataMutation() else { return nil }
        return value
    }

    func startupDayDataPreview(for date: Date) async -> PlanDayDataSnapshot? {
        guard hasPreparedStartupSettings, !isBootstrapped, !isAppLocked,
              allowsRepositoryLoadAttempt(), let dayLoadCoordinator else { return nil }
        let generation = dataDeletionGeneration
        let value = await dayLoadCoordinator.cachedSnapshot(day: date, source: snapshot,
            sourceRevision: dayProjectionRevision)
        guard generation == dataDeletionGeneration, !isAppLocked,
              allowsRepositoryLoadAttempt() else { return nil }
        if let value { return value }
        return await lastDayPreview(for: date)
    }

    private func minuteHistoryPreview(for date: Date, earlySource: HistorySourceRead?) async -> PlanDayDataSnapshot? {
        guard isSceneActive, isBootstrapped, !isAppLocked, acceptsDataMutation(),
              let sensorService else { return nil }
        #if BENCH || (DEBUG && targetEnvironment(simulator))
        MapHomePerfBench.stage("minute_preview_begin")
        #endif
        let selection = selectedDateRefreshGeneration
        let deletion = dataDeletionGeneration
        let revision = dayProjectionRevision
        let readings: [SensorReading]
        do {
            guard let sampled = try await sensorService.archivedMinutePreviewReadings(in: daySpan(containing: date))
            else { return nil }
            readings = sampled
        } catch { return nil }
        guard !readings.isEmpty, !Task.isCancelled,
              selection == selectedDateRefreshGeneration, deletion == dataDeletionGeneration,
              revision == dayProjectionRevision, !isAppLocked,
              Calendar.autoupdatingCurrent.isDate(date, inSameDayAs: selectedDate) else { return nil }
        #if BENCH || (DEBUG && targetEnvironment(simulator))
        MapHomePerfBench.stage("minute_preview_sampled")
        #endif
        let source: TaptionDataSnapshot
        if let earlySource, earlySource.matches(span: daySpan(containing: date), revision: revision,
                                                zone: TimeZone.current.identifier) {
            source = await earlySource.task.value.snapshot
        } else {
            source = await indexedDaySource(snapshot, for: date)
        }
        let worker = Task.detached(priority: .userInitiated) {
            try PlanDayDataSnapshot.make(date: date, sourceRevision: revision, source: source,
                sensorResult: SensorReadingsLoadResult(readings: readings, isComplete: false),
                cancellationCheck: { try Task.checkCancellation() })
        }
        let preview: PlanDayDataSnapshot
        do {
            preview = try await withTaskCancellationHandler(operation: { try await worker.value },
                onCancel: { worker.cancel() })
        } catch { return nil }
        guard !Task.isCancelled, selection == selectedDateRefreshGeneration,
              deletion == dataDeletionGeneration, revision == dayProjectionRevision,
              !isAppLocked, Calendar.autoupdatingCurrent.isDate(date, inSameDayAs: selectedDate) else { return nil }
        #if BENCH || (DEBUG && targetEnvironment(simulator))
        MapHomePerfBench.stage("minute_preview_built")
        #endif
        return preview
    }

    // MARK: 확정한 하루(지나간 날은 다시 계산하지 않는다)

    /// 확정한 하루 요약. 없으면 nil이고, 그때는 지금처럼 원본에서 계산한다.
    func sealedDay(for day: Date) -> TaptionSealedDay? {
        sealedDays[Calendar.autoupdatingCurrent.startOfDay(for: day)]
    }

    /// 이 날을 다시 계산해도 되는지. 확정한 지나간 날은 원본이 바뀌지 않는 한 다시 계산하지 않는다.
    func allowsRecalculation(of day: Date, force: Bool = false) -> Bool {
        PlanDayRecalculationPolicy.allowsRecalculation(
            day: day,
            now: .now,
            isSealed: sealedDay(for: day) != nil,
            force: force
        )
    }

    /// 확정 요약을 저장소에서 읽어 온다. 1분에 한 번만 읽는다(장면이 자주 활성화된다).
    func reloadSealedDaysIfNeeded(force: Bool = false) async {
        guard let daySealStore else { return }
        if !force, let loadedAt = sealedDaysLoadedAt,
           Date().timeIntervalSince(loadedAt) < 60 { return }
        do {
            // 확정 요약은 날마다 하나씩 늘고 본문이 압축돼 있어, 전부 읽고 푸는 시간이 날 수만큼 길어진다.
            // 표가 그대로면(행 수·확정 시각이 같으면) 다시 읽지 않는다. 이 앱이 쓴 것은 메모리에도 바로 반영돼 있다.
            let signature = try await daySealStore.sealedDaysSignature()
            if !force, signature == sealedDaysLoadedSignature {
                sealedDaysLoadedAt = .now
                return
            }
            let days = try await daySealStore.sealedDays()
            let calendar = Calendar.autoupdatingCurrent
            var map: [Date: TaptionSealedDay] = [:]
            map.reserveCapacity(days.count)
            for day in days {
                map[calendar.startOfDay(for: day.dayStart)] = day
            }
            sealedDays = map
            sealedDaysLoadedAt = .now
            sealedDaysLoadedSignature = signature
            TaptionDiagnosticsLog.record(
                "sealed_days_loaded",
                fields: ["days": String(map.count)]
            )
        } catch {
            TaptionDiagnosticsLog.record(
                "sealed_days_load_failed",
                level: .error,
                fields: ["error": String(describing: type(of: error))]
            )
        }
    }

    /// 지나간 날 중 아직 확정하지 않은 날을 확정한다. 최근 `limit`일만 본다(오래된 날은 열 때 확정한다).
    func sealSettledDays(limit: Int = 5) async {
        guard daySealStore != nil, !isSealingSettledDays, acceptsDataMutation() else { return }
        isSealingSettledDays = true
        defer { isSealingSettledDays = false }
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: .now)
        for offset in 1...max(1, limit) {
            guard !Task.isCancelled, acceptsDataMutation() else { return }
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            if let sealed = sealedDays[day] {
                // 확정 뒤 그날 기록이 바뀌었으면(다른 기기 편집 동기화 등) 요약을 다시 만든다. 읽기는 늘리지 않는다.
                guard let cached = await cachedPlanDayDataSnapshot(for: day),
                      PlanDayRecalculationPolicy.sourceChanged(
                        sealed: sealed, fingerprint: cached.sourceFingerprint, isComplete: cached.isComplete)
                else { continue }
                await sealDay(day)
                continue
            }
            // 캐시에 없는 날은 건너뛴다. 확정은 하루치 원본을 읽으므로, 앱을 열 때마다 여러 날을
            // 읽으면 시작이 느려진다. 어제는 늘 확정하고, 그 이전은 지도가 미리 읽어 둔 날만 확정한다.
            if offset > 1, await cachedPlanDayDataSnapshot(for: day) == nil { continue }
            await sealDay(day)
        }
    }

    /// 하루를 확정한다. 이미 같은 원본으로 확정돼 있으면 아무것도 하지 않는다.
    func sealDay(_ day: Date, now: Date = .now) async {
        guard let daySealStore, acceptsDataMutation() else { return }
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: day)
        guard PlanDayRecalculationPolicy.isSettled(start, now: now, calendar: calendar) else { return }
        // 확정에는 하루치 원본이 필요하다. 캐시에 있으면 그대로 쓰고, 없으면 한 번만 읽는다.
        let snapshot = await planDayDataSnapshot(for: start, forceReload: false)
        guard PlanDayRecalculationPolicy.canSeal(
            day: start, now: now, isComplete: snapshot.isComplete, calendar: calendar
        ) else { return }
        if let existing = sealedDays[start],
           existing.version == TaptionSealedDay.currentVersion,
           existing.sourceFingerprint == snapshot.sourceFingerprint {
            return
        }
        let previous = sealedDays[start]?.sealedAt
        let revision = dayProjectionRevision
        let job = sealedDigest(from: snapshot, now: now)
        var digest = await job.value
        guard !Task.isCancelled, hasCurrentDataGeneration, revision == dayProjectionRevision,
              sealedDays[start]?.sealedAt == previous else { return }
        digest.routeRegionsV1 = await StayRegionIndex.indexedRegions(digest)
        guard !Task.isCancelled, hasCurrentDataGeneration, revision == dayProjectionRevision, sealedDays[start]?.sealedAt == previous else { return }
        do {
            let stored = try await daySealStore.storeSealedDay(digest)
            sealedDays[start] = digest
            TaptionDiagnosticsLog.record(
                "day_sealed",
                fields: [
                    "day": String(Int(start.timeIntervalSince1970)),
                    "readings": String(digest.readingCount),
                    "polyline": String(digest.polyline.count / 2),
                    "categories": String(digest.categorySeconds.count),
                    "route_format": stored.packed ? "packed" : "plain",
                ],
                metrics: ["payload_bytes": Double(stored.bytes), "saved_bytes": Double(stored.savedBytes)]
            )
        } catch {
            TaptionDiagnosticsLog.record(
                "day_seal_failed",
                level: .error,
                fields: ["error": String(describing: type(of: error))]
            )
        }
    }

    /// 확정하지 않은 날을 다시 계산하도록 확정을 지운다(사용자가 그 날 기록을 고쳤을 때).
    func removeSeal(for day: Date) async {
        guard let daySealStore else { return }
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: day)
        let number = TaptionReadingRowCodec.dayNumber(for: start, calendar: calendar)
        do {
            try await daySealStore.deleteSealedDays(numbers: [number])
            sealedDays[start] = nil
            TaptionDiagnosticsLog.record("day_seal_removed", fields: ["day": String(number)])
        } catch {
            TaptionDiagnosticsLog.record(
                "day_seal_remove_failed",
                level: .error,
                fields: ["error": String(describing: type(of: error))]
            )
        }
    }

    private func sealedDigest(from snapshot: PlanDayDataSnapshot, now: Date) -> Task<TaptionSealedDay, Never> {
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: snapshot.day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let window = TimeSpan(start: start, end: end)
        let placeKinds = FrequentPlaceResolutionEngine()
            .kindsByPlaceKey(self.snapshot.settings.frequentPlaces)
        let categories = TaptionSealedDayBuilder.categoryDurations(
            actuals: snapshot.actuals,
            travel: snapshot.travel,
            stays: snapshot.places,
            placeKinds: placeKinds,
            day: window,
            asOf: now
        )
        // 달력 지표(거리·장소·이동 횟수·외출)는 대분류가 아닌 값만 따로 담는다.
        var metrics = MapHomeCalendarTimeTotalsPolicy.dayTotals(
            actuals: snapshot.actuals,
            travel: snapshot.travel,
            stays: snapshot.places,
            placeKinds: placeKinds,
            day: start,
            dayEnd: end,
            asOf: now
        )
        for key in categories.keys { metrics[key] = nil }
        metrics["unconfirmed"] = nil
        let steps = snapshot.readings.compactMap(\.stepCount).filter { $0 > 0 }.max() ?? 0
        let distance = snapshot.travel.reduce(0.0) { $0 + max(0, $1.distanceMeters) }
        let weather = self.snapshot.weather
            .filter { context in
                context.isForecast != true && context.observedAt >= start && context.observedAt < end
            }
            .max { $0.observedAt < $1.observedAt }
        let memos = self.snapshot.memos.filter { $0.occurredAt >= start && $0.occurredAt < end }.count
        return Task(priority: .utility) { @concurrent [metrics] in
            return TaptionSealedDayBuilder.make(
                day: start,
                sealedAt: now,
                sourceFingerprint: snapshot.sourceFingerprint,
                categories: categories,
                metrics: metrics,
                steps: steps,
                distanceMeters: distance,
                readings: snapshot.readings,
                weather: weather,
                memoCount: memos,
                actualCount: snapshot.actuals.count,
                travelCount: snapshot.travel.count,
                placeCount: snapshot.places.count
            )
        }
    }

    /// 같은 자료로 완성한 과거 하루만 미리 보기와 재투영을 생략한다.
    struct HistoryReadAhead {
        let day: Date
        let generation: Int
        let revision: UInt64
        let rawRevision: UInt64
        let deletion: UInt64
        let zone: String
        let allowsMinutePreview: Bool
        let earlySource: HistorySourceRead?
        var minutePreview: Task<PlanDayDataSnapshot?, Never>? = nil
        let task: Task<PlanDayDataSnapshot?, Never>
    }

    func cancelHistoryReadAhead() {
        historyReadAhead?.minutePreview?.cancel()
        historyReadAhead?.task.cancel()
        historyReadAhead = nil
    }

    // 화면이 날짜 변경을 처리하는 동안 조회를 시작한다. 화면보다 먼저 끝난 결과는 한 번만 넘긴다.
    func beginHistoryReadAhead() {
        cancelHistoryReadAhead()
        let calendar = Calendar.autoupdatingCurrent
        let day = calendar.startOfDay(for: selectedDate)
        guard day < calendar.startOfDay(for: .now), isSceneActive, isBootstrapped,
              isHistoryComplete, !isAppLocked, acceptsDataMutation() else { return }
        let generation = selectedDateRefreshGeneration
        // 첫 조회의 날짜별 자료 추출은 화면 재평가 동안 독립 실행한다.
        let prefetch = startHistoryReadIfNeeded(for: day)
        let earlySource = prefetch.earlySource
        let earlyStamp = prefetch.earlyStamp
        let task = Task<PlanDayDataSnapshot?, Never>(priority: .userInitiated) { @MainActor [weak self] in
            defer {
                earlySource?.task.cancel()
                earlySource?.readings?.cancel()
                earlyStamp?.task.cancel()
            }
            guard let self, !Task.isCancelled else { return nil }
            #if BENCH
            MapHomePerfBench.stage("ahead_begin")
            defer { MapHomePerfBench.stage("ahead_finish") }
            #endif
            guard !Task.isCancelled, self.isSceneActive, !self.isAppLocked,
                  generation == self.selectedDateRefreshGeneration else { return nil }
            let result = await withTaskCancellationHandler {
                await self.planDayDataSnapshot(for: day, forceReload: false,
                    reuseVerifiedHistory: true, refreshRawReadings: true,
                    earlySource: earlySource, earlyStamp: earlyStamp)
            } onCancel: {
                earlySource?.task.cancel()
                earlySource?.readings?.cancel()
                earlyStamp?.task.cancel()
            }
            guard !Task.isCancelled, self.historyReadAhead?.generation == generation else { return nil }
            // 화면이 사라져 소비자가 없을 때도 하루치 원본을 붙잡지 않는다.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                if self?.historyReadAhead?.generation == generation {
                    self?.historyReadAhead?.minutePreview?.cancel()
                    self?.historyReadAhead = nil
                }
            }
            return result
        }
        #if DEBUG && targetEnvironment(simulator)
        let excludesMinutePreview = ProcessInfo.processInfo.arguments.contains("-benchNoMinutePreview")
        #else
        let excludesMinutePreview = false
        #endif
        let allowsMinutePreview = !excludesMinutePreview
            && dayLoadCoordinator?.hasPreview(for: day) != true
            && earlyStamp == nil
        historyReadAhead = HistoryReadAhead(day: day, generation: generation,
            revision: dayProjectionRevision, rawRevision: rawDataRevision(for: day),
            deletion: dataDeletionGeneration, zone: TimeZone.current.identifier,
            allowsMinutePreview: allowsMinutePreview, earlySource: earlySource,
            task: task)
    }

    func selectedMinuteHistoryPreview(for date: Date) async -> PlanDayDataSnapshot? {
        guard let read = historyReadAhead,
              Calendar.autoupdatingCurrent.isDate(read.day, inSameDayAs: date),
              read.allowsMinutePreview,
              read.generation == selectedDateRefreshGeneration,
              read.revision == dayProjectionRevision,
              read.rawRevision == rawDataRevision(for: date),
              read.deletion == dataDeletionGeneration,
              read.zone == TimeZone.current.identifier,
              isSceneActive, isBootstrapped, !isAppLocked, acceptsDataMutation(),
              Calendar.autoupdatingCurrent.isDate(date, inSameDayAs: selectedDate) else { return nil }
        let task: Task<PlanDayDataSnapshot?, Never>
        if let existing = read.minutePreview {
            task = existing
        } else {
            let created = Task(priority: .utility) { @MainActor [weak self] in
                await self?.minuteHistoryPreview(for: read.day, earlySource: read.earlySource)
            }
            if historyReadAhead?.generation == read.generation {
                historyReadAhead?.minutePreview = created
            }
            task = created
        }
        let preview = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled, historyReadAhead?.generation == read.generation,
              read.revision == dayProjectionRevision,
              read.rawRevision == rawDataRevision(for: date),
              read.deletion == dataDeletionGeneration,
              read.zone == TimeZone.current.identifier, !isAppLocked,
              Calendar.autoupdatingCurrent.isDate(date, inSameDayAs: selectedDate) else { return nil }
        return preview
    }

    func selectedHistorySnapshot(for date: Date) async -> PlanDayDataSnapshot? {
        guard let read = historyReadAhead, Calendar.autoupdatingCurrent.isDate(read.day, inSameDayAs: date) else { return nil }
        let snapshot = await read.task.value
        guard !Task.isCancelled, historyReadAhead?.task == read.task else { return nil }
        read.minutePreview?.cancel()
        historyReadAhead = nil
        if let result = snapshot, !read.task.isCancelled, isSceneActive, !isAppLocked,
           read.generation == selectedDateRefreshGeneration, read.revision == dayProjectionRevision,
           read.rawRevision == rawDataRevision(for: date), read.deletion == dataDeletionGeneration,
           read.zone == TimeZone.current.identifier, acceptsDataMutation(),
           result.sourceRevision == read.revision, result.isComplete {
            return result
        }
        return nil
    }

    @concurrent
    nonisolated private static func historyReadStamp(_ sensor: AppleSensorDataService?, database: PlanDayDatabase?,
                                                     revision: UInt64, zone: String) async -> PlanDayLoadCoordinator.ReadStamp? {
        guard let sensor else { return nil }
        async let watch = database?.changeStamp()
        do {
            let phone = try await sensor.changeStamp()
            return try await .init(sensor: phone, watch: watch, revision: revision, zone: zone)
        } catch { return nil }
    }

    func cachedPlanDayDataSnapshot(for date: Date) async -> PlanDayDataSnapshot? {
        let generation = dataDeletionGeneration
        guard acceptsDataMutation(), let dayLoadCoordinator else { return nil }
        let revision = dayProjectionRevision
        let result = await dayLoadCoordinator.cachedSnapshot(
            day: date,
            source: snapshot,
            sourceRevision: revision
        )
        guard generation == dataDeletionGeneration, revision == dayProjectionRevision, acceptsDataMutation() else {
            return nil
        }
        return result
    }

    private func indexedDaySource(_ source: TaptionDataSnapshot, for date: Date) async -> TaptionDataSnapshot {
        await Self.indexedSource(source, in: daySpan(containing: date), repository: repository)
    }

    nonisolated private static func indexedSource(_ source: TaptionDataSnapshot, in span: TimeSpan,
                                                 repository: any PlanDataRepository) async -> TaptionDataSnapshot {
        var value = source
        do {
            if let actuals = try await repository.actuals(in: span, matching: source.actuals) {
                value.actuals = actuals
            }
        } catch {
            // SQL 조회가 실패하면 정본의 하루 기록으로 계속 진행한다.
        }
        return PlanDayDataSnapshot.sourceForDay(value, in: span)
    }

    func daySpan(containing date: Date) -> TimeSpan {
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start)
            ?? start.addingTimeInterval(24 * 60 * 60)
        return TimeSpan(start: start, end: end)
    }

    func rawDataRevision(for date: Date) -> UInt64 {
        _ = rawDayRevisionSignal
        return rawDayRevisions[
            Calendar.autoupdatingCurrent.startOfDay(for: date)
        ] ?? 0
    }

    func daySourceFingerprint(for date: Date) -> String? {
        let span = daySpan(containing: date)
        if let cached = daySourceFingerprintCache.value(for: span),
           cached.revision == dayProjectionRevision {
            return cached.value
        }
        let value = PlanDayDataSnapshot.sourceFingerprint(
            date: span.start,
            source: snapshot
        )
        daySourceFingerprintCache.insert((dayProjectionRevision, value), for: span)
        return value
    }

    private func startHistoryReadIfNeeded(for day: Date) -> (earlySource: HistorySourceRead?, earlyStamp: HistoryStampRead?) {
        guard !MapHomeDayPreview.usesLegacyDateLoad, let dayLoadCoordinator else { return (nil, nil) }
        let span = daySpan(containing: day)
        let revision = dayProjectionRevision
        let zone = TimeZone.current.identifier
        let cached = daySourceFingerprintCache.value(for: span)
        let fingerprint = cached?.revision == revision ? cached?.value : nil
        // 완성본이 있으면 DB 표식 조회를 화면 재평가와 겹쳐 시작한다. 달라졌으면 본 조회에서 원본을 다시 읽는다.
        if let fingerprint, dayLoadCoordinator.hasHistoryCandidate(day: day, fingerprint: fingerprint,
                                                                    revision: revision, zone: zone) {
            let stampTask = Self.startHistoryStamp(sensorService, dayDatabase, revision: revision, zone: zone)
            return (nil, HistoryStampRead(revision: revision, zone: zone, task: stampTask))
        }
        let task = Self.startHistoryRead(snapshot, span: span, repository: repository, fingerprint: fingerprint)
        let raw = Self.startHistorySensors(span, sensorService, dayDatabase, snapshot.photos, revision, zone)
        return (HistorySourceRead(span: span, revision: revision, zone: zone, task: task, readings: raw), nil)
    }

    @concurrent
    nonisolated private static func resolveHistoryStamp(
        _ sensor: AppleSensorDataService?, database: PlanDayDatabase?, revision: UInt64, zone: String,
        earlyStampTask: Task<PlanDayLoadCoordinator.ReadStamp?, Never>?
    ) async -> PlanDayLoadCoordinator.ReadStamp? {
        if let earlyStampTask { return await earlyStampTask.value }
        return await historyReadStamp(sensor, database: database, revision: revision, zone: zone)
    }

    @concurrent
    nonisolated private static func resolveDaySource(
        earlySourceTask: Task<(snapshot: TaptionDataSnapshot, fingerprint: String?), Never>?, span: TimeSpan,
        input: TaptionDataSnapshot, repository: any PlanDataRepository, cachedFingerprint: String?
    ) async -> (snapshot: TaptionDataSnapshot, fingerprint: String?) {
        if let earlySourceTask { return await earlySourceTask.value }
        return await indexedDaySource(input, in: span, repository: repository, cachedFingerprint: cachedFingerprint)
    }

    nonisolated private static func startHistoryStamp(
        _ sensor: AppleSensorDataService?, _ database: PlanDayDatabase?, revision: UInt64, zone: String
    ) -> Task<PlanDayLoadCoordinator.ReadStamp?, Never> {
        Task(priority: .userInitiated) { await historyReadStamp(sensor, database: database, revision: revision, zone: zone) }
    }

    // 센서 조회 전에 읽은 DB 표식이 본 조회와 같을 때만 선택 날짜의 원본을 넘긴다.
    nonisolated private static func startHistorySensors(
        _ span: TimeSpan, _ sensor: AppleSensorDataService?, _ database: PlanDayDatabase?,
        _ photos: [PhotoMoment], _ revision: UInt64, _ zone: String
    ) -> Task<(PlanDayLoadCoordinator.ReadStamp?, SensorReadingsLoadResult?), Never> {
        Task(priority: .userInitiated) {
            guard let stamp = await historyReadStamp(sensor, database: database, revision: revision, zone: zone),
                  !Task.isCancelled else { return (nil, nil) }
            let readings = await mergedDayReadings(in: span, sensorService: sensor, database: database, photos: photos)
            return (stamp, readings)
        }
    }

    nonisolated private static func startHistoryRead(
        _ input: TaptionDataSnapshot, span: TimeSpan, repository: any PlanDataRepository, fingerprint: String?
    ) -> Task<(snapshot: TaptionDataSnapshot, fingerprint: String?), Never> {
        Task(priority: .userInitiated) {
            await indexedDaySource(input, in: span, repository: repository, cachedFingerprint: fingerprint)
        }
    }

    @concurrent
    nonisolated private static func indexedDaySource(
        _ source: TaptionDataSnapshot, in span: TimeSpan, repository: any PlanDataRepository, cachedFingerprint: String?
    ) async -> (snapshot: TaptionDataSnapshot, fingerprint: String?) {
        let value = await indexedSource(source, in: span, repository: repository)
        if let cachedFingerprint { return (value, cachedFingerprint) }
        let fingerprint = try? PlanDayDataSnapshot.fingerprintOfDaySource(value,
            cancellationCheck: { try Task.checkCancellation() })
        return (value, fingerprint)
    }

    // 사진의 즐겨찾기·연결 대상 변경은 경로와 무관하다. 시각을 옮기면 양쪽 날짜를 갱신한다.
    func invalidatePhotoLocations(from old: [PhotoMoment], to new: [PhotoMoment]) {
        struct Fix: Hashable {
            let id: String
            let time: Date
            let point: GeoPoint

            init?(_ photo: PhotoMoment) {
                guard !photo.isHiddenFromTimeline, let location = photo.location else { return nil }
                id = photo.id
                time = photo.capturedAt
                point = location
            }
        }
        let calendar = Calendar.autoupdatingCurrent
        let changed = Set(old.compactMap(Fix.init)).symmetricDifference(new.compactMap(Fix.init))
        let days = Set(changed.map { calendar.startOfDay(for: $0.time) })
        guard !days.isEmpty else { return }
        if let read = historyReadAhead, days.contains(read.day) { cancelHistoryReadAhead() }
        for day in days {
            photoRouteRevisions[day, default: 0] &+= 1
            rawDayRevisions[day, default: 0] &+= 1
            dayLoadCoordinator?.invalidate(day: day, discardPreview: true)
        }
        rawDayRevisionSignal &+= 1
    }

    func invalidateRawDays(_ dates: [Date]) {
        let calendar = Calendar.autoupdatingCurrent
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        guard !days.isEmpty else { return }
        if let read = historyReadAhead, days.contains(read.day) { cancelHistoryReadAhead() }
        for day in days {
            rawDayRevisions[day, default: 0] &+= 1
            dayLoadCoordinator?.invalidate(day: day)
        }
        rawDayRevisionSignal &+= 1
    }

    func sensorReadings(in span: TimeSpan) async -> [SensorReading] {
        let calendar = Calendar.autoupdatingCurrent
        let dayStart = calendar.startOfDay(for: span.start)
        if dayLoadCoordinator != nil,
           let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart),
           span.start == dayStart,
           span.end == dayEnd {
            return await planDayDataSnapshot(
                for: dayStart,
                forceReload: false
            ).readings
        }
        return await sensorReadingsLoadResult(in: span).readings
    }

    func photoBackfillReadings(
        in span: TimeSpan,
        existingReadings: [SensorReading]
    ) -> [SensorReading] {
        Self.photoBackfillReadings(in: span, existingReadings: existingReadings, photos: snapshot.photos)
    }

    nonisolated static func photoBackfillReadings(
        in span: TimeSpan, existingReadings: [SensorReading], photos: [PhotoMoment]
    ) -> [SensorReading] {
        let dayPhotos = photos.filter {
            span.start <= $0.capturedAt && $0.capturedAt < span.end
                && $0.location != nil
                && !$0.isHiddenFromTimeline
        }
        guard !dayPhotos.isEmpty else { return [] }
        let locationGap: TimeInterval = 5 * 60
        // 사진마다 그날 위치 전체를 훑지 않게 시각을 정렬해 두고 가까운 것만 본다(PRF1211A01).
        var existingLocationTimes: [Date] = []
        var ordered = true
        for i in existingReadings.indices where existingReadings[i].point != nil {
            let stamp = existingReadings[i].timestamp
            guard RouteTimelineTimestamp.isValid(stamp) else { continue }
            if let last = existingLocationTimes.last, stamp < last { ordered = false }
            existingLocationTimes.append(stamp)
        }
        if !ordered { existingLocationTimes.sort() }
        func hasLocation(near date: Date) -> Bool {
            let lower = date.addingTimeInterval(-locationGap)
            var low = 0, high = existingLocationTimes.count
            while low < high {
                let middle = (low + high) / 2
                if existingLocationTimes[middle] < lower { low = middle + 1 } else { high = middle }
            }
            return low < existingLocationTimes.count && existingLocationTimes[low] <= date.addingTimeInterval(locationGap)
        }
        return dayPhotos
            .filter { photo in !hasLocation(near: photo.capturedAt) }
            .map { photo in
                SensorReading(
                    id: UUID(),
                    timestamp: photo.capturedAt,
                    point: photo.location,
                    motion: .stationary,
                    motionConfidence: .low,
                    gpsAvailable: false,
                    watchWorkoutKind: "사진 위치"
                )
            }
    }

    func hasPhotoLocations(in span: TimeSpan) -> Bool {
        snapshot.photos.contains {
            span.start <= $0.capturedAt && $0.capturedAt < span.end
                && $0.location != nil
                && !$0.isHiddenFromTimeline
        }
    }
}
