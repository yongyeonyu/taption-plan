import Foundation

/// 여행 계획표의 재생 헤드(TVP1112A01): 하루의 어느 시각에 지도의 어디에 있는지.
public enum TravelPlayhead {
    private static func wrapped(_ longitude: Double) -> Double {
        if abs(longitude) <= 180 { return longitude }
        let value = longitude.truncatingRemainder(dividingBy: 360)
        return value > 180 ? value - 360 : (value < -180 ? value + 360 : value)
    }

    /// 좌표가 있는 일정 하나(그날 0시부터의 분).
    public struct Stop: Hashable, Sendable {
        public var id: String
        public var startMinute: Int
        public var endMinute: Int
        public var longitude: Double
        public var latitude: Double

        public init(id: String, startMinute: Int, endMinute: Int, longitude: Double, latitude: Double) {
            self.id = id
            self.startMinute = startMinute
            self.endMinute = endMinute
            self.longitude = longitude
            self.latitude = latitude
        }
    }

    public struct Position: Hashable, Sendable {
        public var longitude: Double
        public var latitude: Double
        /// 머무는 중인 일정. 이동 중이면 nil.
        public var stopID: String?
        /// 이동 중일 때 향하는 쪽(오른쪽이면 참). 머무는 중이면 마지막 방향을 그대로 쓴다.
        public var facesEast: Bool
        /// 이동 중일 때 떠난 일정과 향하는 일정.
        public var fromID: String?
        public var toID: String?

        public init(longitude: Double, latitude: Double, stopID: String?, facesEast: Bool, fromID: String? = nil, toID: String? = nil) {
            self.longitude = longitude
            self.latitude = latitude
            self.stopID = stopID
            self.facesEast = facesEast
            self.fromID = fromID
            self.toID = toID
        }
    }

    /// 고양이 동작(TVW1112A01). 머무는 중이면 일정 종류에, 이동 중이면 수단에 맞춘다.
    public enum Pose: String, Sendable, CaseIterable {
        case walk, car, subway, train, bus, airplane, boat, eat, coffee, sleep, rest, shop, sight, activity
    }

    /// 머무는 일정의 동작. 이동 일정(`transfer`·`flight`) 안에 있으면 그 수단.
    public static func pose(kind: String, title: String) -> Pose {
        switch kind {
        case "meal": .eat
        case "cafe": .coffee
        case "lodging", "sleep": .sleep
        case "rest": .rest
        case "shopping": .shop
        case "activity": .activity
        case "flight": .airplane
        case "transfer": vehicle(title: title) ?? .car
        default: .sight
        }
    }

    /// 일정 사이를 갈 때의 동작: 앞뒤 일정 이름에 수단이 적혀 있으면 그것, 아니면 가까우면 걷고 멀면 차.
    public static func movingPose(fromKind: String, fromTitle: String, toKind: String, toTitle: String, meters: Double) -> Pose {
        if fromKind == "flight" || toKind == "flight" { return .airplane }
        if toKind == "transfer", let named = vehicle(title: toTitle) { return named }
        if fromKind == "transfer", let named = vehicle(title: fromTitle) { return named }
        return meters <= 1_500 ? .walk : .car
    }

    static func vehicle(title: String) -> Pose? {
        let text = title.lowercased()
        let words: [(Pose, [String])] = [
            (.airplane, ["비행기", "항공", "flight"]), (.boat, ["배", "페리", "선착장", "ferry", "boat"]),
            (.subway, ["지하철", "전철", "subway", "metro"]), (.train, ["기차", "열차", "신칸센", "ktx", "train"]),
            (.bus, ["버스", "bus"]), (.car, ["택시", "렌터카", "자동차", "taxi", "drive", "car"]), (.walk, ["도보", "걸어", "산책", "walk"]),
        ]
        return words.first { $0.1.contains { text.contains($0) } }?.0
    }

    /// 그 시각의 자리. 일정 안이면 그 곳, 일정 사이면 앞 일정의 끝에서 다음 일정의 시작까지 시간에 비례해 곧게 간다.
    /// 첫 일정 전에는 첫 곳, 마지막 일정 뒤에는 마지막 곳. 좌표 있는 일정이 없으면 nil.
    /// 두 일정 사이 길의 이름표(`paths`의 키).
    public static func legKey(_ from: String, _ to: String) -> String { from + ">" + to }

