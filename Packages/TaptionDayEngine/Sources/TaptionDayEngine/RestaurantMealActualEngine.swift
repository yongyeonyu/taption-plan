import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 등록 식당의 반경 안에서 센서 위치가 연속으로 관측된 구간만 식사로
/// 투영한다. 장소 체류 감지의 기본 반경(70m)과 등록 식당 반경이 달라도
/// 식당 기준을 그대로 적용하기 위해 원본 위치 표본을 직접 읽는다.
public enum RestaurantMealActualEngine: Sendable {
    public static let modelVersion = AutomaticModelVersion.restaurantMeal
    /// 관측 10분이면 식사(대표 결정 2026-11-24, RST1124A02). 15분 넘게 관측돼야 확신 높음.
    public static let minimumDuration: TimeInterval = 10 * 60, highConfidenceDuration: TimeInterval = 15 * 60
    /// 실내에서는 iOS가 위치를 멈춰 표본이 길게 빈다. 앞뒤가 식당 안이면 이만큼까지 이어 식사로 본다.
    public static let maximumSampleGap: TimeInterval = 60 * 60

    public static func records(
        restaurants: [FrequentPlace],
        readings: [SensorReading],
        watchSummaries: [TaptionWatchSensorSummary] = [],
        watchAccelerationSamples: [TaptionWatchAccelerationSample] = [],
        inside: TimeSpan,
        asOf: Date = .now
    ) -> [ActualRecord] {
        let observed = TimeSpan(start: inside.start, end: min(inside.end, asOf))
        guard observed.duration > 0 else { return [] }
        let ordered = readings
            .filter {
                RouteTimelineTimestamp.isValid($0.timestamp)
                    && observed.contains($0.timestamp)
            }
            .sorted { $0.timestamp < $1.timestamp }
        return restaurants
            .filter {
                $0.kind == .restaurant
                    && $0.isAutomaticRecordingEnabled
                    && $0.point != nil
            }
            .flatMap { restaurant in
                stays(for: restaurant, among: restaurants, in: ordered)
                    .compactMap { stay -> ActualRecord? in
                        let span = TimeSpan(
                            start: max(stay.span.start, observed.start),
                            end: min(stay.span.end, observed.end)
                        )
                        guard span.duration >= minimumDuration else {
                            return nil
                        }
                        var evidence = [
                            "등록 식당: \(restaurant.displayName)",
                            "반경 내 10분 이상 연속 체류",
                        ]
                        if !stay.unobserved.isEmpty {
                            evidence.append("관측 안 된 시간 \(Int((stay.span.duration - stay.observedDuration) / 60))분")
                        }
                        evidence.append(contentsOf: watchEvidence(
                            summaries: watchSummaries,
                            rawSamples: watchAccelerationSamples,
                            inside: span
                        ))
                        return ActualRecord(
                            id: stableID(restaurant: restaurant, span: span),
                            planID: nil,
                            title: "식사 · \(restaurant.displayName)",
                            categoryID: "eating",
                            startedAt: span.start,
                            endedAt: span.end,
                            source: .location,
                            confidence: stay.observedDuration < highConfidenceDuration ? .medium : .high,
                            createdAt: span.start,
                            behavior: "meal",
                            evidence: evidence,
                            modelVersion: modelVersion
                        )
                    }
            }
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// 등록 식당의 체류 판정은 매번 새로 따른다(MEAL1103A1). 회사로 묶였던 때 잠긴 `근무`가
    /// 식당을 등록한 뒤에도 제목·분류를 지켜 식당 근거를 단 근무로 남던 것을 막는다. 사용자 기록은 그대로 이긴다.
    public static func freshWins(previous: ActualRecord, candidate: ActualRecord) -> Bool {
        previous.source == .location && candidate.source == .location
            && !previous.manuallyCorrected && !ActualRecord.userOwned(previous)
            && (isRegisteredRestaurantStay(previous) || isRegisteredRestaurantStay(candidate))
    }

    public static func isRegisteredRestaurantStay(_ actual: ActualRecord) -> Bool {
        actual.evidence.contains("자주가는 곳: 식당")
    }

    /// 앱이 자동으로 끝낸 걷기 세션. 정지 판정이 늦으면 식사 내내 이어져 이동으로 덮는다.
    private static func isAutomaticWalkSession(_ actual: ActualRecord) -> Bool {
        actual.title == "걷기" && actual.categoryID == "activity" && actual.source == .location
            && actual.planID == nil && actual.modelVersion == nil
    }

    /// 식사 시간을 자동 업무·수업·걷기 세션 기록에서 잘라 낸다. 회사 반경 안 식당에 머문 시간은 업무가 아니다(대표 지시).
    /// 사용자가 직접 고치거나 넣은 기록은 건드리지 않는다.
    public static func carvingMeals(
        from actuals: [ActualRecord],
        activityCorrections: [UUID: ActivityCorrection] = [:],
        asOf: Date = .now
    ) -> [ActualRecord] {
        // 관측 안 된 체류의 식사 후보는 사용자가 확인한 뒤에만 업무를 자른다.
        let meals = actuals.filter {
            guard $0.source == .location else { return false }
            if AutomaticModelVersion.matches($0.modelVersion, modelVersion) { return true }
            return AutomaticModelVersion.matches($0.modelVersion, UnobservedStayEngine.modelVersion)
                && ActualRecord.userOwned($0, activityCorrections: activityCorrections)
        }.map { $0.span(asOf: asOf) }.sorted { $0.start < $1.start }
        guard !meals.isEmpty else { return actuals }
        return actuals.flatMap { actual -> [ActualRecord] in
            guard actual.categoryID == "work" || actual.categoryID == "study" || isAutomaticWalkSession(actual),
                  !ActualRecord.userOwned(actual, activityCorrections: activityCorrections)
            else { return [actual] }
            let whole = actual.span(asOf: asOf)
            // 겹치는 식사가 없으면 조각을 만들지 않는다(기록마다 전체 식사를 돌며 배열을 새로 만들었다, PRF1211A01).
            guard meals.contains(where: { whole.intersection(with: $0) != nil }) else { return [actual] }
            var pieces = [whole]
            for meal in meals {
                pieces = pieces.flatMap { piece -> [TimeSpan] in
                    guard piece.intersection(with: meal) != nil else { return [piece] }
                    return [
                        TimeSpan(start: piece.start, end: min(piece.end, meal.start)),
                        TimeSpan(start: max(piece.start, meal.end), end: piece.end),
                    ].filter { $0.duration >= minimumCarvedPiece }
                }
            }
            if pieces.count == 1, pieces[0] == actual.span(asOf: asOf) { return [actual] }
            return pieces.enumerated().map { index, piece in
                var value = actual
                // 첫 조각은 원래 id를 지켜 재계산해도 같은 기록으로 이어진다.
                if index > 0 { value.id = stableUUID("carved|\(actual.id.uuidString)|\(Int(piece.start.timeIntervalSinceReferenceDate))") }
                value.startedAt = piece.start
                value.endedAt = piece.end
                return value
            }
        }
    }

    private static let minimumCarvedPiece: TimeInterval = 60

    private static func watchEvidence(
        summaries: [TaptionWatchSensorSummary],
        rawSamples: [TaptionWatchAccelerationSample],
        inside span: TimeSpan
    ) -> [String] {
        let rawCount = rawSamples.filter { span.contains($0.capturedAt) }.count
        guard rawCount >= 3 else { return [] }
        let overlapping = summaries.filter {
            TimeSpan(start: $0.startedAt, end: $0.endedAt)
                .intersection(with: span) != nil
        }
        if let behavior = overlapping
            .compactMap({ summary -> (WatchBehaviorKind, Double)? in
                guard let behavior = summary.behavior else { return nil }
                return (behavior, summary.behaviorConfidenceScore ?? 0.5)
            })
            .max(by: { $0.1 < $1.1 }), behavior.1 >= 0.55 {
            return ["Apple Watch \(behavior.0.title) 감지"]
        }
        return rawCount >= 3 ? ["Apple Watch 가속도 활동"] : []
    }

    /// 지도의 세 원과 같은 판정으로 체류를 찾는다. 겹친 장소와 높이가 어긋나는 체류는 뺀다.
    /// 간격은 식당 기준(`maximumSampleGap`)으로 끊어, 오래 비운 뒤 돌아온 것을 한 끼로 잇지 않는다.
    private static func stays(
        for restaurant: FrequentPlace,
        among places: [FrequentPlace],
        in readings: [SensorReading]
    ) -> [PlaceZoneStayTracker.Stay] {
        guard let anchor = restaurant.point else { return [] }
        var pieces: [[SensorReading]] = []
        for reading in readings {
            if let last = pieces.last?.last,
               reading.timestamp.timeIntervalSince(last.timestamp) <= maximumSampleGap {
                pieces[pieces.count - 1].append(reading)
            } else {
                pieces.append([reading])
            }
        }
        let overlapping = places.filter { place in
            guard let point = place.point else { return false }
            return PlaceZoneStayTracker.centerDistance(point, anchor) <= place.radiusMeters + restaurant.radiusMeters
        }
        return pieces.flatMap { piece in
            PlaceZoneStayTracker.stays(readings: piece, center: anchor, radius: restaurant.radiusMeters)
        }.filter { stay in
            let inside = readings.filter { stay.span.contains($0.timestamp) }
            return PlaceHeightMatch.isClearlyClosest(restaurant, among: overlapping, readings: inside)
                || !PlaceHeightMatch.isAtOtherHeight(restaurant, among: overlapping, readings: inside, maximumGPSVerticalError: 12)
        }
    }

    private static func stableID(
        restaurant: FrequentPlace,
        span: TimeSpan
    ) -> UUID {
        stableUUID(
            "\(modelVersion)|\(restaurant.id.uuidString)|"
                + "\(Int(span.start.timeIntervalSinceReferenceDate.rounded()))|"
                + "\(Int(span.end.timeIntervalSinceReferenceDate.rounded()))"
        )
    }

    private static func stableUUID(_ key: String) -> UUID {
        StableRecordID.indexMixedFNV(key)
    }
}
