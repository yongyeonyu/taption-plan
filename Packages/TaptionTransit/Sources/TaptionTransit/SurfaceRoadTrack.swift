import Foundation
import TaptionPlanCore

/// 지상 도로 위 이동인지 본다(SUB1213A01, 대표 보고 2026-12-13: 지하철 노선 위 도로를 차로 간 길이 지하철로 잡힘).
///
/// 지하를 달리는 동안에는 GPS가 끊긴다. 그래서 이동 내내 정확한 GPS가 이어졌다면 지하 구간을 탄 것이 아니다.
/// 고가·지상 철도는 GPS가 이어지지만 지나가는 역마다 선다. 정확한 GPS가 이어졌는데 지나간 역 대부분에서
/// 서지 않았다면 철도가 아니라 도로 위 차량이다.
/// 신호에 걸려 멈춘 동안에는 위치 갱신이 오지 않기도 한다. 위치가 거의 바뀌지 않은 공백은 끊김이 아니라 정차로 본다.
public enum SurfaceRoadTrack {
    /// 정확한 GPS로 보는 수평 오차.
    static let accurateMeters = 25.0
    /// 구간 안 iPhone 표본 가운데 정확한 GPS의 몫.
    static let minimumAccurateShare = 0.8
    static let minimumFixes = 10
    static let minimumDuration: TimeInterval = 3 * 60
    /// 구간 처음·끝과 가장 가까운 정확한 GPS 사이의 허용 공백.
    static let edgeAllowance: TimeInterval = 90
    /// 이보다 긴 공백 동안 위치가 `blindMoveMeters`보다 많이 바뀌었으면 GPS 없이 움직인 것(지하 구간)이다.
    static let blindGap: TimeInterval = 60
    static let blindMoveMeters = 150.0
    /// 역에서 섰다고 보는 반경·속도·시간. 열차는 승강장에 20초 넘게 선다.
    static let stationRadiusMeters = 200.0
    static let stopSpeed = 1.0
    static let pauseMoveMeters = 60.0
    static let minimumStop: TimeInterval = 10
    /// 고가·지상 철도라면 노선의 역 대부분을 가까이 지나고(`railPassShare`), 지나간 역 대부분에서 선다(`railStopShare`).
    static let railPassShare = 0.6
    static let railStopShare = 0.75

    struct Assessment: Equatable, Sendable {
        var isSurfaceRoad: Bool
        var accurateFixes: Int
        var phoneReadings: Int
        var passedStations: Int
        var stoppedStations: Int
    }

    public static func isSurfaceRoad(_ readings: [SensorReading], span: TimeSpan, route: SubwayRoutePath?) -> Bool {
        assess(readings, span: span, route: route).isSurfaceRoad
    }

    static func assess(_ readings: [SensorReading], span: TimeSpan, route: SubwayRoutePath?) -> Assessment {
        let phone = readings
            .filter { $0.sourceDevice != .appleWatch && span.contains($0.timestamp) }
            .sorted { $0.timestamp < $1.timestamp }
        let fixes = phone.compactMap { reading -> Fix? in
            guard reading.gpsAvailable, let point = reading.point,
                  point.horizontalAccuracy >= 0, point.horizontalAccuracy <= accurateMeters else { return nil }
            return Fix(time: reading.timestamp, point: point,
                       slow: reading.motion == .stationary || (reading.speedMetersPerSecond.map { $0 >= 0 && $0 <= stopSpeed } ?? false))
        }
        var result = Assessment(isSurfaceRoad: false, accurateFixes: fixes.count, phoneReadings: phone.count,
                                passedStations: 0, stoppedStations: 0)
        guard span.duration >= minimumDuration, fixes.count >= minimumFixes,
              Double(fixes.count) >= Double(phone.count) * minimumAccurateShare,
              let first = fixes.first, let last = fixes.last,
              first.time.timeIntervalSince(span.start) <= edgeAllowance,
              span.end.timeIntervalSince(last.time) <= edgeAllowance else { return result }
        for (previous, next) in zip(fixes, fixes.dropFirst())
        where next.time.timeIntervalSince(previous.time) > blindGap
            && PlanarDistance.meters(previous.point, next.point) > blindMoveMeters {
            return result
        }
        let stations = route?.stops.compactMap(\.coordinate) ?? []
        for station in stations {
            let near = fixes.filter { PlanarDistance.meters($0.point, station) <= stationRadiusMeters }
            guard !near.isEmpty else { continue }
            result.passedStations += 1
            if longestPause(near) >= minimumStop { result.stoppedStations += 1 }
        }
        // 노선의 역을 가까이 지나며 역마다 선 이동만 철도로 남긴다. 나머지는 노선 근처 도로를 달린 차량이다.
        let followsLine = result.passedStations >= 2
            && Double(result.passedStations) >= Double(stations.count) * railPassShare
        let stopsAtStations = Double(result.stoppedStations) >= Double(result.passedStations) * railStopShare
        result.isSurfaceRoad = !(followsLine && stopsAtStations)
        return result
    }

    private struct Fix {
        let time: Date
        let point: GeoPoint
        let slow: Bool
    }

    /// 역 근처 표본에서 이어서 멈춘 가장 긴 시간. 위치 갱신이 끊긴 정차도 위치가 거의 같으면 이어서 센다.
    private static func longestPause(_ near: [Fix]) -> TimeInterval {
        var longest: TimeInterval = 0
        var current: TimeInterval = 0
        for (previous, next) in zip(near, near.dropFirst()) {
            let gap = next.time.timeIntervalSince(previous.time)
            let moved = PlanarDistance.meters(previous.point, next.point)
            let paused = gap > 0 && moved <= pauseMoveMeters
                && (moved / gap <= stopSpeed * 1.5 || previous.slow && next.slow)
            current = paused ? current + gap : 0
            longest = max(longest, current)
        }
        return longest
    }
}
