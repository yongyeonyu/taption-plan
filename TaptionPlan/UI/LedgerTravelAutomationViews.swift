import ContactsUI
import SwiftUI

/// 여행 마지막 날부터 보이는 남은 외화(TAU1202A01): 다시 환전했는지, 가지고 있을지 고른다.
struct LedgerLeftoverSection: View {
    /// 「가지고 있기」를 고른 여행·통화(이 기기에만). 남은 금액이 달라지면 다시 묻는다.
    static let keptKey = "ledgerKeptLeftovers"
    let trip: LedgerTrip
    let language: MapHomeLanguage
    @Binding var selling: LedgerExchangeLots.Leftover?
    @AppStorage(LedgerLeftoverSection.keptKey) private var kept = ""
    private var book: LedgerBook { .shared }

    var body: some View {
        let shown = LedgerLeftoverPolicy.currencies(
            for: trip, trips: book.trips, entries: book.entries, lots: book.exchanges, now: .now, calendar: .autoupdatingCurrent
        )
        let left = LedgerExchangeLots.leftovers(book.exchangeSpends(book.entries), lots: book.exchanges).filter { shown.contains($0.currency) }
        let sales = book.exchangeSales.filter { $0.tripID == trip.id }.sorted { $0.occurredAt < $1.occurredAt }
        if !left.isEmpty || !sales.isEmpty {
            Section {
                ForEach(left) { row($0) }
                ForEach(sales) { sale in
                    let sold = LedgerMoney.text(sale.amount, currency: sale.currency, language: language)
                    let received = LedgerMoney.text(sale.receivedKRW, language: language)
                    HStack {
                        Text(language.text("\(sold) → \(received)", "\(sold) → \(received)")).monospacedDigit()
                        Spacer()
                        Button(language.text("되돌리기", "Undo")) { Task { await book.undoSale(sale.id) } }
                            .buttonStyle(.borderless).tint(Color.tpAccent)
                            .frame(minHeight: 44)
                    }
                }
            } header: {
                Text(language.text("남은 외화", "Leftover foreign cash")).tpSectionHeader()
            } footer: {
                Text(language.text("가지고 있으면 다음에 쓸 때 환전한 환율로 셈해요. 다시 환전하면 차액만 여행 지출이나 수입으로 남아요.", "Cash you keep stays at its exchange rate for next time. If you sell it back, only the difference is added to the trip."))
            }
        }
    }

    @ViewBuilder private func row(_ item: LedgerExchangeLots.Leftover) -> some View {
        let mark = "\(trip.id)|\(item.currency)|\(Int((item.amount * 100).rounded()))"
        let isKept = kept.split(separator: "\n").contains(Substring(mark))
        VStack(alignment: .leading, spacing: TaptionSpacing.x2) {
            LabeledContent {
                Text(LedgerMoney.text(item.amount, currency: item.currency, language: language))
                    .fontWeight(TaptionWeight.heading).monospacedDigit().foregroundStyle(Color.tpInk)
            } label: {
                Text(isKept ? language.text("가지고 있는 외화", "Keeping") : language.text("안 쓴 외화", "Unspent"))
            }
            let cost = LedgerMoney.text(item.costKRW, language: language)
            Text(language.text("환전할 때 낸 돈 \(cost)", "Paid \(cost) when exchanged"))
                .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
            HStack(spacing: TaptionSpacing.x3) {
                Button(language.text("다시 환전했어요", "Sold it back")) { selling = item }
                    .frame(minHeight: 44)
                if !isKept {
                    Button(language.text("가지고 있기", "Keep it")) {
                        let prefix = "\(trip.id)|\(item.currency)|"
                        kept = (kept.split(separator: "\n").map(String.init).filter { !$0.hasPrefix(prefix) } + [mark]).joined(separator: "\n")
                    }
                    .frame(minHeight: 44)
                }
            }
            .buttonStyle(.borderless).tint(Color.tpAccent)
        }
    }
}

