import Foundation
import TaptionPlanCore
import TaptionClassifierEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

extension ActualRecord {
    /// 사용자가 직접 만들거나 고친 기록. 자동 재계산이 바꾸지 않는다.
    /// 교정표를 먼저 보고, 한국어 근거 문구는 예전 기록을 위한 대체 경로로만 쓴다.
    public static func userOwned(
        _ actual: ActualRecord,
        activityCorrections: [UUID: ActivityCorrection] = [:]
    ) -> Bool {
        if actual.source == .manual || actual.manuallyCorrected
            || actual.lockReason == .user
            || ActivityCorrectionEngine.matchingCorrection(for: actual, in: activityCorrections) != nil {
            return true
        }
        return actual.evidence.contains {
            $0.contains("사용자 확인") || $0.contains("사용자 교정")
        }
    }

    /// 새로 잠글 때의 이유: 사용자 소유면 user, 아니면 파이프라인이 바뀔 때 풀리는 stability.
    public var defaultLockReason: ActualLockReason {
        Self.userOwned(self) ? .user : .stability
    }
}

extension ActivityClassificationLockEngine {
    /// 분류 파이프라인이 바뀐 날을 다시 만들기 전에, 사용자 소유가 아닌 자동
    /// 기록의 안정 잠금을 푼다. 사용자 기록·수동 기록은 그대로 둔다.
    public static func releasingStabilityLocks(
        _ actuals: [ActualRecord],
        inside span: TimeSpan,
        activityCorrections: [UUID: ActivityCorrection]
    ) -> (records: [ActualRecord], released: Int) {
        var released = 0
        let records = actuals.map { actual -> ActualRecord in
            guard actual.isClassificationLocked,
                  actual.source.usesAutomaticClassification,
                  actual.span(asOf: span.end).intersection(with: span) != nil,
                  !ActualRecord.userOwned(actual, activityCorrections: activityCorrections)
            else { return actual }
            var value = actual
            value.isClassificationLocked = false
            value.lockReason = nil
            released += 1
            return value
        }
        return (records, released)
    }
}

/// 날짜별 재계산 표식.
public protocol ClassificationRecomputeMarkerStore: AnyObject, Sendable {
    func isCompleted(_ key: String) async -> Bool
    func markCompleted(_ key: String, outcome: String) async
}

/// 앱 저장소(`taption-store.sqlite`)의 `meta` 표에 표식을 둔다. 전체 삭제 때 함께 지워진다.
public final class StoreClassificationRecomputeMarkers: ClassificationRecomputeMarkerStore {
    private let store: TaptionStoreV2

    public init(store: TaptionStoreV2) {
        self.store = store
    }

    public func isCompleted(_ key: String) async -> Bool {
        ((try? await store.meta(key)) ?? nil) != nil
    }

    public func markCompleted(_ key: String, outcome: String) async {
        try? await store.setMeta(key, outcome)
    }
}

/// 분류 파이프라인이 바뀐 뒤 과거 자동 분류를 날짜별로 한 번만 다시 만든다.
///
/// 원본이 부족한 날은 기존 결과를 그대로 두고 표식만 남긴다(`skippedNoRaw`).
/// 원본이 있으면 사용자 소유가 아닌 자동 기록의 안정 잠금을 풀고 다시 분류한다.
/// 실패·취소한 날은 표식을 남기지 않아 다음에 이어 한다.
public struct ClassificationRecomputeCoordinator: Sendable {
    public enum Outcome: String, Sendable {
        case recomputed
        case skippedNoRaw = "skipped-no-raw"
        case alreadyDone
        case failed
        case cancelled
    }

    public let markers: any ClassificationRecomputeMarkerStore

