import Foundation
import XCTest
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync
@testable import TaptionTransit

/// RFT1125A04: `TravelModeClassifier.classify`를 단계별로 쪼개기 전에 지금 결과를 고정한다.
/// 시드가 정해진 무작위 입력 1,500개를 넣고, 결과(수단·신뢰도·점수·근거·지하철 노선)의 해시가
/// `TravelModeClassifierGolden.digests`와 같은지 본다. 판정 규칙을 일부러 바꿀 때만 다시 기록한다:
/// `TEST_RUNNER_CLASSIFY_GOLDEN_OUT=<파일>`을 주고 이 시험을 돌리면 새 목록을 그 파일에 쓴다.
final class TravelModeClassifierGoldenTests: XCTestCase {
    static let scenarioCount = 1_500

    func testClassifyMatchesRecordedResults() throws {
        let digests = (0..<Self.scenarioCount).map { Self.digest(for: $0) }
        if let out = ProcessInfo.processInfo.environment["CLASSIFY_GOLDEN_OUT"] {
            try digests.joined(separator: "\n").appending("\n").write(toFile: out, atomically: true, encoding: .utf8)
            return
        }
        XCTAssertEqual(TravelModeClassifierGolden.digests.count, Self.scenarioCount, "기록된 결과 수가 다름")
        for (index, digest) in digests.enumerated() where index < TravelModeClassifierGolden.digests.count {
            if digest != TravelModeClassifierGolden.digests[index] {
                XCTFail("시나리오 \(index): 기록 \(TravelModeClassifierGolden.digests[index]) → 지금 \(digest)")
                return
            }
        }
    }

    func testScenariosCoverEveryMode() {
        let modes = Set(TravelModeClassifierGolden.digests.compactMap { $0.split(separator: " ").first.map(String.init) })
        for mode in TravelMode.allCases {
            XCTAssertTrue(modes.contains(mode.rawValue), "\(mode.rawValue) 결과가 시나리오에 없음")
        }
    }

    /// 이웃 역 순서가 고정돼야 비용이 같은 길 중 늘 같은 길을 고른다.
    func testSubwayNeighborOrderIsFixed() {
        XCTAssertTrue(SubwayStationCatalog.adjacency.allSatisfy { $0 == $0.sorted() })
    }

    // MARK: - 시나리오 만들기

