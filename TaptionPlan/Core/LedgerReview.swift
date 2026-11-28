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
        case tollPlaza, busStop, subwayStation

        var systemImage: String {
            switch self {
            case .tollPlaza: "road.lanes"
            case .busStop: "bus.fill"
            case .subwayStation: "tram.fill"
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
