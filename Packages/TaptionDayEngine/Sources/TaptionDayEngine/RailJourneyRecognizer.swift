import Foundation
import TaptionPlanEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 지하철 탑승을 하루 원본 전체에서 찾는다(SUB1102A01).
///
/// 행동 구간은 모션이 바뀔 때마다 1~5분 조각으로 나뉘어, 조각마다 조건을 보면 역이 두 개 잡힐 수 없다.
/// 그래서 "역 → 역" 이동을 먼저 찾아 잇고, 이어진 탑승 전체를 `SubwayEvidenceGate`로 판정한다.
/// 아직 내리지 않은 탑승은 하차역 조건을 잴 수 없으니 막지 않는다.
public enum RailJourneyRecognizer: Sendable {
    public struct Journey: Equatable, Sendable {
        public var span: TimeSpan
        public var route: SubwayRoutePath
        public var stationNames: [String]
        public var likelihood: RailRideLikelihood.Assessment
        /// 환승 뒤 다음 역에 닿기 전 구간의 실측 거리. 노선을 모르는 구간에만 있다.
        public var measuredMeters: Double?

        public init(
            span: TimeSpan,
            route: SubwayRoutePath,
            stationNames: [String],
            likelihood: RailRideLikelihood.Assessment,
            measuredMeters: Double? = nil
        ) {
            self.span = span
            self.route = route
            self.stationNames = stationNames
            self.likelihood = likelihood
            self.measuredMeters = measuredMeters
        }
    }

    public static let stationRadiusMeters = SubwayEvidenceGate.stationRadiusMeters
    private static let maximumAccuracyMeters = 100.0
    /// 역과 역 사이가 이보다 느리면 타고 간 것이 아니다(승강장 대기는 앞 역에 남아 있어 빠진다).
    private static let minimumRideSpeed = 3.0
    private static let maximumRideSpeed = 45.0
    /// 역 사이 표본이 노선에서 이만큼 벗어나면 다른 길로 간 것이다.
    private static let maximumOffRouteMeters = 700.0
    private static let maximumStepsPerMinute = 40.0
    /// 환승까지 한 번의 탑승으로 잇는 간격.
    private static let maximumLegGap: TimeInterval = 25 * 60
    /// 차량 오디오는 탑승 앞뒤로 이만큼까지 본다. 주차장에서 끊긴 연결도 차를 탔다는 뜻이다.
    private static let carAudioContext: TimeInterval = 5 * 60
    private static let minimumGPSLossShare = 0.35
    private static let dwellExemptStations = 3
    /// 마지막 역 반경에 이보다 오래 있으면 타고 있는 것이 아니라 내린 것이다. 집 근처 역에서 밤까지 탑승으로 늘어나지 않게 한다.
    private static let maximumOngoingStationStay: TimeInterval = 10 * 60
    /// 환승 뒤 이 시간 안에 다음 역이 잡히지 않으면 지하철이라고 볼 수 없다.
    private static let maximumUnconfirmedLeg: TimeInterval = 10 * 60
    private static let minimumBoardedSpeed = 5.0

    private struct Visit {
        public var name: String
        public var first: Date
        public var last: Date
        /// 방문을 연 위치. 튄 방문을 가를 때만 쓴다.
        public var point: GeoPoint
    }

    /// 이보다 짧게 머문 방문만 튄 위치로 볼 수 있다. 실제로 내린 역은 이보다 오래 잡힌다.
    private static let teleportVisitDuration: TimeInterval = 2 * 60

    public static func journeys(readings: [SensorReading]) -> [Journey] {
        // 걸으면서도 연결돼 있던 이어폰은 차량 오디오가 아니다(SUB1111A01).
        let ordered = withoutTeleportFixes(CarAudioTravelConfirmation.withoutWornAudio(readings
            .filter { RouteTimelineTimestamp.isValid($0.timestamp) }
            .sorted { $0.timestamp < $1.timestamp }))
        var chains: [[Visit]] = []
        var chain: [Visit] = []
        let visits = stationVisits(ordered)
        for (from, to) in zip(visits, visits.dropFirst()) {
            if isRide(from: from, to: to, readings: ordered) {
                if chain.isEmpty { chain = [from] }
                chain.append(to)
            } else if chain.count >= 2, to.first.timeIntervalSince(from.last) <= maximumLegGap, from.name == to.name {
                // 같은 역을 잠깐 벗어났다 돌아온 환승은 끊지 않는다.
                chain[chain.count - 1].last = to.last
            } else {
                if chain.count >= 2 { chains.append(chain) }
                chain = []
            }
        }
        if chain.count >= 2 { chains.append(chain) }
        var found = chains.compactMap { journey(from: $0, readings: ordered) { _ in } }
        if let last = found.last, let next = transferContinuation(after: last, readings: ordered) {
            found.append(next)
        }
        return found
    }