    /// 길(경도, 위도 점들)의 `t`(0~1) 지점. 거리에 비례해 간다. 점이 둘보다 적으면 nil.
    public static func along(_ path: [SIMD2<Double>], t: Double) -> (point: SIMD2<Double>, facesEast: Bool)? {
        guard path.count > 1 else { return nil }
        // 좁은 범위라 위도에 맞춘 평면 거리로 충분하다.
        let scale = cos(path[0].y * .pi / 180)
        func length(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
            let dx = wrapped(b.x - a.x) * scale, dy = b.y - a.y
            return (dx * dx + dy * dy).squareRoot()
        }
        let lengths = zip(path, path.dropFirst()).map(length)
        let total = lengths.reduce(0, +)
        guard total > 0 else { return (path[0], true) }
        var left = min(1, max(0, t)) * total
        for (index, piece) in lengths.enumerated() {
            if left <= piece || index == lengths.count - 1 {
                let f = piece > 0 ? min(1, left / piece) : 0
                let a = path[index], b = path[index + 1]
                let dx = wrapped(b.x - a.x)
                return (SIMD2(wrapped(a.x + dx * f), a.y + (b.y - a.y) * f), dx >= 0)
            }
            left -= piece
        }
        return (path[path.count - 1], true)
    }

    /// `paths`에 그 구간의 길이 있으면(키는 `legKey`) 곧은 선 대신 그 길을 따라간다.
    public static func position(at minute: Int, stops: [Stop], paths: [String: [SIMD2<Double>]] = [:]) -> Position? {
        let ordered = stops.sorted { ($0.startMinute, $0.endMinute) < ($1.startMinute, $1.endMinute) }
        guard let first = ordered.first, let last = ordered.last else { return nil }
        if minute <= first.startMinute { return Position(longitude: first.longitude, latitude: first.latitude, stopID: first.id, facesEast: true) }
        var previous = first
        for stop in ordered {
            if minute >= stop.startMinute, minute <= stop.endMinute {
                return Position(longitude: stop.longitude, latitude: stop.latitude, stopID: stop.id, facesEast: wrapped(stop.longitude - previous.longitude) >= 0)
            }
            if minute < stop.startMinute {
                // 앞 일정이 뒤 일정과 겹쳐 끝이 더 늦으면 바로 다음 곳에 둔다.
                let span = stop.startMinute - previous.endMinute
                let t = span > 0 ? min(1, max(0, Double(minute - previous.endMinute) / Double(span))) : 1
                if let spot = paths[legKey(previous.id, stop.id)].flatMap({ along($0, t: t) }) {
                    return Position(longitude: spot.point.x, latitude: spot.point.y, stopID: nil, facesEast: spot.facesEast, fromID: previous.id, toID: stop.id)
                }
                return Position(
                    longitude: wrapped(previous.longitude + wrapped(stop.longitude - previous.longitude) * t),
                    latitude: previous.latitude + (stop.latitude - previous.latitude) * t,
                    stopID: nil, facesEast: wrapped(stop.longitude - previous.longitude) >= 0, fromID: previous.id, toID: stop.id
                )
            }
            if stop.endMinute >= previous.endMinute { previous = stop }
        }
        return Position(longitude: last.longitude, latitude: last.latitude, stopID: last.id, facesEast: true)
    }

    /// 앞 일정에서 오는 데 걸리는 시간보다 사이가 짧은 일정들(TVY1112A01). `travelMinutes`의 키는 `legKey`.
    public static func tightStops(_ stops: [Stop], travelMinutes: [String: Int]) -> Set<String> {
        let ordered = stops.sorted { ($0.startMinute, $0.endMinute) < ($1.startMinute, $1.endMinute) }
        var tight: Set<String> = []
        for (from, to) in zip(ordered, ordered.dropFirst()) {
            guard let need = travelMinutes[legKey(from.id, to.id)], need > 0 else { continue }
            if to.startMinute - from.endMinute < need { tight.insert(to.id) }
        }
        return tight
    }

    /// 재생 헤드를 처음 둘 시각: 오늘이면 지금, 아니면 첫 일정의 시작(없으면 09:00).
    public static func startMinute(nowMinute: Int?, firstStartMinute: Int?) -> Int {
        min(max(nowMinute ?? firstStartMinute ?? 540, 0), 1_439)
    }
}
