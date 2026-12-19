import Foundation
import TaptionPlanCore

/// 휴대폰 수면 판정(충전·정지, 점수형). 하루 자동 분류가 부른다(RFT1116A03).
extension AppModel {
    func applyChargingInactivitySleepRecords(
        readings: [SensorReading],
        inside span: TimeSpan
    ) {
        let maximumSampleGap = max(
            20 * 60,
            settings.gpsLoggingPreferences.interval * 1.6 + 60
        )
        guard !readings.isEmpty else {
            TaptionDiagnosticsLog.record(
                "sleep_inference_completed",
                fields: [
                    "health_enabled": String(settings.healthEnabled),
                    "home_point": String(
                        settings.frequentPlaces.contains {
                            $0.kind == .home
                                && $0.isAutomaticRecordingEnabled
                                && $0.point != nil
                        }
                    ),
                    "readings": "0",
                    "records": "0",
                    "reason": "no_readings",
                ]
            )
            return
        }
        let evidenceSpan = TimeSpan(
            start: readings.map(\.timestamp).min() ?? span.start,
            end: readings.map(\.timestamp).max() ?? span.start
        )
        let homePoint = settings.frequentPlaces.first {
            $0.kind == .home && $0.isAutomaticRecordingEnabled
        }?.point
        // 이 단계가 지난 갱신에 만든 자동 휴대폰 수면은 아래에서 지우고 다시 만든다. 그것을 「방해물」로 넘기면
        // 같은 밤을 스스로 막아 수면이 사라지거나 꼬리만 남는다(REV1117A03). 사용자가 고친 수면은 남겨 막게 한다.
        let corrections = snapshot.settings.activityCorrections
        let isReplaceable: (ActualRecord) -> Bool = { actual in
            PhoneSleepFusion.isPhoneSleep(actual) && !ActualRecord.userOwned(actual, activityCorrections: corrections)
        }
        let otherActuals = snapshot.actuals.filter { !isReplaceable($0) }
        let strictRecords = TaptionActivityEngineAdapter.strictSleepActuals(
            readings: readings,
            actuals: otherActuals,
            inside: span,
            homePoint: homePoint,
            maximumSampleGap: maximumSampleGap,
            authoritativeSleepSpans: sleepSessions.compactMap {
                $0.span.intersection(with: span)
            }
        ).filter { !snapshot.settings.suppressedActualIDs.contains($0.id) }
        let records = PhoneSleepFusion.records(
            readings: readings,
            actuals: otherActuals,
            inside: span,
            nominalMaximumSampleGap: maximumSampleGap,
            authoritativeSleepSpans: sleepSessions.map(\.span),
            strict: strictRecords
        ).filter { !snapshot.settings.suppressedActualIDs.contains($0.id) }
        let fusedStrictCount = records.filter { strictRecords.contains($0) }.count
        let ordered = readings
            .filter { RouteTimelineTimestamp.isValid($0.timestamp) }
            .sorted { $0.timestamp < $1.timestamp }
        let largeGapCount = zip(ordered, ordered.dropFirst()).filter {
            $1.timestamp.timeIntervalSince($0.timestamp) > maximumSampleGap
        }.count
        TaptionDiagnosticsLog.record(
            "sleep_inference_completed",
            fields: [
                "charging": String(readings.filter {
                    $0.powerState?.isCharging == true
                }.count),
                "first": String(evidenceSpan.start.timeIntervalSince1970),
                "engine": records.isEmpty ? "none" : (fusedStrictCount > 0 ? "strict" : "iphone-fallback"),
                "health_enabled": String(settings.healthEnabled),
                "home_point": String(homePoint != nil),
                "large_gaps": String(largeGapCount),
                "max_gap_seconds": String(Int(zip(ordered, ordered.dropFirst()).map {
                    $1.timestamp.timeIntervalSince($0.timestamp)
                }.max() ?? 0)),
                "stationary": String(ordered.filter { $0.motion == .stationary }.count),
                "stationary_dark": String(ordered.filter {
                    $0.motion == .stationary && $0.screenIsOn == false
                }.count),
                "last": String(evidenceSpan.end.timeIntervalSince1970),
                "readings": String(readings.count),
                "records": String(records.count),
                "reason": records.isEmpty
                    ? "conditions_or_continuity_not_met"
                    : "recorded",
                "strict_records": String(fusedStrictCount),
                "fallback_records": String(records.count - fusedStrictCount),
                "screen_missing": String(readings.filter {
                    $0.screenIsOn == nil
                }.count),
                "screen_off": String(readings.filter {
                    $0.screenIsOn == false
                }.count),
                "screen_on": String(readings.filter {
                    $0.screenIsOn == true
                }.count),
            ]
        )
        snapshot.actuals.removeAll { actual in
            AutomaticModelVersion.matches(actual.modelVersion, AutomaticModelVersion.phoneSleep)
                && !ActualRecord.userOwned(actual, activityCorrections: corrections)
                && actual.span(asOf: span.end)
                    .intersection(with: evidenceSpan) != nil
        }
        snapshot.actuals.removeAll { actual in
            AutomaticModelVersion.matches(actual.modelVersion, TaptionActivityEngineAdapter.strictSleepModelVersion)
                && !ActualRecord.userOwned(actual, activityCorrections: corrections)
                && actual.span(asOf: span.end)
                    .intersection(with: evidenceSpan) != nil
        }
        snapshot.actuals.append(contentsOf: records)
        snapshot.actuals.sort { $0.startedAt < $1.startedAt }
    }