    /// 환승해 다음 열차를 탄 직후는 역이 하나도 안 잡혀 사슬이 생기지 않고, 모션은 자동차라고 한다(SUB1103A01).
    /// 다음 역이 잡히면 사슬로 이어지고, 정해진 시간 안에 안 잡히면 이 구간은 사라져 자동차로 돌아간다.
    private static func transferContinuation(after previous: Journey, readings: [SensorReading]) -> Journey? {
        // 앞 열차가 역에 들어오며 감속하는 표본은 건너뛰고, 멈춘 뒤부터 다음 열차를 찾는다.
        let after = Array(readings.filter { $0.timestamp > previous.span.end }
            .drop { ($0.speedMetersPerSecond ?? 0) >= RailRideLikelihood.stoppedSpeed })
        guard let now = after.last?.timestamp,
              let index = after.firstIndex(where: {
                  ($0.speedMetersPerSecond ?? 0) >= minimumBoardedSpeed && $0.motion != .walking && $0.motion != .running
              }), index > 0,
              let platform = after[index - 1].point,
              SubwayStationCatalog.nearest(to: platform, maximumDistanceMeters: stationRadiusMeters) != nil else { return nil }
        let boarded = after[index - 1].timestamp
        guard boarded.timeIntervalSince(previous.span.end) <= maximumLegGap,
              (60...maximumUnconfirmedLeg).contains(now.timeIntervalSince(boarded)) else { return nil }
        let context = readings.filter { $0.timestamp >= previous.span.end.addingTimeInterval(-carAudioContext) }
        guard !context.contains(where: { $0.carAudioRouteName?.isEmpty == false }) else { return nil }
        let ride = after.filter { $0.timestamp >= boarded }
        guard ride.allSatisfy({ ($0.speedMetersPerSecond ?? 0) <= maximumRideSpeed }),
              stepsPerMinute(ride) <= maximumStepsPerMinute else { return nil }
        let points = ride.filter(\.gpsAvailable).compactMap(\.point)
        var value = previous
        value.span = TimeSpan(start: boarded, end: now)
        value.stationNames = []
        value.measuredMeters = zip(points, points.dropFirst()).reduce(0) { $0 + PlanarDistance.meters($1.0, $1.1) }
        return value
    }

    /// 후보 탑승이 왜 빠졌는지 읽는다. 재생 판정과 진단에만 쓴다.
    public static func rejections(readings: [SensorReading]) -> [String] {
        // 걸으면서도 연결돼 있던 이어폰은 차량 오디오가 아니다(SUB1111A01).
        let ordered = withoutTeleportFixes(CarAudioTravelConfirmation.withoutWornAudio(readings
            .filter { RouteTimelineTimestamp.isValid($0.timestamp) }
            .sorted { $0.timestamp < $1.timestamp }))
        var result: [String] = []
        var chain: [Visit] = []
        func finish() {
            if chain.count >= 2 { _ = journey(from: chain, readings: ordered) { result.append($0) } }
            chain = []
        }
        let visits = stationVisits(ordered)
        result.append("방문 \(visits.map(\.name).joined(separator: ">"))")
        for (from, to) in zip(visits, visits.dropFirst()) {
            let rejection = rideRejection(from: from, to: to, readings: ordered)
            if rejection == nil {
                if chain.isEmpty { chain = [from] }
                chain.append(to)
            } else if !(chain.count >= 2 && from.name == to.name && to.first.timeIntervalSince(from.last) <= maximumLegGap) {
                if from.name != to.name, let rejection {
                    result.append("\(from.name)>\(to.name): 역 사이 이동 아님 \(Int(to.first.timeIntervalSince(from.last)))초 · \(rejection)")
                }
                finish()
            }
        }
        finish()
        return result
    }

