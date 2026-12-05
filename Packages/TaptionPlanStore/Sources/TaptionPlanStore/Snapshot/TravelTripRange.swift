import Foundation

/// 여행 하나를 처음부터 끝까지 재생·영상으로 만들 때의 구간(TRR1204A01, 대표 지시 2026-12-04).
public enum TravelTripRange {
    /// 그 날을 품은 여행. 날짜를 정하지 않은 여행은 보지 않고, 겹치면 가장 짧은 여행(같으면 늦게 시작한 것)을 고른다.
    public static func trip(covering day: String, trips: [TravelTrip]) -> TravelTrip? {
        var best: (trip: TravelTrip, length: Int)?
        for trip in trips where !trip.startDay.isEmpty && trip.startDay <= day && day <= trip.endDay {
            guard let length = TravelTripDay.days(from: trip.startDay, to: trip.endDay), length >= 0 else { continue }
            if let current = best, current.length < length || (current.length == length && current.trip.startDay >= trip.startDay) { continue }
            best = (trip, length)
        }
        return best?.trip
    }

    /// 재생할 첫날과 끝날. 아직 시작하지 않은 여행은 nil이고, 끝은 오늘과 `maximumDays`를 넘지 않는다.
    public static func span(of trip: TravelTrip, today: String, maximumDays: Int) -> (start: String, end: String)? {
        guard maximumDays >= 1, TravelTripDay.components(trip.startDay) != nil, TravelTripDay.components(trip.endDay) != nil,
              trip.startDay <= trip.endDay, trip.startDay <= today else { return nil }
        var end = min(trip.endDay, today)
        if let length = TravelTripDay.days(from: trip.startDay, to: end), length >= maximumDays,
           let capped = adding(maximumDays - 1, to: trip.startDay) {
            end = capped
        }
        return (trip.startDay, end)
    }

    static func adding(_ days: Int, to day: String) -> String? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let parts = TravelTripDay.components(day), let date = calendar.date(from: parts),
              let moved = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
        let result = calendar.dateComponents([.year, .month, .day], from: moved)
        return TravelTripDay.string(year: result.year ?? 0, month: result.month ?? 1, day: result.day ?? 1)
    }
}
