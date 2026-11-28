import Foundation
import TaptionPlanCore

/// 아이폰과 워치의 누적 걸음은 서로 다른 계수기다. 한 줄로 이으면 값이 오갈 때마다 가짜 증가가 생긴다.
public enum DeviceStepCounter: Sendable {
    /// 기기별 증가분 중 가장 큰 값. 같은 걸음을 두 기기가 함께 세므로 더하지 않는다.
    public static func increase(in readings: [SensorReading]) -> Int {
        increases(in: readings).values.max() ?? 0
    }

    public static func increases(in readings: [SensorReading]) -> [TrackingDevice: Int] {
        Dictionary(grouping: readings.filter { $0.stepCount != nil }) { $0.sourceDevice ?? .iPhone }
            .mapValues { group in
                let counts = group.sorted { $0.timestamp < $1.timestamp }.compactMap(\.stepCount)
                return zip(counts, counts.dropFirst()).reduce(0) { total, pair in
                    total + stepIncrease(from: pair.0, to: pair.1)
                }
            }
    }

    /// 걷기·달리기 거리 누적값도 같은 이유로 기기별로 잰다.
    public static func distanceIncrease(in readings: [SensorReading]) -> Double {
        Dictionary(grouping: readings.filter { $0.walkingRunningDistanceMeters != nil }) { $0.sourceDevice ?? .iPhone }
            .values.map { group in
                let values = group.sorted { $0.timestamp < $1.timestamp }.compactMap(\.walkingRunningDistanceMeters)
                return zip(values, values.dropFirst()).reduce(0) { $0 + ($1.1 >= $1.0 ? $1.1 - $1.0 : $1.1) }
            }.max() ?? 0
    }

    /// 누적값이 줄면 측정이 다시 시작된 것이므로 새 값 전체가 새 걸음이다.
    public static func stepIncrease(from previous: Int, to current: Int) -> Int {
        current >= previous ? current - previous : current
    }
}
