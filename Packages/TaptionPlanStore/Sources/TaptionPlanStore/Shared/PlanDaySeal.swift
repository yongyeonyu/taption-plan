import Foundation
#if canImport(PlanRoute)
import PlanRoute
#endif
import TaptionPlanCore
import TaptionWatchSync

/// 지나간 날을 다시 계산할지 정하는 규칙.
///
/// 한 번 확정(seal)한 날은 원본이 바뀌지 않는 한 다시 계산하지 않는다. 지도·연봉 카운터·날씨가
/// 매번 같은 값을 처음부터 다시 만들면 배터리와 시간만 쓰고 결과는 달라지지 않는다.
/// 사용자가 그 날 기록을 직접 고치면(`force`) 확정을 풀고 다시 계산한다.
public enum PlanDayRecalculationPolicy: Sendable {
    /// 오늘보다 앞선 날짜인지. 오늘은 아직 진행 중이라 항상 다시 계산한다.
    public static func isSettled(_ day: Date, now: Date, calendar: Calendar = .autoupdatingCurrent) -> Bool {
        calendar.startOfDay(for: day) < calendar.startOfDay(for: now)
    }

    /// 이 날의 파생 값(경로·시급·날씨·요약)을 다시 계산해도 되는지.
    public static func allowsRecalculation(
        day: Date,
        now: Date,
        isSealed: Bool,
        force: Bool = false,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Bool {
        if force { return true }
        guard isSettled(day, now: now, calendar: calendar) else { return true }
        return !isSealed
    }

    /// 확정해도 되는 날인지. 하루가 끝까지 읽혔고(`isComplete`) 이미 지나갔을 때만 확정한다.
    public static func canSeal(
        day: Date,
        now: Date,
        isComplete: Bool,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Bool {
        isComplete && isSettled(day, now: now, calendar: calendar)
    }

    /// 확정한 날의 기록(실제·장소·이동)이 확정 뒤에 바뀌었는지. 끝까지 읽힌 날의 지문으로만 판단하고,
    /// 지문이 없는 예전 확정은 그대로 둔다.
    public static func sourceChanged(sealed: TaptionSealedDay, fingerprint: String?, isComplete: Bool) -> Bool {
        guard isComplete, sealed.sourceFingerprint != nil, fingerprint != nil else { return false }
        return !sealed.matches(sourceFingerprint: fingerprint)
    }
}

// `TaptionSealedWeather`·`TaptionSealedDay`는 저장 형식이라 `TaptionPlanStore/TaptionSealedDay.swift`에 있다.
extension TaptionSealedWeather {
    public init?(context: WeatherContext) {
        guard context.isForecast != true else { return nil }
        self.init(
            observedAt: context.observedAt,
            symbolName: context.symbolName,
            condition: context.condition,
            temperatureCelsius: context.temperatureCelsius,
            placeName: context.placeName
        )
    }
}

extension TaptionSealedDay {
    /// 단순화한 경로를 좌표로 되돌린다. 지도는 이 점들로 선을 긋고 원본 센서 행을 읽지 않는다.
    public var routePoints: [GeoPoint] {
        TaptionSealedPolyline.decode(polyline)
    }
}

/// 확정한 경로의 단순화·압축. 꺾은점만 남기고 좌표를 1e-7도 정수로 바꾼다.
public enum TaptionSealedPolyline: Sendable {
    /// 위도·경도를 1e-7도(약 1.1cm) 정수로. `Int32` 범위(±21억)에 넉넉히 들어간다.
    public static let scale = 10_000_000.0
    /// 경로를 단순화할 때 허용하는 오차(미터). 8m면 걷기·차 이동 모양이 그대로 보인다.
    public static let defaultToleranceMeters = 8.0

    /// 선까지의 거리 대신 같은 시각의 등속 예상 위치와 비교한다.
    /// 직선에서 멈추거나 속도가 크게 달라지는 지점도 남는다.
    static func timedPath(_ readings: [SensorReading], day: Date, tolerance: Double)
        -> (points: [GeoPoint], times: [Int32], breaks: [Int]) {
        var points: [GeoPoint] = []
        var times: [Int32] = []
        var starts: [Int] = []
        var interrupted = false
        for reading in readings {
            guard let p = reading.point, p.latitude.isFinite, p.longitude.isFinite,
                  let ms = Int32(exactly: (reading.timestamp.timeIntervalSince(day) * 1000).rounded()) else {
                if !reading.gpsAvailable { interrupted = true }
                continue
            }
            if let last = times.last, interrupted || !reading.gpsAvailable || ms <= last ||
                Int64(ms) - Int64(last) > 120_000 || abs(p.longitude - points[points.count - 1].longitude) > 180 {
                starts.append(points.count)
            }
            interrupted = !reading.gpsAvailable
            times.append(ms)
            points.append(p)
        }
        guard points.count > 2, tolerance > 0 else { return (points, times, starts) }
        var keep = [Bool](repeating: false, count: points.count)
        var output: [GeoPoint] = []
        var offsets: [Int32] = []
        var breaks: [Int] = []
        // 긴 경로에서만 좌표 보정값을 한 번 계산한다. 원본이나 식별자는 전달하지 않는다.
        #if canImport(PlanRoute)
        var vectors: [Double] = []
        if points.count >= 64 {
            vectors.reserveCapacity(points.count * 4)
            for i in points.indices {
                vectors.append(points[i].latitude)
                vectors.append(points[i].longitude)
                vectors.append(max(0.01, cos(points[i].latitude * .pi / 180)))
                vectors.append(Double(times[i]))
            }
        }
        #endif
        func splitIndex(_ lo: Int, _ hi: Int) -> Int {
            #if canImport(PlanRoute)
            if hi - lo >= 63 {
                let result = vectors.withUnsafeBufferPointer { buffer in
                    plan_route_split(buffer.baseAddress! + lo * 4, (hi - lo + 1) * 4, tolerance * tolerance)
                }
                if result > 0, result <= UInt64(hi - lo) { return lo + Int(result) - 1 }
            }
            #endif
            let a = points[lo], b = points[hi]
            let duration = Double(times[hi]) - Double(times[lo])
            var worst = tolerance * tolerance
            var split = lo
            for j in (lo + 1)..<hi {
                let ratio = (Double(times[j]) - Double(times[lo])) / duration
                let p = points[j]
                let dy = (p.latitude - a.latitude - (b.latitude - a.latitude) * ratio) * 111_320
                let dx = (p.longitude - a.longitude - (b.longitude - a.longitude) * ratio)
                    * 111_320 * max(0.01, cos(p.latitude * .pi / 180))
                let error = dx * dx + dy * dy
                if error > worst { split = j; worst = error }
            }
            return split
        }
        var first = 0
        for limit in starts + [points.count] {
            if first > 0 { breaks.append(output.count) }
            keep[first] = true
            keep[limit - 1] = true
            var pending = [(first, limit - 1, 0)]
            while let (lo, hi, depth) = pending.popLast() {
                guard hi > lo + 1 else { continue }
                var split = splitIndex(lo, hi)
                guard split != lo else { continue }
                // 극단적인 지그재그에서도 한쪽으로만 분할되지 않게 한다.
                if depth >= 24 { split = (lo + hi) / 2 }
                keep[split] = true
                pending.append((lo, split, depth + 1))
                pending.append((split, hi, depth + 1))
            }
            for j in first..<limit where keep[j] {
                output.append(points[j])
                offsets.append(times[j])
            }
            first = limit
        }
        return (output, offsets, breaks)
    }

    public static func encode(
        points: [GeoPoint],
        toleranceMeters: Double = defaultToleranceMeters
    ) -> [Int32] {
        guard !points.isEmpty else { return [] }
        let simplified = simplify(points, toleranceMeters: max(0, toleranceMeters))
        var result: [Int32] = []
        result.reserveCapacity(simplified.count * 2)
        var previousLatitude: Int32 = 0
        var previousLongitude: Int32 = 0
        for (index, point) in simplified.enumerated() {
            let latitude = quantize(point.latitude)
            let longitude = quantize(point.longitude)
            if index == 0 {
                result.append(latitude)
                result.append(longitude)
            } else {
                result.append(latitude &- previousLatitude)
                result.append(longitude &- previousLongitude)
            }
            previousLatitude = latitude
            previousLongitude = longitude
        }
        return result
    }

    public static func decode(_ deltas: [Int32]) -> [GeoPoint] {
        guard deltas.count >= 2 else { return [] }
        var result: [GeoPoint] = []
        result.reserveCapacity(deltas.count / 2)
        var latitude: Int32 = 0
        var longitude: Int32 = 0
        var index = 0
        while index + 1 < deltas.count {
            if index == 0 {
                latitude = deltas[0]
                longitude = deltas[1]
            } else {
                latitude = latitude &+ deltas[index]
                longitude = longitude &+ deltas[index + 1]
            }
            result.append(
                GeoPoint(
                    latitude: Double(latitude) / scale,
                    longitude: Double(longitude) / scale,
                    altitude: 0,
                    horizontalAccuracy: 0,
                    verticalAccuracy: 0
                )
            )
            index += 2
        }
        return result
    }

    /// Douglas–Peucker. 시작·끝은 항상 남기고, 직선에서 `toleranceMeters` 안쪽인 점은 버린다.
    public static func simplify(_ points: [GeoPoint], toleranceMeters: Double) -> [GeoPoint] {
        guard points.count > 2, toleranceMeters > 0 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            var farthestIndex = first
            var farthestDistance = 0.0
            for index in (first + 1)..<last {
                let distance = perpendicularDistance(points[index], from: points[first], to: points[last])
                if distance > farthestDistance {
                    farthestDistance = distance
                    farthestIndex = index
                }
            }
            if farthestDistance > toleranceMeters {
                keep[farthestIndex] = true
                stack.append((first, farthestIndex))
                stack.append((farthestIndex, last))
            }
        }
        return points.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }

    /// 점 `point`에서 선분 `start`–`end`까지의 거리(미터). 좁은 지역이라 평면 근사로 충분하다.
    public static func perpendicularDistance(_ point: GeoPoint, from start: GeoPoint, to end: GeoPoint) -> Double {
        let metersPerDegreeLatitude = 111_320.0
        let metersPerDegreeLongitude = metersPerDegreeLatitude
            * max(0.01, cos(point.latitude * .pi / 180))
        let px = (point.longitude - start.longitude) * metersPerDegreeLongitude
        let py = (point.latitude - start.latitude) * metersPerDegreeLatitude
        let ex = (end.longitude - start.longitude) * metersPerDegreeLongitude
        let ey = (end.latitude - start.latitude) * metersPerDegreeLatitude
        let lengthSquared = ex * ex + ey * ey
        guard lengthSquared > 0 else { return (px * px + py * py).squareRoot() }
        let t = min(max((px * ex + py * ey) / lengthSquared, 0), 1)
        let dx = px - ex * t
        let dy = py - ey * t
        return (dx * dx + dy * dy).squareRoot()
    }

    private static func quantize(_ value: Double) -> Int32 {
        guard value.isFinite else { return 0 }
        let scaled = (value * scale).rounded()
        return Int32(min(max(scaled, Double(Int32.min)), Double(Int32.max)))
    }
}

/// 하루 화면·연봉 카운터에 필요한 값을 모아 확정 요약을 만든다.
public enum TaptionSealedDayBuilder: Sendable {
    /// 연봉 카운터가 쓰는 근무 대분류 ID(`MapHomeCalendarTimeKind.work`).
    public static let workCategoryID = "work"