    /// 다른 수면 판정이 없는 밤만 점수로 판정한다. 위치를 꺼 표본이 없어도 동작 기록으로 판정한다(SLP1110A01).
    func applyPhoneSleepScoreRecords(
        readings: [SensorReading],
        motionActivities: [MotionActivityRecord],
        night: TimeSpan
    ) {
        let corrections = snapshot.settings.activityCorrections
        let retained = snapshot.actuals.filter { actual in
            !AutomaticModelVersion.matches(actual.modelVersion, PhoneSleepScoreAdapter.modelVersion)
                || actual.span(asOf: night.end).intersection(with: night) == nil
                || ActualRecord.userOwned(actual, activityCorrections: corrections)
        }
        let home = settings.frequentPlaces.first { $0.kind == .home && $0.isAutomaticRecordingEnabled }
        let assessment = PhoneSleepScoreAdapter.assess(
            night: night,
            readings: readings,
            motionActivities: motionActivities,
            actuals: retained,
            homePoint: home?.point,
            homeRadiusMeters: home?.radiusMeters ?? 100,
            wearableSleepSpans: sleepSessions.map(\.span)
        )
        // 같은 밤의 식별자는 교정으로 시간이 창 밖으로 옮겨져도 유지된다.
        let records = assessment.records.filter { candidate in
            !snapshot.settings.suppressedActualIDs.contains(candidate.id)
                && !retained.contains { $0.id == candidate.id }
        }
        // 어느 근거로 그 밤을 판정했는지(워치 / HealthKit / 휴대폰 추정 / 근거 부족)를 기기 안에 남긴다.
        TaptionDiagnosticsLog.record(
            "sleep_score_completed",
            fields: [
                "tier": assessment.tier.rawValue,
                "reason": assessment.reason,
                // 점수가 nil이면 판정 자체가 없었다는 뜻이다(나머지 근거 칸도 "none").
                "score": assessment.score.map { String($0) } ?? "none",
                "evidence_kinds": assessment.score == nil
                    ? "none"
                    : assessment.evidenceKinds.joined(separator: ";"),
                "readings": String(readings.count),
                "motion_activities": String(motionActivities.count),
                "records": String(records.count),
                "factors": assessment.score == nil
                    ? "none"
                    : assessment.factors.joined(separator: ";"),
            ]
        )
        guard retained.count != snapshot.actuals.count || !records.isEmpty else { return }
        snapshot.actuals = records.isEmpty ? retained : (retained + records).sorted { $0.startedAt < $1.startedAt }
    }
}
