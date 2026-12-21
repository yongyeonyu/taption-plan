import Foundation
import TaptionPlanCore
import TaptionActivityEngine
import TaptionPlanStore
import TaptionWatchSync
import TaptionTransit
import TaptionDiagnostics
import TaptionRules

/// 걷기 거리를 GPS로 잰 몫과 걸음으로 추정한 몫으로 나눈다(ALG1102A01).
/// 두 값은 출처가 달라 합치지 않고 근거에 따로 남긴다. 저장된 거리·원본은 바꾸지 않는다.
public struct WalkingDistanceBreakdown: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public var gpsMeters: Double
        public var stepEstimatedMeters: Double

        public init(
            gpsMeters: Double,
            stepEstimatedMeters: Double
        ) {
            self.gpsMeters = gpsMeters
            self.stepEstimatedMeters = stepEstimatedMeters
        }
    }

    private static let cleanAccuracy = WalkingStride.maximumAccuracyMeters
    /// 재지 못한 날의 기본 보폭. 추정임을 근거에 함께 적는다.
    public static let defaultStride = 0.7

    public var stride: Double
    public var isStrideCalibrated: Bool
    public var parts: [UUID: Part]

    public static func make(travel: [TravelSegment], readings: [SensorReading]) -> WalkingDistanceBreakdown {
        let walking = travel.filter { $0.mode == .walking }
        let ordered = readings.sorted { $0.timestamp < $1.timestamp }
        let bouts = walking.map { bout(for: $0.span, readings: ordered) }
        let calibrated = WalkingStride.calibrated(bouts)
        let stride = calibrated ?? defaultStride
        var parts: [UUID: Part] = [:]
        for (segment, bout) in zip(walking, bouts) {
            parts[segment.id] = bout.isCleanOutdoor
                ? Part(gpsMeters: bout.meters, stepEstimatedMeters: 0)
                : Part(gpsMeters: 0, stepEstimatedMeters: Double(bout.steps) * stride)
        }
        return WalkingDistanceBreakdown(stride: stride, isStrideCalibrated: calibrated != nil, parts: parts)
    }

    /// 자동 걷기 구간에 출처별 거리를 근거로 덧붙인다. 사용자가 확정한 구간은 그대로 둔다.
    public func annotating(_ travel: [TravelSegment]) -> [TravelSegment] {
        travel.map { segment in
            guard !segment.isConfirmed, let part = parts[segment.id] else { return segment }
            var value = segment
            if part.gpsMeters > 0 {
                value.evidence.append("GPS 걷기 \(Int(part.gpsMeters.rounded()))m")
            } else if part.stepEstimatedMeters > 0 {
                let source = isStrideCalibrated ? "재어 둔 보폭" : "기본 보폭"
                value.evidence.append("걸음 추정 \(Int(part.stepEstimatedMeters.rounded()))m · \(source) \(String(format: "%.2f", stride))m")
            }
            return value
        }
    }

    private static func bout(for span: TimeSpan, readings: [SensorReading]) -> WalkingBout {
        let inside = readings.filter { span.contains($0.timestamp) }
        let fixes = inside.filter { reading in
            guard reading.gpsAvailable, let point = reading.point else { return false }
            return (0...100).contains(point.horizontalAccuracy)
        }
        var meters = 0.0
        for (a, b) in zip(fixes, fixes.dropFirst()) {
            guard let from = a.point, let to = b.point else { continue }
            meters += PlanarDistance.meters(from, to)
        }
        let accuracy = fixes.isEmpty ? -1 : fixes.compactMap { $0.point?.horizontalAccuracy }.reduce(0, +) / Double(fixes.count)
        return WalkingBout(
            meters: meters,
            steps: DeviceStepCounter.increase(in: inside),
            duration: span.duration,
            meanAccuracyMeters: accuracy
        )
    }

    public init(
        stride: Double,
        isStrideCalibrated: Bool,
        parts: [UUID: Part]
    ) {
        self.stride = stride
        self.isStrideCalibrated = isStrideCalibrated
        self.parts = parts
    }
}