    /// 원본이 충분하면 그날 사용자 소유가 아닌 자동 기록의 안정 잠금을 푼다.
    /// 부족하면 기존 결과를 그대로 둔다. 되돌림은 갱신 전 스냅숏이 맡는다.
    public static func prepare(
        _ actuals: [ActualRecord],
        rawSampleCount: Int,
        inside span: TimeSpan,
        activityCorrections: [UUID: ActivityCorrection]
    ) -> (records: [ActualRecord], outcome: Outcome) {
        guard TaptionClassifier.hasEnoughRawData(sampleCount: rawSampleCount) else {
            return (actuals, .skippedNoRaw)
        }
        let released = ActivityClassificationLockEngine.releasingStabilityLocks(
            actuals, inside: span, activityCorrections: activityCorrections
        )
        TaptionDiagnosticsLog.record(
            "classifier_recompute_released",
            fields: ["released": String(released.released)]
        )
        return (released.records, .recomputed)
    }

    /// 갱신이 성공한 뒤에만 표식을 남긴다. 실패·취소한 날은 다음에 이어 한다.
    public func complete(_ outcome: Outcome?, day: Date) async {
        // 오늘은 원본이 아직 쌓이는 중이라 '원본 부족'으로 닫지 않는다.
        guard !Task.isCancelled, let outcome,
              outcome == .recomputed || (outcome == .skippedNoRaw && !Calendar.autoupdatingCurrent.isDateInToday(day))
        else { return }
        await markers.markCompleted(Self.markerKey(for: day), outcome: outcome.rawValue)
        TaptionDiagnosticsLog.record(
            "classifier_recompute_day",
            fields: ["outcome": outcome.rawValue]
        )
    }

    public static func markerKey(for day: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%@:%04d-%02d-%02d", ClassificationRules.version, parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public func needsRecompute(_ day: Date, calendar: Calendar = .autoupdatingCurrent) async -> Bool {
        await !markers.isCompleted(Self.markerKey(for: day, calendar: calendar))
    }

    /// 최신 날부터 하나씩. `rawSampleCount`·`recompute`는 앱이 넘긴다.
    public func run(
        days: [Date],
        calendar: Calendar = .autoupdatingCurrent,
        rawSampleCount: (Date) async -> Int,
        recompute: (Date) async -> Bool
    ) async -> [(day: Date, outcome: Outcome)] {
        let ordered = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted(by: >)
        var results: [(day: Date, outcome: Outcome)] = []
        for day in ordered {
            guard !Task.isCancelled else {
                results.append((day, .cancelled))
                continue
            }
            let key = Self.markerKey(for: day, calendar: calendar)
            guard await !markers.isCompleted(key) else {
                results.append((day, .alreadyDone))
                continue
            }
            let count = await rawSampleCount(day)
            guard !Task.isCancelled else {
                results.append((day, .cancelled))
                break
            }
            guard TaptionClassifier.hasEnoughRawData(sampleCount: count) else {
                if !calendar.isDateInToday(day) {
                    await markers.markCompleted(key, outcome: Outcome.skippedNoRaw.rawValue)
                }
                results.append((day, .skippedNoRaw))
                continue
            }
            if await recompute(day), !Task.isCancelled {
                await markers.markCompleted(key, outcome: Outcome.recomputed.rawValue)
                results.append((day, .recomputed))
            } else {
                results.append((day, Task.isCancelled ? .cancelled : .failed))
            }
        }
        return results
    }

    public init(
        markers: any ClassificationRecomputeMarkerStore
    ) {
        self.markers = markers
    }
}

/// 분류 패키지(`TaptionClassifierEngine`)와 앱 모델 사이의 어댑터. UI는 엔진을
/// 모르므로 걸음·외출 같은 파생 지표도 여기서 앱 타입으로 돌려준다.
public enum ClassifierAdapter: Sendable {
    /// 하루 갱신에서 실제로 들여다본 원본의 시간 범위.
    public static func sensorEvidenceSpan(
        readings: [SensorReading],
        activities: [MotionActivityRecord],
        inside span: TimeSpan
    ) -> TimeSpan? {
        let moments = readings.map(\.timestamp)
            + activities.flatMap { [$0.span.start, $0.span.end] }
        guard let start = moments.min(), let end = moments.max() else {
            return nil
        }
        return TimeSpan(start: start, end: end).intersection(with: span)
    }

    public static func interval(_ span: TimeSpan) -> ClassifierInterval {
        ClassifierInterval(start: span.start, end: span.end)
    }

