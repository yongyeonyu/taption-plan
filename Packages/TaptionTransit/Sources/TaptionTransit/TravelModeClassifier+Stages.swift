import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync

// RFT1125A04: `TravelModeClassifier.classify`(839줄)를 단계별로 나눈 것이다.
// 단계 순서·문턱값·점수·근거 문구는 그대로이고, 한 함수 안에서 지역 변수로 이어지던 값을
// 아래 구조체에 담아 단계 사이로 넘긴다. 결과는 `TravelModeClassifierGoldenTests`가 고정한다.

/// 후보 수단별 누적 점수와 근거.
struct TravelCandidateBoard: Sendable {
    public var candidates: [TravelMode: (Double, [String])] = [:]

    public mutating func add(_ mode: TravelMode, _ score: Double, _ evidence: String) {
        var current = candidates[mode] ?? (0, [])
        current.0 += score
        current.1.append(evidence)
        candidates[mode] = current
    }
}

/// 표본 전체에서 한 번만 구하는 기본 신호.
struct TravelBaseSignals: Sendable {
    public let ordered: [SensorReading]
    public let inferenceSpan: TimeSpan
    public let explicitWatchBehavior: WatchBehaviorKind?
    public let speeds: [Double]
    public let averageSpeed: Double
    public let maxSpeed: Double
    public let hasVehicleSpeed: Bool
    public let gpsLossRatio: Double
    public let altitudeDelta: Double
    public let dominantMotion: MotionKind
    public let dominantMotionWeight: Double
}

/// 걸음 신호와 거기서 나온 값.
struct TravelStepSummary: Sendable {
    public let stepSignal: TravelModeClassifier.StepSignal
    public let durationMinutes: Double
    public let stepsPerMinute: Double
    public let gaitSpeed: Double
    public let walkingStepThreshold: Int
    public let hasPedestrianCadence: Bool
}

/// 철도·지하철 판정에 쓰는 신호.
struct TravelRailContext: Sendable {
    public let stationRatio: Double
    public let railRatio: Double
    public let transitRatio: Double
    public let stopRatio: Double
    public let taxiHintRatio: Double
    public let airportRatio: Double
    public let portRatio: Double
    public let waterRatio: Double
    public let roadRatio: Double
    public let displacementMeters: Double
    public let repeatedRailMatch: Bool
    public let watchVibration: Bool
    public let lowStepSignal: Bool
    public let railSpeedSignal: Bool
    public let stationStateConfirmation: Bool
    public let coordinateRailContext: Bool
    public let confirmedRailContext: Bool
    public let railContext: Bool
    public let subwayWiFiSignal: Bool
    public let userStationRouteConfirmation: Bool
    public let routeHasTransferPattern: Bool
    public let stationStopConfirmation: Bool
    public let hasSubwayAltitudeChange: Bool
    public let undergroundSignal: Bool
    public let undergroundDescent: Bool
    public let stationAltitudeDrop: Bool
    public let lowStepsForTransit: Bool
    public let observedLowStepsSignal: Bool
    public let prioritizedSingleUserStation: Bool
    public let watchVibrationAbsent: Bool
    public let coordinateTrajectorySignal: Bool
    public let trustedStationSequence: Bool
    public let stationToStationSubway: Bool
    /// 정확한 GPS가 내내 이어졌고 지나간 역마다 서지 않은 지상 도로 이동(SUB1213A01).
    public let surfaceRoadTrack: Bool
    public let subwayWiFiStreak: Int
    public let userStationIndependentSignals: Int
    public let latestSubwayWiFi: SensorReading?
    public let subwayWiFiFamily: String?
    public let stationJourney: SubwayStationCatalog.StationJourney?
    public let resolvedSubwayRoute: SubwayRoutePath?
    public let userStationRouteMatches: [String]
    public let userStationNames: [String]
    public let railStations: [String]
    public let deepUndergroundRecovery: TravelModeClassifier.AltitudeRecoveryProfile?
}

/// 물리적으로 불가능한 수단을 가르는 값.
struct TravelPhysicsLimits: Sendable {
    public let displacementSpeed: Double
    public let displacementNote: String
    public let pedestrianEvidence: Bool
    public let vehicleSpeedEvidence: Bool
    public let impossibleModes: Set<TravelMode>
}

extension TravelModeClassifier {
        /// 교정·차량 오디오·Watch 운동처럼 점수 융합 없이 바로 확정하는 근거.
    public func earlyAuthoritativeInference(ordered: [SensorReading], inferenceSpan: TimeSpan, healthEvidence: [AppleMovementEvidence], altitudeContext: [SensorReading], registeredCarAudioNames: Set<String>) -> MovementInference? {
        // 등록한 차의 오디오 연결은 사용자 교정 다음으로 강한 근거다(CAR1029A01). 등록 안 한 기기는 근거가 아니다(CAR1111A01).
        if let carAudio = CarAudioTravelConfirmation.evaluate(
            readings: ordered,
            context: altitudeContext,
            span: inferenceSpan,
            registered: registeredCarAudioNames
        ), carAudio.isRegistered {
            return MovementInference(
                mode: .car,
                confidence: .high,
                score: 1,
                evidence: [carAudio.evidence]
            )
        }
        if let watchWorkout = authoritativeWatchWorkout(
            in: inferenceSpan,
            evidence: healthEvidence
        ), !Self.workoutContradictsSpeed(watchWorkout.workoutMode, averageSpeed: trimmedMean(speedSeries(for: ordered))) {
            return MovementInference(
                mode: watchWorkout.workoutMode ?? .walking,
                confidence: .high,
                score: 0.98,
                evidence: [
                    "Apple Watch \(modeName(watchWorkout.workoutMode)) 운동",
                    "HealthKit 기기 출처 확인",
                ]
            )
        }

        return nil
    }

