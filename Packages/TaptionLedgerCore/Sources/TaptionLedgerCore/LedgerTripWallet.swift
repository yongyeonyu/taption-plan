import Foundation

/// 여행 지갑 계산(TRP1215A01, U10 지갑·선입선출 환율 + 참고 가중평균 단가).
/// 순수 함수로 화면(`TravelMoneyBar`·`LedgerTripView`·`TravelTodayCard`)이 모두 이 결과를 그대로 쓴다.
public struct LedgerTripWallet: Equatable, Sendable {
    public struct CurrencyPocket: Equatable, Identifiable, Sendable {
        public var currency: String
        /// 이 여행에서 내가 현금으로 쓴 순액(원 통화, 유효 환불 차감).
        public var spentCash: Double
        /// 이 여행에서 내가 카드로 쓴 순액(원 통화, 유효 환불 차감).
        public var spentCard: Double
        /// 환전한 외화 가운데 지금 남은 현금. 원화이거나 환전 기록이 없으면 nil.
        public var remainingCash: Double?
        /// 남은 외화의 원화 원가(선입선출 기준).
        public var remainingCostKRW: Double
        /// 참고 표시용 가중평균 환율(1단위 = 원). 남은 외화가 있으면 남은 몫의 평균, 다 썼으면 해당 통화 환전 전체 평균.
        public var averageRateKRW: Double?

        public var id: String { currency }

        public init(
            currency: String,
            spentCash: Double,
            spentCard: Double,
            remainingCash: Double?,
            remainingCostKRW: Double,
            averageRateKRW: Double?
        ) {
            self.currency = currency
            self.spentCash = spentCash
            self.spentCard = spentCard
            self.remainingCash = remainingCash
            self.remainingCostKRW = remainingCostKRW
            self.averageRateKRW = averageRateKRW
        }
    }

    public var hasBudget: Bool
    /// 이 여행에서 내가 카드로 쓴 순액(원화).
    public var cardSpentKRW: Double
    /// 이 여행에서 내가 현금으로 쓴 순액(원화).
    public var cashSpentKRW: Double
    /// 이 여행 통화들에 남아 있는 환전 외화의 원화 원가 합.
    public var unspentForeignKRW: Double
    /// 예산이 있을 때 카드로 쓸 수 있는 남은 돈(`sheet.cashLeft - unspentForeignKRW`). 넘겨 쓰면 마이너스. 예산이 없으면 nil.
    public var cardRemainingKRW: Double?
    /// 통화별 현금·카드 칸(여행지 통화 우선 → 외화 → 원화).
    public var pockets: [CurrencyPocket]

    /// 돈 표시줄에 바로 올릴 대표 외화 현금 칸(여행지 통화 우선, 없으면 첫 외화 칸).
    public var primaryForeignPocket: CurrencyPocket? {
        pockets.first { $0.currency != "KRW" && ($0.remainingCash != nil || $0.spentCash > 0) }
    }

    /// 대표 외화 칸 외에 지갑에 더 있는 통화 수(`+N` 표시용).
    public var extraPocketCount: Int {
        let primaryID = primaryForeignPocket?.currency
        return pockets.filter { $0.currency != primaryID && $0.currency != "KRW" && (($0.remainingCash ?? 0) >= 0.005 || $0.spentCash > 0) }.count
    }