    public static func make(
        day: Date,
        sealedAt: Date,
        sourceFingerprint: String?,
        categories: [String: TimeInterval],
        metrics: [String: TimeInterval] = [:],
        steps: Int,
        distanceMeters: Double,
        readings: [SensorReading],
        weather: WeatherContext?,
        memoCount: Int,
        actualCount: Int,
        travelCount: Int,
        placeCount: Int,
        polylineToleranceMeters: Double = TaptionSealedPolyline.defaultToleranceMeters
    ) -> TaptionSealedDay {
        let rounded = categories.compactMapValues { value -> Int? in
            let seconds = Int(value.rounded())
            return seconds > 0 ? seconds : nil
        }
        let path = TaptionSealedPolyline.timedPath(readings, day: day, tolerance: polylineToleranceMeters)
        var digest = TaptionSealedDay(
            dayStart: day,
            sealedAt: sealedAt,
            sourceFingerprint: sourceFingerprint,
            categorySeconds: rounded,
            metrics: metrics.filter { $0.value.isFinite && $0.value > 0 },
            stepCount: max(0, steps),
            distanceMeters: max(0, distanceMeters),
            workSeconds: rounded[workCategoryID] ?? 0,
            readingCount: readings.count,
            firstReadingAt: readings.first?.timestamp,
            lastReadingAt: readings.last?.timestamp,
            polyline: TaptionSealedPolyline.encode(
                points: path.points,
                toleranceMeters: 0
            ),
            weather: weather.flatMap(TaptionSealedWeather.init(context:)),
            memoCount: max(0, memoCount),
            actualCount: max(0, actualCount),
            travelCount: max(0, travelCount),
            placeCount: max(0, placeCount)
        )
        digest.routeMilliseconds = path.times.isEmpty ? nil : path.times
        digest.routeBreaks = path.breaks.isEmpty ? nil : path.breaks
        return digest
    }
}