    func baseSignals(ordered: [SensorReading], inferenceSpan: TimeSpan) -> TravelBaseSignals {
        // A Watch behavior chunk may be the only source when HealthKit has
        // not finished publishing the workout.  Respect explicit transit and
        // vehicle labels before falling back to the broader score fusion.
        let explicitWatchBehavior = ordered
            .reversed()
            .compactMap { (reading: SensorReading) -> WatchBehaviorKind? in
                guard reading.sourceDevice == .appleWatch,
                      let behavior = reading.behavior.flatMap(
                          WatchBehaviorKind.init(rawValue:)
                      ),
                      reading.behaviorConfidenceScore.map({ $0 >= 0.55 })
                          ?? false else {
                    return nil
                }
                return behavior
            }
            .first
        let speeds = speedSeries(for: ordered)
        let averageSpeed = trimmedMean(speeds)
        let maxSpeed = percentile(speeds, fraction: 0.9) ?? 0
        let hasVehicleSpeed = averageSpeed > 5.5 || maxSpeed > 8
        let gpsLossRatio = ordered.isEmpty
            ? 0
            : Double(ordered.filter { !$0.gpsAvailable }.count)
                / Double(ordered.count)
        let relativeAltitudes = ordered.compactMap(\.relativeAltitudeMeters)
        let altitudeDelta = (relativeAltitudes.last ?? 0) - (relativeAltitudes.first ?? 0)
        let motionScores = ordered.reduce(into: [MotionKind: Double]()) {
            scores,
            reading in
            scores[reading.motion, default: 0] += confidenceWeight(
                reading.motionConfidence
            )
        }
        let dominantMotionEntry = motionScores.max {
            if $0.value != $1.value {
                return $0.value < $1.value
            }
            let leftPriority = motionTiePriority($0.key)
            let rightPriority = motionTiePriority($1.key)
            if leftPriority != rightPriority {
                return leftPriority > rightPriority
            }
            return $0.key.rawValue > $1.key.rawValue
        }
        let dominantMotion = dominantMotionEntry?.key ?? .unknown
        let dominantMotionWeight = min(
            1,
            (dominantMotionEntry?.value ?? 0)
                / Double(max(1, ordered.count))
        )

        return TravelBaseSignals(
            ordered: ordered,
            inferenceSpan: inferenceSpan,
            explicitWatchBehavior: explicitWatchBehavior,
            speeds: speeds,
            averageSpeed: averageSpeed,
            maxSpeed: maxSpeed,
            hasVehicleSpeed: hasVehicleSpeed,
            gpsLossRatio: gpsLossRatio,
            altitudeDelta: altitudeDelta,
            dominantMotion: dominantMotion,
            dominantMotionWeight: dominantMotionWeight
        )
    }

    /// Watch 행동·Core Motion 라벨·운동 기록이 주는 점수.
    func scoreLabels(_ base: TravelBaseSignals, healthEvidence: [AppleMovementEvidence], board: inout TravelCandidateBoard) {
        let ordered = base.ordered
        let inferenceSpan = base.inferenceSpan
        let explicitWatchBehavior = base.explicitWatchBehavior
        let hasVehicleSpeed = base.hasVehicleSpeed
        let dominantMotion = base.dominantMotion
        let dominantMotionWeight = base.dominantMotionWeight
        switch explicitWatchBehavior {
        case .subway:
            board.add(.subway, 0.7, "Apple Watch 행동 분류: 지하철")
        case .publicTransit:
            board.add(.bus, 0.48, "Apple Watch 행동 분류: 대중교통")
        case .automotive:
            board.add(.car, 0.52, "Apple Watch 행동 분류: 자동차")
        default:
            break
        }

        switch dominantMotion {
        case .walking:
            board.add(
                .walking,
                (hasVehicleSpeed ? 0.2 : 0.75) * dominantMotionWeight,
                hasVehicleSpeed
                    ? "Core Motion 보행 · 차량 속도와 불일치"
                    : "Core Motion 보행"
            )
        case .running:
            board.add(
                .running,
                0.82 * dominantMotionWeight,
                "Core Motion 달리기"
            )
        case .cycling:
            board.add(
                .cycling,
                0.82 * dominantMotionWeight,
                "Core Motion 자전거"
            )
        case .automotive:
            board.add(
                .car,
                0.48 * dominantMotionWeight,
                "Core Motion 자동차 후보"
            )
            board.add(.bus, 0.2 * dominantMotionWeight, "동력 이동")
            board.add(.taxi, 0.2 * dominantMotionWeight, "동력 이동")
        case .stationary, .unknown:
            break
        }

        for workout in ordered.compactMap(\.watchWorkoutKind).map({
            $0.localizedLowercase
        }) {
            if workout.contains("run") || workout.contains("달리") {
                board.add(.running, 0.25, "Apple Watch 달리기 운동")
            } else if workout.contains("walk") || workout.contains("걷") {
                board.add(.walking, 0.25, "Apple Watch 걷기 운동")
            } else if workout.contains("cycl") || workout.contains("자전거") {
                board.add(.cycling, 0.25, "Apple Watch 자전거 운동")
            }
        }

        for workout in healthEvidence where workout.kind == .workout {
            guard workout.span.intersection(with: inferenceSpan) != nil,
                  let mode = workout.workoutMode else {
                continue
            }
            let sourceName = workout.source == .appleWatch
                ? "Apple Watch"
                : "HealthKit"
            board.add(
                mode,
                workout.source == .appleWatch ? 0.62 : 0.42,
                "\(sourceName) \(modeName(mode)) 운동"
            )
        }

    }

    func stepSummary(_ base: TravelBaseSignals, healthEvidence: [AppleMovementEvidence]) -> TravelStepSummary {
        let ordered = base.ordered
        let inferenceSpan = base.inferenceSpan
        let stepSignal = stepSignal(
            readings: ordered,
            evidence: healthEvidence,
            inside: inferenceSpan
        )
        let durationMinutes = max(1, inferenceSpan.duration / 60)
        let stepsPerMinute = Double(stepSignal.bestCount) / durationMinutes
        let gaitSpeed = stepSignal.distanceMeters
            / max(1, inferenceSpan.duration)
        let walkingStepThreshold = max(12, Int(durationMinutes * 10))
        let hasPedestrianCadence = stepSignal.cadenceStepsPerSecond >= 0.75
        return TravelStepSummary(
            stepSignal: stepSignal,
            durationMinutes: durationMinutes,
            stepsPerMinute: stepsPerMinute,
            gaitSpeed: gaitSpeed,
            walkingStepThreshold: walkingStepThreshold,
            hasPedestrianCadence: hasPedestrianCadence
        )
    }