    /// 인식한 탑승으로 겹치는 자동 차량 구간을 바꾼다. 걷기(환승)와 사용자가 고른 수단은 그대로 둔다.
    public static func applying(
        _ journeys: [Journey],
        to segments: [TravelSegment],
        corrections: [TravelModeCorrection]
    ) -> [TravelSegment] {
        guard !journeys.isEmpty else { return segments }
        func isReplaceable(_ segment: TravelSegment) -> Bool {
            segment.mode != .walking && segment.mode != .running && segment.mode != .cycling
                && !segment.isConfirmed
                && !segment.evidence.contains { $0.hasPrefix("사용자 확인") }
                && !corrections.contains { $0.span.overlapsMostly(segment.span) }
        }
        var result = segments.filter { segment in
            !(isReplaceable(segment) && journeys.contains { segment.span.overlapsMostly($0.span) || $0.span.contains(segment.span.start) })
        }
        // 탑승 경계를 넘어 걸린 자동 걷기는 경계에서 자른다. 탑승 안에만 있는 걷기(환승)는 그대로 둔다(SUB1111A01).
        result = result.flatMap { segment -> [TravelSegment] in
            guard segment.mode == .walking, !segment.isConfirmed,
                  !segment.evidence.contains(where: { $0.hasPrefix("사용자 확인") }),
                  !corrections.contains(where: { $0.span.overlapsMostly(segment.span) }) else { return [segment] }
            let pieces = journeys.reduce([segment.span]) { spans, journey in
                spans.flatMap { span -> [TimeSpan] in
                    guard span.intersection(with: journey.span) != nil,
                          span.start < journey.span.start || span.end > journey.span.end else { return [span] }
                    return remaining(span, removing: [journey.span])
                }
            }
            guard pieces != [segment.span] else { return [segment] }
            return pieces.filter { $0.duration >= 30 }.enumerated().map { index, span in
                var piece = segment
                if index > 0 { piece.id = UUID() }
                piece.distanceMeters = segment.distanceMeters * span.duration / max(1, segment.span.duration)
                piece.span = span
                return piece
            }
        }
        for journey in journeys {
            let blockers = result.filter { $0.span.intersection(with: journey.span) != nil }.map(\.span)
            for span in remaining(journey.span, removing: blockers) where span.duration >= 60 {
                result.append(TravelSegment(
                    mode: .subway,
                    span: span,
                    distanceMeters: journey.measuredMeters.map { $0 * span.duration / max(1, journey.span.duration) }
                        ?? routeMeters(journey.route) * span.duration / max(1, journey.span.duration),
                    confidence: .high,
                    evidence: journey.measuredMeters != nil ? ["환승 뒤 다음 역 확인 전"] : [
                        "지하철 노선 후보 확정",
                        "노선 " + journey.route.lineNames.joined(separator: " → "),
                        "역 감지 " + journey.stationNames.joined(separator: " · "),
                        String(format: "철도 대 도로 %+.1f", journey.likelihood.logLikelihoodRatio),
                    ] + journey.likelihood.evidence,
                    isConfirmed: false,
                    subwayRoute: journey.measuredMeters != nil ? nil : journey.route
                ))
            }
        }
        return result.sorted { $0.span.start < $1.span.start }
    }

    /// Core Motion은 지하철도 자동차라고 한다. 탑승 구간에 든 자동 차량 기록의 이름을 지하철로 바꾼다.
    public static func retitling(
        _ actuals: [ActualRecord],
        subwaySpans: [TimeSpan],
        activityCorrections: [UUID: ActivityCorrection] = [:],
        asOf now: Date
    ) -> [ActualRecord] {
        guard !subwaySpans.isEmpty else { return actuals }
        return actuals.map { actual in
            guard !ActualRecord.userOwned(actual, activityCorrections: activityCorrections),
                  MovementPresentation.mode(for: actual) == .car,
                  subwaySpans.contains(where: { $0.overlapsMostly(actual.span(asOf: now)) }) else { return actual }
            var value = actual
            value.title = "지하철"
            value.behavior = WatchBehaviorKind.subway.rawValue
            value.evidence.append("지하철 노선 후보 확정")
            return value
        }
    }