    /// 원본 판독을 그대로 옮긴다(값을 고치지 않는다).
    public static func sample(_ reading: SensorReading) -> ClassifierSample {
        let motion: MotionHint = switch reading.motion {
        case .stationary: .stationary
        case .walking: .walking
        case .running: .running
        case .cycling: .cycling
        case .automotive: .automotive
        case .unknown: .unknown
        }
        return ClassifierSample(
            timestamp: reading.timestamp,
            point: reading.point.map { ClassifierPoint(latitude: $0.latitude, longitude: $0.longitude) },
            horizontalAccuracy: reading.point?.horizontalAccuracy,
            speed: reading.speedMetersPerSecond,
            course: reading.courseDegrees,
            pressureKilopascals: reading.pressureKilopascals,
            accelerationStandardDeviationG: reading.deviceMotionSummary?.userAccelerationStandardDeviationG
                ?? reading.watchAccelerationStandardDeviationG,
            accelerationJerkGPerSecond: reading.watchAccelerationMeanJerkGPerSecond,
            rotationRate: reading.deviceMotionSummary?.meanRotationRateRadiansPerSecond,
            motion: motion,
            nearTransitStop: reading.frequentStops || reading.matchesPublicTransitRoute,
            nearRailStation: reading.nearbyStation || reading.matchesRailRoute,
            nearAirport: reading.nearAirport,
            onWater: reading.onWater,
            isCharging: reading.powerState.map(\.isCharging),
            screenIsOn: reading.screenIsOn,
            screenBrightness: reading.screenBrightness,
            stepCadence: reading.currentCadenceStepsPerSecond
        )
    }

    public static func travelMode(_ mode: TransportMode) -> TravelMode? {
        switch mode {
        case .stationary: nil
        case .walking: .walking
        case .running: .running
        case .cycling: .cycling
        case .car: .car
        case .bus: .bus
        case .subway: .subway
        case .train: .train
        case .ship: .ship
        case .airplane: .airplane
        }
    }

    /// 하루 수단 구간을 앱 타입으로(정지는 mode nil). 시험·진단이 패키지 타입을 몰라도 된다.
    public static func travelTimeline(readings: [SensorReading], in span: TimeSpan) throws -> [TimelineSegment] {
        try classifyDay(readings: readings, in: span).segments.map {
            TimelineSegment(span: TimeSpan(start: $0.interval.start, end: $0.interval.end),
                            mode: travelMode($0.mode), meters: $0.distanceMeters, score: $0.score)
        }
    }

    /// 주 행위자 밖(전역 실행기)에서 계산한다. 비격리 async 함수라 호출한 MainActor를 비운다.
    public static func travelTimelineInBackground(readings: [SensorReading], in span: TimeSpan) async throws -> [TimelineSegment] {
        try travelTimeline(readings: readings, in: span)
    }

    public struct TimelineSegment: Equatable, Sendable {
        public var span: TimeSpan
        /// 정지는 nil.
        public var mode: TravelMode?
        public var meters: Double
        /// 구간 사후 확률 평균(0…1).
        public var score: Double

        public init(
            span: TimeSpan,
            mode: TravelMode? = nil,
            meters: Double,
            score: Double
        ) {
            self.span = span
            self.mode = mode
            self.meters = meters
            self.score = score
        }
    }

    /// 혼합 판정: 지하철은 역 궤적 감지기, 나머지 수단은 HMM으로 정한다(HMM1101A01).
    /// HMM이 볼 수 없는 근거(사용자 확인·잠금·워치·유효 노선)가 있는 구간, 버스·택시·기차는
    /// 규칙 결과를 지킨다. HMM은 지하철·기차를 새로 만들지 않고, 차량을 걷기로 내리지도 않는다.
    public static func resolvingTravelModes(_ travel: [TravelSegment], timeline: [TimelineSegment]) -> [TravelSegment] {
        travel.map { segment in
            guard let decision = hybridDecision(for: segment, timeline: timeline) else { return segment }
            var value = segment
            value.mode = decision.mode
            value.subwayRoute = nil
            value.confidence = decision.score >= 0.8 ? .high : (decision.score >= 0.55 ? .medium : .low)
            value.distanceMeters = max(segment.distanceMeters, decision.meters)
            value.evidence.append("혼합 판정: 규칙 \(segment.mode.rawValue) → HMM \(decision.mode.rawValue)")
            return value
        }
    }