    /// 걸음 수·보행 속도가 주는 점수.
    func scoreSteps(_ base: TravelBaseSignals, _ steps: TravelStepSummary, board: inout TravelCandidateBoard) {
        let inferenceSpan = base.inferenceSpan
        let averageSpeed = base.averageSpeed
        let maxSpeed = base.maxSpeed
        let hasVehicleSpeed = base.hasVehicleSpeed
        let dominantMotion = base.dominantMotion
        let stepSignal = steps.stepSignal
        let stepsPerMinute = steps.stepsPerMinute
        let gaitSpeed = steps.gaitSpeed
        let walkingStepThreshold = steps.walkingStepThreshold
        let hasPedestrianCadence = steps.hasPedestrianCadence
        if (stepSignal.bestCount >= walkingStepThreshold
            && stepsPerMinute >= 10)
            || hasPedestrianCadence {
            let stepScore = hasVehicleSpeed ? 0.18 : 0.58
            board.add(.walking, stepScore, stepSignal.gaitEvidence)
            if stepSignal.cadenceStepsPerSecond >= 2.15
                || stepSignal.paceSecondsPerMeter > 0
                    && stepSignal.paceSecondsPerMeter <= 0.52
                || averageSpeed >= 2.2
                    && averageSpeed < 6
                    && stepsPerMinute >= 100 {
                board.add(.running, 0.42, "빠른 보행 cadence·pace")
            }
            if dominantMotion == .automotive, averageSpeed <= 5.5 {
                board.add(.walking, 0.12, "차량 진동보다 지속적인 걸음 우선")
            }
            if dominantMotion == .automotive, hasVehicleSpeed {
                board.add(.car, 0.56, "차량 속도대와 자동차 모션 우선")
                board.add(.taxi, 0.18, "차량 속도대와 자동차 모션 우선")
            } else if hasVehicleSpeed {
                board.add(.car, 0.56, "보행 불가능 속도와 걸음 신호 불일치")
            }
        } else if stepSignal.hasCoverage,
                  inferenceSpan.duration >= 2 * 60,
                  stepsPerMinute <= 2.5,
                  stepSignal.cadenceStepsPerSecond <= 0.2,
                  dominantMotion == .automotive || averageSpeed > 4 {
            board.add(.car, 0.42, "iPhone·Apple Watch 걸음 증가 거의 없음")
            board.add(.bus, 0.2, "보행이 아닌 동력 이동")
            board.add(.taxi, 0.2, "보행이 아닌 동력 이동")
            board.add(.train, 0.1, "보행이 아닌 동력 이동")
        } else if !stepSignal.hasCoverage,
                  inferenceSpan.duration >= 2 * 60,
                  dominantMotion == .automotive || averageSpeed > 5.5 || maxSpeed > 8 {
            board.add(.car, 0.24, "걸음 데이터 미수집 · 차량/속도 신호 우선")
            board.add(.bus, 0.12, "걸음 데이터 미수집 · 동력 이동 후보")
            board.add(.taxi, 0.12, "걸음 데이터 미수집 · 동력 이동 후보")
        }

        if gaitSpeed >= 0.5, gaitSpeed < 2.2 {
            board.add(.walking, 0.14, "걸음 거리·시간 보행 속도 일치")
        } else if gaitSpeed >= 2.2, gaitSpeed < 6 {
            board.add(.running, 0.16, "걸음 거리·시간 달리기 속도 일치")
        }

    }

    /// iPhone 가속도·회전 요약이 주는 점수.
    func scoreDeviceMotion(_ base: TravelBaseSignals, _ steps: TravelStepSummary, board: inout TravelCandidateBoard) {
        let ordered = base.ordered
        let averageSpeed = base.averageSpeed
        let dominantMotion = base.dominantMotion
        let stepSignal = steps.stepSignal
        let stepsPerMinute = steps.stepsPerMinute
        let hasPedestrianCadence = steps.hasPedestrianCadence
        let motionSignal = deviceMotionSignal(ordered)
        if motionSignal.sampleCount >= 3 {
            if hasPedestrianCadence,
               motionSignal.meanAccelerationG >= 0.025,
               averageSpeed < 5.5 {
                board.add(.walking, 0.12, "걸음 cadence와 3축 가속도 일치")
            }
            if dominantMotion == .running,
               motionSignal.accelerationDeviationG >= 0.08 {
                board.add(.running, 0.12, "달리기 가속도 변동")
            }
            if dominantMotion == .automotive,
               stepsPerMinute <= 5,
               motionSignal.accelerationDeviationG >= 0.015 {
                board.add(.car, 0.12, "저걸음 차량 진동 패턴")
            }
            if dominantMotion == .cycling,
               stepSignal.cadenceStepsPerSecond <= 0.35,
               motionSignal.meanRotationRate >= 0.02,
               averageSpeed >= 2,
               averageSpeed <= 15 {
                board.add(.cycling, 0.14, "저걸음·자전거 속도·회전 센서 일치")
            }
        }

    }

    /// 평균·최대 속도대가 주는 점수.
    func scoreSpeedBand(_ base: TravelBaseSignals, board: inout TravelCandidateBoard) {
        let ordered = base.ordered
        let speeds = base.speeds
        let averageSpeed = base.averageSpeed
        let maxSpeed = base.maxSpeed
        if !speeds.isEmpty {
            if averageSpeed < 2.2 {
                board.add(.walking, 0.14, "평균 저속")
            } else if averageSpeed < 5.5 {
                board.add(.running, 0.12, "달리기 속도대")
                board.add(.cycling, 0.14, "자전거 속도대")
            } else if averageSpeed > 55 {
                // D3(대표 결정 2026-11-24): 198km/h를 넘어도 공항·고도 근거가 있을 때만 비행기. 없으면 고속철도 쪽으로 본다.
                let nearAirport = ordered.contains(where: \.nearAirport)
                let highAltitude = (ordered.compactMap { $0.point?.altitude }.max() ?? 0) >= 1_500
                if nearAirport || highAltitude {
                    board.add(.airplane, 0.65, "고속 이동·공항 또는 고고도")
                } else {
                    board.add(.train, 0.3, "고속철도 가능 속도(공항·고도 근거 없음)")
                }
            } else if averageSpeed > 18 {
                board.add(.train, 0.2, "철도 가능 속도")
                board.add(.car, 0.16, "도로 이동 가능 속도")
            } else if averageSpeed > 5.5 || maxSpeed > 8 {
                board.add(.car, 0.24, "차량 가능 속도")
                board.add(.taxi, 0.12, "차량 가능 속도")
            }
        }

    }

