import Foundation

/// 환불 연결(TRP1111A01 U5, Taption Trip `isValidRefund`에서 옮김). 함께 쓴 지출의 환불이 내 수입으로만 잡히던 것을
/// 원 지출에 붙여 순액(원 지출 − 환불)을 원 지출의 결제자·몫으로 나누게 한다.
public enum LedgerRefunds {
    /// 맞는 환불만 모은 결과. `refundedKRW`는 원 지출 id → 환불 원화 합(원 지출의 환율로 셈),
    /// `refundedAmount`는 원 지출 id → 원 통화 환불 합, `refundIDs`는 맞는 환불 기록 id.
    public struct Applied: Equatable, Sendable {
        public var refundedKRW: [UUID: Double] = [:]
        public var refundedAmount: [UUID: Double] = [:]
        public var refundIDs: Set<UUID> = []
        /// 환불 기록 id → 원 지출 id(맞는 환불만).
        public var originalByRefundID: [UUID: UUID] = [:]
        /// 환불 기록 id → 원 지출 환율로 셈한 환불 원화.
        public var krwByRefundID: [UUID: Double] = [:]

        public init(
            refundedKRW: [UUID: Double] = [:],
            refundedAmount: [UUID: Double] = [:],
            refundIDs: Set<UUID> = [],
            originalByRefundID: [UUID: UUID] = [:],
            krwByRefundID: [UUID: Double] = [:]
        ) {
            self.refundedKRW = refundedKRW
            self.refundedAmount = refundedAmount
            self.refundIDs = refundIDs
            self.originalByRefundID = originalByRefundID
            self.krwByRefundID = krwByRefundID
        }
    }

    /// 맞는 환불: 수입이고, 원 지출이 같은 장부(같은 여행)에 있는 지출이며, 금액이 0보다 크고, 통화가 같고, 원 지출 이후이고,
    /// 먼저 온 환불부터 더해 원 지출 금액을 넘지 않는 것. 취소된 기록과 짝 기록은 보지 않는다.
    public static func applied(_ entries: [LedgerEntry]) -> Applied {
        let originals = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = Applied()
        var usedAmount: [UUID: Double] = [:]
        let refunds = entries
            .filter { $0.refundOf != nil && $0.kind == .income && $0.transfer == nil && $0.canceledAt == nil }
            .sorted { ($0.occurredAt, $0.createdAt, $0.id.uuidString) < ($1.occurredAt, $1.createdAt, $1.id.uuidString) }
        for refund in refunds {
            guard let originalID = refund.refundOf, let original = originals[originalID],
                  original.kind == .expense, original.transfer == nil, original.canceledAt == nil,
                  original.tripID == refund.tripID,
                  refund.amount.isFinite, refund.amount > 0, original.amount.isFinite, original.amount > 0,
                  refund.currency.uppercased() == original.currency.uppercased(),
                  refund.occurredAt >= original.occurredAt
            else { continue }
            let used = usedAmount[originalID, default: 0] + refund.amount
            // 소수 끝자리 오차는 넘침으로 보지 않는다.
            guard used <= original.amount + 0.000_001 else { continue }
            usedAmount[originalID] = used
            let rate = (original.amountKRW ?? 0) / original.amount
            let refundKRW = refund.amount * rate
            result.refundedKRW[originalID, default: 0] += refundKRW
            result.refundedAmount[originalID, default: 0] += refund.amount
            result.refundIDs.insert(refund.id)
            result.originalByRefundID[refund.id] = originalID
            result.krwByRefundID[refund.id] = refundKRW
        }
        return result
    }

    /// 이 수입을 붙일 수 있는 원 지출: 같은 장부(같은 여행)의 같은 통화 지출 가운데 이 수입보다 앞선 것, 가까운 것부터.
    public static func candidates(for refund: LedgerEntry, in entries: [LedgerEntry]) -> [LedgerEntry] {
        entries
            .filter {
                $0.id != refund.id && $0.kind == .expense && $0.transfer == nil && $0.canceledAt == nil
                    && $0.tripID == refund.tripID && $0.currency.uppercased() == refund.currency.uppercased()
                    && $0.occurredAt <= refund.occurredAt
            }
            .sorted { $0.occurredAt > $1.occurredAt }
    }
}
