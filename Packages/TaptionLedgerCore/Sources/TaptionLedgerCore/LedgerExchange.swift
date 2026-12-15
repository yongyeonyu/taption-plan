import Foundation

/// 환전 한 번(L8, 대표 결정 2026-11-24): 그때 받은 외화 금액과 환율. 그 돈을 다 쓸 때까지 이 환율로 원화를 셈한다.
/// 저장: 앱 SQLite에 자기 종류(`ledger-exchange`)로 둔다. 월별 백업에 그대로 들어가고, 이 종류를 모르는 옛 빌드는 건드리지 않는다.
public struct LedgerExchange: Codable, Identifiable, Equatable, Sendable {
    public static let kind = "ledger-exchange"

    public var id = UUID()
    public var occurredAt: Date
    public var currency: String
    /// 받은 외화(양수).
    public var amount: Double
    /// 1 `currency` = 몇 원.
    public var krwPerUnit: Double
    public var createdAt = Date()

    public init(id: UUID = UUID(), occurredAt: Date, currency: String, amount: Double, krwPerUnit: Double, createdAt: Date = Date()) {
        self.id = id
        self.occurredAt = occurredAt
        self.currency = currency.uppercased()
        self.amount = amount
        self.krwPerUnit = krwPerUnit
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        occurredAt = try values.decode(Date.self, forKey: .occurredAt)
        currency = try values.decode(String.self, forKey: .currency).uppercased()
        amount = try values.decode(Double.self, forKey: .amount)
        krwPerUnit = try values.decode(Double.self, forKey: .krwPerUnit)
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt) ?? occurredAt
    }

    /// 쓸 수 있는 환전인가(금액·환율이 양수이고 원화가 아님).
    public var isUsable: Bool {
        currency != "KRW" && amount.isFinite && amount > 0 && krwPerUnit.isFinite && krwPerUnit > 0
    }
}

/// 환전한 돈을 먼저 받은 것부터 쓴다(선입선출). 환전보다 앞선 지출은 그 환전을 쓰지 않는다.
/// 덮지 못한 부분(환전이 없거나 다 씀)은 하루 환율(`LedgerFX.krwPerUnit`)로 셈한다.
public enum LedgerExchangeLots {
    public struct Spend: Equatable, Sendable {
        public var id: UUID
        public var occurredAt: Date
        public var createdAt: Date
        public var currency: String
        public var amount: Double

        public init(id: UUID, occurredAt: Date, createdAt: Date, currency: String, amount: Double) {
            self.id = id
            self.occurredAt = occurredAt
            self.createdAt = createdAt
            self.currency = currency.uppercased()
            self.amount = amount
        }
    }

    /// 한 지출 가운데 환전한 돈으로 덮은 외화와 그 부분의 원화.
    public struct Cover: Equatable, Sendable {
        public var covered: Double
        public var krw: Double

        public init(covered: Double, krw: Double) {
            self.covered = covered
            self.krw = krw
        }
    }

    /// 환전한 돈을 쓰는 지출: 내가 현금으로 낸 외화 지출(취소·짝 기록·카드 결제 빼고).
    public static func isSpend(_ entry: LedgerEntry) -> Bool {
        guard entry.kind == .expense, entry.transfer == nil, entry.canceledAt == nil,
              entry.effectivePaymentMethod == .cash,
              entry.currency.uppercased() != "KRW", entry.amount.isFinite, entry.amount > 0 else { return false }
        let payer = entry.payer?.trimmingCharacters(in: .whitespaces) ?? ""
        return payer.isEmpty || payer == LedgerTrip.me
    }

    /// 현금 외화 지출 목록. 연결된 유효 환불이 있으면 그만큼 빼고 환전 묶음에서 쓴다.
    public static func spends(_ entries: [LedgerEntry]) -> [Spend] {
        let refunded = LedgerRefunds.applied(entries).refundedAmount
        return entries.filter(isSpend).compactMap { entry in
            let net = max(0, entry.amount - refunded[entry.id, default: 0])
            guard net > epsilon else { return nil }
            return Spend(id: entry.id, occurredAt: entry.occurredAt, createdAt: entry.createdAt, currency: entry.currency, amount: net)
        }
    }