    /// 역·철도 경로·노선·고도·Wi-Fi에서 지하철 신호를 모은다.
    func railContext(_ base: TravelBaseSignals, _ steps: TravelStepSummary, userTransitLocations: [UserTransitLocation], altitudeContext: [SensorReading]) -> TravelRailContext {
        let ordered = base.ordered
        let averageSpeed = base.averageSpeed
        let maxSpeed = base.maxSpeed
        let hasVehicleSpeed = base.hasVehicleSpeed
        let gpsLossRatio = base.gpsLossRatio
        let altitudeDelta = base.altitudeDelta
        let stepSignal = steps.stepSignal
        let stepsPerMinute = steps.stepsPerMinute
        let watchAcceleration = watchAccelerationSignal(ordered)
        let stationRatio = ratio(ordered, where: \.nearbyStation)
        let railMatchCount = ordered.filter(\.matchesRailRoute).count
        let railRatio = ratio(ordered, where: \.matchesRailRoute)
        let repeatedRailMatch = railMatchCount >= 2 && railRatio >= 0.25
        let transitRatio = ratio(ordered, where: \.matchesPublicTransitRoute)
        let stopRatio = ratio(ordered, where: \.frequentStops)
        let taxiHintRatio = ratio(ordered, where: \.rideHailingHint)
        let airportRatio = ratio(ordered, where: \.nearAirport)
        let portRatio = ratio(ordered, where: \.nearPort)
        let waterRatio = ratio(ordered, where: \.onWater)
        let roadRatio = ordered.isEmpty ? 0 : Double(ordered.filter {
            $0.behaviorEvidence?.contains("Apple 지도 도로 인접") == true
        }.count) / Double(ordered.count)

        let watchVibration = watchAcceleration.sampleCount >= 2
            && watchAcceleration.standardDeviationG >= 0.012
            && watchAcceleration.meanJerkGPerSecond >= 0.04
        let lowStepSignal = !stepSignal.hasCoverage
            || stepsPerMinute <= 5
        let railSpeedSignal = averageSpeed >= 4
            && averageSpeed <= 35
            || maxSpeed >= 8
                && maxSpeed <= 40
        let signaledRailStations = SubwayStationCatalog.stationNames(
            from: ordered
        )
        let strictCoordinateTrajectory = SubwayStationCatalog.coordinateTrajectory(
            from: ordered
        )
        let stationJourney = SubwayStationCatalog.stationJourney(
            from: ordered
        )
        let stationStateConfirmation = stationJourney?.hasRailEvidence == true
        // 지하 구간에서는 출발·도착역 두 개만 GPS에 남을 수 있다. 이 보조
        // 궤적은 철도 지도 신호가 충분한 경우에만 허용해 도로 주행을 막는다.
        let coordinateTrajectory = strictCoordinateTrajectory
            ?? (repeatedRailMatch
                ? SubwayStationCatalog.sparseEndpointTrajectory(from: ordered)
                : nil)
        let signaledSubwayRoute = signaledRailStations.count >= 2
            ? SubwayStationCatalog.route(for: signaledRailStations)
            : nil
        let userStationNames = SubwayStationCatalog.userStationNames(
            from: ordered,
            locations: userTransitLocations
        )
        let userSubwayRoute = userStationNames.count >= 2
            ? SubwayStationCatalog.route(for: userStationNames)
            : nil
        // 원본 좌표로 복원한 역 순서는 하루 전체의 역 이름을 이어 붙인
        // 보강값보다 우선한다. 보강값만 고르면 출근·퇴근이 한 경로로
        // 합쳐져 환승역을 다시 통과하는 순환 노선이 선택될 수 있다.
        let resolvedSubwayRoute = stationJourney?.route
            ?? coordinateTrajectory?.route
            ?? signaledSubwayRoute
            ?? userSubwayRoute
        let userStationRouteMatches = resolvedSubwayRoute.map {
            SubwayStationCatalog.userStationRouteMatches(
                route: $0,
                locations: userTransitLocations
            )
        } ?? []
        let userStationRouteConfirmation = userSubwayRoute != nil
            || userStationRouteMatches.count >= 1
        let usesCoordinateRoute = coordinateTrajectory != nil
        let railStations = stationJourney?.stationNames
            ?? (usesCoordinateRoute
            ? coordinateTrajectory?.observedStationNames ?? signaledRailStations
            : (signaledRailStations.isEmpty ? userStationNames : signaledRailStations))
        let coordinateRailContext = usesCoordinateRoute
        let confirmedRailContext = repeatedRailMatch
            || coordinateRailContext
            || stationStateConfirmation
            || userStationRouteConfirmation
        let railContext = stationRatio >= 0.2 || confirmedRailContext
        let subwayWiFiStreak = ordered.compactMap {
            $0.subwayWiFiObservationStreak
        }.max() ?? 0
        let latestSubwayWiFi = ordered.last {
            SubwayWiFiSSID.isAllowed($0.connectedWiFiSSID)
        }
        let subwayWiFiFamily = subwayWiFiFamily(
            for: latestSubwayWiFi?.connectedWiFiSSID
        )
        let subwayWiFiSignal = subwayWiFiFamily != nil
            && SubwayWiFiSSID.hasContinuousEvidence(
                streak: subwayWiFiStreak
            )
            && railSpeedSignal
            && railContext
        let stationStopPattern = resolvedSubwayRoute.map {
            SubwayStationCatalog.stationStopPattern(
                from: ordered,
                route: $0
            )
        }
        let routeHasTransferPattern = stationJourney.map {
            stationStateConfirmation && !$0.transferStationNames.isEmpty
        } ?? resolvedSubwayRoute.map {
            !$0.transferStationNames.isEmpty
                && Set(railStations).count >= 3
        } ?? false
        let stationStopConfirmation = routeHasTransferPattern
            && stationStopPattern?.isStrong == true
        let routeTrajectoryConfirmation = coordinateRailContext
            && railSpeedSignal
            && hasVehicleSpeed
            && (
                Set(railStations).count >= 3
                || coordinateTrajectory?.isSparseEndpointTrajectory == true
                    && repeatedRailMatch
            )
        // 역 출입의 오르내림은 승차 전·하차 후에 일어나므로 앞뒤 표본도 함께 본다.
        // 기압계 표본이 하나도 없으면 "변화 없음"이 아니라 "확인 불가"라 막지 않는다.
        let altitudeSamples = ordered + altitudeContext
        let hasAltitudeData = altitudeSamples.contains {
            $0.pressureKilopascals != nil || $0.relativeAltitudeMeters != nil
        }
        let hasSubwayAltitudeChange = !hasAltitudeData
            || Self.altitudeChangeMeters(altitudeSamples) >= Self.subwayAltitudeChangeMeters
        let undergroundSignal = gpsLossRatio >= 0.35
            || altitudeDelta <= -2
        let displacementMeters = firstLastDisplacement(ordered)
        let deepUndergroundRecovery = altitudeDropAndRecovery(ordered)
        let altitudeDropMeters = maxAltitudeDrop(ordered)
        let undergroundDescent = altitudeDropMeters >= 8
            || altitudeDelta <= -8
            || gpsLossRatio >= 0.45
        let stationAltitudeDrop = stationAltitudeDropSignal(ordered)
        let lowStepsForTransit = !stepSignal.hasCoverage
            || stepsPerMinute <= 5
                && stepSignal.cadenceStepsPerSecond <= 0.2
        let observedLowStepsSignal = stepSignal.hasCoverage
            && stepsPerMinute <= 5
            && stepSignal.cadenceStepsPerSecond <= 0.2
        let userStationMatchCount = Set(
            userStationNames.map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
        ).count
        let userStationIndependentSignals = [
            repeatedRailMatch,
            gpsLossRatio >= 0.35 || altitudeDelta <= -2,
            observedLowStepsSignal,
            watchVibration,
            subwayWiFiFamily != nil && subwayWiFiStreak >= 2,
        ].filter { $0 }.count
        let prioritizedSingleUserStation = userStationMatchCount == 1
            && userStationIndependentSignals >= 1
        let watchVibrationUnavailable = watchAcceleration.sampleCount < 2
        let watchVibrationAbsent = watchAcceleration.sampleCount >= 2
            && watchAcceleration.standardDeviationG < 0.012
            && watchAcceleration.meanJerkGPerSecond < 0.04
        let coordinateTrajectorySignal = routeTrajectoryConfirmation
        let trustedStationSequence = repeatedRailMatch
            || coordinateRailContext
            || stationStateConfirmation
            || userStationRouteConfirmation
            || stationStopConfirmation
            || subwayWiFiSignal
        // 지하철 노선 후보가 있을 때만 본다. 지하철 Wi-Fi가 이어졌으면 지하철 쪽 근거가 더 직접적이다.
        let surfaceRoadTrack = !subwayWiFiSignal && resolvedSubwayRoute.map {
            SurfaceRoadTrack.isSurfaceRoad(ordered, span: base.inferenceSpan, route: $0)
        } == true
        let stationToStationSubway = railStations.count >= 2
            && resolvedSubwayRoute != nil
            && !surfaceRoadTrack
            && railContext
            && trustedStationSequence
            && (
                stationStateConfirmation
                ||
                coordinateTrajectorySignal
                || stationStopConfirmation
                || subwayWiFiSignal
                || undergroundDescent
                    && lowStepsForTransit
                    && (watchVibrationAbsent || watchVibrationUnavailable)
                || userStationRouteConfirmation
            )

        return TravelRailContext(
            stationRatio: stationRatio,
            railRatio: railRatio,
            transitRatio: transitRatio,
            stopRatio: stopRatio,
            taxiHintRatio: taxiHintRatio,
            airportRatio: airportRatio,
            portRatio: portRatio,
            waterRatio: waterRatio,
            roadRatio: roadRatio,
            displacementMeters: displacementMeters,
            repeatedRailMatch: repeatedRailMatch,
            watchVibration: watchVibration,
            lowStepSignal: lowStepSignal,
            railSpeedSignal: railSpeedSignal,
            stationStateConfirmation: stationStateConfirmation,
            coordinateRailContext: coordinateRailContext,
            confirmedRailContext: confirmedRailContext,
            railContext: railContext,
            subwayWiFiSignal: subwayWiFiSignal,
            userStationRouteConfirmation: userStationRouteConfirmation,
            routeHasTransferPattern: routeHasTransferPattern,
            stationStopConfirmation: stationStopConfirmation,
            hasSubwayAltitudeChange: hasSubwayAltitudeChange,
            undergroundSignal: undergroundSignal,
            undergroundDescent: undergroundDescent,
            stationAltitudeDrop: stationAltitudeDrop,
            lowStepsForTransit: lowStepsForTransit,
            observedLowStepsSignal: observedLowStepsSignal,
            prioritizedSingleUserStation: prioritizedSingleUserStation,
            watchVibrationAbsent: watchVibrationAbsent,
            coordinateTrajectorySignal: coordinateTrajectorySignal,
            trustedStationSequence: trustedStationSequence,
            stationToStationSubway: stationToStationSubway,
            surfaceRoadTrack: surfaceRoadTrack,
            subwayWiFiStreak: subwayWiFiStreak,
            userStationIndependentSignals: userStationIndependentSignals,
            latestSubwayWiFi: latestSubwayWiFi,
            subwayWiFiFamily: subwayWiFiFamily,
            stationJourney: stationJourney,
            resolvedSubwayRoute: resolvedSubwayRoute,
            userStationRouteMatches: userStationRouteMatches,
            userStationNames: userStationNames,
            railStations: railStations,
            deepUndergroundRecovery: deepUndergroundRecovery
        )
    }