    private static func stationVisits(_ ordered: [SensorReading]) -> [Visit] {
        droppingTeleportVisits(rawStationVisits(ordered)).kept
    }

    /// 튄 방문을 만든 위치를 지운 표본. 노선 밖 검사·거리 계산이 그 위치를 보지 않는다.
    private static func withoutTeleportFixes(_ ordered: [SensorReading]) -> [SensorReading] {
        let times = droppingTeleportVisits(rawStationVisits(ordered)).dropped.map { $0.first...$0.last }
        guard !times.isEmpty else { return ordered }
        return ordered.map { reading in
            guard reading.gpsAvailable, times.contains(where: { $0.contains(reading.timestamp) }) else { return reading }
            var value = reading
            value.point = nil
            return value
        }
    }

    private static func rawStationVisits(_ ordered: [SensorReading]) -> [Visit] {
        var visits: [Visit] = []
        for reading in ordered {
            guard reading.gpsAvailable, let point = reading.point,
                  (0...maximumAccuracyMeters).contains(point.horizontalAccuracy),
                  let station = SubwayStationCatalog.nearest(to: point, maximumDistanceMeters: stationRadiusMeters)
            else { continue }
            // 오래 비었다가 같은 역이면 다른 방문이다. 아침에 지나간 역이 저녁 탑승의 대기로 세이지 않게 한다.
            if let last = visits.last, last.name == station.stationName,
               reading.timestamp.timeIntervalSince(last.last) <= maximumLegGap {
                visits[visits.count - 1].last = reading.timestamp
            } else {
                visits.append(Visit(name: station.stationName, first: reading.timestamp, last: reading.timestamp, point: point))
            }
        }
        return visits
    }

    /// 지하에서 멀리 튄 위치 하나가 엉뚱한 역 방문이 된다(SUB1111A01: 9호선 안에서 차량기지 쪽 한 점이 「개화」로 잡힘).
    /// 짧은 방문과 이웃 방문 사이가 열차로도 갈 수 없는 속도면 짧은 쪽을 뺀다.
    private static func droppingTeleportVisits(_ visits: [Visit]) -> (kept: [Visit], dropped: [Visit]) {
        func impossible(_ from: Visit, _ to: Visit) -> Bool {
            let meters = PlanarDistance.meters(from.point, to.point)
            guard meters > 2 * stationRadiusMeters else { return false }
            let seconds = to.first.timeIntervalSince(from.last)
            return seconds <= 0 || meters / seconds > maximumRideSpeed
        }
        func isShort(_ visit: Visit) -> Bool { visit.last.timeIntervalSince(visit.first) <= teleportVisitDuration }
        var result: [Visit] = []
        var dropped: [Visit] = []
        for visit in visits {
            if let last = result.last, impossible(last, visit) {
                if isShort(last) {
                    dropped.append(result.removeLast())
                } else if isShort(visit) {
                    dropped.append(visit)
                    continue
                }
            }
            result.append(visit)
        }
        return (result, dropped)
    }

    private static func isRide(from: Visit, to: Visit, readings: [SensorReading]) -> Bool {
        rideRejection(from: from, to: to, readings: readings) == nil
    }

