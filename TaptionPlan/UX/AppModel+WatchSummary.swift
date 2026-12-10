import Foundation
import TaptionPlanCore

extension AppModel {
    func noteAppleWatchDataReceived(
        _ kinds: Set<AppleWatchDataKind>,
        measuredAt: Date,
        receivedAt: Date = .now,
        requestID: String? = nil
    ) {
        guard !kinds.isEmpty else { return }
        let hadPendingRequest = appleWatchDataSyncRequestedAt != nil
        let receipt = appleWatchDataReceiptStore.record(
            kinds,
            measuredAt: measuredAt,
            receivedAt: receivedAt
        )
        let latestDataAt = receipt.latestDataAt
        if appleWatchLastDataReceivedAt != latestDataAt {
            appleWatchLastDataReceivedAt = latestDataAt
        }
        let clearedPendingRequest: Bool
        if let requestedAt = appleWatchDataSyncRequestedAt,
           AppleWatchDataSyncReceiptPolicy.satisfiesPendingRequest(
               requestedAt: requestedAt,
               expectedRequestID: appleWatchDataSyncRequestID,
               receivedRequestID: requestID,
               measuredAt: measuredAt,
               receivedAt: receivedAt
           ) {
            appleWatchDataSyncRequestedAt = nil
            appleWatchDataSyncRequestID = nil
            appleWatchDataSyncRequestStatus = nil
            clearedPendingRequest = true
        } else {
            clearedPendingRequest = false
        }
        let recentKinds = receipt.recentKinds(at: receivedAt)
        if appleWatchReceivedDataKinds != recentKinds {
            appleWatchReceivedDataKinds = recentKinds
        }
        TaptionDiagnosticsLog.record(
            "watch_receipt_recorded",
            fields: [
                "kinds": kinds.map(\.rawValue).sorted().joined(separator: ","),
                "measured_at": String(measuredAt.timeIntervalSince1970),
                "received_at": String(receivedAt.timeIntervalSince1970),
                "latest_received_at": receipt.latestDataAt.map {
                    String($0.timeIntervalSince1970)
                } ?? "none",
                "pending_before": String(hadPendingRequest),
                "pending_cleared": String(clearedPendingRequest),
                "request_id": requestID ?? "none",
                "pending_after": String(
                    appleWatchDataSyncRequestedAt != nil
                ),
                "recent_kinds": recentKinds.map(\.rawValue)
                    .sorted().joined(separator: ","),
            ]
        )
    }

    func applyWatchAccelerationChunk(
        _ chunk: TaptionWatchAccelerationChunk,
        receivedAt: Date,
        requestID: String?
    ) async -> Bool {
        let deletionCutoff = TaptionDataDeletionFence.cutoff()
        guard let chunk = chunk.retainingData(
            after: deletionCutoff,
            receivedAt: receivedAt
        ) else {
            return deletionCutoff.map { cutoff in
                chunk.endedAt <= cutoff
                    || chunk.samples.allSatisfy { $0.capturedAt <= cutoff }
            } ?? false
        }
        guard acceptsDataMutation(capturedAt: chunk.endedAt) else { return false }
        activeDataMutationCount += 1
        defer { activeDataMutationCount -= 1 }
        TaptionDiagnosticsLog.record(
            "watch_acceleration_chunk_apply_started",
            fields: [
                "chunk": chunk.id.uuidString,
                "samples": String(chunk.samples.count),
                "start": String(chunk.startedAt.timeIntervalSince1970),
                "end": String(chunk.endedAt.timeIntervalSince1970),
                "received_at": String(receivedAt.timeIntervalSince1970),
                "request_id": requestID ?? "none",
            ]
        )
        var storedInDayDatabase = false
        if let dayDatabase {
            do {
                try await dayDatabase.recordWatchAccelerationChunk(chunk)
                storedInDayDatabase = true
                TaptionDiagnosticsLog.record(
                    "watch_acceleration_day_database_recorded",
                    fields: ["chunk": chunk.id.uuidString]
                )
            } catch {
                TaptionDiagnosticsLog.record(
                    "watch_acceleration_day_database_failed",
                    level: .error,
                    fields: TaptionDiagnosticError.fields(for: error).merging([
                        "chunk": chunk.id.uuidString,
                    ]) { _, new in new }
                )
            }
        }
        guard storedInDayDatabase else {
            TaptionDiagnosticsLog.record(
                "watch_acceleration_persistence_failed",
                level: .error,
                fields: ["chunk": chunk.id.uuidString]
            )
            return false
        }
        noteAppleWatchDataReceived(
            [.motion],
            measuredAt: chunk.endedAt,
            receivedAt: receivedAt,
            requestID: requestID
        )
        invalidateRawDays([chunk.startedAt, chunk.endedAt])
        TaptionDiagnosticsLog.record(
            "watch_acceleration_chunk_applied",
            fields: [
                "chunk": chunk.id.uuidString,
                "samples": String(chunk.samples.count),
            ]
        )
        guard acceptsDataMutation(capturedAt: chunk.endedAt) else { return true }
        scheduleSensorAnalysis(
            containing: chunk.startedAt,
            immediately: chunk.isFinal
        )
        if !Calendar.autoupdatingCurrent.isDate(
            chunk.startedAt,
            inSameDayAs: chunk.endedAt
        ) {
            scheduleSensorAnalysis(
                containing: chunk.endedAt,
                immediately: chunk.isFinal
            )
        }
        return true
    }