    /// 철도 신호가 주는 지하철·기차 점수.
    func scoreRail(_ base: TravelBaseSignals, _ steps: TravelStepSummary, _ rail: TravelRailContext, board: inout TravelCandidateBoard) {
        let gpsLossRatio = base.gpsLossRatio
        let altitudeDelta = base.altitudeDelta
        let stationRatio = rail.stationRatio
        let railRatio = rail.railRatio
        let displacementMeters = rail.displacementMeters
        let repeatedRailMatch = rail.repeatedRailMatch
        let watchVibration = rail.watchVibration
        let lowStepSignal = rail.lowStepSignal
        let railSpeedSignal = rail.railSpeedSignal
        let coordinateRailContext = rail.coordinateRailContext
        let confirmedRailContext = rail.confirmedRailContext
        let railContext = rail.railContext
        let subwayWiFiSignal = rail.subwayWiFiSignal
        let undergroundSignal = rail.undergroundSignal
        let stationAltitudeDrop = rail.stationAltitudeDrop
        let subwayWiFiStreak = rail.subwayWiFiStreak
        let latestSubwayWiFi = rail.latestSubwayWiFi
        let subwayWiFiFamily = rail.subwayWiFiFamily
        let deepUndergroundRecovery = rail.deepUndergroundRecovery
        if stationRatio >= 0.25 {
            board.add(.subway, 0.16, "역 접근")
            board.add(.train, 0.1, "역 접근")
        }
        if repeatedRailMatch, railRatio >= 0.5 {
            board.add(.subway, 0.2, "철도 경로 일치")
            board.add(.train, 0.28, "철도 경로 일치")
        }
        if coordinateRailContext {
            board.add(.subway, 0.42, "역 좌표 궤적 일치")
            board.add(.train, 0.12, "철도역 순차 통과")
        }
        if gpsLossRatio >= 0.45 && confirmedRailContext {
            board.add(.subway, 0.18, "GPS 약화")
        }
        if altitudeDelta <= -2 && railContext {
            board.add(.subway, 0.16, "상대고도 하강")
        }
        if stationAltitudeDrop && confirmedRailContext {
            board.add(.subway, 0.24, "지하철역 주변 고도 하강")
        }
        if subwayWiFiSignal, let subwayWiFiFamily {
            board.add(
                .subway,
                0.82,
                subwayWiFiEvidence(
                    family: subwayWiFiFamily,
                    streak: subwayWiFiStreak,
                    observedAt: latestSubwayWiFi?.timestamp
                )
            )
        }
        if stationRatio >= 0.25,
           repeatedRailMatch,
           railRatio >= 0.5,
           gpsLossRatio >= 0.45,
           altitudeDelta <= -2 {
            board.add(.subway, 0.3, "지하철 복합 신호 충족")
        }

        if let profile = deepUndergroundRecovery,
           profile.dropMeters >= 100,
           profile.recoveryMeters >= 80,
           displacementMeters >= 100,
           lowStepSignal,
           railContext {
            board.add(.subway, 0.9, "상대고도 100m 이상 하강 후 회복")
            board.add(.subway, 0.24, "지하 구간 위치 변화 \(Int(displacementMeters.rounded()))m")
        }

        if watchVibration && lowStepSignal && undergroundSignal
            && railContext && railSpeedSignal {
            board.add(.subway, 0.62, "Apple Watch 3축 가속도 철도 진동")
            board.add(.subway, 0.18, "걸음 거의 없음 · 지하 구간")
            if railContext {
                board.add(.subway, 0.18, "역·철도·반복 정차 패턴")
            }
        }

    }

