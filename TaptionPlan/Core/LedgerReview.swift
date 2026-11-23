import Foundation
import Observation
import TaptionPlanCore

/// 가계부 「확인 필요」(LRV1111A01, 대표 결정). 가게 이름이 없거나 중복·이체가 의심되는 결제는 조용히 넣지 않고
/// 여기 모아 사용자가 넣거나 버린다. 문자 원문은 두지 않고 읽어 낸 기록만 기기에 둔다.
@MainActor
@Observable
final class LedgerReviewStore {
    enum Reason: String, Codable, Sendable { case noMerchant, duplicate, transfer, toll, cardBill, fare }

    struct Item: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var entry: LedgerEntry
        var reason: Reason
        var receivedAt = Date()
        /// 확인할 자리(톨게이트·정류장·역·항구·공항). 있으면 지도에서 그 위에 띄운다(TOL1123A07). 예전 기록에는 없다.
        var point: GeoPoint?
        var placeKind: PlaceKind?
    }

    /// 지도 핀 모양을 정하는 자리 종류.
    enum PlaceKind: String, Codable, Sendable {
        case tollPlaza, busStop, subwayStation, trainStation, port, airport

        var systemImage: String {
            switch self {
            case .tollPlaza: "road.lanes"
            case .busStop: "bus.fill"
            case .subwayStation: "tram.fill"
            case .trainStation: "train.side.front.car"
            case .port: "ferry.fill"
            case .airport: "airplane"
            }
        }
    }

    static let shared = LedgerReviewStore()
    static let key = "ledgerReviewItems"
    static let limit = 50

    private(set) var items: [Item]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    func add(_ entry: LedgerEntry, reason: Reason, now: Date = .now, point: GeoPoint? = nil, placeKind: PlaceKind? = nil) {
        // 같은 결제가 문자·앱 알림으로 두 번 와도 한 줄만 둔다.
        guard !items.contains(where: { LedgerMessageParser.isSamePayment($0.entry, entry) }) else { return }
        items.append(Item(entry: entry, reason: reason, receivedAt: now, point: point, placeKind: point == nil ? nil : placeKind ?? (reason == .toll ? .tollPlaza : nil)))
        if items.count > Self.limit { items.removeFirst(items.count - Self.limit) }
        persist()
    }

    /// 같은 기록의 제목 등을 고친다(TGT1120A03).
    func update(_ entry: LedgerEntry) {
        guard let index = items.firstIndex(where: { $0.entry.id == entry.id }) else { return }
        items[index].entry = entry
        persist()
    }

    /// 버린다.
    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    /// 가계부에 넣고 목록에서 뺀다.
    func accept(_ id: UUID, into book: LedgerBook = .shared) async {
        guard let item = items.first(where: { $0.id == id }) else { return }
        await book.save(item.entry)
        remove(id)
    }

    /// 되돌리기(ACX1112A01): AI가 넣거나 버린 것을 받은 순서 자리에 다시 둔다.
    func restore(_ item: Item) {
        guard !items.contains(where: { $0.id == item.id }) else { return }
        items.append(item)
        items.sort { $0.receivedAt < $1.receivedAt }
        if items.count > Self.limit { items.removeFirst(items.count - Self.limit) }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: Self.key) }
    }
}

/// 내 계좌 이름(LIN1111A01, 대표 결정). 기기에만 두고, 이 이름이 든 이체·출금 문자는 지출로 넣지 않는다.
enum LedgerOwnAccounts {
    static let key = "ledgerOwnAccountNames"
    static let transferWords = ["이체", "송금", "출금", "충전", "적금"]

    static func names(_ defaults: UserDefaults = .standard) -> [String] {
        let own = defaults.stringArray(forKey: key) ?? []
        // 서버 규칙으로 온 이름을 더한다(AIX1114A01 P3). 시험용 저장소에는 섞지 않는다.
        guard defaults === UserDefaults.standard else { return own }
        return own + RuleEngine.ownAccountNames(rules: AssistantRuleSnapshot.rules).filter { !own.contains($0) }
    }

