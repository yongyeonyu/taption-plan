import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

public struct FrequentPlaceResolutionEngine: Sendable {
    public func applying(
        _ frequentPlaces: [FrequentPlace],
        to detectedPlaces: [PlaceStay],
        readings: [SensorReading]
    ) -> [PlaceStay] {
        let candidates = frequentPlaces.filter {
            $0.point != nil && $0.isAutomaticRecordingEnabled
        }
        guard !candidates.isEmpty else { return detectedPlaces }
        let readingIndex = SensorEvidenceTimeIndex(readings: readings)

        return detectedPlaces.map { place in
            guard let point = place.point,
                  let match = nearestMatch(
                    to: point,
                    candidates: candidates,
                    readings: readingIndex.readings(in: place.span)
                  ) ?? zoneMatch(
                    candidates: candidates,
                    span: place.span,
                    readings: readingIndex.readings(in: place.span)
                  ) else {
                return place
            }

            // 짧은 방문은 일반 장소로 남겨 두고, 설정한 체류 시간 이상일
            // 때만 자주가는 곳으로 확정합니다.
            let minimumDwellMinutes = match.kind == .restaurant
                ? 15
                : match.minimumDwellMinutes
            guard place.span.duration
                    >= TimeInterval(minimumDwellMinutes * 60) else {
                return place
            }

            var updated = place
            updated.placeKey = match.stablePlaceKey
            updated.displayName = match.name
            updated.buildingName = match.name

            let placeReadings = readingIndex.readings(in: place.span)
            let anchor = placeReadings.min { $0.timestamp < $1.timestamp }
            // 층수는 이 관측에서 파생된다. 표본은 7일 뒤 지워지므로 근거가
            // 된 숫자를 기록 옆에 남겨 둔다. 이번 새로고침에 표본이 없다면
            // 이미 적어 둔 근거를 지우지 않는다.
            if let evidence = anchor.flatMap({ FloorEvidence($0) }) {
                updated.floorEvidence = evidence
            }

            // A user-confirmed floor is the building anchor. GPS altitude and
            // barometric altitude drift by several metres while standing in
            // one place, so recalculating from the first sample made a fixed
            // home/company floor jump on every refresh. Real floor changes
            // are handled separately by FloorTimelineEngine after they remain
            // stable across multiple samples.
            if let floor = match.floor {
                // 등록된 기준 층은 날씨·문 개폐·사람 움직임에 따른
                // 기압/GPS drift로 덮지 않는다. 실제 층 이동은 여러 표본을
                // 본 FloorTimelineEngine이 별도로 확정한다.
                updated.floor = floor
                updated.confidence = .high
            } else if let calibration = match.floorCalibration,
                      let estimate = FloorCalibrationEngine().estimate(
                          readings: placeReadings,
                          calibration: calibration
                      ) {
                updated.floor = estimate.floor
                updated.confidence = estimate.confidence
            }
            updated.isConfirmed = true
            return updated
        }
    }

    /// 체류 중심이 반경 밖이어도 표본이 세 원 판정으로 체류의 절반 넘게 그 안에 있었으면 그 장소다.
    /// 반경을 줄인 장소에서 표본 몇 개가 중심을 끌어 머문 것을 놓치지 않게 한다.
    private func zoneMatch(
        candidates: [FrequentPlace],
        span: TimeSpan,
        readings: [SensorReading]
    ) -> FrequentPlace? {
        return candidates.filter { place in
            guard let center = place.point else { return false }
            let covered = PlaceZoneStayTracker.stays(readings: readings, center: center, radius: place.radiusMeters)
                .reduce(0) { $0 + ($1.span.intersection(with: span)?.duration ?? 0) }
            return covered >= span.duration / 2
        }.min { $0.radiusMeters < $1.radiusMeters }
    }