    /// 역·역 이동이나 노선이 확정되면 점수 융합 없이 지하철로 끝낸다.
    func subwayDecision(_ base: TravelBaseSignals, _ steps: TravelStepSummary, _ rail: TravelRailContext, board: inout TravelCandidateBoard) -> MovementInference? {
        let repeatedRailMatch = rail.repeatedRailMatch
        let coordinateRailContext = rail.coordinateRailContext
        let railContext = rail.railContext
        let userStationRouteConfirmation = rail.userStationRouteConfirmation
        let routeHasTransferPattern = rail.routeHasTransferPattern
        let stationStopConfirmation = rail.stationStopConfirmation
        let hasSubwayAltitudeChange = rail.hasSubwayAltitudeChange
        let undergroundDescent = rail.undergroundDescent
        let stationAltitudeDrop = rail.stationAltitudeDrop
        let lowStepsForTransit = rail.lowStepsForTransit
        let prioritizedSingleUserStation = rail.prioritizedSingleUserStation
        let watchVibrationAbsent = rail.watchVibrationAbsent
        let coordinateTrajectorySignal = rail.coordinateTrajectorySignal
        let trustedStationSequence = rail.trustedStationSequence
        let stationToStationSubway = rail.stationToStationSubway
        let subwayWiFiStreak = rail.subwayWiFiStreak
        let userStationIndependentSignals = rail.userStationIndependentSignals
        let latestSubwayWiFi = rail.latestSubwayWiFi
        let subwayWiFiFamily = rail.subwayWiFiFamily
        let stationJourney = rail.stationJourney
        let resolvedSubwayRoute = rail.resolvedSubwayRoute
        let userStationRouteMatches = rail.userStationRouteMatches
        let userStationNames = rail.userStationNames
        let railStations = rail.railStations
        // 지도 보강값이 있으면 역·역 이동과 지하 신호를 함께 확인한다.
        // 과거처럼 보강값이 비어 있으면 세 역 이상의 좌표 순서와 철도 속도가
        // 일치할 때만 복원해, 환승 보행 때문에 전체 걸음 수가 늘어도 놓치지 않는다.
        if stationToStationSubway, hasSubwayAltitudeChange {
            let first = stationJourney?.startStationName
                ?? railStations.first
                ?? "출발역"
            let last = stationJourney?.destinationStationName
                ?? railStations.last
                ?? "도착역"
            let subwayRoute = resolvedSubwayRoute
            var routeEvidence: [String] = []
            if let stationJourney {
                routeEvidence.append(contentsOf: stationJourney.evidence)
            }
            if let subwayRoute {
                routeEvidence.append(
                    "노선 " + subwayRoute.lineNames.joined(separator: " → ")
                )
                if !subwayRoute.transferStationNames.isEmpty {
                    routeEvidence.append(
                        "환승 " + subwayRoute.transferStationNames.joined(separator: ", ")
                    )
                }
            }
            board.add(
                .subway,
                1.35,
                "지하철역 \(first) → \(last)"
            )
            board.add(.subway, 0.42, "역·역 이동 구간")
            if undergroundDescent {
                board.add(.subway, 0.32, "지하 하강·GPS 약화")
            }
            if lowStepsForTransit {
                board.add(.subway, 0.18, "걸음 거의 없음")
            } else if coordinateTrajectorySignal {
                board.add(.subway, 0.18, "환승 보행 포함")
            }
            if coordinateRailContext {
                board.add(.subway, 0.28, "원본 좌표로 역 순서 복원")
            }
            if routeHasTransferPattern {
                board.add(.subway, 0.36, "출발역·환승역·도착역 순서")
            }
            if userStationRouteConfirmation {
                let names = userStationRouteMatches.isEmpty
                    ? userStationNames
                    : userStationRouteMatches
                board.add(
                    .subway,
                    0.55,
                    "사용자 지정 지하철역 일치"
                        + (names.isEmpty ? "" : " (" + names.joined(separator: ", ") + ")")
                )
            }
            if stationStopConfirmation {
                board.add(.subway, 0.5, "역별 가다·서다 정차 패턴")
            }
            if watchVibrationAbsent {
                board.add(.subway, 0.12, "Apple Watch 진동 없음")
            }
            let evidence = Array(
                Set((board.candidates[.subway]?.1 ?? []) + routeEvidence)
            ).sorted()
            return MovementInference(
                mode: .subway,
                confidence: .high,
                score: 0.96,
                evidence: Array(Set(evidence)).sorted(),
                subwayRoute: subwayRoute
            )
        }

        // 역 이름·노선이 두 곳 이상 확인됐지만 아직 5분 체류/이탈
        // 상태가 끝나지 않은 실시간 구간도 지하철 노선을 유지한다.
        // 그렇지 않으면 철도 경로의 일반적인 속도 점수가 `.train`을
        // 앞서면서 이미 확인한 지하철 노선이 표시에서 사라질 수 있다.
        if let resolvedSubwayRoute,
           SubwayStationCatalog.isValid(resolvedSubwayRoute),
           railContext,
           trustedStationSequence,
           railStations.count >= 2,
           hasSubwayAltitudeChange,
           (repeatedRailMatch || stationAltitudeDrop || undergroundDescent),
           !rail.surfaceRoadTrack {
            var evidence = [
                "지하철 노선 후보 확정",
                "노선 " + resolvedSubwayRoute.lineNames.joined(separator: " → "),
            ]
            if !resolvedSubwayRoute.transferStationNames.isEmpty {
                evidence.append(
                    "환승 " + resolvedSubwayRoute.transferStationNames.joined(separator: ", ")
                )
            }
            if stationAltitudeDrop {
                evidence.append("지하철역 주변 고도 하강")
            }
            return MovementInference(
                mode: .subway,
                confidence: .high,
                score: 0.92,
                evidence: Array(Set(evidence)).sorted(),
                subwayRoute: resolvedSubwayRoute
            )
        }

        // 사용자 등록 역 하나는 역 자체만으로 확정하지 않는다. 독립적인
        // 철도 신호가 하나 이상 붙은 경우에만 자동차 후보보다 먼저 처리한다.
        // 두 역 이상 경로는 위의 노선·역 순서 판정에서 높은 신뢰도로 확정한다.
        if prioritizedSingleUserStation, hasSubwayAltitudeChange {
            var evidence = [
                "사용자 지정 지하철역 일치 1곳",
                "독립 철도 신호 \(userStationIndependentSignals)개",
            ]
            if let subwayWiFiFamily, subwayWiFiStreak >= 2 {
                evidence.append(
                    subwayWiFiEvidence(
                        family: subwayWiFiFamily,
                        streak: subwayWiFiStreak,
                        observedAt: latestSubwayWiFi?.timestamp
                    )
                )
            }
            return MovementInference(
                mode: .subway,
                confidence: .medium,
                score: 0.88,
                evidence: evidence,
                subwayRoute: nil
            )
        }

        return nil
    }