    private static func hybridDecision(
        for segment: TravelSegment,
        timeline: [TimelineSegment]
    ) -> (mode: TravelMode, score: Double, meters: Double)? {
        guard !segment.isConfirmed, !segment.isClassificationLocked, segment.span.duration > 0,
              ![.bus, .taxi, .train].contains(segment.mode),
              !(segment.mode == .subway && segment.subwayRoute.map(SubwayStationCatalog.isValid) == true),
              !segment.evidence.contains(where: { $0.contains("Apple Watch") || $0.contains("사용자") })
        else { return nil }
        var covered = 0.0
        var byMode: [TravelMode: (seconds: Double, weighted: Double, meters: Double)] = [:]
        for item in timeline {
            guard let overlap = item.span.intersection(with: segment.span)?.duration, overlap > 0 else { continue }
            covered += overlap
            guard let mode = item.mode else { continue }
            let share = item.span.duration > 0 ? overlap / item.span.duration : 0
            var total = byMode[mode] ?? (0, 0, 0)
            total.seconds += overlap
            total.weighted += overlap * item.score
            total.meters += item.meters * share
            byMode[mode] = total
        }
        guard covered >= segment.span.duration * hybridMinimumCoverage,
              let best = byMode.max(by: { $0.value.seconds < $1.value.seconds }),
              best.key != segment.mode, best.value.seconds >= covered * hybridMinimumShare,
              best.value.weighted / best.value.seconds >= hybridMinimumScore,
              hybridAllows(from: segment.mode, to: best.key)
        else { return nil }
        return (best.key, best.value.weighted / best.value.seconds, best.value.meters)
    }

    public static let hybridMinimumCoverage = 0.5
    public static let hybridMinimumShare = 0.6
    public static let hybridMinimumScore = 0.5

    private static func hybridAllows(from rule: TravelMode, to hmm: TravelMode) -> Bool {
        switch hmm {
        case .car, .bus, .airplane, .ship: true
        case .walking, .running, .cycling: [.walking, .running, .cycling].contains(rule)
        case .subway, .train, .taxi: false
        }
    }

    /// 자동 이동 기록에 HMM 점수를 붙인다: 기록 시간 중 같은 수단으로 본 구간의 사후 확률을
    /// 겹친 시간으로 가중 평균한다. 원본이 기록의 절반도 덮지 못하면 점수를 두지 않는다.
    /// 분류(범주·제목·behavior)는 바꾸지 않고, 사용자 소유 기록은 그대로 둔다.
    public static func scoring(
        _ actuals: [ActualRecord],
        timeline: [TimelineSegment],
        inside span: TimeSpan,
        activityCorrections: [UUID: ActivityCorrection]
    ) -> [ActualRecord] {
        guard !timeline.isEmpty else { return actuals }
        return actuals.map { actual in
            let recordSpan = actual.span(asOf: span.end)
            guard actual.source.usesAutomaticClassification, recordSpan.duration > 0,
                  recordSpan.intersection(with: span) != nil,
                  !ActualRecord.userOwned(actual, activityCorrections: activityCorrections),
                  let mode = ClassifierKeywords.mode(in: "\(actual.behavior ?? "") \(actual.title)").flatMap(travelMode)
            else { return actual }
            var covered = 0.0, weighted = 0.0
            for segment in timeline {
                guard let overlap = segment.span.intersection(with: recordSpan)?.duration, overlap > 0 else { continue }
                covered += overlap
                if segment.mode == mode { weighted += overlap * segment.score }
            }
            guard covered >= recordSpan.duration / 2 else { return actual }
            var value = actual
            value.classificationScore = (weighted / covered * 100).rounded() / 100
            return value
        }
    }