    /// 기준점을 고친 뒤, 이미 저장된 이 장소의 체류를 새 기준으로 다시
    /// 매긴다. 기록이 스스로 지닌 근거를 먼저 쓰고, 그것이 없는 옛 기록은
    /// 7일 보관분과 대표 GPS 고도 순으로 보완한다. 어느 근거도 없을 때만
    /// 있던 층수를 그대로 둔다.
    public func reapplyingFloors(
        of place: FrequentPlace,
        to places: [PlaceStay],
        readings: [SensorReading]
    ) -> [PlaceStay] {
        guard let calibration = place.floorCalibration else { return places }
        let key = place.stablePlaceKey
        let readingIndex = SensorEvidenceTimeIndex(readings: readings)
        let engine = FloorCalibrationEngine()
        return places.map { stay in
            guard stay.placeKey == key else { return stay }
            let estimate: CalibratedAltitudeEstimate?
            if let evidence = stay.floorEvidence {
                estimate = engine.estimate(
                    evidence: evidence,
                    at: stay.point ?? place.point,
                    calibration: calibration
                )
            } else {
                let stayReadings = readingIndex.readings(in: stay.span)
                if !stayReadings.isEmpty {
                    estimate = engine.estimate(
                        readings: stayReadings,
                        calibration: calibration
                    )
                } else if let point = stay.point,
                          point.altitude.isFinite {
                    // 예전 기록도 대표 GPS 고도는 자체 보관한다. 기압 원본이
                    // 만료됐더라도 이 낮은 신뢰도의 근거로 현재 보정값을 다시
                    // 적용할 수 있으며, 저장된 좌표와 원본 센서는 바꾸지 않는다.
                    estimate = engine.estimate(
                        evidence: FloorEvidence(measuredAt: stay.span.start),
                        at: point,
                        calibration: calibration
                    )
                } else {
                    estimate = nil
                }
            }
            guard let estimate else { return stay }
            var updated = stay
            updated.floor = estimate.floor
            updated.confidence = estimate.confidence
            return updated
        }
    }

    /// 층 이동 기록도 기준 층 위에 얹혀 있다. 오르내린 층수는 그대로 두고
    /// 출발 층만 새 기준으로 다시 매겨 도착 층까지 함께 옮긴다. 사용자가
    /// 직접 고른 도착 층은 건드리지 않는다.
    public func reapplyingFloors(
        of place: FrequentPlace,
        to transitions: [FloorTransition]
    ) -> [FloorTransition] {
        guard let calibration = place.floorCalibration else {
            return transitions
        }
        let key = place.stablePlaceKey
        let engine = FloorCalibrationEngine()
        return transitions.map { transition in
            guard transition.placeKey == key,
                  !transition.isUserConfirmed,
                  let evidence = transition.floorEvidence,
                  let from = transition.fromFloor,
                  let estimate = engine.estimate(
                    evidence: evidence,
                    at: place.point,
                    calibration: calibration
                  ) else {
                return transition
            }
            var updated = transition
            updated.fromFloor = estimate.floor
            updated.toFloor = transition.toFloor.map {
                $0 - from + estimate.floor
            }
            return updated
        }
    }

    /// `applying` 은 확정된 체류의 `placeKey` 를 자주가는 곳의 안정 키로
    /// 바꾼다. 그 키로 장소 종류를 되찾아 정지 구간 문맥 추론에 넘긴다.
    public func kindsByPlaceKey(
        _ frequentPlaces: [FrequentPlace]
    ) -> [String: FrequentPlaceKind] {
        frequentPlaces.reduce(into: [:]) { $0[$1.stablePlaceKey] = $1.kind }
    }

    /// 반경 안 후보를 점수로 고른다(ALG1102A01). 회사 반경 안의 식당에 있으면 식당이 이긴다.
    /// 높이가 어긋나는 후보는 빼서 5층 사무실이 1층 식당으로 잡히지 않게 하고, 하나만 남는 경우 그 하나를 높이로 지우지 않는다.
    /// 사용자가 정한 장소의 좌표·키는 바꾸지 않는다. 판정 입력일 뿐이다.
    public func nearestMatch(
        to point: GeoPoint,
        candidates: [FrequentPlace],
        readings: [SensorReading] = []
    ) -> FrequentPlace? {
        let containing = candidates.compactMap { frequent -> (FrequentPlace, Double)? in
            guard let frequentPoint = frequent.point else { return nil }
            let distance = distanceMeters(point, frequentPoint)
            return distance <= frequent.radiusMeters
                ? (frequent, distance)
                : nil
        }
        let places = containing.map(\.0)
        // 높이는 같은 자리에 겹친 곳만 가른다. 한쪽이 수평으로 훨씬 가까우면 기압 오차로 빼지 않는다.
        let closest = containing.map(\.1).min() ?? 0
        let atHeight = containing.filter { candidate in
            candidate.1 <= closest + 1 && containing.contains { $0.1 >= candidate.1 + Self.horizontalDecisionMeters }
                || !PlaceHeightMatch.isAtOtherHeight(candidate.0, among: places, readings: readings)
        }
        let accuracy = point.horizontalAccuracy >= 0 ? point.horizontalAccuracy : 0
        return (atHeight.isEmpty ? containing : atHeight)
            .max(by: {
                let left = Self.matchScore(distance: $0.1, radius: $0.0.radiusMeters, accuracy: accuracy)
                let right = Self.matchScore(distance: $1.1, radius: $1.0.radiusMeters, accuracy: accuracy)
                return left != right ? left < right : $0.0.stablePlaceKey > $1.0.stablePlaceKey
            })?
            .0
    }