    func applyWatchSensorSummary(
        _ summary: TaptionWatchSensorSummary,
        receivedAt: Date,
        requestID: String?
    ) async -> Bool {
        let deletionCutoff = TaptionDataDeletionFence.cutoff()
        guard let summary = summary.retainingData(
            after: deletionCutoff,
            receivedAt: receivedAt
        ) else {
            return deletionCutoff.map {
                summary.startedAt <= $0 || summary.endedAt <= $0
            } ?? false
        }
        guard acceptsDataMutation(capturedAt: summary.endedAt) else {
            return false
        }
        activeDataMutationCount += 1
        defer { activeDataMutationCount -= 1 }
        do {
            try await restoreWatchSummaryHighWaterIfNeeded(for: summary)
        } catch {
            return false
        }
        let version = Self.watchSummaryVersion(summary)
        let previousVersion = latestWatchSummaryVersion[summary.sessionID]
        let appliedVersion = appliedWatchSummaryVersion[summary.sessionID]
        if previousVersion.map({ version < $0 }) ?? false {
            return await applyOlderWatchSummary(
                summary, version: version, previousVersion: previousVersion,
                appliedVersion: appliedVersion, receivedAt: receivedAt, requestID: requestID
            )
        }
        if appliedVersion.map({ version <= $0 }) ?? false {
            return await keepAlreadyAppliedWatchSummary(summary, version: version)
        }
        latestWatchSummaryVersion[summary.sessionID] = version
        if summary.isFinal {
            finalizedWatchSummarySessionIDs.insert(summary.sessionID)
        }
        let dataKinds = Self.watchSummaryDataKinds(summary)
        recordWatchSummaryApplyStarted(summary, dataKinds: dataKinds)
        guard await storeWatchSummaryInDayDatabase(summary) else {
            rollBackUnstoredWatchSummary(summary, version: version, previousVersion: previousVersion)
            return false
        }
        Self.persistWatchSummaryHighWater(version, for: summary.sessionID)
        guard latestWatchSummaryVersion[summary.sessionID] == version else {
            return false
        }
        noteAppleWatchDataReceived(
            dataKinds,
            measuredAt: summary.endedAt,
            receivedAt: receivedAt,
            requestID: requestID
        )
        noteWatchSummaryHeartRate(summary)
        updateWatchTrackingSession(from: summary)
        await archiveRawDeviceData(
            source: .appleWatch,
            kind: "watch-sensor-summary",
            payload: summary,
            capturedAt: summary.endedAt
        )
        guard acceptsDataMutation(capturedAt: summary.endedAt),
              isCurrentWatchSummary(summary, version: version)
        else { return false }
        forEachWatchSummaryDay(summary) { dayLoadCoordinator?.invalidate(day: $0) }
        return await mergeWatchSummaryIntoRecords(summary, version: version)
    }

    /// 이미 받은 것보다 오래된 요약. 원본만 남기고, 최신 요약이 아직 적용되지 않았으면 그것을 다시 적용한다.
    private func applyOlderWatchSummary(
        _ summary: TaptionWatchSensorSummary,
        version: WatchSummaryVersion,
        previousVersion: WatchSummaryVersion?,
        appliedVersion: WatchSummaryVersion?,
        receivedAt: Date,
        requestID: String?
    ) async -> Bool {
        guard await persistWatchSummaryForDelivery(summary) else {
            return false
        }
        guard await persistWatchSummaryReadings(summary),
              acceptsDataMutation(capturedAt: summary.endedAt) else {
            return false
        }
        Self.persistWatchSummaryHighWater(version, for: summary.sessionID)
        if let previousVersion,
           appliedVersion.map({ $0 < previousVersion }) ?? true {
            let latest: TaptionWatchSensorSummary?
            do {
                latest = try await latestPersistedWatchSummary(
                    for: summary.sessionID
                )
            } catch {
                return false
            }
            guard let latest,
                  Self.watchSummaryVersion(latest) == previousVersion else {
                return false
            }
            return await applyWatchSensorSummary(
                latest,
                receivedAt: receivedAt,
                requestID: requestID
            )
        }
        return true
    }

    /// 이미 적용한 요약이 다시 왔다. 원본만 다시 남기고 기록은 건드리지 않는다.
    private func keepAlreadyAppliedWatchSummary(
        _ summary: TaptionWatchSensorSummary,
        version: WatchSummaryVersion
    ) async -> Bool {
        guard await persistWatchSummaryForDelivery(summary),
              await persistWatchSummaryReadings(summary),
              acceptsDataMutation(capturedAt: summary.endedAt) else {
            return false
        }
        Self.persistWatchSummaryHighWater(version, for: summary.sessionID)
        return true
    }