    /// 하루 원본으로 수단 구간을 만든다. 취소는 `Task.checkCancellation`을 따른다.
    public static func classifyDay(readings: [SensorReading], in span: TimeSpan) throws -> ClassifierDayOutput {
        try TaptionClassifier.classifyDay(
            ClassifierDayInput(day: interval(span), samples: readings.map(sample)),
            cancellation: { try Task.checkCancellation() }
        )
    }

    /// 기기별 하루 누적 걸음을 구간 증가분으로 바꿔, 워치가 덮은 시간은 워치 걸음만,
    /// 나머지 시간은 아이폰 걸음을 더한다(아이폰·워치 max 금지).
    public static func stepCount(readings: [SensorReading], in span: TimeSpan) -> Int? {
        let samples = Dictionary(grouping: readings.filter { ($0.stepCount ?? 0) > 0 }) {
            $0.sourceDevice == .appleWatch
        }.flatMap { isWatch, values -> [StepSample] in
            let ordered = values.sorted { $0.timestamp < $1.timestamp }
            var previous: (time: Date, steps: Int)?
            return ordered.compactMap { reading in
                let steps = reading.stepCount ?? 0
                defer { previous = (reading.timestamp, steps) }
                guard let last = previous else {
                    return StepSample(interval: ClassifierInterval(start: reading.timestamp, end: reading.timestamp), count: Double(steps), device: isWatch ? .appleWatch : .iPhone)
                }
                // 누적값이 줄면 측정이 다시 시작된 것이다. 그 값 전체가 새 걸음이다.
                let delta = steps >= last.steps ? steps - last.steps : steps
                guard delta > 0 else { return nil }
                return StepSample(interval: ClassifierInterval(start: last.time, end: reading.timestamp), count: Double(delta), device: isWatch ? .appleWatch : .iPhone)
            }
        }
        guard !samples.isEmpty else { return nil }
        let total = DayMetrics.steps(samples, in: interval(span))
        return total > 0 ? Int(total.rounded()) : nil
    }

    /// 외출 시간 = 집 밖 체류 + 이동. 기록 공백은 외출로 세지 않는다.
    public static func awaySeconds(stays: [PlaceStay], travel: [TravelSegment], homeKeys: Set<String>, in span: TimeSpan) -> TimeInterval? {
        guard !homeKeys.isEmpty, !stays.isEmpty, span.duration > 0 else { return nil }
        let away = DayMetrics.away(
            home: stays.filter { homeKeys.contains($0.placeKey) }.map { interval($0.span) },
            elsewhere: stays.filter { !homeKeys.contains($0.placeKey) }.map { interval($0.span) },
            travel: travel.map { interval($0.span) },
            in: interval(span)
        )
        return away.awaySeconds
    }

    /// 오늘 걸음: 건강 앱 합계(워치 포함)가 있으면 그것, 없으면 아이폰 실시간 값(기기 간 max 금지).
    public static func todaySteps(health: Double?, liveIPhone: Double) -> Double {
        if let health, health > 0 { return health }
        return liveIPhone
    }

    /// 날짜별 걸음: 건강 앱 값은 HealthKit이 이미 기기 간 겹침을 정리한 합계라 우선한다.
    /// 건강 앱 값이 없는 날만 센서 값을 쓴다(둘의 max는 다른 시간의 걸음을 버린다).
    public static func mergedDailySteps(health: [Date: Double], sensor: [Date: Double]) -> [Date: Double] {
        health.filter { $0.value > 0 }.merging(sensor.filter { $0.value > 0 }) { health, _ in health }
    }
}

/// 자동 분류 기록의 `modelVersion`. 새 기록은 `classifier-v1/<단계>`이고, 예전 문자열은
/// 같은 단계의 별칭으로 읽는다. 원본(HealthKit·워치)과 사용자 확정 기록의 버전은 바꾸지 않는다.
public enum AutomaticModelVersion: Sendable {
    public static let context = ClassifierPipeline.modelVersion("context")
    public static let restaurantMeal = ClassifierPipeline.modelVersion("meal")
    public static let mealCandidate = ClassifierPipeline.modelVersion("meal-candidate")
    public static let placeActivity = ClassifierPipeline.modelVersion("place")
    public static let inferredGap = ClassifierPipeline.modelVersion("gap")
    public static let classifiedActivity = ClassifierPipeline.modelVersion("activity")
    public static let strictSleep = ClassifierPipeline.modelVersion("sleep-rule")
    public static let phoneSleep = ClassifierPipeline.modelVersion("sleep")
    public static let motion = ClassifierPipeline.modelVersion("motion")