    private static let horizontalDecisionMeters = 60.0

    /// 위치 오차를 감안해 반경 안에 있을 확률에 장소 크기 가중을 곱한다. 작은 장소가 더 구체적인 답이라
    /// 식당(30m)은 회사(100m 이상) 반경 안에서도 이기고, 크기가 비슷하면 거리와 정확도가 가른다.
    public static func matchScore(distance: Double, radius: Double, accuracy: Double) -> Double {
        let sigma = max(5, accuracy)
        let inside = 0.5 * erfc(-(radius - distance) / (sigma * 2.0.squareRoot()))
        return inside * 100 / (30 + radius)
    }

    public init() {}
}

/// 실내에서 가만히 있으면 iOS가 위치를 몇 시간씩 주지 않는다. 체류 판정은 표본이 90분 넘게 비면 끊으므로
/// 「회사에 도착 → 위치 없음 → 회사에서 출발」이 통째로 사라져 장소도 대분류도 비었다(PLG1126A01).
/// 빈 시간의 앞뒤가 같은 등록 지점이고 그사이 탈것 움직임이 없으면 그곳에 머문 것으로 잇는다.
public enum RegisteredPlaceSilentStay: Sendable {
    /// 이보다 오래 비면 다녀왔는지 알 수 없어 잇지 않는다.
    public static let maximumSilence: TimeInterval = 6 * 60 * 60
    /// 빈 시간 앞의 같은 곳 표본은 이 간격 안이면 같은 방문으로 앞당긴다.
    private static let arrivalGap: TimeInterval = 10 * 60
    private static let maximumAccuracyMeters = 100.0
    /// 빈 시간 앞에 이만큼 그곳에 있었거나, 빈 시간의 대부분이 「가만히 있음」이어야 잇는다. 지나가며 한 번 찍힌 것은 잇지 않는다.
    private static let minimumPresence: TimeInterval = 5 * 60
    /// 걷기·달리기가 이만큼 이어졌으면 나갔다 온 것으로 본다.
    private static let walkAway: TimeInterval = 15 * 60