struct LedgerLeftoverSaleForm: View {
    let trip: LedgerTrip
    let leftover: LedgerExchangeLots.Leftover
    let language: MapHomeLanguage
    @State private var amountText: String
    @State private var receivedText = ""
    @State private var date = Date.now
    @State private var isSaving = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    init(trip: LedgerTrip, leftover: LedgerExchangeLots.Leftover, language: MapHomeLanguage) {
        self.trip = trip
        self.leftover = leftover
        self.language = language
        _amountText = State(initialValue: LedgerEntryForm.plain(leftover.amount))
    }

    private var amount: Double? {
        LedgerNumber.parse(amountText).flatMap { $0 > 0 && $0 <= leftover.amount + 0.005 ? min($0, leftover.amount) : nil }
    }
    private var received: Double? { LedgerNumber.parse(receivedText).flatMap { $0 > 0 && $0.isFinite ? $0.rounded() : nil } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField(language.text("되판 금액", "Amount sold"), text: $amountText).keyboardType(.decimalPad).monospacedDigit()
                        Text(leftover.currency).foregroundStyle(Color.tpSecondary)
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    HStack {
                        TextField(language.text("받은 원화", "KRW received"), text: $receivedText).keyboardType(.numberPad).monospacedDigit()
                        Text("KRW").foregroundStyle(Color.tpSecondary)
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                    DatePicker(language.text("때", "When"), selection: $date, in: ...Date.now)
                } footer: {
                    if amount == nil {
                        let most = LedgerMoney.text(leftover.amount, currency: leftover.currency, language: language)
                        Text(language.text("남은 \(most)까지 적을 수 있어요.", "Up to \(most) is left."))
                    } else if failed {
                        Text(language.text("저장하지 못했어요. 남은 금액과 날짜를 확인해 주세요.", "Couldn't save. Check the amount left and the date."))
                            .foregroundStyle(Color.tpDanger)
                    }
                }
                .tpListRows()
            }
            .tpListStyle()
            .font(.taptionStyle(.subheadline))
            .navigationTitle(language.text("다시 환전", "Sell back"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("저장", "Save")) { save() }.disabled(amount == nil || received == nil || isSaving)
                }
            }
        }
    }

    private func save() {
        guard let amount, let received else { return }
        isSaving = true
        let sale = LedgerExchangeSale(occurredAt: date, currency: leftover.currency, amount: amount, receivedKRW: received, tripID: trip.id)
        Task {
            if await LedgerBook.shared.sellLeftover(sale) { return dismiss() }
            failed = true
            isSaving = false
        }
    }
}

struct LedgerTransitCardForm: View {
    let tripID: String
    let language: MapHomeLanguage
    private let original: LedgerTransitCard?
    @State private var card: LedgerTransitCard
    @State private var movementKind = LedgerTransitCard.Movement.Kind.load
    @State private var amount = ""
    @State private var movementDate = Date.now
    @State private var saving = false
    @State private var failed = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss
    private let book: LedgerBook

    init(tripID: String, card: LedgerTransitCard, language: MapHomeLanguage, book: LedgerBook) {
        self.tripID = tripID
        self.language = language
        self.book = book
        original = card.name.isEmpty ? nil : card
        _card = State(initialValue: card)
    }

    private var entries: [LedgerEntry] { book.tripEntries(tripID) }