    /// 지출마다 덮은 몫. 덮은 것이 없는 지출은 빠진다.
    public static func allocate(_ spends: [Spend], lots: [LedgerExchange]) -> [UUID: Cover] {
        let usable = lots.filter(\.isUsable)
        guard !usable.isEmpty else { return [:] }
        var result: [UUID: Cover] = [:]
        let lotsByCurrency = Dictionary(grouping: usable, by: \.currency)
        for (currency, currencyLots) in lotsByCurrency {
            let ordered = currencyLots.sorted { a, b in
                if a.occurredAt != b.occurredAt { return a.occurredAt < b.occurredAt }
                if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
                return a.id.uuidString < b.id.uuidString
            }
            var left = ordered.map(\.amount)
            var index = 0
            let list = spends.filter { $0.currency == currency && $0.amount.isFinite && $0.amount > 0 }.sorted { a, b in
                if a.occurredAt != b.occurredAt { return a.occurredAt < b.occurredAt }
                if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
                return a.id.uuidString < b.id.uuidString
            }
            for spend in list {
                var need = spend.amount
                var cover = Cover(covered: 0, krw: 0)
                while need > epsilon, index < ordered.count, ordered[index].occurredAt <= spend.occurredAt {
                    let take = min(need, left[index])
                    cover.covered += take
                    cover.krw += take * ordered[index].krwPerUnit
                    need -= take
                    left[index] -= take
                    if left[index] <= epsilon { index += 1 }
                }
                if cover.covered > epsilon { result[spend.id] = cover }
            }
        }
        return result
    }

    /// 환전마다 남은 외화.
    public static func remaining(_ spends: [Spend], lots: [LedgerExchange]) -> [UUID: Double] {
        var left = Dictionary(uniqueKeysWithValues: lots.filter(\.isUsable).map { ($0.id, $0.amount) })
        // 덮은 몫을 같은 순서로 다시 빼면 된다: allocate와 같은 선입선출이다.
        let covers = allocate(spends, lots: lots)
        let byCurrency = Dictionary(grouping: lots.filter(\.isUsable), by: \.currency)
        for (currency, currencyLots) in byCurrency {
            var used = spends.filter { $0.currency == currency }.reduce(0) { $0 + (covers[$1.id]?.covered ?? 0) }
            for lot in currencyLots.sorted(by: { ($0.occurredAt, $0.createdAt, $0.id.uuidString) < ($1.occurredAt, $1.createdAt, $1.id.uuidString) }) {
                let take = min(used, lot.amount)
                left[lot.id] = lot.amount - take
                used -= take
            }
        }
        return left
    }

    /// 지출 원화: 덮은 몫은 환전 환율, 나머지는 `fallback`(1단위 = 원). 나머지가 있는데 `fallback`이 없으면 nil.
    public static func krw(amount: Double, cover: Cover?, fallback: Double?) -> Double? {
        let covered = min(cover?.covered ?? 0, amount)
        let rest = amount - covered
        var total = cover?.krw ?? 0
        if rest > epsilon {
            guard let fallback else { return nil }
            total += rest * fallback
        }
        return total.rounded()
    }

    static let epsilon = 1e-9
}

extension LedgerFX {
    /// 환전 기록을 아는 하루 환율: 그 통화에 환전이 하나라도 있으면 예전 「직접 넣는 환율」은 버리고 서버 환율을 쓴다
    /// (대표 결정 2026-11-24: 환전한 돈을 다 쓰면 하루 환율). 환전이 없는 통화는 예전처럼 직접 넣은 값이 먼저다.
    public static func krwPerUnit(_ currency: String, table: Table?, manual: [String: Double], exchanges: [LedgerExchange]) -> Double? {
        let code = currency.uppercased()
        guard exchanges.contains(where: { $0.isUsable && $0.currency == code }) else { return krwPerUnit(code, table: table, manual: manual) }
        var kept = manual
        kept[code] = nil
        return krwPerUnit(code, table: table, manual: kept)
    }
}