    private static func walkedAway(_ spans: [TimeSpan]) -> Bool {
        var continuous: TimeSpan?
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let previous = continuous, span.start <= previous.end {
                continuous = TimeSpan(start: previous.start, end: max(previous.end, span.end))
            } else {
                continuous = span
            }
            if let continuous, continuous.duration >= walkAway { return true }
        }
        return false
    }

    public static func applying(
        to places: [PlaceStay],
        readings: [SensorReading],
        frequentPlaces: [FrequentPlace],
        motionActivities: [MotionActivityRecord]
    ) -> [PlaceStay] {
        // 식당은 몇 시간씩 머무는 곳이 아니라 식사 판정이 따로 맡는다.
        let candidates = frequentPlaces.filter {
            $0.point != nil && $0.isAutomaticRecordingEnabled && $0.kind != .restaurant
        }
        guard !candidates.isEmpty else { return places }
        let all = frequentPlaces.filter { $0.point != nil && $0.isAutomaticRecordingEnabled }
        let samples = readings
            .filter {
                RouteTimelineTimestamp.isValid($0.timestamp)
                    && (0...maximumAccuracyMeters).contains($0.point?.horizontalAccuracy ?? -1)
            }
            .sorted { $0.timestamp < $1.timestamp }
        let engine = FrequentPlaceResolutionEngine()
        func place(at index: Int) -> FrequentPlace? {
            samples[index].point.flatMap { engine.nearestMatch(to: $0, candidates: all) }
        }
        let silence = PlaceDetectionEngine().maximumSampleGap
        var result = places
        for index in samples.indices.dropFirst() {
            let gap = samples[index].timestamp.timeIntervalSince(samples[index - 1].timestamp)
            guard gap > silence, gap <= maximumSilence,
                  let before = place(at: index - 1), let after = place(at: index), before.id == after.id,
                  candidates.contains(where: { $0.id == before.id }) else { continue }
            let hidden = TimeSpan(start: samples[index - 1].timestamp, end: samples[index].timestamp)
            var foot: [TimeSpan] = []
            var stationary: [TimeSpan] = []
            var rodeAway = false
            for record in motionActivities {
                guard let span = record.span.intersection(with: hidden) else { continue }
                switch record.motion {
                case .automotive, .cycling: rodeAway = true
                case .walking, .running: foot.append(span)
                case .stationary: stationary.append(span)
                default: break
                }
                if rodeAway { break }
            }
            guard !rodeAway, !walkedAway(foot) else { continue }
            // 정확도가 낮아 판정에 쓰지 않은 표본이라도 오차를 빼고도 반경 밖이면 그곳을 벗어난 것이다.
            guard !readings.contains(where: { reading in
                guard reading.timestamp > hidden.start, reading.timestamp < hidden.end, let point = reading.point,
                      point.horizontalAccuracy > maximumAccuracyMeters, let center = before.point else { return false }
                return distanceMeters(point, center) - point.horizontalAccuracy > before.radiusMeters
            }) else { continue }
            var first = index - 1
            while first > 0,
                  samples[first].timestamp.timeIntervalSince(samples[first - 1].timestamp) <= arrivalGap,
                  place(at: first - 1)?.id == before.id {
                first -= 1
            }
            guard samples[index - 1].timestamp.timeIntervalSince(samples[first].timestamp) >= minimumPresence
                    || TimeSpan.unionDuration(stationary) * 2 >= hidden.duration else { continue }
            // 겹치거나 맞닿은 같은 곳 조각은 이 체류 하나로 합친다.
            var span = TimeSpan(start: samples[first].timestamp, end: hidden.end)
            while true {
                let joined = result.filter { other in
                    other.span.start <= span.end && other.span.end >= span.start
                        && (other.placeKey == before.stablePlaceKey
                            || other.point.flatMap { engine.nearestMatch(to: $0, candidates: all) }?.id == before.id)
                }
                guard !joined.isEmpty else { break }
                span = TimeSpan(start: min(span.start, joined.map(\.span.start).min() ?? span.start),
                                end: max(span.end, joined.map(\.span.end).max() ?? span.end))
                let ids = Set(joined.map(\.id))
                result.removeAll { ids.contains($0.id) }
            }
            var stay = PlaceStay(
                placeKey: before.stablePlaceKey, displayName: before.name,
                span: span, confidence: .medium, point: samples[index - 1].point
            )
            stay.buildingName = before.name
            stay.floor = before.floor
            stay.isConfirmed = true
            result.append(stay)
        }
        return result.sorted { $0.span.start < $1.span.start }
    }
}

/// 지정 장소의 층·기준 고도와 체류 고도를 견준다(ALT1102A01).
public enum PlaceHeightMatch: Sendable {
    /// 기압 절대값은 날씨로 몇 시간 만에 수십 미터씩 움직인다. 기준을 그 방문 안에서 잰 경우만 비교한다(ALG1102A01).
    private static let visitMargin: TimeInterval = 30 * 60
    private static let gpsToleranceMeters = 12.0

    /// 체류 표본 기준으로 겹친 다른 장소보다 수평으로 `margin`m 이상 가까운가. 그러면 높이를 볼 필요가 없다.
    public static func isClearlyClosest(
        _ place: FrequentPlace,
        among places: [FrequentPlace],
        readings: [SensorReading],
        margin: Double = 60
    ) -> Bool {
        func median(_ target: GeoPoint) -> Double? {
            let values = readings.compactMap(\.point).map { PlaceZoneStayTracker.centerDistance($0, target) }.sorted()
            return values.isEmpty ? nil : values[values.count / 2]
        }
        guard let center = place.point, let own = median(center) else { return false }
        return places.allSatisfy { other in
            guard other.id != place.id, let point = other.point, let distance = median(point) else { return true }
            return distance >= own + margin
        }
    }