    /// 버스·도로·택시·비행기·배 단서가 주는 점수.
    func scoreRoadTransitAir(_ base: TravelBaseSignals, _ steps: TravelStepSummary, _ rail: TravelRailContext, board: inout TravelCandidateBoard) {
        let ordered = base.ordered
        let averageSpeed = base.averageSpeed
        let maxSpeed = base.maxSpeed
        let hasVehicleSpeed = base.hasVehicleSpeed
        let dominantMotion = base.dominantMotion
        let stationRatio = rail.stationRatio
        let railRatio = rail.railRatio
        let transitRatio = rail.transitRatio
        let stopRatio = rail.stopRatio
        let taxiHintRatio = rail.taxiHintRatio
        let airportRatio = rail.airportRatio
        let portRatio = rail.portRatio
        let waterRatio = rail.waterRatio
        let roadRatio = rail.roadRatio
        let displacementMeters = rail.displacementMeters
        let lowStepSignal = rail.lowStepSignal
        let busStopPathSignal = transitRatio >= 0.5
            && stopRatio >= 0.35
            && stationRatio >= 0.2
            && railRatio < 0.5
        if busStopPathSignal {
            board.add(.bus, 0.7, "버스정류장 인접 경로·정차")
        } else if transitRatio >= 0.5 {
            board.add(.bus, 0.35, "대중교통 도로 경로 일치")
        }
        if stopRatio >= 0.35 {
            board.add(.bus, 0.22, "정류장형 반복 정차")
        }
        if roadRatio >= 0.5,
           hasVehicleSpeed || dominantMotion == .automotive {
            if transitRatio >= 0.3 && stopRatio >= 0.2 {
                board.add(.bus, 0.64, "도로·버스정류장·반복 정차 일치")
            } else {
                board.add(.car, 0.7, "도로 위 차량 속도·자동차 모션 우선")
                board.add(.bus, 0.16, "도로 위 동력 이동")
            }
        }
        if taxiHintRatio >= 0.5 {
            board.add(.taxi, 0.55, "택시 이용 단서")
        }
        let endpointAirportSignal = ordered.first?.nearAirport == true
            || ordered.last?.nearAirport == true
        let maximumAltitude = ordered.compactMap { $0.point?.altitude }.max() ?? 0
        if endpointAirportSignal,
           maxSpeed > 55 || displacementMeters >= 50_000 {
            board.add(.airplane, 0.82, "공항 출도착·장거리 고속 경로")
        }
        if maximumAltitude >= 1_500, maxSpeed > 45, lowStepSignal {
            board.add(.airplane, 0.72, "고고도·항공 속도·걸음 없음")
        } else if airportRatio >= 0.25, averageSpeed > 35 {
            board.add(.airplane, 0.32, "공항 인접 고속 이동")
        }
        if waterRatio >= 0.4, lowStepSignal,
           averageSpeed >= 1, averageSpeed <= 20 {
            board.add(.ship, 0.88, "수상 경로·선박 속도·걸음 없음")
        } else if portRatio >= 0.2 || waterRatio >= 0.4 {
            board.add(.ship, 0.55, "항구·수상 경로")
        }

    }

    func physicsLimits(_ base: TravelBaseSignals, _ steps: TravelStepSummary, _ rail: TravelRailContext) -> TravelPhysicsLimits {
        let inferenceSpan = base.inferenceSpan
        let averageSpeed = base.averageSpeed
        let hasVehicleSpeed = base.hasVehicleSpeed
        let stepsPerMinute = steps.stepsPerMinute
        let hasPedestrianCadence = steps.hasPedestrianCadence
        let displacementMeters = rail.displacementMeters
        // 직선 변위만으로 계산한 최소 속도는 실제 경로보다 항상 과소평가된다.
        // 이 값으로도 불가능한 수단은 어떤 신호보다 우선해 배제한다.
        let displacementSpeed = inferenceSpan.duration >= 120
            ? displacementMeters / inferenceSpan.duration
            : 0
        let displacementNote =
            "직선 변위 최소 속도 \(Int((displacementSpeed * 3.6).rounded()))km/h"
        // 걸음이 실제로 늘어나면 차량 안일 수 없고, 걸음 없이 차량 속도가
        // 지속되면 보행일 수 없다. Core Motion 라벨을 뒤집는 유일한 근거다.
        let pedestrianEvidence = hasPedestrianCadence || stepsPerMinute >= 40
        let vehicleSpeedEvidence = hasVehicleSpeed && !pedestrianEvidence
        var impossibleModes: Set<TravelMode> = []
        if displacementSpeed > 2.6 || vehicleSpeedEvidence {
            impossibleModes.insert(.walking)
        }
        if displacementSpeed > 5.5 || vehicleSpeedEvidence {
            impossibleModes.insert(.running)
        }
        if displacementSpeed > 8.5
            || (averageSpeed > 12 && !pedestrianEvidence) {
            impossibleModes.insert(.cycling)
        }

        return TravelPhysicsLimits(
            displacementSpeed: displacementSpeed,
            displacementNote: displacementNote,
            pedestrianEvidence: pedestrianEvidence,
            vehicleSpeedEvidence: vehicleSpeedEvidence,
            impossibleModes: impossibleModes
        )
    }