    /// 두 역 방문이 한 번의 탑승이 아닌 까닭. 탑승이면 nil이다. 재생 판정과 진단에 그대로 쓴다.
    private static func rideRejection(from: Visit, to: Visit, readings: [SensorReading]) -> String? {
        guard from.name != to.name else { return "같은 역" }
        guard let route = SubwayStationCatalog.route(for: [from.name, to.name]),
              SubwayStationCatalog.isValid(route) else { return "노선 없음" }
        let duration = to.first.timeIntervalSince(from.last)
        guard duration > 0, duration <= maximumLegGap else { return "간격 \(Int(duration))초" }
        let speed = routeMeters(route) / duration
        guard (minimumRideSpeed...maximumRideSpeed).contains(speed) else { return "속도 \(Int(speed))m/s" }
        let between = readings.filter { $0.timestamp >= from.last && $0.timestamp <= to.first }
        // 차량 오디오에 연결돼 있었으면 등록 여부와 상관없이 차다.
        if between.contains(where: { $0.carAudioRouteName?.isEmpty == false }) { return "차량 오디오" }
        let steps = stepsPerMinute(between)
        if steps > maximumStepsPerMinute { return "걸음 \(Int(steps))보/분" }
        let off = between.compactMap { reading -> Double? in
            guard reading.gpsAvailable, let point = reading.point,
                  (0...maximumAccuracyMeters).contains(point.horizontalAccuracy) else { return nil }
            return offRouteMeters(point, route: route)
        }.max() ?? 0
        return off <= maximumOffRouteMeters ? nil : "노선 밖 \(Int(off))m"
    }

    private static func journey(from visits: [Visit], readings: [SensorReading], rejected: (String) -> Void) -> Journey? {
        guard let first = visits.first, let last = visits.last else { return nil }
        guard let route = SubwayStationCatalog.route(for: visits.map(\.name)),
              SubwayStationCatalog.isValid(route) else {
            rejected("\(visits.map(\.name).joined(separator: ">")): 노선 없음")
            return nil
        }
        // 차량 오디오가 1순위 근거다. 다른 조건을 볼 것도 없이 차다.
        let carContext = readings.filter {
            $0.timestamp >= first.last.addingTimeInterval(-carAudioContext)
                && $0.timestamp <= last.first.addingTimeInterval(carAudioContext)
        }
        let label = visits.map(\.name).joined(separator: ">")
        if carContext.contains(where: { $0.carAudioRouteName?.isEmpty == false }) {
            rejected("\(label): 차량 오디오")
            return nil
        }
        let inside = readings.filter { $0.timestamp >= first.first && $0.timestamp <= last.last }
        // 역 출입의 오르내림은 승차 전·하차 후에 일어난다.
        let altitudeContext = readings.filter {
            $0.timestamp >= first.first.addingTimeInterval(-TravelModeClassifier.subwayAltitudeWindow)
                && $0.timestamp <= last.last.addingTimeInterval(TravelModeClassifier.subwayAltitudeWindow)
        }
        let hasAltitudeData = altitudeContext.contains { $0.pressureKilopascals != nil || $0.relativeAltitudeMeters != nil }
        let after = readings.filter { $0.timestamp > last.last }
        let hasAlighted = hasLeftStation(after, from: last.name)
            || (readings.last?.timestamp ?? last.last).timeIntervalSince(last.first) > maximumOngoingStationStay
        let boardingDwell = first.last.timeIntervalSince(first.first) + leftAfter(first, readings: readings)
        let likelihood = RailRideLikelihood.assess(
            route: route, boarding: first.last, alighting: last.first, hasAlighted: hasAlighted,
            boardingDwell: boardingDwell, readings: readings
        )
        guard likelihood.logLikelihoodRatio >= RailRideLikelihood.minimumLogLikelihoodRatio else {
            rejected("\(label): 가능도 \(likelihood.logLikelihoodRatio) \(likelihood.evidence)")
            return nil
        }
        let stationCount = Set(visits.map(\.name)).count
        let gpsLost = likelihood.gpsLossShare >= minimumGPSLossShare
        // 역을 순서대로 세 곳 지나며 멈췄으면 타고 간 것이 분명하다. 빨리 나간 날에도 자동차로 돌아가지 않는다(대표 결정).
        // 차는 역이 아닌 곳에서도 신호에 멈추므로, 역 사이에서 멈췄으면 면제하지 않는다.
        let isDwellExempt = stationCount >= dwellExemptStations
            && likelihood.stopsAtStations >= 1 && likelihood.stopsBetweenStations == 0
        let gate = SubwayEvidenceGate.Input(
            hasBoardingToAlightingRoute: true,
            sensedStationCount: stationCount,
            hasAltitudeChange: !hasAltitudeData
                || TravelModeClassifier.altitudeChangeMeters(altitudeContext) >= TravelModeClassifier.subwayAltitudeChangeMeters,
            // 지하철은 역 사이에 거의 서지 않는다. 역 밖 정차 하나가 역 정차 둘을 지운다.
            // 지하철 Wi-Fi와 역 주변 수직 이동도 지하철에서만 나타난다. GPS가 살아 정차를 못 잡은 날의 근거다(SUB1103A01).
            transitSpecificSignals: max(0, likelihood.stopsAtStations - likelihood.stopsBetweenStations * 2) + (gpsLost ? 1 : 0)
                + (likelihood.evidence.contains("지하철 Wi-Fi") ? 1 : 0)
                + (likelihood.evidence.contains { $0.hasSuffix("수직 이동") } ? 1 : 0),
            supportingSignals: stepsPerMinute(inside) <= maximumStepsPerMinute ? 1 : 0,
            boardingDwell: isDwellExempt ? nil : boardingDwell,
            alightingDwell: isDwellExempt || !hasAlighted ? nil : last.last.timeIntervalSince(last.first)
        )
        let missing = SubwayEvidenceGate.missingConditions(gate)
        guard missing.isEmpty else {
            rejected("\(label): 조건 \(missing) 가능도 \(likelihood.logLikelihoodRatio) \(likelihood.evidence)")
            return nil
        }
        let end = hasAlighted ? last.first : (readings.last?.timestamp ?? last.last)
        let start = first.last
        guard end > start else { return nil }
        return Journey(span: TimeSpan(start: start, end: end), route: route, stationNames: visits.map(\.name), likelihood: likelihood)
    }