    /// 예전 자동 기록 문자열 → 지금 단계.
    public static let legacyAutomaticModelVersions: [String: String] = [
        "stationary-context-v1": context,
        "stationary-context-v2": context,
        "registered-restaurant-meal-v1": restaurantMeal,
        "place-activity-v1": placeActivity,
        "activity-gap-viterbi-v1": inferredGap,
        "activity-classifier-v1": classifiedActivity,
        "sleep-rule-v1": strictSleep,
        "charging-inactivity-sleep-v1": phoneSleep,
        "iphone-sleep-wake-v1": phoneSleep,
        "iphone-core-motion-v1": motion,
    ]

    /// 예전 문자열이면 지금 단계로, 아니면 그대로.
    public static func normalized(_ value: String?) -> String? {
        value.map { legacyAutomaticModelVersions[$0] ?? $0 }
    }

    public static func matches(_ value: String?, _ stage: String) -> Bool {
        normalized(value) == stage
    }

    public static func isAutomaticClassification(_ value: String?) -> Bool {
        normalized(value)?.hasPrefix(ClassifierPipeline.version + "/") == true
    }
}

/// 휴대폰 수면 하나. 감지기(엄격 규칙·화면 꺼짐·충전 정지)는 후보만 내고, 어느 것을 쓸지는
/// `SleepFusion.phoneOnly`가 정한다: 30분 미만·낮 창(9~21시) 안 후보를 먼저 버리고(ALG1102A01),
/// 엄격 규칙 후보가 있으면 그것만, 없으면 화면 후보에 겹치지 않는 충전 후보를 더한다.
/// 워치·HealthKit 수면과 겹치는 후보는 버린다.
public enum PhoneSleepFusion: Sendable {
    /// 배경 수집 간격이 길어도 밤 한 번은 이어서 본다.
    public static let maximumBackgroundSampleGap: TimeInterval = 4 * 60 * 60

    public static func records(
        readings: [SensorReading],
        actuals: [ActualRecord],
        inside span: TimeSpan,
        nominalMaximumSampleGap: TimeInterval,
        authoritativeSleepSpans: [TimeSpan] = [],
        strict: [ActualRecord] = [],
        asOf: Date = .now
    ) -> [ActualRecord] {
        let iPhoneReadings = readings.filter { $0.sourceDevice != .appleWatch }
        let wearable = authoritativeSleepSpans + actuals.compactMap { actual -> TimeSpan? in
            guard actual.source == .healthKit || actual.source == .appleWatch,
                  AutomaticRecordTimelineEngine.isSleep(actual) else { return nil }
            return actual.span(asOf: asOf).intersection(with: span)
        }
        let maximumSampleGap = max(nominalMaximumSampleGap, maximumBackgroundSampleGap)
        let detectors: [[ActualRecord]] = [
            strict,
            PhoneSleepWakeEngine.records(readings: iPhoneReadings, actuals: actuals, inside: span,
                                         watchAvailable: false, maximumSampleGap: maximumSampleGap, asOf: asOf),
            ChargingInactivitySleepEngine.records(readings: iPhoneReadings, actuals: actuals, inside: span,
                                                  watchAvailable: false, maximumSampleGap: maximumSampleGap, asOf: asOf),
        ]
        let picks = SleepFusion.phoneOnly(
            wearable: wearable.map(ClassifierAdapter.interval),
            tiers: detectors.map { $0.map { ClassifierAdapter.interval($0.span(asOf: asOf)) } }
        )
        // 같은 밤(앞뒤 6시간 안)에 워치·HealthKit 수면이 있으면 겹치지 않는 휴대폰 추정 수면도 버린다(SLP1111A01).
        let wearableNights = wearable.map { TimeSpan(start: $0.start.addingTimeInterval(-6 * 3_600), end: $0.end.addingTimeInterval(6 * 3_600)) }
        return picks.map { detectors[$0.tier][$0.index] }
            .filter { record in !wearableNights.contains { $0.intersection(with: record.span(asOf: asOf)) != nil } }
            .sorted {
            $0.startedAt != $1.startedAt ? $0.startedAt < $1.startedAt : $0.id.uuidString < $1.id.uuidString
        }
    }

