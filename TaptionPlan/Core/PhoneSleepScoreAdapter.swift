import CoreLocation
import Foundation
import TaptionPlanCore
import TaptionActivityEngine
import TaptionClassifierEngine
import TaptionTransit

/// 휴대폰 점수형 수면(SLP1110A01, SLP1210A01)을 앱 기록으로 바꾼다.
///
/// 워치·HealthKit 수면이 있는 밤에는 그쪽이 정본이라 쓰지 않는다(웨어러블 우선).
/// 없는 밤은 iOS 동작 기록(정지·걷기), 충전 상태, 집 위치, 화면 꺼짐·밝기, 걸음 증가를
/// 묶어 판정한다. 화면·충전 표본이 아예 없어도(위치를 끈 밤) 동작 기록만으로 판정한다.
/// 앱 사용 기록(Screen Time)은 오는 기기에서만 「깨어 있던 근거」로 더하고, 오지 않는
/// 기기·지역(비유럽연합)에서는 그 자리를 비운 채 나머지 근거로 판정한다 — 오류가 아니다.
///
/// 어느 근거로 구간을 잡았는지(워치 수면 / HealthKit / 휴대폰 추정 / 근거 부족)를
/// `Assessment`로 함께 돌려주고 `sleep_score_completed` 진단 기록에 남긴다. 근거가 하나도
/// 없는 구간은 수면으로 만들지 않는다.
enum PhoneSleepScoreAdapter {
    static let modelVersion = ClassifierPipeline.modelVersion("sleep-score")
    /// 개인 수면 시간대를 배우는 기간.
    static let learningDays = 30
    /// 정지 기록 사이가 이만큼 안이면 이어진 것으로 본다.
    static let stillJoinGap: TimeInterval = 60
    /// 집으로 보는 최소 반경. 위치 표본이 거칠어도 같은 자리로 묶는다.
    static let minimumHomeRadiusMeters: Double = 150

    /// 그 밤의 수면을 무엇으로 판정했는가.
    enum EvidenceTier: String, Sendable {
        /// 워치가 직접 잰 수면이 그 밤을 덮었다.
        case appleWatchSleep
        /// HealthKit(아이폰·서드파티 앱) 수면이 그 밤을 덮었다.
        case healthKitSleep
        /// 휴대폰 근거(동작·충전·위치·화면·걸음)로 추정했다.
        case phoneEstimate
        /// 근거가 모자라 구간을 만들지 않았다.
        case insufficient
    }

    /// 한 밤의 판정. 근거 종류와 이유를 호출부(진단 기록)에 넘긴다.
    ///
    /// 엔진 타입(`PhoneSleepScore.Verdict`)은 저장하지 않고 값만 옮긴다. 이 구조체는
    /// 앱 타깃의 단위 시험에서도 값으로 쓰이는데, 엔진 타입을 저장 프로퍼티로 두면
    /// 시험 번들이 `TaptionClassifierEngine` 메타데이터를 직접 링크해야 해서
    /// `app-tests` 링크가 깨진다(2026-12-10 main CI).
    struct Assessment: Sendable {
        var tier: EvidenceTier
        var reason: String
        var record: ActualRecord? = nil
        /// 판정 점수. 점수를 낸 판정이 없었으면 nil이다.
        var score: Int? = nil
        /// 실제로 확인된 근거 종류(`PhoneSleepScore.EvidenceKind`의 rawValue).
        var evidenceKinds: [String] = []
        var factors: [String] = []

        var records: [ActualRecord] { record.map { [$0] } ?? [] }
    }

    /// 판정에서 값만 옮겨 Assessment를 만든다.
    private static func assessment(
        tier: EvidenceTier,
        reason: String,
        verdict: PhoneSleepScore.Verdict,
        record actual: ActualRecord? = nil
    ) -> Assessment {
        Assessment(
            tier: tier,
            reason: reason,
            record: actual,
            score: verdict.score,
            evidenceKinds: verdict.evidence.map(\.rawValue),
            factors: verdict.factors
        )
    }