    /// 요약에 든 자료 종류. 연결 상태 화면이 「무엇을 받았는지」로 쓴다.
    static func watchSummaryDataKinds(_ summary: TaptionWatchSensorSummary) -> Set<AppleWatchDataKind> {
        var dataKinds: Set<AppleWatchDataKind> = [.motion, .activity]
        if summary.latestHeartRate != nil
            || summary.averageHeartRate != nil
            || summary.maximumHeartRate != nil {
            dataKinds.insert(.heartRate)
        }
        if !(summary.routePoints ?? []).isEmpty {
            dataKinds.insert(.route)
        }
        return dataKinds
    }

    private func recordWatchSummaryApplyStarted(
        _ summary: TaptionWatchSensorSummary,
        dataKinds: Set<AppleWatchDataKind>
    ) {
        TaptionDiagnosticsLog.record(
            "watch_sensor_summary_apply_started",
            fields: [
                "sequence": String(summary.sequence),
                "samples": String(summary.accelerometerSampleCount),
                "final": String(summary.isFinal),
                "ambient": String(summary.isAmbient == true),
                "has_route": String(!(summary.routePoints ?? []).isEmpty),
                "data_kinds": dataKinds.map(\.rawValue)
                    .sorted().joined(separator: ","),
            ]
        )
    }

    /// 하루 데이터베이스에 원본 요약을 남긴다. 데이터베이스가 없거나 실패하면 거짓.
    private func storeWatchSummaryInDayDatabase(_ summary: TaptionWatchSensorSummary) async -> Bool {
        guard let dayDatabase else { return false }
        do {
            try await dayDatabase.recordWatchSummary(summary)
            TaptionDiagnosticsLog.record(
                "watch_day_database_merge_succeeded",
                fields: ["sequence": String(summary.sequence)]
            )
            return true
        } catch {
            TaptionDiagnosticsLog.record(
                "watch_day_database_merge_failed",
                level: .error,
                fields: TaptionDiagnosticError.fields(for: error).merging([
                    "sequence": String(summary.sequence),
                ]) { _, new in new }
            )
            return false
        }
    }

    /// 원본을 못 남긴 요약은 받지 않은 것으로 되돌린다. 그 사이 더 새 요약이 왔으면 그대로 둔다.
    private func rollBackUnstoredWatchSummary(
        _ summary: TaptionWatchSensorSummary,
        version: WatchSummaryVersion,
        previousVersion: WatchSummaryVersion?
    ) {
        if acceptsDataMutation(capturedAt: summary.endedAt) {
            userFacingError = AppLanguagePreference.text(
                korean: "Apple Watch 센서 기록을 저장하지 못했습니다.",
                english: "Could not save Apple Watch sensor records."
            )
        }
        if latestWatchSummaryVersion[summary.sessionID] == version {
            latestWatchSummaryVersion[summary.sessionID] = previousVersion
            if summary.isFinal {
                finalizedWatchSummarySessionIDs.remove(summary.sessionID)
            }
        }
        TaptionDiagnosticsLog.record(
            "watch_sensor_summary_persistence_failed",
            level: .error,
            fields: [
                "session": summary.sessionID.uuidString,
                "sequence": String(summary.sequence),
            ]
        )
    }

    private func noteWatchSummaryHeartRate(_ summary: TaptionWatchSensorSummary) {
        if let heartRate = summary.latestHeartRate,
           heartRate.isFinite, heartRate > 0 {
            latestHeartRate = heartRate
            latestHeartRateUpdatedAt = summary.endedAt
        }
    }

    /// 운동 요약이 오면 Watch 추적 세션을 열고, 마지막 요약이 오면 닫는다. 평상시 요약은 세션을 열지 않는다.
    private func updateWatchTrackingSession(from summary: TaptionWatchSensorSummary) {
        if summary.isFinal {
            if activeTrackingSession?.id == summary.sessionID {
                activeTrackingSession = nil
                trackingSessionWasRecovered = false
                liveRouteState.session = nil
                TrackingSessionRecoveryStore.clear()
                lastTrackingSessionRecoveryPersistAt = nil
            }
        } else if summary.isAmbient != true,
                  activeTrackingSession == nil {
            let kind: TrackingKind = summary.workoutKind == .running
                ? .running
                : .walking
            let session = TrackingSession(
                id: summary.sessionID,
                kind: kind,
                startedAt: summary.startedAt,
                linkedPlanID: summary.linkedPlanID,
                sourceDevice: .appleWatch,
                iPhoneActive: false,
                watchActive: true,
                wasAutomaticallyDetected: false
            )
            activeTrackingSession = session
            liveRouteState = LiveRouteState(
                session: session,
                readings: [],
                lastUpdatedAt: summary.endedAt
            )
            TrackingSessionRecoveryStore.save(session)
            lastTrackingSessionRecoveryPersistAt = summary.endedAt
        }
    }

    /// 요약이 걸친 날마다 한 번씩(시작 날, 끝 날이 다르면 끝 날도).
    private func forEachWatchSummaryDay(
        _ summary: TaptionWatchSensorSummary,
        _ body: (Date) -> Void
    ) {
        body(summary.startedAt)
        if !Calendar.autoupdatingCurrent.isDate(
            summary.startedAt,
            inSameDayAs: summary.endedAt
        ) {
            body(summary.endedAt)
        }
    }