    /// Core Motion 라벨을 물리적으로 불가능하지 않을 때 최종 권위로 쓴다.
    func applyCoreMotionAuthority(_ base: TravelBaseSignals, _ steps: TravelStepSummary, _ phys: TravelPhysicsLimits, board: inout TravelCandidateBoard) -> MovementInference? {
        let dominantMotion = base.dominantMotion
        let dominantMotionWeight = base.dominantMotionWeight
        let pedestrianEvidence = phys.pedestrianEvidence
        let impossibleModes = phys.impossibleModes
        // Core Motion 라벨을 최종 권위로 사용한다. 점수 융합이 실제 기록과
        // 다른 수단을 만들어 내는 문제가 있어, 물리적으로 불가능할 때만
        // 무시한다. 자동차 라벨은 계열만 고정하고 세부 수단은 유지한다.
        let coreMotionMode: TravelMode? = switch dominantMotion {
        case .walking: .walking
        case .running: .running
        case .cycling: .cycling
        case .automotive: .car
        case .stationary, .unknown: nil
        }
        if let motionMode = coreMotionMode,
           dominantMotionWeight >= 0.4,
           !impossibleModes.contains(motionMode) {
            switch dominantMotion {
            case .walking, .running, .cycling:
                let score = min(1, 0.7 + 0.3 * dominantMotionWeight)
                return MovementInference(
                    mode: motionMode,
                    confidence: ConfidenceLevel(score: score),
                    score: score,
                    evidence: ["iPhone Core Motion \(modeName(motionMode))"]
                )
            case .automotive:
                // 걸음이 계속 늘고 있으면 차량 라벨이 틀린 것이므로
                // 계열을 고정하지 않는다.
                if !pedestrianEvidence {
                    let vehicles: Set<TravelMode> = [
                        .car, .bus, .taxi, .subway, .train, .airplane, .ship,
                    ]
                    board.candidates = board.candidates.filter { vehicles.contains($0.key) }
                    if board.candidates.isEmpty {
                        board.add(.car, 0.62, "iPhone Core Motion 자동차")
                    }
                }
            case .stationary, .unknown:
                break
            }
        }

        return nil
    }

    /// 불가능한 수단·증거 부족 지하철을 빼고 가장 높은 점수를 고른다.
    func finalInference(_ base: TravelBaseSignals, _ steps: TravelStepSummary, _ rail: TravelRailContext, _ phys: TravelPhysicsLimits, altitudeContext: [SensorReading], board: inout TravelCandidateBoard) -> MovementInference {
        let ordered = base.ordered
        let gpsLossRatio = base.gpsLossRatio
        let repeatedRailMatch = rail.repeatedRailMatch
        let watchVibration = rail.watchVibration
        let stationStateConfirmation = rail.stationStateConfirmation
        let subwayWiFiSignal = rail.subwayWiFiSignal
        let userStationRouteConfirmation = rail.userStationRouteConfirmation
        let stationStopConfirmation = rail.stationStopConfirmation
        let hasSubwayAltitudeChange = rail.hasSubwayAltitudeChange
        let stationAltitudeDrop = rail.stationAltitudeDrop
        let observedLowStepsSignal = rail.observedLowStepsSignal
        let stationToStationSubway = rail.stationToStationSubway
        let resolvedSubwayRoute = rail.resolvedSubwayRoute
        let railStations = rail.railStations
        let displacementSpeed = phys.displacementSpeed
        let displacementNote = phys.displacementNote
        let impossibleModes = phys.impossibleModes
        for mode in impossibleModes {
            board.candidates.removeValue(forKey: mode)
        }
        let rejectedSubway = !hasSubwayAltitudeChange
            && board.candidates.removeValue(forKey: .subway) != nil
        let routeEnds = resolvedSubwayRoute?.coordinates
        let dwellReadings = altitudeContext.isEmpty ? [] : Self.appendingNew(altitudeContext, to: ordered)
        func stationDwell(_ station: GeoPoint?) -> TimeInterval? {
            guard !dwellReadings.isEmpty, let station else { return nil }
            return SubwayEvidenceGate.stationDwell(readings: dwellReadings, station: station)
        }
        let missingSubwayConditions = SubwayEvidenceGate.missingConditions(.init(
            hasBoardingToAlightingRoute: resolvedSubwayRoute.map(SubwayStationCatalog.isValid) == true,
            sensedStationCount: Set(railStations).count,
            hasAltitudeChange: hasSubwayAltitudeChange,
            transitSpecificSignals: [
                gpsLossRatio >= 0.35, subwayWiFiSignal, stationStopConfirmation, stationStateConfirmation,
                stationAltitudeDrop, userStationRouteConfirmation,
            ].filter { $0 }.count,
            supportingSignals: [repeatedRailMatch, observedLowStepsSignal, watchVibration].filter { $0 }.count,
            boardingDwell: stationDwell(routeEnds?.first),
            alightingDwell: stationDwell(routeEnds?.last)
        ))
        let subwayNotProven = !missingSubwayConditions.isEmpty
            && board.candidates.removeValue(forKey: .subway) != nil
        let surfaceRoadSubway = rail.surfaceRoadTrack
            && board.candidates.removeValue(forKey: .subway) != nil
        if board.candidates.isEmpty {
            board.add(
                displacementSpeed > 8.5 ? .car : .cycling,
                0.4,
                displacementNote
            )
        }

        let ranked = board.candidates.sorted {
            if $0.value.0 != $1.value.0 {
                return $0.value.0 > $1.value.0
            }
            let leftOrder = TravelMode.allCases.firstIndex(of: $0.key) ?? Int.max
            let rightOrder = TravelMode.allCases.firstIndex(of: $1.key) ?? Int.max
            return leftOrder < rightOrder
        }
        let winner = ranked.first
            ?? (.walking, (0.2, ["기본 저신뢰 보행 후보"]))
        let runnerUpScore = ranked.dropFirst().first?.value.0 ?? 0
        let margin = max(0, winner.value.0 - runnerUpScore)
        let score = min(
            1,
            min(1, winner.value.0) * (0.82 + min(0.18, margin))
        )
        let subwayRoute = winner.key == .subway ? resolvedSubwayRoute : nil
        var winnerEvidence = winner.value.1
        if rejectedSubway || stationToStationSubway && !hasSubwayAltitudeChange {
            winnerEvidence.append(Self.noAltitudeChangeEvidence)
        }
        if surfaceRoadSubway || rail.surfaceRoadTrack && subwayNotProven {
            winnerEvidence.append(Self.surfaceRoadEvidence)
        }
        if subwayNotProven, !rejectedSubway {
            winnerEvidence.append("지하철 조건 부족: " + missingSubwayConditions.joined(separator: ", "))
        }
        if let subwayRoute {
            winnerEvidence.append(
                "노선 " + subwayRoute.lineNames.joined(separator: " → ")
            )
            if !subwayRoute.transferStationNames.isEmpty {
                winnerEvidence.append(
                    "환승 " + subwayRoute.transferStationNames.joined(separator: ", ")
                )
            }
        }
        return MovementInference(
            mode: winner.key,
            confidence: ConfidenceLevel(score: score),
            score: score,
            evidence: Array(Set(winnerEvidence)).sorted(),
            subwayRoute: subwayRoute
        )
    }
}