    /// 마지막 역 이후 표본이 역을 벗어났으면 내린 것이다. 표본이 없으면 아직 타고 있는 것으로 본다.
    private static func hasLeftStation(_ after: [SensorReading], from name: String) -> Bool {
        after.contains { reading in
            guard reading.gpsAvailable, let point = reading.point else { return false }
            return SubwayStationCatalog.nearest(to: point, maximumDistanceMeters: stationRadiusMeters)?.stationName != name
        }
    }

    /// 탑승역에 닿고 마지막으로 잡힌 뒤 다음 표본까지. 지하에서 위치가 끊긴 시간은 아직 역에 있던 것으로 친다.
    private static func leftAfter(_ visit: Visit, readings: [SensorReading]) -> TimeInterval {
        guard let next = readings.first(where: { $0.timestamp > visit.last && $0.point != nil && $0.gpsAvailable }) else { return 0 }
        let silence = next.timestamp.timeIntervalSince(visit.last)
        let hasSilentReadings = readings.contains { $0.timestamp > visit.last && $0.timestamp < next.timestamp }
        return hasSilentReadings || silence >= 60 ? silence : 0
    }

    private static func stepsPerMinute(_ readings: [SensorReading]) -> Double {
        let counts = readings.compactMap(\.stepCount)
        guard let first = counts.first, let last = counts.last, last >= first,
              let start = readings.first?.timestamp, let end = readings.last?.timestamp,
              end > start else { return 0 }
        return Double(last - first) / max(1, end.timeIntervalSince(start) / 60)
    }

    private static func remaining(_ span: TimeSpan, removing blockers: [TimeSpan]) -> [TimeSpan] {
        var pieces = [span]
        for blocker in blockers {
            pieces = pieces.flatMap { piece -> [TimeSpan] in
                guard piece.intersection(with: blocker) != nil else { return [piece] }
                var kept: [TimeSpan] = []
                if blocker.start > piece.start { kept.append(TimeSpan(start: piece.start, end: blocker.start)) }
                if blocker.end < piece.end { kept.append(TimeSpan(start: blocker.end, end: piece.end)) }
                return kept
            }
        }
        return pieces
    }

    private static func routeMeters(_ route: SubwayRoutePath) -> Double {
        let points = route.coordinates
        return zip(points, points.dropFirst()).reduce(0) { $0 + PlanarDistance.meters($1.0, $1.1) }
    }

    private static func offRouteMeters(_ point: GeoPoint, route: SubwayRoutePath) -> Double {
        let points = route.coordinates
        return zip(points, points.dropFirst()).map { PlanarDistance.segmentMeters(point, $0.0, $0.1) }.min() ?? .infinity
    }


}