    /// 배운 행동·제안을 반영해 기록에 넣고, 저장이 끝나면 적용 표시를 남긴다.
    private func mergeWatchSummaryIntoRecords(
        _ summary: TaptionWatchSensorSummary,
        version: WatchSummaryVersion
    ) async -> Bool {
        let homeWindow = watchSummaryHomeWindow(summary)
        let atHome = homeWindow != nil
        let resolution = WatchActivityPersonalizationEngine.resolve(
            summary,
            atHome: atHome,
            learnedSamples: WatchActivityLearningStore.read()
        )
        let interpretedSummary = Self.interpretedWatchSummary(summary, learned: resolution.learnedBehavior)
        updateWatchActivitySuggestion(resolution, for: summary)
        if summary.isAmbient != true {
            guard await persistWatchSummaryReadings(summary),
                  acceptsDataMutation(capturedAt: summary.endedAt),
                  isCurrentWatchSummary(summary, version: version) else {
                return false
            }
        }
        let vitals = await watchChunkVitals(for: [summary], atHome: atHome)[WatchChunkVitals.key(for: summary)]
        guard acceptsDataMutation(capturedAt: summary.endedAt),
              isCurrentWatchSummary(summary, version: version) else {
            return false
        }
        if resolution.suggestion == nil {
            let linkedPlan = summary.linkedPlanID.flatMap { planID in
                snapshot.plans.first { $0.id == planID }
            }
            // 모아서 한 번만 쓴다. 쓸 때마다 전체 기록을 견주고 화면에 알린다(PRF1211A03).
            var actuals = AppleWatchSensorActivityEngine.upserting(
                interpretedSummary,
                into: snapshot.actuals,
                linkedPlan: linkedPlan,
                atHome: atHome,
                homeWindow: homeWindow,
                vitals: vitals
            )
            actuals = WatchHomeWindow.trimmingAwayFromHome(actuals, away: awayFromHomeSpans(), asOf: Date())
            snapshot.actuals = ActualRecordSuppressionEngine.visibleRecords(
                from: actuals,
                suppressedIDs: snapshot.settings.suppressedActualIDs
            )
        } else {
            removeWatchRecordsAwaitingAnswer(for: summary)
            snapshot.actuals = ActualRecordSuppressionEngine.visibleRecords(
                from: snapshot.actuals,
                suppressedIDs: snapshot.settings.suppressedActualIDs
            )
        }
        // 적용 표시·응답(ack)은 이 저장이 끝나야 한다. 진행 중인 다른 저장에 합쳐 미루면 적용이 실패로 끝나
        // 재전송 때까지 응답하지 못한다. 강제 저장도 앞선 쓰기 뒤에 줄을 선다(REV1117A03).
        guard await persistDeviceLocalSnapshot(force: true) else { return false }
        guard acceptsDataMutation(capturedAt: summary.endedAt),
              isCurrentWatchSummary(summary, version: version) else {
            return false
        }
        markWatchSummaryApplied(version, for: summary.sessionID)
        forEachWatchSummaryDay(summary) {
            scheduleSensorAnalysis(containing: $0, immediately: summary.isFinal)
        }
        return true
    }

    /// 사용자가 가르친 행동이 있으면 요약의 행동·근거를 그것으로 바꾼다.
    static func interpretedWatchSummary(
        _ summary: TaptionWatchSensorSummary,
        learned: WatchBehaviorInference?
    ) -> TaptionWatchSensorSummary {
        var interpretedSummary = summary
        if let learned {
            interpretedSummary.behavior = learned.kind
            interpretedSummary.behaviorConfidenceScore = learned.confidenceScore
            interpretedSummary.behaviorEvidence = Array(Set(
                (summary.behaviorEvidence ?? []) + learned.evidence
            )).sorted()
            interpretedSummary.behaviorModelVersion = learned.modelVersion
        }
        return interpretedSummary
    }

    /// 물어볼 후보가 생기면 합쳐 두고, 배운 행동이 있거나 그 세션이 끝나면 지운다. 바뀌면 Watch에 알린다.
    private func updateWatchActivitySuggestion(
        _ resolution: WatchActivityResolution,
        for summary: TaptionWatchSensorSummary
    ) {
        let previousSuggestion = pendingWatchActivitySuggestion
        if let suggestion = resolution.suggestion {
            pendingWatchActivitySuggestion = mergingWatchSuggestion(suggestion)
        } else if resolution.learnedBehavior != nil
                    || (pendingWatchActivitySuggestion?.sensorSessionID
                        == summary.sessionID && summary.isFinal) {
            pendingWatchActivitySuggestion = nil
        }
        if previousSuggestion != pendingWatchActivitySuggestion {
            publishWatchPayload()
        }
    }

    /// 답변 전에는 후보를 최종 활동으로 보이지 않는다. 원시 센서와 요약 아카이브는 앞에서 이미 보존했다.
    /// 평상시 세션은 며칠을 잇는다. 이번 묶음과 겹치는 기록만 내린다(WSN1112A01).
    private func removeWatchRecordsAwaitingAnswer(for summary: TaptionWatchSensorSummary) {
        let pendingSpan = summary.isAmbient == true
            ? TimeSpan(start: summary.startedAt, end: max(summary.startedAt, summary.endedAt))
            : nil
        snapshot.actuals.removeAll { actual in
            guard actual.source == .appleWatch, !actual.manuallyCorrected,
                  actual.id == summary.sessionID
                    || actual.sensorChunkID == summary.sessionID else {
                return false
            }
            guard let pendingSpan, actual.id != summary.sessionID else {
                return true
            }
            return actual.span(asOf: pendingSpan.end)
                .intersection(with: pendingSpan) != nil
        }
    }