    var body: some View {
        NavigationStack {
            Form {
                let current = entries
                let otherIDs = Set((book.trip(tripID)?.transitCards ?? []).filter { $0.id != card.id }.flatMap(\.fareIDs))
                let candidates = current.filter { card.accepts($0, tripID: tripID) || card.fareIDs.contains($0.id) }
                let refunds = LedgerRefunds.applied(current).refundedAmount
                Section {
                    TextField(language.text("카드 이름", "Card name"), text: $card.name)
                        .accessibilityIdentifier("transitCardName")
                    if original == nil {
                        Picker(language.text("통화", "Currency"), selection: $card.currency) {
                            ForEach(Array(Set(LedgerEntryForm.currencies + [card.currency])).sorted(), id: \.self) { Text($0).tag($0) }
                        }
                        .disabled(!card.movements.isEmpty || !card.fareIDs.isEmpty)
                    } else { LabeledContent(language.text("통화", "Currency"), value: card.currency) }
                    let balance = card.balance(tripID: tripID, entries: current, refunded: refunds)
                    LabeledContent(language.text("기록된 잔액", "Recorded balance")) {
                        Text(LedgerMoney.text(balance, currency: card.currency, language: language))
                            .foregroundStyle(balance < 0 ? Color.tpDanger : Color.tpInk)
                            .accessibilityIdentifier("transitCardBalance")
                    }
                    if balance < 0 {
                        Text(language.text("충전 내역을 확인하세요.", "Check your top-up history.")).foregroundStyle(Color.tpDanger)
                    }
                }
                Section(language.text("충전·반환 내역", "Top-ups and returns")) {
                    ForEach(card.movements) { movement in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(movementLabel(movement.kind))
                                Text(movement.date.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                            }
                            Spacer()
                            Text((movement.kind == .load ? "+" : "−") + LedgerMoney.text(movement.amount, currency: card.currency, language: language))
                        }
                    }
                    .onDelete { card.movements.remove(atOffsets: $0) }
                    Picker(language.text("종류", "Type"), selection: $movementKind) {
                        ForEach(LedgerTransitCard.Movement.Kind.allCases, id: \.self) { Text(movementLabel($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("transitCardMovementKind")
                    DatePicker(language.text("시각", "Date"), selection: $movementDate)
                    TextField(language.text("금액", "Amount"), text: $amount).keyboardType(.decimalPad)
                        .accessibilityIdentifier("transitCardMovementAmount")
                    Button(language.text("내역 추가", "Add movement")) {
                        guard let value = LedgerNumber.parse(amount), value.isFinite, value > 0 else { return }
                        card.movements.append(.init(kind: movementKind, amount: value, date: movementDate))
                        amount = ""
                    }
                    .disabled(!(LedgerNumber.parse(amount).map { $0.isFinite && $0 > 0 } ?? false))
                    .accessibilityIdentifier("transitCardAddMovement")
                }
                Section(language.text("실제 교통비 연결", "Link recorded fares")) {
                    if candidates.isEmpty { Text(language.text("연결할 교통비 기록이 없어요.", "No fare entries to link.")).foregroundStyle(Color.tpSecondary) }
                    let missing = Set(card.fareIDs).subtracting(current.map(\.id))
                    if !missing.isEmpty {
                        Button(language.text("사라진 기록 연결 해제 (\(missing.count))", "Unlink missing entries (\(missing.count))")) {
                            card.fareIDs.removeAll { missing.contains($0) }
                        }
                    }
                    ForEach(candidates) { entry in
                        let selected = card.fareIDs.contains(entry.id)
                        Button {
                            if selected { card.fareIDs.removeAll { $0 == entry.id } }
                            else if card.accepts(entry, tripID: tripID), !otherIDs.contains(entry.id) {
                                card.fareIDs.append(entry.id)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(entry.title)
                                    Text(LedgerMoney.text(entry.amount, currency: entry.currency, language: language)).font(.caption)
                                    if !card.accepts(entry, tripID: tripID) { Text(language.text("변경된 기록", "Entry changed")).font(.caption) }
                                }
                                Spacer()
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? Color.tpAccent : Color.tpSecondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(selected ? language.text("연결됨", "Linked") : language.text("연결 안 됨", "Not linked"))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .disabled(otherIDs.contains(entry.id) || (!card.accepts(entry, tripID: tripID) && !selected))
                    }
                }
                if original != nil {
                    Button(language.text("교통카드 지우기", "Remove card"), role: .destructive) { confirmDelete = true }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(saving)
            .navigationTitle(language.text("교통카드", "Transit card"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button(language.text("저장", "Save")) { save() }.disabled(saving || card.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
            .interactiveDismissDisabled(saving)
            .alert(language.text("여행 장부가 바뀌었거나 입력을 확인해야 해요.", "The ledger changed or the input needs checking."), isPresented: $failed) {
                Button(language.text("확인", "OK")) {}
            }
            .confirmationDialog(language.text("카드 기록만 지울까요?", "Remove only this card log?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(language.text("지우기", "Remove"), role: .destructive) { remove() }
            }
        }
    }

    private func movementLabel(_ kind: LedgerTransitCard.Movement.Kind) -> String {
        kind == .load ? language.text("충전", "Top-up") : language.text("잔액 반환", "Balance returned")
    }

    private func save() {
        guard !saving else { return }
        saving = true
        var draft = card
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            let result = await book.updateTrip(tripID) { trip in
                trip.setTransitCard(draft, replacing: original, entries: book.tripEntries(tripID))
            }
            saving = false
            if result == true { dismiss() } else { failed = true }
        }
    }

    private func remove() {
        guard !saving, let original else { return }
        saving = true
        Task {
            let result = await book.updateTrip(tripID) { trip in
                guard trip.transitCards?.contains(original) == true else { return false }
                trip.transitCards?.removeAll { $0.id == original.id }
                return true
            }
            saving = false
            if result == true { dismiss() } else { failed = true }
        }
    }
}

enum LedgerTaxRefund {
    static func remaining(_ purchase: LedgerEntry, refunded: [UUID: Double]) -> Double {
        guard purchase.tripID != nil, purchase.kind == .expense, purchase.transfer == nil,
              purchase.canceledAt == nil, purchase.amount.isFinite else { return 0 }
        let left = purchase.amount - refunded[purchase.id, default: 0]
        return left > 0.000_001 ? left : 0
    }

    static func draft(purchase: LedgerEntry, amount: Double, date: Date, title: String, entries: [LedgerEntry]) -> LedgerEntry? {
        guard amount.isFinite, amount > 0, date >= purchase.occurredAt, entries.contains(purchase) else { return nil }
        let left = remaining(purchase, refunded: LedgerRefunds.applied(entries).refundedAmount)
        guard left > 0, amount <= left + 0.000_001 else { return nil }
        var result = LedgerEntry(occurredAt: date, amount: amount, currency: purchase.currency,
                                 amountKRW: purchase.amountKRW.map { $0 * (amount / purchase.amount) },
                                 kind: .income, title: title, tripID: purchase.tripID)
        result.refundOf = purchase.id
        return result
    }
}

struct LedgerTaxRefundForm: View {
    let purchase: LedgerEntry
    let language: MapHomeLanguage
    @State private var amount = ""
    @State private var date = Date.now
    @State private var saving = false
    @State private var failure: TripShareLedger.Failure?
    @Environment(\.dismiss) private var dismiss
    private var title: String { language.text("택스리펀드", "Tax refund") }
    private var entries: [LedgerEntry] { LedgerBook.shared.tripEntries(purchase.tripID ?? "") }
    private var draft: LedgerEntry? {
        LedgerTaxRefund.draft(purchase: purchase, amount: LedgerNumber.parse(amount) ?? 0,
                              date: date, title: title, entries: entries)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(purchase.title)
                    let left = LedgerTaxRefund.remaining(purchase, refunded: LedgerRefunds.applied(entries).refundedAmount)
                    LabeledContent(language.text("환불 제외 잔액", "Unrefunded balance"),
                                   value: LedgerMoney.text(left, currency: purchase.currency, language: language))
                    HStack {
                        TextField(language.text("실제로 받은 금액", "Amount received"), text: $amount).keyboardType(.decimalPad)
                        Text(purchase.currency)
                    }
                    DatePicker(language.text("환급일", "Received"), selection: $date, in: purchase.occurredAt...)
                } footer: {
                    Text(language.text("결제 통화로 받은 환급액만 입력하세요. 공동 지출이면 동행과 공유하고 원래 몫대로 정산해요.",
                                       "Enter only refunds received in the purchase currency. Shared refunds are visible to the group and follow the original split."))
                }
                if !entries.contains(purchase) {
                    Text(language.text("결제가 변경됐어요. 장부에서 다시 열어 주세요.", "Purchase changed. Reopen it from the ledger."))
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("취소", "Cancel")) { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("저장", "Save")) {
                        guard !saving, let value = draft else { return }
                        saving = true
                        Task {
                            failure = await TripShareLedger.save(value, scope: .ownHidden)
                            saving = false
                            if failure == nil { dismiss() }
                        }
                    }.disabled(saving || draft == nil)
                }
            }
            .interactiveDismissDisabled(saving)
            .alert(failure?.message(language) ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button(language.text("확인", "OK")) { failure = nil }
            }
        }
    }
}