    static func set(_ names: [String], defaults: UserDefaults = .standard) {
        var seen = Set<String>()
        let clean = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 && seen.insert($0).inserted }
        defaults.set(Array(clean.prefix(20)), forKey: key)
    }

    /// 내 계좌로 옮기는 돈인가: 등록한 이름과 이체 낱말이 함께 있을 때.
    static func isOwnTransfer(_ text: String, names: [String]) -> Bool {
        names.contains { $0.count >= 2 && text.contains($0) } && transferWords.contains(where: text.contains)
    }
}

extension LedgerMessageParser {
    enum DuplicateVerdict: Equatable { case none, same, suspect }

    static let duplicateWindow: TimeInterval = 600
    static let cancelWindow: TimeInterval = 30 * 86_400
    static let salaryWords = ["급여", "월급", "상여"]

    /// 같은 금액·통화·종류가 10분 안에 있는가.
    static func isSamePayment(_ lhs: LedgerEntry, _ rhs: LedgerEntry) -> Bool {
        lhs.amount == rhs.amount && lhs.currency == rhs.currency && lhs.kind == rhs.kind
            && abs(lhs.occurredAt.timeIntervalSince(rhs.occurredAt)) <= duplicateWindow
    }

    /// 가게 이름을 읽지 못해 카드 이름이나 「결제」가 제목이 된 기록.
    static func lacksMerchant(_ entry: LedgerEntry) -> Bool { entry.title == entry.note || entry.title == "결제" }

    /// 문자와 앱 알림이 같은 결제를 넘긴 것(same)과, 10분 안 같은 금액의 다른 가게 결제(suspect)를 가른다(LRV1111A01).
    /// 어느 한쪽이 가게 이름을 못 읽었거나 이름이 서로를 품으면 같은 결제로 본다.
    static func duplicateVerdict(_ entry: LedgerEntry, in entries: [LedgerEntry]) -> DuplicateVerdict {
        let near = entries.filter { $0.source == .message && isSamePayment($0, entry) }
        guard !near.isEmpty else { return .none }
        let name = normalizedName(entry.title)
        let same = lacksMerchant(entry) || near.contains { other in
            let otherName = normalizedName(other.title)
            return lacksMerchant(other) || otherName == name || otherName.contains(name) || name.contains(otherName)
        }
        return same ? .same : .suspect
    }

    static func normalizedName(_ title: String) -> String {
        title.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
    }

    /// 취소 문자가 가리키는 원래 결제(LCN1111A01): 30일 안, 같은 금액·통화, 아직 취소되지 않은 지출. 가게가 같은 것을 먼저, 그다음 가장 최근 것.
    static func canceledOriginal(for cancel: LedgerEntry, in entries: [LedgerEntry]) -> LedgerEntry? {
        let candidates = entries.filter {
            $0.kind == .expense && $0.canceledAt == nil && $0.transfer == nil && $0.amount == cancel.amount && $0.currency == cancel.currency
                && $0.occurredAt <= cancel.occurredAt.addingTimeInterval(3_600) && cancel.occurredAt.timeIntervalSince($0.occurredAt) <= cancelWindow
        }.sorted { $0.occurredAt > $1.occurredAt }
        let name = normalizedName(cancel.title)
        return candidates.first { !lacksMerchant(cancel) && normalizedName($0.title) == name } ?? candidates.first
    }

    /// 같은 취소가 문자와 앱 알림으로 두 번 온 경우(RVW1124A02): 같은 금액·통화의 지출이 이 취소 시각 ±10분에 이미 「취소됨」이면 다시 처리하지 않는다.
    /// 다시 처리하면 다른 결제를 취소로 표시하거나 「환불 수입」이 한 건 생긴다.
    static func cancelAlreadyApplied(_ cancel: LedgerEntry, in entries: [LedgerEntry]) -> Bool {
        entries.contains {
            guard $0.kind == .expense, $0.amount == cancel.amount, $0.currency == cancel.currency, let canceledAt = $0.canceledAt else { return false }
            return abs(canceledAt.timeIntervalSince(cancel.occurredAt)) <= 600
        }
    }

