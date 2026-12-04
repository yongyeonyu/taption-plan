import Foundation

/// 여행 재생의 도착 도장 하나(TPS1204A01). 그 시각에 화면에 찍혀 있어야 할 도장이다.
public struct TravelArrivalStamp: Equatable, Sendable {
    public var title: String
    public var arrival: Date
    /// 도착한 곳의 표준시 차이(초). 도장 날짜를 그곳 달력으로 적는다.
    public var offsetSeconds: Int
    /// 도장이 보이는 동안의 진행(0 이상 1 미만). 0 근처에서 찍히고 1 근처에서 사라진다.
    public var progress: Double

    public init(title: String, arrival: Date, offsetSeconds: Int, progress: Double) {
        self.title = title
        self.arrival = arrival
        self.offsetSeconds = offsetSeconds
        self.progress = progress
    }
}

/// 여행 날 재생 중 일정에 닿는 순간 여권 도장을 찍는 판정(대표 지시 2026-12-04).
///
/// 재생 시각만 보고 정하므로 되감거나 건너뛰어도 같은 결과가 나온다. 계획한 시각을 따르며 실제 기록의 도착 시각은 보지 않는다.
public enum TravelArrivalStamps {
    public struct Arrival: Equatable, Sendable {
        public var title: String
        public var at: Date
        public var until: Date
        public var offsetSeconds: Int

        public init(title: String, at: Date, until: Date, offsetSeconds: Int) {
            self.title = title
            self.at = at
            self.until = until
            self.offsetSeconds = offsetSeconds
        }
    }

    /// 머무는 시간 가운데 도장이 보이는 몫과 그 아래·위 한도(재생 속 시간, 초).
    public static let share = 0.3
    public static let minimumSeconds: TimeInterval = 10 * 60
    public static let maximumSeconds: TimeInterval = 40 * 60
    /// 비행기는 내린 뒤 이만큼 보인다.
    public static let flightSeconds: TimeInterval = 30 * 60

    /// 일정에서 도착 순간을 뽑는다. 비행기는 내리는 시각과 도착 공항, 나머지는 시작 시각과 제목이다.
    /// 딸린 세부 일정과 제목이 빈 일정은 뺀다.
    public static func arrivals(items: [TravelTripItem]) -> [Arrival] {
        var result: [Arrival] = []
        for item in items where item.parentItemID == nil {
            if item.kind == "flight" {
                let code = (item.destinationCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let title = code.isEmpty ? item.title.trimmingCharacters(in: .whitespacesAndNewlines) : code
                guard !title.isEmpty else { continue }
                result.append(Arrival(title: title, at: item.end, until: item.end.addingTimeInterval(flightSeconds / share), offsetSeconds: item.endOffsetSeconds))
            } else {
                let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                result.append(Arrival(title: title, at: item.start, until: max(item.start, item.end), offsetSeconds: item.startOffsetSeconds))
            }
        }
        result.sort { $0.at == $1.at ? $0.title < $1.title : $0.at < $1.at }
        return result
    }

    /// `date`에 보일 도장. 가장 최근에 닿은 곳의 도장만 보이고, 다음 곳에 닿으면 바로 바뀐다.
    public static func stamp(at date: Date, arrivals: [Arrival]) -> TravelArrivalStamp? {
        guard let index = arrivals.lastIndex(where: { $0.at <= date }) else { return nil }
        let arrival = arrivals[index]
        let stay = arrival.until.timeIntervalSince(arrival.at)
        let window = min(max(stay * share, minimumSeconds), maximumSeconds)
        let elapsed = date.timeIntervalSince(arrival.at)
        guard elapsed < window else { return nil }
        return TravelArrivalStamp(title: arrival.title, arrival: arrival.at, offsetSeconds: arrival.offsetSeconds, progress: elapsed / window)
    }

    /// 도장에 적는 날짜(그곳 달력, `2026.01.02`).
    public static func dateText(_ stamp: TravelArrivalStamp) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day], from: stamp.arrival.addingTimeInterval(TimeInterval(stamp.offsetSeconds)))
        return String(format: "%04d.%02d.%02d", parts.year ?? 0, parts.month ?? 1, parts.day ?? 1)
    }
}