    /// 휴대폰만으로 만든 자동 수면인가(엄격 규칙 포함).
    public static func isPhoneSleep(_ actual: ActualRecord) -> Bool {
        AutomaticModelVersion.matches(actual.modelVersion, AutomaticModelVersion.phoneSleep)
            || AutomaticModelVersion.matches(actual.modelVersion, AutomaticModelVersion.strictSleep)
    }

    /// 워치·HealthKit 수면이 들어오면 그 시간과 겹치는 휴대폰 수면을 바로 뺀다. 하루 갱신의
    /// `records`와 같은 웨어러블 우선 규칙을 건강 갱신 경로에서도 지킨다. 사용자 기록은 그대로 둔다.
    public static func droppingCovered(_ actuals: [ActualRecord], by sessions: [SleepSession], inside span: TimeSpan, asOf date: Date) -> [ActualRecord] {
        let wearable = sessions.compactMap { $0.span.intersection(with: span) }
        guard !wearable.isEmpty else { return actuals }
        return actuals.filter { actual in
            guard isPhoneSleep(actual), !ActualRecord.userOwned(actual) else { return true }
            let span = actual.span(asOf: date)
            return !wearable.contains { ($0.intersection(with: span)?.duration ?? 0) > 0 }
        }
    }
}

/// 하루 갱신이 `applyClassifierOutput`에 넘기는 입력. 지문이 같은 갱신과 전체 갱신이 같은 순서를 쓴다.
public struct ClassifierRefreshInput: Sendable {
    public var span: TimeSpan
    public var mealReadings: [SensorReading]
    public var contextStays: [PlaceStay]
    public var contextTravel: [TravelSegment]
    public var contextReadings: [SensorReading]
    public var motionActivities: [MotionActivityRecord]
    public var archivedReadings: [SensorReading]
    public var watchSummaries: [TaptionWatchSensorSummary]
    public var watchAccelerationSamples: [TaptionWatchAccelerationSample]
    public var sleepReadings: [SensorReading]
    public var sleepSpan: TimeSpan
    public var classifiedReadings: [SensorReading]
    public var gapReadings: [SensorReading]
    /// 밤 구간(전날 18시~당일 12시)의 iOS 동작 기록. 위치를 끈 밤의 점수형 수면에 쓴다(SLP1110A01).
    public var sleepMotionActivities: [MotionActivityRecord] = []

    public init(
        span: TimeSpan,
        mealReadings: [SensorReading],
        contextStays: [PlaceStay],
        contextTravel: [TravelSegment],
        contextReadings: [SensorReading],
        motionActivities: [MotionActivityRecord],
        archivedReadings: [SensorReading],
        watchSummaries: [TaptionWatchSensorSummary],
        watchAccelerationSamples: [TaptionWatchAccelerationSample],
        sleepReadings: [SensorReading],
        sleepSpan: TimeSpan,
        classifiedReadings: [SensorReading],
        gapReadings: [SensorReading],
        sleepMotionActivities: [MotionActivityRecord] = []
    ) {
        self.span = span
        self.mealReadings = mealReadings
        self.contextStays = contextStays
        self.contextTravel = contextTravel
        self.contextReadings = contextReadings
        self.motionActivities = motionActivities
        self.archivedReadings = archivedReadings
        self.watchSummaries = watchSummaries
        self.watchAccelerationSamples = watchAccelerationSamples
        self.sleepReadings = sleepReadings
        self.sleepSpan = sleepSpan
        self.classifiedReadings = classifiedReadings
        self.gapReadings = gapReadings
        self.sleepMotionActivities = sleepMotionActivities
    }
}