    /// 급여 입금 문자(LIN1111A01): 「입금」과 급여 낱말, 금액이 있고 광고·안내가 아닐 때만 수입으로 넣는다.
    static func salaryDeposit(_ text: String, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> LedgerEntry? {
        let flat = text.replacingOccurrences(of: "\r", with: "\n")
        guard flat.count <= 1_000, flat.contains("입금"), let word = salaryWords.first(where: flat.contains),
              !isNotice(flat), !flat.contains("취소"), let money = amount(flat) else { return nil }
        return LedgerEntry(
            occurredAt: when(flat, now: now, calendar: calendar)?.date ?? now, amount: money.value, currency: money.currency,
            kind: .income, category: .salary, title: word, note: card(flat).map { $0 + "은행" }, source: .message
        )
    }

    /// 가게 없이 이체·송금·충전 낱말만 있는 결제 문자.
    static func looksLikeTransfer(_ text: String) -> Bool {
        ["이체", "송금", "충전", "적금"].contains(where: text.contains)
    }

    /// 통장에서 카드사로 빠져나간 카드 대금. 카드 결제 문자와 두 번 잡히므로 스스로 넣지 않는다(CBR1112A01).
    static func looksLikeCardBill(_ text: String, merchant: String?) -> Bool {
        guard text.contains("출금"), let merchant, merchant.hasSuffix("카드") else { return false }
        return cards.contains(where: merchant.contains)
    }
}

/// 이미 들어간 이체·입금의 제목을 상대 이름으로(TPY1115A01, 대표 지시). 받은 문자함(7일)에 남은 글로만 고친다.
enum LedgerTransferRename {
    /// 은행·규칙 이름이 제목인 결제 문자 기록 가운데, 같은 금액의 받은 글(10분 안)에서 상대 이름을 읽은 것.
    static func renames(entries: [LedgerEntry], inbox: [PaymentInbox.Item]) -> [LedgerEntry] {
        var result: [LedgerEntry] = []
        for item in inbox where item.outcome == .added {
            guard let party = LedgerMessageParser.transferParty(item.text), let money = LedgerMessageParser.amount(item.text),
                  let entry = entries.first(where: { entry in
                      entry.source == .message && isBankTitle(entry) && entry.title != party
                          && entry.amount == money.value && entry.currency == money.currency
                          && abs(entry.createdAt.timeIntervalSince(item.receivedAt)) <= 600 && !result.contains { $0.id == entry.id }
                  }) else { continue }
            var fixed = entry
            fixed.title = party
            if fixed.note == nil { fixed.note = entry.title }
            result.append(fixed)
        }
        return result
    }

    /// 가게 이름 대신 은행·카드·규칙 이름이 제목에 들어간 기록.
    static func isBankTitle(_ entry: LedgerEntry) -> Bool {
        entry.title == entry.note || LedgerMessageParser.cards.contains(entry.title)
            || ["은행", "뱅크", "페이", "금고"].contains(where: entry.title.hasSuffix)
    }

    @MainActor
    static func run(defaults: UserDefaults = .standard, now: Date = .now) async {
        let inbox = PaymentInbox.items(defaults, now: now)
        guard inbox.contains(where: { $0.outcome == .added }) else { return }
        await LedgerBook.shared.load()
        guard LedgerBook.shared.isLoaded else { return }
        for fixed in renames(entries: LedgerBook.shared.entries, inbox: inbox) {
            await LedgerBook.shared.save(fixed)
            TaptionPlanDiagnosticsLogger.shared.record("ledger_transfer_renamed", fields: [:])
        }
    }
}