    /// `maximumGPSVerticalError`보다 수직 오차가 큰 GPS 고도만 있으면 빼지 않는다. 층을 가를 만큼 믿을 수 없다.
    public static func isAtOtherHeight(
        _ place: FrequentPlace,
        among places: [FrequentPlace],
        readings: [SensorReading],
        maximumGPSVerticalError: Double = .infinity
    ) -> Bool {
        guard places.count >= 2, !readings.isEmpty, let targetFloor = place.floor else { return false }
        // 층만 적은 장소는 겹친 다른 장소의 기준 고도에 층 차이를 더해 쓴다(같은 건물이라고 본다).
        let own = references(of: place)
        let sources = own.isEmpty ? places.filter { $0.id != place.id }.flatMap(references) : own
        guard let reference = sources.min(by: { abs($0.0.floor - targetFloor) < abs($1.0.floor - targetFloor) }) else { return false }
        let floorHeight = max(2.2, reference.1)
        let times = readings.map(\.timestamp)
        let visit = (times.min() ?? .distantPast)...(times.max() ?? .distantFuture)
        let measured = readings.compactMap { reading -> (meters: Double, source: AltitudeDelta.Source)? in
            guard let delta = AltitudeDelta.between(
                sample(reference.0, visit: visit),
                and: currentSample(reading)
            ) else { return nil }
            return (delta.meters, delta.source)
        }
        guard let source = measured.first?.source else { return false }
        let values = measured.filter { $0.source == source }.map(\.meters).sorted()
        let expected = Double(targetFloor - reference.0.floor) * floorHeight
        let gap = abs(values[values.count / 2] - expected)
        switch source {
        case .relativeAltitude: return gap > floorHeight * 0.75
        case .pressure: return gap > floorHeight * 1.5
        case .gps:
            let errors = readings.compactMap { $0.point?.verticalAccuracy }.filter { $0 >= 0 }.sorted()
            guard let error = errors.isEmpty ? nil : errors[errors.count / 2], error <= maximumGPSVerticalError else { return false }
            return gap > max(floorHeight * 1.5, gpsToleranceMeters)
        }
    }

    private static func references(of place: FrequentPlace) -> [(FloorCalibrationPoint, Double)] {
        // 지도에서 찍기만 한 장소는 기준 고도가 없다.
        (place.floorCalibration?.resolvedReferencePoints ?? [])
            .filter { $0.point.verticalAccuracy >= 0 || $0.pressureKilopascals != nil || $0.relativeAltitudeMeters != nil }
            .map { ($0, place.floorHeightMeters) }
    }

    private static func sample(_ reference: FloorCalibrationPoint, visit: ClosedRange<Date>) -> AltitudeDelta.Sample {
        var value = AltitudeDelta.Sample(reference)
        if reference.point.verticalAccuracy < 0 { value.altitudeMeters = nil }
        let isSameVisit = reference.capturedAt >= visit.lowerBound.addingTimeInterval(-visitMargin)
            && reference.capturedAt <= visit.upperBound.addingTimeInterval(visitMargin)
        if !isSameVisit { value.pressureKilopascals = nil }
        return value
    }

    private static func currentSample(_ reading: SensorReading) -> AltitudeDelta.Sample {
        var value = AltitudeDelta.Sample(reading)
        if (reading.point?.verticalAccuracy ?? -1) < 0 { value.altitudeMeters = nil }
        return value
    }
}

/// 등록되지 않았는데 반복해서 머문 자리. 앱은 이름을 지어내지 않고, 이미
/// 역지오코딩으로 받아 둔 이름이 있으면 그것만 제안한다. 등록은 사용자가 한다.
public struct FrequentPlaceSuggestion: Identifiable, Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// 한 주 안에 세 번 이상.
        case weekly
        /// 한 달 안에 열 번 이상.
        case monthly
    }

    public var id: String
    public var point: GeoPoint
    public var suggestedName: String?
    public var visitCount: Int
    public var firstVisitedAt: Date
    public var lastVisitedAt: Date
    public var reason: Reason

    public init(
        id: String,
        point: GeoPoint,
        suggestedName: String? = nil,
        visitCount: Int,
        firstVisitedAt: Date,
        lastVisitedAt: Date,
        reason: Reason
    ) {
        self.id = id
        self.point = point
        self.suggestedName = suggestedName
        self.visitCount = visitCount
        self.firstVisitedAt = firstVisitedAt
        self.lastVisitedAt = lastVisitedAt
        self.reason = reason
    }
}