    /// 여행 지갑을 계산한다.
    /// - Parameters:
    ///   - trip: 대상 여행 장부.
    ///   - preferredCurrency: 여행지 주 통화(예: `JPY`). 있으면 최우선 칸이 된다.
    ///   - entries: 가계부 전체 기록(전역 선입선출 환전 잔액 계산에 필요).
    ///   - exchanges: 전체 환전 기록.
    ///   - sales: 전체 남은 외화 되팔기 기록.
    ///   - upTo: 재생 헤드 시각 제한. nil이면 전체, 값이 있으면 그 시각 이하의 기록·환전·되팔기만 센다.
    public static func make(
        trip: LedgerTrip,
        preferredCurrency: String? = nil,
        entries: [LedgerEntry],
        exchanges: [LedgerExchange],
        sales: [LedgerExchangeSale] = [],
        upTo: Date? = nil,
        calendar: Calendar = .autoupdatingCurrent
    ) -> LedgerTripWallet {
        let scopedEntries = upTo.map { limit in entries.filter { $0.occurredAt <= limit } } ?? entries
        let scopedExchanges = upTo.map { limit in exchanges.filter { $0.occurredAt <= limit } } ?? exchanges
        let scopedSales = upTo.map { limit in sales.filter { $0.occurredAt <= limit } } ?? sales

        let sheet = LedgerTripMath.sheet(trip, entries: scopedEntries)
        let tripEntries = scopedEntries.filter { $0.tripID == trip.id }
        let refunds = LedgerRefunds.applied(tripEntries)

        var cashSpentKRW = 0.0
        var cardSpentKRW = 0.0
        var cashByCurrency: [String: Double] = [:]
        var cardByCurrency: [String: Double] = [:]
        var usedCurrencies = Set<String>()

        for entry in tripEntries where entry.transfer == nil && entry.canceledAt == nil && entry.kind == .expense {
            let code = entry.currency.uppercased()
            usedCurrencies.insert(code)
            let payer = entry.payer?.trimmingCharacters(in: .whitespaces) ?? ""
            guard payer.isEmpty || payer == LedgerTrip.me else { continue }
            let netAmount = max(0, entry.amount - refunds.refundedAmount[entry.id, default: 0])
            let netKRW = max(0, entry.countedKRW - refunds.refundedKRW[entry.id, default: 0])
            if entry.effectivePaymentMethod == .card {
                cardSpentKRW += netKRW
                cardByCurrency[code, default: 0] += netAmount
            } else {
                cashSpentKRW += netKRW
                cashByCurrency[code, default: 0] += netAmount
            }
        }

        let preferred = preferredCurrency?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let validPreferred = preferred.flatMap { $0.isEmpty ? nil : $0 }

        // 이 여행에 속하는 통화: 여행지 주 통화 + 이 여행에서 쓴 통화 + 여행 기간(출국 30일 전~귀국 날) 환전 통화.
        let windowStart = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: trip.start)) ?? trip.start
        let windowEnd = calendar.nextStartOfDay(after: trip.end)
        let usableExchanges = scopedExchanges.filter(\.isUsable)
        var currencies = usedCurrencies
        if let validPreferred { currencies.insert(validPreferred) }
        for exchange in usableExchanges where exchange.occurredAt >= windowStart && exchange.occurredAt < windowEnd {
            currencies.insert(exchange.currency)
        }

        let spends = LedgerExchangeLots.spends(scopedEntries) + scopedSales.filter(\.isUsable).map(\.spend)
        let remainingByLot = LedgerExchangeLots.remaining(spends, lots: usableExchanges)
        let lotsByCurrency = Dictionary(grouping: usableExchanges, by: \.currency)

        var pockets: [CurrencyPocket] = []
        var unspentForeignKRW = 0.0

        for code in currencies {
            let spentCash = cashByCurrency[code, default: 0]
            let spentCard = cardByCurrency[code, default: 0]
            if code == "KRW" {
                if spentCash > 0 || spentCard > 0 || code == validPreferred {
                    pockets.append(CurrencyPocket(
                        currency: "KRW",
                        spentCash: spentCash,
                        spentCard: spentCard,
                        remainingCash: nil,
                        remainingCostKRW: 0,
                        averageRateKRW: nil
                    ))
                }
                continue
            }
            let lots = lotsByCurrency[code] ?? []
            if lots.isEmpty {
                if spentCash > 0 || spentCard > 0 {
                    pockets.append(CurrencyPocket(
                        currency: code,
                        spentCash: spentCash,
                        spentCard: spentCard,
                        remainingCash: nil,
                        remainingCostKRW: 0,
                        averageRateKRW: nil
                    ))
                }
                continue
            }
            let remainingAmount = lots.reduce(0.0) { $0 + (remainingByLot[$1.id] ?? 0) }
            let remainingCost = lots.reduce(0.0) { $0 + (remainingByLot[$1.id] ?? 0) * $1.krwPerUnit }
            let cleanedRemaining = remainingAmount >= 0.005 ? remainingAmount : 0
            let cleanedCost = remainingAmount >= 0.005 ? remainingCost.rounded() : 0
            let avgRate: Double? = {
                if remainingAmount >= 0.005 {
                    return remainingCost / remainingAmount
                }
                let totalAmount = lots.reduce(0.0) { $0 + $1.amount }
                guard totalAmount > 0 else { return nil }
                let totalCost = lots.reduce(0.0) { $0 + $1.amount * $1.krwPerUnit }
                return totalCost / totalAmount
            }()
            unspentForeignKRW += cleanedCost
            pockets.append(CurrencyPocket(
                currency: code,
                spentCash: spentCash,
                spentCard: spentCard,
                remainingCash: cleanedRemaining,
                remainingCostKRW: cleanedCost,
                averageRateKRW: avgRate
            ))
        }

        pockets.sort { a, b in
            if a.currency == validPreferred { return true }
            if b.currency == validPreferred { return false }
            if a.currency == "KRW" { return false }
            if b.currency == "KRW" { return true }
            if a.remainingCostKRW != b.remainingCostKRW { return a.remainingCostKRW > b.remainingCostKRW }
            return a.currency < b.currency
        }

        let hasBudget = sheet.budget > 0
        // 항등식: 손에 남은 돈(sheet.cashLeft) = 남은 외화 원가(unspentForeignKRW) + 카드/원화 남은 예산(cardRemainingKRW).
        let cardRemainingKRW: Double? = hasBudget ? (sheet.cashLeft - unspentForeignKRW).rounded() : nil

        return LedgerTripWallet(
            hasBudget: hasBudget,
            cardSpentKRW: cardSpentKRW.rounded(),
            cashSpentKRW: cashSpentKRW.rounded(),
            unspentForeignKRW: unspentForeignKRW.rounded(),
            cardRemainingKRW: cardRemainingKRW,
            pockets: pockets
        )
    }
}