    private func persistWatchSummaryReadings(
        _ summary: TaptionWatchSensorSummary
    ) async -> Bool {
        guard summary.isAmbient != true, let sensorService else { return true }
        let routePoints = summary.routePoints ?? []
        let watchAccelerationAverageG = summary.accelerometerAverageG.map {
            SensorVector3(x: $0.x, y: $0.y, z: $0.z)
        }
        let routeSpeeds = routePoints.compactMap(\.speedMetersPerSecond)
            .filter { $0.isFinite && $0 >= 0 }
        let routeAverageSpeed = routeSpeeds.isEmpty
            ? nil
            : routeSpeeds.reduce(0, +) / Double(routeSpeeds.count)
        let behavior = summary.behavior.map {
            WatchBehaviorInference(
                kind: $0,
                confidenceScore: summary.behaviorConfidenceScore ?? 0.5,
                evidence: summary.behaviorEvidence ?? [],
                modelVersion: summary.behaviorModelVersion
                    ?? WatchBehaviorClassifier.rulesVersion
            )
        } ?? WatchBehaviorClassifier.classify(
            WatchBehaviorInput(
                workoutKind: summary.workoutKind,
                duration: summary.endedAt.timeIntervalSince(
                    summary.startedAt
                ),
                accelerometerSampleCount: summary.accelerometerSampleCount,
                accelerometerStandardDeviationG:
                    summary.accelerometerStandardDeviationG,
                accelerometerMeanJerkGPerSecond:
                    summary.accelerometerMeanJerkGPerSecond,
                peakAccelerationG: summary.peakAccelerationG,
                peakRotationRateRadiansPerSecond:
                    summary.peakRotationRateRadiansPerSecond,
                steps: summary.stepCount,
                distanceMeters: summary.distanceMeters,
                floorsAscended: summary.floorsAscended,
                floorsDescended: summary.floorsDescended,
                averageHeartRate: summary.averageHeartRate,
                gpsAverageSpeedMetersPerSecond: routeAverageSpeed,
                gpsAvailable: !routePoints.isEmpty,
                gpsLossRatio: routePoints.isEmpty ? 1 : 0
            )
        )
        let watchMotion: MotionKind = switch behavior.kind {
        case .running: .running
        case .walking, .stairsUp, .stairsDown: .walking
        case .cycling: .cycling
        case .automotive, .publicTransit, .subway: .automotive
        case .stationary, .standing, .sitting, .lying, .elevator,
             .exercise, .brushingTeeth, .eating, .typing, .housework,
             .showering,
             .sleep, .unknown:
            .stationary
        }
        let behaviorSegments = summary.behaviorSegments ?? []
        func behaviorAt(_ date: Date) -> WatchBehaviorInference {
            guard let segment = behaviorSegments.first(where: {
                $0.startedAt <= date && date < $0.endedAt
            }) else { return behavior }
            return WatchBehaviorInference(
                kind: segment.behavior,
                confidenceScore: segment.confidenceScore,
                evidence: segment.evidence,
                modelVersion: segment.modelVersion
            )
        }
        func motionKind(for inference: WatchBehaviorInference) -> MotionKind {
            switch inference.kind {
            case .running: .running
            case .walking, .stairsUp, .stairsDown: .walking
            case .cycling: .cycling
            case .automotive, .publicTransit, .subway: .automotive
            default: .stationary
            }
        }
        var readings = routePoints.enumerated().map { offset, point in
            let pointBehavior = behaviorAt(point.capturedAt)
            return SensorReading(
                id: point.id,
                timestamp: point.capturedAt,
                point: GeoPoint(
                    latitude: point.latitude,
                    longitude: point.longitude,
                    altitude: point.altitude,
                    horizontalAccuracy: point.horizontalAccuracy,
                    verticalAccuracy: point.verticalAccuracy
                ),
                speedMetersPerSecond: point.speedMetersPerSecond,
                courseDegrees: point.courseDegrees,
                motion: motionKind(for: pointBehavior),
                motionConfidence: ConfidenceLevel(
                    score: pointBehavior.confidenceScore
                ),
                relativeAltitudeMeters: summary.relativeAltitudeMeters,
                pressureKilopascals: summary.pressureKilopascals,
                altimeterSessionID: summary.sessionID,
                floorsAscended: summary.floorsAscended,
                floorsDescended: summary.floorsDescended,
                stepCount: summary.stepCount,
                walkingRunningDistanceMeters: summary.distanceMeters,
                watchAccelerationAverageG: watchAccelerationAverageG,
                watchAccelerationStandardDeviationG:
                    summary.accelerometerStandardDeviationG,
                watchAccelerationMeanJerkGPerSecond:
                    summary.accelerometerMeanJerkGPerSecond,
                gpsAvailable: true,
                watchWorkoutKind: summary.workoutKind.rawValue,
                behavior: pointBehavior.kind.rawValue,
                behaviorConfidenceScore: pointBehavior.confidenceScore,
                behaviorEvidence: pointBehavior.evidence,
                behaviorModelVersion: pointBehavior.modelVersion,
                trackingSessionID: summary.sessionID,
                trackingKind: summary.workoutKind == .running
                    ? .running
                    : .walking,
                sourceDevice: .appleWatch,
                sequence: summary.sequence * 10_000 + offset,
                trackingSessionEnded: false
            )
        }
        if readings.isEmpty,
           summary.accelerometerSampleCount > 0,
           !summary.isFinal {
            readings.append(
                SensorReading(
                    id: summary.fallbackReadingID,
                    timestamp: summary.endedAt,
                    motion: watchMotion,
                    motionConfidence: .medium,
                    relativeAltitudeMeters: summary.relativeAltitudeMeters,
                    pressureKilopascals: summary.pressureKilopascals,
                    altimeterSessionID: summary.sessionID,
                    floorsAscended: summary.floorsAscended,
                    floorsDescended: summary.floorsDescended,
                    stepCount: summary.stepCount,
                    walkingRunningDistanceMeters: summary.distanceMeters,
                    watchAccelerationAverageG: watchAccelerationAverageG,
                    watchAccelerationStandardDeviationG:
                        summary.accelerometerStandardDeviationG,
                    watchAccelerationMeanJerkGPerSecond:
                        summary.accelerometerMeanJerkGPerSecond,
                    gpsAvailable: false,
                    watchWorkoutKind: summary.workoutKind.rawValue,
                    behavior: behavior.kind.rawValue,
                    behaviorConfidenceScore: behavior.confidenceScore,
                    behaviorEvidence: behavior.evidence,
                    behaviorModelVersion: behavior.modelVersion,
                    trackingSessionID: summary.sessionID,
                    trackingKind: summary.workoutKind == .running
                        ? .running
                        : .walking,
                    sourceDevice: .appleWatch,
                    sequence: summary.sequence * 10_000,
                    trackingSessionEnded: summary.isFinal
                )
            )
        }
        if summary.isFinal {
            readings.append(
                SensorReading(
                    id: summary.sessionID,
                    timestamp: summary.endedAt,
                    motion: watchMotion,
                    motionConfidence: ConfidenceLevel(
                        score: behavior.confidenceScore
                    ),
                    relativeAltitudeMeters: summary.relativeAltitudeMeters,
                    pressureKilopascals: summary.pressureKilopascals,
                    altimeterSessionID: summary.sessionID,
                    floorsAscended: summary.floorsAscended,
                    floorsDescended: summary.floorsDescended,
                    stepCount: summary.stepCount,
                    walkingRunningDistanceMeters: summary.distanceMeters,
                    watchAccelerationAverageG: watchAccelerationAverageG,
                    watchAccelerationStandardDeviationG:
                        summary.accelerometerStandardDeviationG,
                    watchAccelerationMeanJerkGPerSecond:
                        summary.accelerometerMeanJerkGPerSecond,
                    gpsAvailable: false,
                    watchWorkoutKind: summary.workoutKind.rawValue,
                    behavior: behavior.kind.rawValue,
                    behaviorConfidenceScore: behavior.confidenceScore,
                    behaviorEvidence: behavior.evidence,
                    behaviorModelVersion: behavior.modelVersion,
                    trackingSessionID: summary.sessionID,
                    trackingKind: summary.workoutKind == .running
                        ? .running
                        : .walking,
                    sourceDevice: .appleWatch,
                    sequence: summary.sequence * 10_000 + routePoints.count,
                    trackingSessionEnded: true
                )
            )
        }
        do {
            try await sensorService.recordExternalReadings(readings)
        } catch {
            Self.integrationLogger.error(
                "Watch route archive failed: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
        return true
    }

    private func persistWatchSummaryForDelivery(
        _ summary: TaptionWatchSensorSummary
    ) async -> Bool {
        if let dayDatabase {
            do {
                try await dayDatabase.recordWatchSummary(summary)
                return true
            } catch { }
        }
        return false
    }

    private func latestPersistedWatchSummary(
        for sessionID: UUID
    ) async throws -> TaptionWatchSensorSummary? {
        try await dayDatabase?.latestWatchSummary(for: sessionID)
    }

    private func restoreWatchSummaryHighWaterIfNeeded(
        for summary: TaptionWatchSensorSummary
    ) async throws {
        let sessionID = summary.sessionID
        guard !restoredWatchSummarySessions.contains(sessionID) else { return }

        var restored = latestWatchSummaryVersion[sessionID]
        let cached = Self.persistedWatchSummaryHighWater(for: sessionID)
        if let saved = cached {
            restored = max(restored ?? saved, saved)
        }
        let applied = Self.persistedAppliedWatchSummaryHighWater(
            for: sessionID
        )
        if let applied {
            appliedWatchSummaryVersion[sessionID] = applied
            restored = max(restored ?? applied, applied)
        }

        var persisted: WatchSummaryVersion?
        if let dayDatabase,
           let latest = try await dayDatabase.latestWatchSummary(for: sessionID) {
            persisted = WatchSummaryVersion(
                sequence: latest.sequence,
                revision: latest.ambientRevision ?? 0
            )
        }
        if let persisted {
            restored = max(restored ?? persisted, persisted)
            Self.persistWatchSummaryHighWater(persisted, for: sessionID)
        }

        if let latest = latestWatchSummaryVersion[sessionID] {
            latestWatchSummaryVersion[sessionID] = max(restored ?? latest, latest)
        } else {
            latestWatchSummaryVersion[sessionID] = restored
        }
        restoredWatchSummarySessions.insert(sessionID)
    }

    private func isCurrentWatchSummary(
        _ summary: TaptionWatchSensorSummary,
        version: WatchSummaryVersion
    ) -> Bool {
        latestWatchSummaryVersion[summary.sessionID] == version
            && (summary.isFinal
                || !finalizedWatchSummarySessionIDs.contains(summary.sessionID))
    }

    private static func persistedWatchSummaryHighWater(
        for sessionID: UUID
    ) -> WatchSummaryVersion? {
        let key = watchSummaryHighWaterKeyPrefix + sessionID.uuidString
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return nil
        }
        return try? PropertyListDecoder().decode(
            WatchSummaryVersion.self,
            from: data
        )
    }

    private static func persistedAppliedWatchSummaryHighWater(
        for sessionID: UUID
    ) -> WatchSummaryVersion? {
        let key = watchSummaryAppliedHighWaterKeyPrefix + sessionID.uuidString
        guard let data = UserDefaults.standard.data(forKey: key) else {
            return nil
        }
        return try? PropertyListDecoder().decode(
            WatchSummaryVersion.self,
            from: data
        )
    }

    private func markWatchSummaryApplied(
        _ version: WatchSummaryVersion,
        for sessionID: UUID
    ) {
        let applied = max(
            appliedWatchSummaryVersion[sessionID] ?? version,
            version
        )
        appliedWatchSummaryVersion[sessionID] = applied
        Self.persistAppliedWatchSummaryHighWater(applied, for: sessionID)
    }

    private static func persistWatchSummaryHighWater(
        _ version: WatchSummaryVersion,
        for sessionID: UUID
    ) {
        let defaults = UserDefaults.standard
        let key = watchSummaryHighWaterKeyPrefix + sessionID.uuidString
        if let current = persistedWatchSummaryHighWater(for: sessionID),
           current >= version {
            return
        }
        guard let data = try? PropertyListEncoder().encode(version) else {
            return
        }
        defaults.set(data, forKey: key)
    }

    private static func persistAppliedWatchSummaryHighWater(
        _ version: WatchSummaryVersion,
        for sessionID: UUID
    ) {
        let defaults = UserDefaults.standard
        let key = watchSummaryAppliedHighWaterKeyPrefix + sessionID.uuidString
        if let current = persistedAppliedWatchSummaryHighWater(for: sessionID),
           current >= version {
            return
        }
        guard let data = try? PropertyListEncoder().encode(version) else {
            return
        }
        defaults.set(data, forKey: key)
    }

    private static func watchSummaryVersion(
        _ summary: TaptionWatchSensorSummary
    ) -> WatchSummaryVersion {
        WatchSummaryVersion(
            sequence: summary.sequence,
            revision: summary.ambientRevision ?? 0
        )
    }

    static func clearPersistedWatchSummaryHighWater() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys
            where key.hasPrefix(watchSummaryHighWaterKeyPrefix)
                || key.hasPrefix(watchSummaryAppliedHighWaterKeyPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    /// Watch의 답을 파생 기록과 개인화 표본에 반영한다. 원시 센서 아카이브는
    /// 수정하지 않으며 같은 패턴이 충분히 쌓이기 전까지 자동 확정하지 않는다.
    func applyWatchActivityConfirmation(
        _ confirmation: TaptionWatchActivityConfirmation,
        receivedAt: Date
    ) async {
        guard let confirmation = confirmation.retainingData(
            after: TaptionDataDeletionFence.cutoff(),
            receivedAt: receivedAt
        ) else { return }
        guard acceptsDataMutation(capturedAt: confirmation.respondedAt) else {
            return
        }
        guard let suggestion = pendingWatchActivitySuggestion,
              let confirmationToken = suggestion.confirmationToken,
              confirmation.suggestionID == suggestion.id,
              confirmation.sensorSessionID == suggestion.sensorSessionID,
              confirmation.confirmationToken == confirmationToken,
              confirmation.observedStartedAt == suggestion.startedAt,
              confirmation.observedEndedAt == suggestion.endedAt,
              confirmation.observedBehavior == suggestion.proposedBehavior
        else {
            TaptionDiagnosticsLog.record(
                "watch_activity_confirmation_rejected",
                level: .notice,
                fields: ["reason": "missing_or_invalid_capability"]
            )
            return
        }
        activeDataMutationCount += 1
        defer { activeDataMutationCount -= 1 }
        guard !WatchActivityConfirmationStore.read().contains(where: {
            $0.id == confirmation.id
        }) else { return }
        WatchActivityConfirmationStore.append(confirmation)
        let label = confirmation.isCorrect
            ? confirmation.observedBehavior
            : confirmation.correctedBehavior
        if let label {
            let pattern = suggestion.pattern
            WatchActivityLearningStore.append(
                WatchActivityPatternSample(
                    id: confirmation.id,
                    capturedAt: confirmation.respondedAt,
                    pattern: pattern,
                    label: label
                )
            )
        }
        if let label {
            let sessionID = confirmation.sensorSessionID
                ?? suggestion.sensorSessionID
            let previous = snapshot.actuals.first {
                $0.id == sessionID && $0.source == .appleWatch
            }
            snapshot.actuals.removeAll {
                $0.source == .appleWatch
                    && !$0.manuallyCorrected
                    && ($0.id == sessionID || $0.sensorChunkID == sessionID)
            }
            snapshot.actuals.append(
                ActualRecord(
                    id: sessionID,
                    planID: nil,
                    title: label.title,
                    categoryID: watchCategoryID(for: label),
                    startedAt: confirmation.observedStartedAt,
                    endedAt: confirmation.observedEndedAt,
                    source: .appleWatch,
                    confidence: .high,
                    createdAt: previous?.createdAt
                        ?? confirmation.observedStartedAt,
                    behavior: label.rawValue,
                    evidence: Array(Set(
                        suggestion.evidence + ["사용자 확인"]
                    )).sorted(),
                    sensorChunkID: sessionID,
                    modelVersion:
                        WatchActivityPersonalizationEngine.modelVersion,
                    manuallyCorrected: true
                )
            )
            snapshot.actuals.sort { $0.startedAt < $1.startedAt }
            dayLoadCoordinator?.invalidate(day: confirmation.observedStartedAt)
            if !Calendar.autoupdatingCurrent.isDate(
                confirmation.observedStartedAt,
                inSameDayAs: confirmation.observedEndedAt
            ) {
                dayLoadCoordinator?.invalidate(day: confirmation.observedEndedAt)
            }
        }
        if pendingWatchActivitySuggestion?.id == confirmation.suggestionID {
            pendingWatchActivitySuggestion = nil
        }
        Self.integrationLogger.notice(
            "Watch activity confirmation received: correct=\(confirmation.isCorrect, privacy: .public)"
        )
        await persistDeviceLocalSnapshot()
    }

    private func mergingWatchSuggestion(
        _ candidate: TaptionWatchActivitySuggestion
    ) -> TaptionWatchActivitySuggestion {
        guard let current = pendingWatchActivitySuggestion,
              current.sensorSessionID == candidate.sensorSessionID,
              current.proposedBehavior == candidate.proposedBehavior,
              candidate.startedAt <= current.endedAt.addingTimeInterval(10 * 60)
        else { return candidate }
        var merged = candidate
        merged.id = current.id
        merged.startedAt = min(current.startedAt, candidate.startedAt)
        merged.evidence = Array(Set(current.evidence + candidate.evidence))
            .sorted()
        return merged
    }

    private func watchCategoryID(for behavior: WatchBehaviorKind) -> String {
        if behavior.isMovement { return "movement" }
        if behavior == .sleep { return "sleep" }
        return "activity"
    }
}

extension AppModel {
    /// 묶음 앞 몇 시간을 함께 읽어 평소 낮은 심박을 구한다.
    static let watchVitalsLookback: TimeInterval = 6 * 3_600

    /// 집에서 잰 평상시 묶음마다 HealthKit 심박·걸음을 붙인다. 건강 연동이 꺼져 있거나
    /// 읽지 못하면 비어 있고, 판정은 가속도만으로 한다(WSN1112A02).
    func watchChunkVitals(
        for summaries: [TaptionWatchSensorSummary],
        atHome: Bool? = nil
    ) async -> [UUID: WatchChunkVitals] {
        guard snapshot.settings.healthEnabled else { return [:] }
        let stays = atHome == nil ? watchHomeStays() : nil
        let ambient = summaries.filter {
            $0.isAmbient == true && (atHome ?? isWatchSummaryAtHome($0, stays: stays))
        }
        guard let first = ambient.map(\.startedAt).min(),
              let last = ambient.map(\.endedAt).max(), first <= last,
              let records = try? await healthService.importedRecords(
                in: TimeSpan(
                    start: first.addingTimeInterval(-Self.watchVitalsLookback),
                    end: last
                )
              ) else { return [:] }
        let relevant = records.filter {
            $0.typeIdentifier == "HKQuantityTypeIdentifierHeartRate"
                || $0.typeIdentifier == "HKQuantityTypeIdentifierStepCount"
        }
        guard !relevant.isEmpty else { return [:] }
        var result: [UUID: WatchChunkVitals] = [:]
        for summary in ambient {
            let span = TimeSpan(
                start: summary.startedAt,
                end: max(summary.startedAt, summary.endedAt)
            )
            let window = relevant.filter {
                $0.endDate >= span.start.addingTimeInterval(-Self.watchVitalsLookback)
                    && $0.startDate <= span.end
            }
            result[WatchChunkVitals.key(for: summary)] = WatchChunkVitals.measured(in: span, records: window)
        }
        return result
    }
}