    static func records(
        night: TimeSpan,
        readings: [SensorReading],
        motionActivities: [MotionActivityRecord],
        actuals: [ActualRecord],
        homePoint: GeoPoint?,
        homeRadiusMeters: Double,
        wearableSleepSpans: [TimeSpan],
        asOf: Date = .now,
        createdAt: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> [ActualRecord] {
        assess(
            night: night,
            readings: readings,
            motionActivities: motionActivities,
            actuals: actuals,
            homePoint: homePoint,
            homeRadiusMeters: homeRadiusMeters,
            wearableSleepSpans: wearableSleepSpans,
            asOf: asOf,
            createdAt: createdAt,
            calendar: calendar
        ).records
    }

    static func assess(
        night: TimeSpan,
        readings: [SensorReading],
        motionActivities: [MotionActivityRecord],
        actuals: [ActualRecord],
        homePoint: GeoPoint?,
        homeRadiusMeters: Double,
        wearableSleepSpans: [TimeSpan],
        asOf: Date = .now,
        createdAt: Date = .now,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Assessment {
        guard night.start < asOf else {
            return Assessment(tier: .insufficient, reason: "night_not_ended")
        }
        let clipped = TimeSpan(start: night.start, end: min(night.end, asOf))

        // 그 밤을 이미 워치·HealthKit이 쟀으면 휴대폰 추정을 얹지 않는다.
        if let tier = authoritativeSleepTier(
            in: clipped,
            actuals: actuals,
            wearableSleepSpans: wearableSleepSpans,
            asOf: asOf
        ) {
            return Assessment(tier: tier, reason: "authoritative_sleep_present")
        }

        let signals = PhoneSleepScore.Signals(
            night: interval(clipped),
            wakeEvents: wakeEvents(
                readings: readings,
                motionActivities: motionActivities,
                actuals: actuals,
                inside: clipped,
                asOf: asOf
            ),
            stillEvents: motionActivities.filter { $0.motion == .stationary }.map { interval($0.span) },
            samples: samples(readings: readings, inside: clipped, homePoint: homePoint, homeRadiusMeters: homeRadiusMeters),
            usualWindow: PhoneSleepScore.usualWindow(
                pastSleeps: pastWatchSleeps(actuals, before: night.start, calendar: calendar),
                calendar: calendar
            )
        )
        guard let verdict = PhoneSleepScore.evaluate(signals, calendar: calendar) else {
            return Assessment(tier: .insufficient, reason: "no_quiet_span")
        }
        guard verdict.isSleep else {
            return assessment(tier: .insufficient, reason: "score_below_threshold", verdict: verdict)
        }
        // 밤 시간대와 조용한 시간만으로 점수가 넘는 밤이 있다. 실제 센서 근거가 하나도
        // 없으면 구간을 억지로 만들지 않는다.
        guard !verdict.evidence.isEmpty else {
            return assessment(tier: .insufficient, reason: "no_sensor_evidence", verdict: verdict)
        }
        guard SleepFusion.acceptsPhoneOnly(verdict.interval, calendar: calendar) else {
            return assessment(tier: .insufficient, reason: "daytime_or_too_short", verdict: verdict)
        }

        return assessment(
            tier: .phoneEstimate,
            reason: "phone_estimate",
            verdict: verdict,
            record: record(
                verdict: verdict,
                night: night,
                readings: readings,
                inside: clipped,
                createdAt: createdAt
            )
        )
    }

    private static func record(
        verdict: PhoneSleepScore.Verdict,
        night: TimeSpan,
        readings: [SensorReading],
        inside: TimeSpan,
        createdAt: Date
    ) -> ActualRecord {
        ActualRecord(
            // 밤마다 하나라 밤 시작으로 정한다. 구간 시각으로 정하면 다시 계산할 때마다 바뀌어 사용자가 지운 기록이 되살아난다.
            id: ActivityStableID.uuid(seed: "\(modelVersion)|night|\(night.start.timeIntervalSince1970)"),
            planID: nil,
            title: "수면",
            categoryID: "sleep",
            startedAt: verdict.interval.start,
            endedAt: verdict.interval.end,
            source: .motion,
            confidence: ConfidenceLevel(score: min(0.9, Double(verdict.score) / 100)),
            createdAt: createdAt,
            behavior: "sleep-score",
            evidence: ["휴대폰 수면 점수 \(verdict.score)"]
                + verdict.factors
                + provenanceEvidence(verdict, readings: readings, inside: inside),
            modelVersion: modelVersion
        )
    }

    /// 이 구간을 무엇으로 추정했는지 기록에 남긴다.
    private static func provenanceEvidence(
        _ verdict: PhoneSleepScore.Verdict,
        readings: [SensorReading],
        inside: TimeSpan
    ) -> [String] {
        var notes = ["동작·충전·위치·화면 기록으로 추정"]
        if verdict.evidence.contains(.screenBrightness) { notes.append("화면 밝기 표본 사용") }
        let nightReadings = readings.filter { $0.sourceDevice != .appleWatch && inside.contains($0.timestamp) }
        if !nightReadings.isEmpty {
            notes.append("표본 \(nightReadings.count)개")
        } else {
            notes.append("휴대폰 표본 없음(동작 기록만)")
        }
        return notes
    }

    /// 그 밤을 덮는 워치·HealthKit 수면이 있으면 그 등급. 없으면 nil.
    private static func authoritativeSleepTier(
        in night: TimeSpan,
        actuals: [ActualRecord],
        wearableSleepSpans: [TimeSpan],
        asOf: Date
    ) -> EvidenceTier? {
        let recorded = actuals.filter {
            AutomaticRecordTimelineEngine.isSleep($0)
                && !AutomaticModelVersion.matches($0.modelVersion, modelVersion)
        }
        let overlapping = recorded.filter { $0.span(asOf: asOf).intersection(with: night) != nil }
        if overlapping.contains(where: { $0.source == .appleWatch }) { return .appleWatchSleep }
        if !overlapping.isEmpty { return .healthKitSleep }
        if wearableSleepSpans.contains(where: { $0.intersection(with: night) != nil }) {
            return .appleWatchSleep
        }
        return nil
    }

    /// 한 표본. 모르는 값은 nil로 두고, 화면 켜짐/꺼짐이 없으면 밝기만 넘긴다.
    private static func samples(
        readings: [SensorReading],
        inside night: TimeSpan,
        homePoint: GeoPoint?,
        homeRadiusMeters: Double
    ) -> [PhoneSleepScore.Sample] {
        let radius = max(homeRadiusMeters, minimumHomeRadiusMeters)
        return readings
            .filter { $0.sourceDevice != .appleWatch && night.contains($0.timestamp) }
            .map { reading in
                PhoneSleepScore.Sample(
                    timestamp: reading.timestamp,
                    screenIsOn: reading.screenIsOn,
                    screenBrightness: reading.screenBrightness,
                    isCharging: reading.powerState?.isCharging,
                    isAtHome: homePoint.flatMap { home in
                        reading.point.map { distance($0, home) <= radius }
                    }
                )
            }
    }

    /// 깨어 있던 근거. 걷기·차 동작은 구간, 휴대폰을 집어 들어 동작 기록이 바뀐 순간은 길이 0으로 넣는다.
    /// 걸음은 누적값이라 표본 사이 늘어난 만큼만 깸으로 센다.
    static func wakeEvents(
        readings: [SensorReading],
        motionActivities: [MotionActivityRecord],
        actuals: [ActualRecord],
        inside night: TimeSpan,
        asOf: Date
    ) -> [ClassifierInterval] {
        var events: [ClassifierInterval] = []
        var previous: MotionActivityRecord?
        for activity in motionActivities.sorted(by: { $0.span.start < $1.span.start }) {
            defer { previous = activity }
            switch activity.motion {
            case .walking, .running, .cycling, .automotive:
                events.append(interval(activity.span))
            case .stationary, .unknown:
                // iOS는 휴대폰을 두기만 해도 신뢰도가 바뀌면 정지 기록을 끊는다. 정지 기록끼리 이어진 경계는 깬 근거가 아니다.
                if let previous, activity.motion == .stationary, previous.motion == .stationary,
                   activity.span.start.timeIntervalSince(previous.span.end) <= stillJoinGap {
                    if let last = events.last, last.duration == 0, last.start == previous.span.end { events.removeLast() }
                } else {
                    events.append(ClassifierInterval(start: activity.span.start, end: activity.span.start))
                }
                events.append(ClassifierInterval(start: activity.span.end, end: activity.span.end))
            }
        }
        // 걸음 수는 그 세션에서 쌓인 누적값이다. 값이 있다는 것만으로 깨어 있었다고 보면
        // 밤새 자던 밤도 낮에 걸은 걸음 때문에 깸으로 끊긴다. 늘어난 만큼만 본다.
        var lastSteps: Int?
        for reading in readings
            .filter({ night.contains($0.timestamp) && $0.sourceDevice != .appleWatch })
            .sorted(by: { $0.timestamp < $1.timestamp }) {
            let increase = reading.stepCount.flatMap { count in
                lastSteps.map { DeviceStepCounter.stepIncrease(from: $0, to: count) }
            } ?? 0
            lastSteps = reading.stepCount ?? lastSteps
            if reading.screenIsOn == true || increase > 0
                || [.walking, .running, .cycling, .automotive].contains(reading.motion) {
                events.append(ClassifierInterval(start: reading.timestamp, end: reading.timestamp))
            }
        }
        // 앱 사용 기록(Screen Time)은 오는 기기에서만 더한다. 오지 않는 기기·지역에서는
        // 이 근거 없이 수면을 판정한다(SLP1210A01).
        for actual in actuals where actual.source == .appUsage || AutomaticRecordTimelineEngine.isConfirmedWorkout(actual) {
            let span = actual.span(asOf: asOf)
            if span.intersection(with: night) != nil { events.append(interval(span)) }
        }
        return events
    }

    /// 워치·HealthKit이 잰 지난 밤들(최근 30일). 평소 잠드는·깨는 시각을 배운다.
    static func pastWatchSleeps(_ actuals: [ActualRecord], before date: Date, calendar: Calendar) -> [ClassifierInterval] {
        let earliest = calendar.date(byAdding: .day, value: -learningDays, to: date) ?? date
        return actuals.filter {
            ($0.source == .healthKit || $0.source == .appleWatch) && AutomaticRecordTimelineEngine.isSleep($0)
                && $0.startedAt >= earliest && $0.startedAt < date
        }
        .compactMap { actual in actual.endedAt.map { ClassifierInterval(start: actual.startedAt, end: $0) } }
    }

    private static func interval(_ span: TimeSpan) -> ClassifierInterval {
        ClassifierInterval(start: span.start, end: span.end)
    }

    private static func distance(_ lhs: GeoPoint, _ rhs: GeoPoint) -> Double {
        CLLocation(latitude: lhs.latitude, longitude: lhs.longitude)
            .distance(from: CLLocation(latitude: rhs.latitude, longitude: rhs.longitude))
    }
}
