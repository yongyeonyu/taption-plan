import Foundation

/// 남은 외화를 원화로 되판 한 번(TAU1202A01, 대표 결정 2026-12-02: 차액만 여행 지출·수입).
/// 저장은 자기 종류(`ledger-exchange-sale`)다. `ledger-exchange`에 섞으면 옛 빌드가 새로 환전한 돈으로 읽는다.
public struct LedgerExchangeSale: Codable, Identifiable, Equatable, Sendable {
    public static let kind = "ledger-exchange-sale"

    public var id: UUID
    public var occurredAt: Date
    public var currency: String
    /// 되판 외화(양수).
    public var amount: Double
    public var receivedKRW: Double
    public var tripID: String
    /// 차액을 적은 여행 기록의 번호. 차액이 0이면 그 기록은 없다.
    public var entryID: UUID
    public var createdAt: Date

    public init(id: UUID = UUID(), occurredAt: Date, currency: String, amount: Double, receivedKRW: Double, tripID: String, entryID: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.occurredAt = occurredAt
        self.currency = currency.uppercased()
        self.amount = amount
        self.receivedKRW = receivedKRW
        self.tripID = tripID
        self.entryID = entryID
        self.createdAt = createdAt
    }

    public var isUsable: Bool {
        currency != "KRW" && amount.isFinite && amount > 0 && receivedKRW.isFinite && receivedKRW >= 0
    }

    /// 환전한 돈을 쓰는 순서에 지출과 같이 넣는다.
    public var spend: LedgerExchangeLots.Spend {
        .init(id: id, occurredAt: occurredAt, createdAt: createdAt, currency: currency, amount: amount)
    }

    /// 받은 원화 − 환전할 때 낸 원화(원 단위). 나중에 지출이 고쳐져 덜 덮이면 덮인 몫만 셈한다.
    public func profitKRW(cover: LedgerExchangeLots.Cover?) -> Double {
        guard let cover, amount > 0 else { return 0 }
        return (receivedKRW * min(1, cover.covered / amount) - cover.krw).rounded()
    }
}

extension LedgerExchangeLots {
    /// 통화 하나에 남은 외화와 그 돈을 환전할 때 낸 원화.
    public struct Leftover: Equatable, Identifiable, Sendable {
        public var currency: String
        public var amount: Double
        public var costKRW: Double
        public var id: String { currency }

        public init(currency: String, amount: Double, costKRW: Double) {
            self.currency = currency
            self.amount = amount
            self.costKRW = costKRW
        }
    }

    public static func leftovers(_ spends: [Spend], lots: [LedgerExchange]) -> [Leftover] {
        let left = remaining(spends, lots: lots)
        return Dictionary(grouping: lots.filter(\.isUsable), by: \.currency).compactMap { currency, list in
            let amount = list.reduce(0) { $0 + (left[$1.id] ?? 0) }
            // 화면에 0으로 보이는 부스러기는 남은 돈이 아니다.
            guard amount >= 0.005 else { return nil }
            return Leftover(currency: currency, amount: amount, costKRW: list.reduce(0) { $0 + (left[$1.id] ?? 0) * $1.krwPerUnit }.rounded())
        }
        .sorted { $0.currency < $1.currency }
    }
}

public enum LedgerLeftoverPolicy {
    /// 이 여행에서 보일 통화: 여행의 마지막 날부터, 그 여행에서 쓰거나 여행 중에 환전한 통화.
    /// 같은 통화를 쓴 더 나중 여행이 시작됐으면 그 여행에서만 보인다(같은 돈을 두 번 정산하지 않게).
    public static func currencies(
        for trip: LedgerTrip, trips: [LedgerTrip], entries: [LedgerEntry], lots: [LedgerExchange], now: Date, calendar: Calendar
    ) -> Set<String> {
        guard now >= calendar.startOfDay(for: trip.end) else { return [] }
        func used(_ trip: LedgerTrip) -> Set<String> {
            let from = calendar.startOfDay(for: trip.start)
            let to = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: trip.end)) ?? trip.end
            return Set(entries.filter { $0.tripID == trip.id && $0.canceledAt == nil }.map { $0.currency.uppercased() })
                .union(lots.filter { $0.isUsable && $0.occurredAt >= from && $0.occurredAt < to }.map(\.currency))
                .subtracting(["KRW"])
        }
        let later = trips.filter { $0.id != trip.id && $0.start > trip.start && $0.start <= now }
        return later.reduce(used(trip)) { $0.subtracting(used($1)) }
    }
}
