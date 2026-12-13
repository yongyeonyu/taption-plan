import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync

public struct TravelModeClassifier: Sendable {
    /// 지하철은 고도 변화가 있어야 탑승으로 본다(대표 지시, SUB1029A01). 역 출입(계단·에스컬레이터)은
    /// 지하·고가 모두 몇 미터 이상 오르내린다. 20분 안에 5m 이상 바뀌지 않으면 지하철에서 뺀다.
    /// 필요조건일 뿐이다: 실제 기록에서 자동차 출근도 엘리베이터·지하 주차장으로 70m 넘게 오르내렸다.
    public static let subwayAltitudeChangeMeters = 5.0
    public static let subwayAltitudeWindow: TimeInterval = 20 * 60
    public static let noAltitudeChangeEvidence = "고도 변화 없음 · 지하철 제외"
    /// 정확한 GPS가 내내 이어졌고 지나간 역마다 서지 않았다(SUB1213A01).
    public static let surfaceRoadEvidence = "지상 연속 GPS · 역 정차 없음 · 지하철 제외"
    /// iPhone 모션이 차량이라고 말한 고신뢰 자동차. 예전 자동 지하철이 이 판정을 덮지 못한다(EXP1029A01).
    /// 근거 문자열만으로 가르는 이유: 모션 없이 속도만 본 자동차(지하 GPS 튐)는 여전히 지하철이 이긴다.
    public static func isMotionBackedCar(_ segment: TravelSegment) -> Bool {
        segment.mode == .car && segment.confidence == .high
            && segment.evidence.contains { $0.contains("Core Motion 자동차") }
    }
    /// 승차 전·하차 후로 고도를 함께 보는 여유.
    public static let altitudeContextMargin: TimeInterval = 10 * 60

    public static func altitudeContextSpan(_ span: TimeSpan) -> TimeSpan {
        TimeSpan(start: span.start.addingTimeInterval(-altitudeContextMargin),
                 end: span.end.addingTimeInterval(altitudeContextMargin))
    }

    public func classify(
        readings: [SensorReading],
        inside requestedSpan: TimeSpan? = nil,
        healthEvidence: [AppleMovementEvidence] = [],
        correctedMode: TravelMode? = nil,
        userTransitLocations: [UserTransitLocation] = [],
        altitudeContext: [SensorReading] = [],
        registeredCarAudioNames: Set<String> = []
    ) -> MovementInference {
        if let correctedMode {
            return MovementInference(
                mode: correctedMode,
                confidence: .high,
                score: 1,
                evidence: ["사용자 교정"]
            )
        }
        let validReadings = readings.filter {
            RouteTimelineTimestamp.isValid($0.timestamp)
        }
        guard !validReadings.isEmpty || !healthEvidence.isEmpty else {
            return MovementInference(
                mode: .walking,
                confidence: .low,
                score: 0,
                evidence: ["센서 데이터 부족"]
            )
        }

        let ordered = validReadings.sorted { $0.timestamp < $1.timestamp }
        let inferenceSpan = requestedSpan ?? sensorSpan(for: ordered)
        if let early = earlyAuthoritativeInference(
            ordered: ordered, inferenceSpan: inferenceSpan, healthEvidence: healthEvidence,
            altitudeContext: altitudeContext, registeredCarAudioNames: registeredCarAudioNames
        ) {
            return early
        }

        let base = baseSignals(ordered: ordered, inferenceSpan: inferenceSpan)
        var board = TravelCandidateBoard()
        scoreLabels(base, healthEvidence: healthEvidence, board: &board)
        let steps = stepSummary(base, healthEvidence: healthEvidence)
        scoreSteps(base, steps, board: &board)
        scoreDeviceMotion(base, steps, board: &board)
        scoreSpeedBand(base, board: &board)
        let rail = railContext(base, steps, userTransitLocations: userTransitLocations, altitudeContext: altitudeContext)
        scoreRail(base, steps, rail, board: &board)
        if let decided = subwayDecision(base, steps, rail, board: &board) { return decided }
        scoreRoadTransitAir(base, steps, rail, board: &board)
        let phys = physicsLimits(base, steps, rail)
        if let decided = applyCoreMotionAuthority(base, steps, phys, board: &board) { return decided }
        return finalInference(base, steps, rail, phys, altitudeContext: altitudeContext, board: &board)
    }

    public init() {}
}

extension TravelModeClassifier {
    /// D2(대표 결정 2026-11-24): 속도가 운동 종류로 낼 수 없는 수준이면 Watch 운동을 확정 근거로 쓰지 않는다
    /// (걷기 운동을 켠 채 운전·대중교통). 걷기·달리기·하이킹은 평균 7m/s(약 25km/h), 자전거는 15m/s(54km/h) 초과.
    public static func workoutContradictsSpeed(_ mode: TravelMode?, averageSpeed: Double) -> Bool {
        switch mode ?? .walking {
        case .cycling: averageSpeed > 15
        case .walking, .running: averageSpeed > 7
        default: false
        }
    }
}
