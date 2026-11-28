import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
import TaptionDayEngine
import TaptionRules
import TaptionAssistantProtocol
import TaptionWatchSync

/// 내 계좌 이름(LIN1111A01, 대표 결정). 기기에만 두고, 이 이름이 든 이체·출금 문자는 지출로 넣지 않는다.
public enum LedgerOwnAccounts: Sendable {
    public static let key = "ledgerOwnAccountNames"
    public static let transferWords = ["이체", "송금", "출금", "충전", "적금"]

    public static func names(_ defaults: UserDefaults = .standard) -> [String] {
        let own = defaults.stringArray(forKey: key) ?? []
        // 서버 규칙으로 온 이름을 더한다(AIX1114A01 P3). 시험용 저장소에는 섞지 않는다.
        guard defaults === UserDefaults.standard else { return own }
        return own + RuleEngine.ownAccountNames(rules: AssistantRuleSnapshot.rules).filter { !own.contains($0) }
    }

    public static func set(_ names: [String], defaults: UserDefaults = .standard) {
        var seen = Set<String>()
        let clean = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 && seen.insert($0).inserted }
        defaults.set(Array(clean.prefix(20)), forKey: key)
    }

    /// 내 계좌로 옮기는 돈인가: 등록한 이름과 이체 낱말이 함께 있을 때.
    public static func isOwnTransfer(_ text: String, names: [String]) -> Bool {
        names.contains { $0.count >= 2 && text.contains($0) } && transferWords.contains(where: text.contains)
    }
}

extension LedgerMessageParser {
    public enum DuplicateVerdict: Equatable, Sendable { case none, same, suspect }

    public static let duplicateWindow: TimeInterval = 600
    public static let cancelWindow: TimeInterval = 30 * 86_400
    public static let salaryWords = ["급여", "월급", "상여"]

    /// 같은 금액·통화·종류가 10분 안에 있는가.
    public static func isSamePayment(_ lhs: LedgerEntry, _ rhs: LedgerEntry) -> Bool {
        lhs.amount == rhs.amount && lhs.currency == rhs.currency && lhs.kind == rhs.kind
            && abs(lhs.occurredAt.timeIntervalSince(rhs.occurredAt)) <= duplicateWindow
    }

    /// 가게 이름을 읽지 못해 카드 이름이나 「결제」가 제목이 된 기록.
    public static func lacksMerchant(_ entry: LedgerEntry) -> Bool { entry.title == entry.note || entry.title == "결제" }

    /// 문자와 앱 알림이 같은 결제를 넘긴 것(same)과, 10분 안 같은 금액의 다른 가게 결제(suspect)를 가른다(LRV1111A01).
    /// 어느 한쪽이 가게 이름을 못 읽었거나 이름이 서로를 품으면 같은 결제로 본다.
    public static func duplicateVerdict(_ entry: LedgerEntry, in entries: [LedgerEntry]) -> DuplicateVerdict {
        let near = entries.filter { $0.source == .message && isSamePayment($0, entry) }
        guard !near.isEmpty else { return .none }
        let name = normalizedName(entry.title)
        let same = lacksMerchant(entry) || near.contains { other in
            let otherName = normalizedName(other.title)
            return lacksMerchant(other) || otherName == name || otherName.contains(name) || name.contains(otherName)
        }
        return same ? .same : .suspect
    }

    public static func normalizedName(_ title: String) -> String {
        title.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
    }

    /// 취소 문자가 가리키는 원래 결제(LCN1111A01): 30일 안, 같은 금액·통화, 아직 취소되지 않은 지출. 가게가 같은 것을 먼저, 그다음 가장 최근 것.
    public static func canceledOriginal(for cancel: LedgerEntry, in entries: [LedgerEntry]) -> LedgerEntry? {
        let candidates = entries.filter {
            $0.kind == .expense && $0.canceledAt == nil && $0.transfer == nil && $0.amount == cancel.amount && $0.currency == cancel.currency
                && $0.occurredAt <= cancel.occurredAt.addingTimeInterval(3_600) && cancel.occurredAt.timeIntervalSince($0.occurredAt) <= cancelWindow
        }.sorted { $0.occurredAt > $1.occurredAt }
        let name = normalizedName(cancel.title)
        return candidates.first { !lacksMerchant(cancel) && normalizedName($0.title) == name } ?? candidates.first
    }

    /// 같은 취소가 문자와 앱 알림으로 두 번 온 경우(RVW1124A02): 같은 금액·통화의 지출이 이 취소 시각 ±10분에 이미 「취소됨」이면 다시 처리하지 않는다.
    /// 다시 처리하면 다른 결제를 취소로 표시하거나 「환불 수입」이 한 건 생긴다.
    public static func cancelAlreadyApplied(_ cancel: LedgerEntry, in entries: [LedgerEntry]) -> Bool {
        entries.contains {
            guard $0.kind == .expense, $0.amount == cancel.amount, $0.currency == cancel.currency, let canceledAt = $0.canceledAt else { return false }
            return abs(canceledAt.timeIntervalSince(cancel.occurredAt)) <= 600
        }
    }

    /// 급여 입금 문자(LIN1111A01): 「입금」과 급여 낱말, 금액이 있고 광고·안내가 아닐 때만 수입으로 넣는다.
    public static func salaryDeposit(_ text: String, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> LedgerEntry? {
        let flat = text.replacingOccurrences(of: "\r", with: "\n")
        guard flat.count <= 1_000, flat.contains("입금"), let word = salaryWords.first(where: flat.contains),
              !isNotice(flat), !flat.contains("취소"), let money = amount(flat) else { return nil }
        return LedgerEntry(
            occurredAt: when(flat, now: now, calendar: calendar)?.date ?? now, amount: money.value, currency: money.currency,
            kind: .income, category: .salary, title: word, note: card(flat).map { $0 + "은행" }, source: .message
        )
    }

    /// 가게 없이 이체·송금·충전 낱말만 있는 결제 문자.
    public static func looksLikeTransfer(_ text: String) -> Bool {
        ["이체", "송금", "충전", "적금"].contains(where: text.contains)
    }

    /// 통장에서 카드사로 빠져나간 카드 대금. 카드 결제 문자와 두 번 잡히므로 스스로 넣지 않는다(CBR1112A01).
    public static func looksLikeCardBill(_ text: String, merchant: String?) -> Bool {
        guard text.contains("출금"), let merchant, merchant.hasSuffix("카드") else { return false }
        return cards.contains(where: merchant.contains)
    }
}
