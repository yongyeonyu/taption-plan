import Foundation

/// 직접 넣은 환율은 그 여행 동안만 쓴다(대표 결정 2026-11-24 「그 여행 동안만」, FXW1124A01).
/// 여행이 끝나면 서버 환율로 돌아가 다음 여행에 옛 환율이 남지 않는다.
public enum LedgerManualRateWindow {
    /// 환율이 살아 있는 마지막 시각(이 시각 전까지).
    /// 고른 여행(`tripID`) → 그 날짜를 덮는 여행 → 아직 안 끝난 가장 가까운 여행의 끝날 다음 0시. 여행이 없으면 그 날짜 다음 0시.
    public static func until(for date: Date, tripID: String?, trips: [LedgerTrip], calendar: Calendar) -> Date {
        func endOf(_ trip: LedgerTrip) -> Date { calendar.startOfDay(for: trip.end).addingTimeInterval(86_400) }
        let day = calendar.startOfDay(for: date)
        let trip = trips.first { $0.id == tripID }
            ?? trips.first { calendar.startOfDay(for: $0.start) <= day && day < endOf($0) }
            ?? trips.filter { endOf($0) > date }.min { $0.start < $1.start }
        // 끝난 여행을 골라 넣어도 적어도 그 날은 쓴다(PBT1130A02 반례: 여행 뒤에 온 청구에 환율을 넣으면 넣자마자 만료됐다).
        return max(trip.map(endOf) ?? day, day.addingTimeInterval(86_400))
    }

    /// 지금 쓸 수 있는 환율만. 기한이 없는 예전 값은 아직 안 끝난 여행이 있을 때만 그 여행 동안 쓴다.
    public static func active(_ rates: [String: Double], until: [String: Date], trips: [LedgerTrip], now: Date, calendar: Calendar) -> [String: Double] {
        let hasOpenTrip = trips.contains { !$0.hasEnded(asOf: now, calendar: calendar) }
        return rates.filter { currency, rate in
            guard rate.isFinite, rate > 0 else { return false }
            if let end = until[currency] { return now < end }
            return hasOpenTrip
        }
    }
}