    private struct Rng {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
        mutating func int(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % UInt64(range.count)) }
        mutating func double(_ range: ClosedRange<Double>) -> Double { range.lowerBound + unit() * (range.upperBound - range.lowerBound) }
        mutating func chance(_ p: Double) -> Bool { unit() < p }
        mutating func pick<T>(_ items: [T]) -> T { items[int(0...(items.count - 1))] }
    }

    private enum Profile: CaseIterable { case walk, run, bike, car, bus, subway, train, plane, ship, noise }

    private static let stations = ["마곡나루역", "검암역", "가정역", "강남역", "잠실역", "시청역", "서울역"]
    private static let ssids = ["T wifi zone", "KT GiGA WiFi", "u+ zone", "home-wifi"]
    private static let carAudio = ["내 차 블루투스", "Car Audio", "AirPods"]
    private static let base = Date(timeIntervalSince1970: 1_790_000_000)

    private static func scenario(_ index: Int) -> (
        readings: [SensorReading], span: TimeSpan?, health: [AppleMovementEvidence], corrected: TravelMode?,
        altitude: [SensorReading], registered: Set<String>
    ) {
        var rng = Rng(state: UInt64(index) &* 0x1234_5678_9ABC_DEF1 &+ 0xC1A5_51F1)
        let profile = Profile.allCases[index % Profile.allCases.count]
        let count = rng.int(2...14)
        let interval = rng.double(20...120)
        var readings: [SensorReading] = []
        var altitude = rng.double(-5...30)
        var steps = rng.int(0...500)
        var distance = 0.0
        var lat = 37.5 + rng.double(-0.1...0.1)
        var lon = 127.0 + rng.double(-0.1...0.1)
        let ssid = rng.chance(0.25) ? rng.pick(ssids) : nil
        var shuffled = stations
        for i in stride(from: shuffled.count - 1, to: 0, by: -1) { shuffled.swapAt(i, rng.int(0...i)) }
        let stationTrail = Array(shuffled.prefix(rng.int(2...4)))

        func speedRange() -> ClosedRange<Double> {
            switch profile {
            case .walk: 0.3...2.2
            case .run: 2.2...5.4
            case .bike: 3...9
            case .car: 8...30
            case .bus: 4...16
            case .subway: 8...24
            case .train: 18...70
            case .plane: 60...250
            case .ship: 2...12
            case .noise: 0...40
            }
        }
        func motions() -> [MotionKind] {
            switch profile {
            case .walk: [.walking, .walking, .stationary]
            case .run: [.running, .running, .walking]
            case .bike: [.cycling, .cycling, .unknown]
            case .car, .bus, .subway, .train: [.automotive, .automotive, .stationary, .unknown]
            case .plane, .ship: [.automotive, .unknown, .stationary]
            case .noise: [.walking, .running, .cycling, .automotive, .stationary, .unknown]
            }
        }
        let railLike = profile == .subway || profile == .train
        for i in 0..<count {
            let speed: Double? = rng.chance(0.8) ? rng.double(speedRange()) : nil
            let moved = (speed ?? 0) * interval
            lat += moved / 111_000 * rng.double(0.3...1)
            lon += moved / 88_000 * rng.double(0.3...1)
            distance += moved
            altitude += profile == .subway ? rng.double(-6...3) : rng.double(-1...1)
            steps += (profile == .walk || profile == .run) ? Int(interval * rng.double(1...3)) : rng.int(0...3)
            var reading = SensorReading(
                timestamp: base.addingTimeInterval(Double(i) * interval),
                point: rng.chance(0.9) ? GeoPoint(
                    latitude: lat, longitude: lon,
                    altitude: profile == .plane ? rng.double(500...3_000) : rng.double(0...80),
                    horizontalAccuracy: rng.double(3...60), verticalAccuracy: rng.double(3...30)
                ) : nil,
                speedMetersPerSecond: speed,
                motion: rng.pick(motions()),
                motionConfidence: rng.pick(ConfidenceLevel.allCases),
                relativeAltitudeMeters: rng.chance(0.7) ? altitude : nil,
                pressureKilopascals: rng.chance(0.4) ? 100 - altitude * 0.012 : nil,
                stepCount: rng.chance(0.75) ? steps : nil,
                walkingRunningDistanceMeters: rng.chance(0.5) ? distance * rng.double(0.5...1) : nil,
                currentPaceSecondsPerMeter: rng.chance(0.3) ? rng.double(0.3...1.2) : nil,
                currentCadenceStepsPerSecond: rng.chance(0.4) ? rng.double(0...3) : nil,
                deviceMotionSummary: rng.chance(0.4) ? DeviceMotionSummary(
                    sampleCount: rng.int(0...30), meanUserAccelerationG: rng.double(0...0.2),
                    userAccelerationStandardDeviationG: rng.double(0...0.2), peakUserAccelerationG: rng.double(0...0.6),
                    meanRotationRateRadiansPerSecond: rng.double(0...0.3),
                    rotationRateStandardDeviationRadiansPerSecond: rng.double(0...0.3),
                    peakRotationRateRadiansPerSecond: rng.double(0...1)
                ) : nil,
                watchAccelerationAverageG: nil,
                watchAccelerationStandardDeviationG: rng.chance(0.4) ? rng.double(0...0.05) : nil,
                watchAccelerationMeanJerkGPerSecond: rng.chance(0.4) ? rng.double(0...0.15) : nil,
                gpsAvailable: rng.chance(profile == .subway ? 0.5 : 0.92),
                connectedWiFiSSID: ssid,
                subwayWiFiObservationStreak: ssid == nil ? nil : rng.int(0...4),
                nearbyStation: railLike ? rng.chance(0.6) : rng.chance(0.1),
                nearbyStationName: rng.chance(railLike ? 0.8 : 0.1) ? stationTrail[min(i * stationTrail.count / count, stationTrail.count - 1)] : nil,
                matchesRailRoute: railLike ? rng.chance(0.7) : rng.chance(0.05),
                matchesPublicTransitRoute: profile == .bus ? rng.chance(0.7) : rng.chance(0.08),
                frequentStops: profile == .bus ? rng.chance(0.6) : rng.chance(0.1),
                rideHailingHint: rng.chance(0.05),
                nearAirport: profile == .plane ? rng.chance(0.5) : rng.chance(0.03),
                nearPort: profile == .ship ? rng.chance(0.5) : rng.chance(0.03),
                onWater: profile == .ship ? rng.chance(0.7) : rng.chance(0.03),
                watchWorkoutKind: rng.chance(0.08) ? rng.pick(["Walking", "Running", "Cycling", "달리기", "걷기", "yoga"]) : nil,
                behavior: rng.chance(0.15) ? rng.pick(["subway", "publicTransit", "automotive", "walking"]) : nil,
                behaviorConfidenceScore: rng.double(0.3...0.95),
                behaviorEvidence: rng.chance(0.2) ? ["Apple 지도 도로 인접"] : nil,
                sourceDevice: rng.chance(0.3) ? .appleWatch : .iPhone,
                carAudioRouteName: rng.chance(0.06) ? rng.pick(carAudio) : nil
            )
            if rng.chance(0.02) { reading.point?.altitude = 1_800 }
            readings.append(reading)
        }
        let start = readings.first?.timestamp ?? base
        let end = readings.last?.timestamp ?? base
        let span: TimeSpan? = rng.chance(0.4) ? TimeSpan(start: start.addingTimeInterval(-30), end: end.addingTimeInterval(rng.double(0...600))) : nil
        var health: [AppleMovementEvidence] = []
        if rng.chance(0.3) {
            health.append(AppleMovementEvidence(
                span: TimeSpan(start: start, end: end), source: rng.pick([.appleWatch, .iPhone, .other]),
                kind: rng.pick([.workout, .steps]), workoutMode: rng.pick([TravelMode.walking, .running, .cycling, .car, nil] as [TravelMode?]),
                stepCount: rng.chance(0.6) ? rng.int(0...1_500) : nil,
                distanceMeters: rng.chance(0.6) ? rng.double(0...5_000) : nil,
                sourceName: "Health", deviceName: rng.chance(0.5) ? "Apple Watch" : nil
            ))
        }
        var context: [SensorReading] = []
        if rng.chance(0.3) {
            for k in 1...3 {
                var r = SensorReading(timestamp: start.addingTimeInterval(Double(-k) * 200), pressureKilopascals: 100 + rng.double(-0.3...0.3))
                r.relativeAltitudeMeters = altitude + rng.double(-8...8)
                context.append(r)
            }
        }
        let corrected: TravelMode? = rng.chance(0.02) ? rng.pick(TravelMode.allCases) : nil
        let registered: Set<String> = rng.chance(0.15) ? [rng.pick(carAudio)] : []
        return (readings, span, health, corrected, context, registered)
    }

    private static func canonical(for index: Int) -> String {
        let s = scenario(index)
        let result = TravelModeClassifier().classify(
            readings: s.readings, inside: s.span, healthEvidence: s.health, correctedMode: s.corrected,
            altitudeContext: s.altitude, registeredCarAudioNames: s.registered
        )
        let route = result.subwayRoute.map { $0.lineNames.joined(separator: ">") + "/" + $0.transferStationNames.joined(separator: ",") + "/\($0.stops.count)" } ?? "-"
        let canonical = [
            result.mode.rawValue, result.confidence.rawValue, String(format: "%.9f", result.score),
            result.evidence.joined(separator: "¦"), route,
        ].joined(separator: "|")
        return canonical
    }

    private static func digest(for index: Int) -> String {
        let canonical = canonical(for: index)
        let mode = String(canonical.prefix(while: { $0 != "|" }))
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in canonical.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
        return "\(mode) \(String(hash, radix: 16))"
    }
}
