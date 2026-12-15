import ContactsUI
import SwiftUI

/// 여행 장부(LED1111A05). 일상에서 받은 예산 안에서 쓴 돈과, 맨 아래 내 기준 대차대조·정산.
struct LedgerTripView: View {
    let tripID: String
    let language: MapHomeLanguage
    @State private var isAdding = false
    @State private var isEditingTrip = false
    @State private var editing: LedgerEntry?
    @State private var selling: LedgerExchangeLots.Leftover?
    @State private var hasLoaded = false
    @Environment(\.dismiss) private var dismissView
    private var book: LedgerBook { .shared }

    var body: some View {
        if let trip = book.trip(tripID) {
            let entries = book.tripEntries(tripID).sorted { $0.occurredAt < $1.occurredAt }
            let sheet = LedgerTripMath.sheet(trip, entries: book.entries)
            let preferredCurrency = AppModel.live?.settings.travelTrips?.first { $0.id == trip.id }?.currencyCode
            let wallet = LedgerTripWallet.make(
                trip: trip, preferredCurrency: preferredCurrency,
                entries: book.entries, exchanges: book.exchanges, sales: book.exchangeSales
            )
            List {
            Group {
                Section {
                    LabeledContent(language.text("기간", "Dates"), value: "\(trip.start.formatted(date: .abbreviated, time: .omitted)) – \(trip.end.formatted(date: .abbreviated, time: .omitted))")
                    LabeledContent(language.text("예산", "Budget"), value: trip.budgetKRW.map { LedgerMoney.text($0, language: language) } ?? language.text("없음", "None"))
                    LabeledContent(language.text("함께 간 사람", "With"), value: trip.members.isEmpty ? language.text("나 혼자", "Just me") : trip.members.joined(separator: ", "))
                    Button(language.text("여행 장부 고치기", "Edit trip ledger")) { isEditingTrip = true }
                }
                LedgerTripWalletSection(wallet: wallet, language: language)
                TPSection(language.text("기록", "Entries")) {
                    if entries.isEmpty {
                        Text(language.text("+ 로 여행 중 쓴 돈을 넣어요. 다 같이 쓴 돈은 n분의 1로 나눠요.", "Tap + to add trip spending. Money spent by everyone is split evenly."))
                            .foregroundStyle(Color.tpSecondary)
                    }
                    ForEach(entries) { entry in
                        Button { editing = entry } label: { LedgerTripRow(entry: entry, trip: trip, language: language) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(language.text("지우기", "Delete"), role: .destructive) { Task { await TripShareLedger.remove(entry, alertingIn: language) } }
                            }
                    }
                }
                if TripShareStore.shared.isShared(tripID), let model = TripShareStore.shared.model {
                    // 함께 쓰는 여행: 내 기준 정산 대신 모두가 같은 결과를 보는 공유 정산과 일행의 공개 지출(TSH1114A26).
                    TripShareOpenExpensesSection(language: language, tripID: tripID)
                    TripShareSettlementSection(model: model, language: language, tripID: tripID)
                } else {
                    LedgerTripSheetSection(trip: trip, sheet: sheet, language: language)
                }
                LedgerLeftoverSection(trip: trip, language: language, selling: $selling)
            }
            .tpListRows()
        }
        .tpListStyle()
            .font(.taptionStyle(.subheadline))
            .refreshable { await AssistantCommandRefresh.now(language: language, manual: true) }
            .navigationTitle(trip.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { isAdding = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(language.text("여행 기록 더하기", "Add trip entry"))
                }
            }
            .task {
                await book.syncTrip(tripID)
                await TripShareLedger.open(tripID: tripID)
            }
            .sheet(isPresented: $isAdding) {
                LedgerEntryForm(language: language, entry: LedgerEntry(occurredAt: .now, amount: 0, title: "", tripID: tripID), members: trip.members)
            }
            .sheet(item: $editing) { entry in LedgerEntryForm(language: language, entry: entry, isNew: false, members: trip.members) }
            // 구역(Section)에 달면 줄마다 따로 달리므로 목록에 하나만 단다.
            .sheet(item: $selling) { LedgerLeftoverSaleForm(trip: trip, leftover: $0, language: language) }
            .sheet(isPresented: $isEditingTrip) {
                LedgerTripForm(language: language, trip: trip, onDelete: {
                    Task { await book.deleteTrip(trip.id); dismissView() }
                }) { updated in Task { await book.saveTrip(updated) } }
            }
        } else if hasLoaded {
            // 지웠거나 없는 여행 장부: 끝없이 기다리지 않고 알린다(리뷰).
            Text(language.text("이 여행 장부가 없어요. 가계부의 「여행 장부」에서 만들 수 있어요.", "This trip ledger doesn't exist. You can create one under Trip ledgers."))
                .foregroundStyle(Color.tpSecondary).padding()
        } else {
            ProgressView().task { await book.load(); hasLoaded = true }
        }
    }
}

/// 가계부 달 화면의 여행 묶음 줄이 여는 곳(LTR1204A01). 길(`path`)이 문자열 배열이라 문자열로 싣는다.
struct LedgerTripMonthRoute: Equatable {
    static let prefix = "tripMonth:"
    /// `yyyy-MM`(`LedgerBook.monthKey`).
    let month: String
    let tripID: String

    static func value(month: String, tripID: String) -> String { prefix + month + ":" + tripID }

    init?(value: String) {
        guard value.hasPrefix(Self.prefix) else { return nil }
        let parts = value.dropFirst(Self.prefix.count).split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        month = parts[0]
        tripID = parts[1]
    }

    /// 그 달의 시작~끝. 달 화면의 묶음 줄과 같은 구간이다.
    func interval(calendar: Calendar = .autoupdatingCurrent) -> DateInterval? {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)) else { return nil }
        return calendar.dateInterval(of: .month, for: start)
    }
}

/// 한 여행에서 그 달에 쓴 내역. 맨 위 금액은 달 화면 묶음 줄과 같은 내 몫이고, 맨 아래에서 여행 장부 전체로 간다.
struct LedgerTripMonthView: View {
    let route: LedgerTripMonthRoute
    let language: MapHomeLanguage
    @State private var editing: LedgerEntry?
    private var book: LedgerBook { .shared }

    var body: some View {
        let trip = book.trip(route.tripID)
        let rollup = route.interval().flatMap { interval in
            book.tripRollups(from: interval.start, to: interval.end).first { $0.tripID == route.tripID }
        }
        List {
            Group {
                if let trip, let rollup {
                    Section {
                        LabeledContent(language.text("이 달 내 몫", "My share this month"), value: LedgerMoney.text(rollup.amountKRW, language: language))
                    } footer: {
                        Text(language.text("이 여행에서 이 달에 쓴 기록만 보여요. 함께 쓴 돈은 내 몫만 더해요.", "Only this trip's entries from this month. Shared costs count only your share."))
                    }
                    TPSection(language.text("기록", "Entries")) {
                        ForEach(rollup.entries) { entry in
                            Button { editing = entry } label: { LedgerTripRow(entry: entry, trip: trip, language: language) }
                                .buttonStyle(.plain)
                        }
                    }
                    Section {
                        NavigationLink(value: trip.id) {
                            Label(language.text("여행 장부 전체 보기", "Open the whole trip ledger"), systemImage: "airplane.circle")
                        }
                        .accessibilityIdentifier("ledgerTripMonthOpenTrip")
                    }
                } else {
                    Text(language.text("이 달에 이 여행에서 쓴 돈이 없어요.", "No spending from this trip this month."))
                        .foregroundStyle(Color.tpSecondary)
                }
            }
            .tpListRows()
        }
        .tpListStyle()
        .font(.taptionStyle(.subheadline))
        .navigationTitle(rollup.map { language.text("\($0.labelName) 여행 경비", "\($0.labelName) trip spending") } ?? trip?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { entry in LedgerEntryForm(language: language, entry: entry, isNew: false, members: trip?.members) }
    }
}

struct LedgerTripRow: View {
    let entry: LedgerEntry
    let trip: LedgerTrip
    let language: MapHomeLanguage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.transfer != nil ? "arrow.left.arrow.right.circle" : entry.category.symbol)
                .frame(width: 24).foregroundStyle(Color.tpAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).lineLimit(1)
                Text(detail).font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
            }
            Spacer()
            Text((entry.kind == .expense ? "−" : "+") + LedgerMoney.text(entry.amount, currency: entry.currency, language: language))
                .fontWeight(TaptionWeight.emphasis).monospacedDigit()
                .foregroundStyle(entry.kind == .expense ? Color.tpInk : Color.tpPositive)
        }
    }

    private var detail: String {
        let time = entry.occurredAt.formatted(date: .abbreviated, time: .shortened)
        guard entry.transfer == nil, entry.kind == .expense else { return time }
        let payer = LedgerName.display(entry.payer ?? LedgerTrip.me, language)
        let share: String = {
            guard let names = entry.effectiveShareNames else { return language.text("다 같이", "Everyone") }
            if names == [LedgerTrip.me] { return language.text("나만", "Only me") }
            return names.map { LedgerName.display($0, language) }.joined(separator: "·")
        }()
        let method = entry.effectivePaymentMethod == .card ? " · " + language.text("카드", "Card") : ""
        return language.text("\(time) · \(payer) 냄 · \(share)", "\(time) · \(payer) paid · \(share)") + method
    }
}

/// 여행 지갑 구역(TRP1215A01, U10): 통화별 현금 잔액(선입선출 원가 + 참고 가중평균 환율)과 카드 잔액·지출을 한눈에 보인다.
struct LedgerTripWalletSection: View {
    let wallet: LedgerTripWallet
    let language: MapHomeLanguage

    var body: some View {
        if wallet.hasBudget || wallet.cardSpentKRW > 0 || !wallet.pockets.isEmpty {
            Section {
                ForEach(wallet.pockets) { pocket in
                    pocketRow(pocket)
                }
                if let cardLeft = wallet.cardRemainingKRW {
                    LabeledContent {
                        Text(LedgerMoney.text(cardLeft, language: language))
                            .fontWeight(TaptionWeight.heading).monospacedDigit()
                            .foregroundStyle(cardLeft < 0 ? Color.tpDanger : Color.tpInk)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(language.text("카드 남은 예산", "Card budget left"), systemImage: "creditcard")
                            if wallet.cardSpentKRW > 0 {
                                let spent = LedgerMoney.text(wallet.cardSpentKRW, language: language)
                                Text(language.text("카드 지출 \(spent)", "Card spent \(spent)"))
                                    .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("ledgerTripWalletCard")
                } else if wallet.cardSpentKRW > 0 {
                    LabeledContent {
                        Text(LedgerMoney.text(wallet.cardSpentKRW, language: language))
                            .fontWeight(TaptionWeight.emphasis).monospacedDigit()
                    } label: {
                        Label(language.text("카드 지출", "Card spent"), systemImage: "creditcard")
                    }
                    .accessibilityIdentifier("ledgerTripWalletCard")
                }
            } header: {
                Text(language.text("지갑", "Wallet")).tpSectionHeader()
            } footer: {
                Text(language.text(
                    "현금은 먼저 환전한 돈부터 그 환율로 셈하고, 카드는 환전 현금에서 빼지 않아요.",
                    "Cash uses your earliest exchange rate first; card spending doesn't draw from exchanged cash."
                ))
            }
        }
    }

    @ViewBuilder private func pocketRow(_ pocket: LedgerTripWallet.CurrencyPocket) -> some View {
        let code = pocket.currency
        LabeledContent {
            if let remaining = pocket.remainingCash {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(LedgerMoney.text(remaining, currency: code, language: language))
                        .fontWeight(TaptionWeight.heading).monospacedDigit()
                    if pocket.remainingCostKRW > 0 {
                        Text(LedgerMoney.text(pocket.remainingCostKRW, language: language))
                            .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary).monospacedDigit()
                    }
                }
            } else {
                Text(LedgerMoney.text(pocket.spentCash, currency: code, language: language))
                    .fontWeight(TaptionWeight.emphasis).monospacedDigit()
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Label(
                    pocket.remainingCash != nil
                        ? language.text("\(code) 현금 남음", "\(code) cash left")
                        : language.text("\(code) 현금 지출", "\(code) cash spent"),
                    systemImage: "banknote"
                )
                if let avg = pocket.averageRateKRW {
                    let rateText = LedgerEntryForm.plain((avg * 100).rounded() / 100)
                    Text(language.text("평균 1 \(code) = \(rateText)원", "Avg 1 \(code) = ₩\(rateText)"))
                        .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
                }
            }
        }
    }
}

enum LedgerName {
    static func display(_ name: String, _ language: MapHomeLanguage) -> String {
        name == LedgerTrip.me ? language.text("나", "Me") : name
    }
}

/// 맨 아래 내 기준 대차대조와 정산(대표 결정: 「A에게 줄 돈 −3만」「B에게 받을 돈 +2만」).
struct LedgerTripSheetSection: View {
    let trip: LedgerTrip
    let sheet: LedgerTripSheet
    let language: MapHomeLanguage

    var body: some View {
        Section {
            line(language.text("일상에서 받은 예산", "Budget from daily"), sheet.budget)
            if sheet.otherIncome > 0 { line(language.text("그 밖의 수입", "Other income"), sheet.otherIncome) }
            if sheet.settled > 0 { line(language.text("추가 경비 받음", "Extra budget received"), sheet.settled) }
            if sheet.settled < 0 { line(language.text("정산 반납", "Returned to daily"), sheet.settled) }
            line(language.text("내가 낸 돈", "I paid"), -sheet.myPaid)
            line(language.text("지금 남은 돈", "Cash left now"), sheet.cashLeft, bold: true)
            if sheet.receivedFromOthers > 0 { line(language.text("친구에게 미리 받은 돈", "Collected from friends"), sheet.receivedFromOthers) }
            line(language.text("다 같이 쓴 돈", "Spent together"), sheet.sharedTotal, signed: false)
            line(language.text("내 몫", "My share"), sheet.myCost, signed: false)
        } header: {
            Text(language.text("대차대조", "Balance"))
                .tpSectionHeader()
        }
        Section {
            if sheet.mine.isEmpty {
                Text(language.text("주고받을 돈이 없어요.", "Nothing to settle.")).foregroundStyle(Color.tpSecondary)
            }
            ForEach(Array(sheet.mine.enumerated()), id: \.offset) { _, transfer in
                if transfer.to == LedgerTrip.me {
                    line(language.text("\(transfer.from)에게 받을 돈", "From \(transfer.from)"), transfer.amountKRW)
                } else {
                    line(language.text("\(transfer.to)에게 줄 돈", "To \(transfer.to)"), -transfer.amountKRW)
                }
            }
            line(sheet.leftover >= 0 ? language.text("정산 뒤 일상으로 돌아갈 돈", "Back to daily after settling") : language.text("일상에서 더 보낼 돈", "More from daily"),
                 sheet.leftover, bold: true)
            ForEach(Array(sheet.transfers.filter { $0.from != LedgerTrip.me && $0.to != LedgerTrip.me }.enumerated()), id: \.offset) { _, transfer in
                Text(language.text("\(transfer.from) → \(transfer.to) \(LedgerMoney.text(transfer.amountKRW, language: language))", "\(transfer.from) → \(transfer.to) \(LedgerMoney.text(transfer.amountKRW, language: language))"))
                    .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
            }
        } header: {
            Text(language.text("정산(내 기준)", "Settle up (for me)"))
                .tpSectionHeader()
        } footer: {
            Text(language.text("여행이 끝난 다음 날 남은 돈은 일상으로 돌아가고, 모자라면 일상에서 더 보내요.", "The day after the trip, leftovers go back to daily; a shortfall is topped up from daily."))
        }
    }

    private func line(_ title: String, _ amount: Double, bold: Bool = false, signed: Bool = true) -> some View {
        LabeledContent {
            Text((signed && amount > 0 ? "+" : "") + LedgerMoney.text(amount, language: language))
                .fontWeight(bold ? TaptionWeight.heading : TaptionWeight.body).monospacedDigit()
                .foregroundStyle(signed && amount < 0 ? Color.tpDanger : (signed && amount > 0 ? Color.tpPositive : Color.tpInk))
        } label: {
            Text(title).fontWeight(bold ? TaptionWeight.heading : TaptionWeight.body)
        }
    }
}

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

/// 여행 수입이 누구에게 받은 돈인지(총무일 때 친구에게 미리 받은 돈). 나면 내 다른 수입(환불 등)이다.
struct LedgerIncomeFromSection: View {
    let language: MapHomeLanguage
    let members: [String]
    @Binding var payer: String?

    var body: some View {
        Section {
            Picker(language.text("누구에게 받은 돈", "Received from"), selection: Binding(get: { payer ?? LedgerTrip.me }, set: { payer = $0 == LedgerTrip.me ? nil : $0 })) {
                Text(language.text("내 수입(환불 등)", "My income (refund etc.)")).tag(LedgerTrip.me)
                ForEach(members, id: \.self) { Text($0).tag($0) }
            }
        } footer: {
            Text(language.text("총무라서 친구에게 미리 받은 돈이면 그 사람을 고르세요. 정산에서 그 사람이 낸 돈으로 쳐요.", "If you collected it from a friend as the organizer, pick them. It counts as what they paid when settling."))
        }
    }
}

/// 여행 수입을 어떤 지출의 환불로 붙인다(TRP1111A01 U5, 대표 결정 2026-12-14). 붙이면 원 지출의 결제자·몫으로 순액을 나눈다.
/// 같은 여행의 같은 통화 지출 가운데 이 수입보다 앞선 것만 고른다(`LedgerRefunds.candidates`).
struct LedgerRefundOfSection: View {
    let language: MapHomeLanguage
    let candidates: [LedgerEntry]
    @Binding var refundOf: UUID?

    var body: some View {
        if !candidates.isEmpty || refundOf != nil {
            Section {
                Picker(language.text("어떤 지출의 환불", "Refund of"), selection: $refundOf) {
                    Text(language.text("환불 아님", "Not a refund")).tag(UUID?.none)
                    ForEach(candidates) { item in
                        Text(item.title + " · " + LedgerMoney.text(item.amount, currency: item.currency, language: language)).tag(UUID?.some(item.id))
                    }
                }
            } footer: {
                Text(language.text("원래 지출에 붙이면 그 지출을 나눈 사람들에게 똑같이 되돌려 나눠요.", "Linked refunds go back to the people who shared the original."))
            }
        }
    }
}

/// 여행 지출의 「낸 사람」과 「누구 몫」(대표 결정: 공금 없이 「다 같이」는 n분의 1).
struct LedgerShareSection: View {
    let language: MapHomeLanguage
    let members: [String]
    @Binding var payer: String?
    @Binding var shareNames: [String]?

    private enum Mode: Hashable { case me, everyone, pick }

    private var mode: Mode {
        guard let names = shareNames else { return .everyone }
        return names == [LedgerTrip.me] ? .me : .pick
    }

    var body: some View {
        Section {
            Picker(language.text("낸 사람", "Paid by"), selection: Binding(get: { payer ?? LedgerTrip.me }, set: { payer = $0 == LedgerTrip.me ? nil : $0 })) {
                ForEach([LedgerTrip.me] + members, id: \.self) { Text(LedgerName.display($0, language)).tag($0) }
            }
            Picker(language.text("누구 몫", "For whom"), selection: Binding(get: { mode }, set: { next in
                switch next {
                case .me: shareNames = [LedgerTrip.me]
                case .everyone: shareNames = nil
                case .pick: shareNames = [LedgerTrip.me] + members
                }
            })) {
                Text(language.text("나만", "Only me")).tag(Mode.me)
                Text(language.text("다 같이", "Everyone")).tag(Mode.everyone)
                Text(language.text("골라서", "Pick")).tag(Mode.pick)
            }
            .pickerStyle(.segmented)
            if mode == .pick {
                ForEach([LedgerTrip.me] + members, id: \.self) { name in
                    Toggle(LedgerName.display(name, language), isOn: Binding(
                        get: { shareNames?.contains(name) ?? true },
                        set: { on in
                            var names = shareNames ?? ([LedgerTrip.me] + members)
                            if on { if !names.contains(name) { names.append(name) } } else { names.removeAll { $0 == name } }
                            shareNames = names.isEmpty ? [LedgerTrip.me] : names
                        }
                    ))
                }
            }
        } header: {
            Text(language.text("나누기", "Split"))
                .tpSectionHeader()
        } footer: {
            Text(language.text("「다 같이」는 n분의 1로 나눠요. 친구가 낸 돈도 넣으면 정산에 들어가요.", "\"Everyone\" splits evenly. Add what friends paid too so settling is right."))
        }
    }
}

/// 여행 장부 만들기·고치기: 이름·기간·예산·함께 간 사람.
struct LedgerTripForm: View {
    let language: MapHomeLanguage
    @State var trip: LedgerTrip
    /// 있으면 「여행 장부 지우기」를 보인다(고칠 때만).
    var onDelete: (() -> Void)? = nil
    let onSave: (LedgerTrip) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var budgetText = ""
    @State private var newMember = ""
    @State private var isPickingContact = false

    @State private var isConfirmingDelete = false

    init(language: MapHomeLanguage, trip: LedgerTrip, onDelete: (() -> Void)? = nil, onSave: @escaping (LedgerTrip) -> Void) {
        self.language = language
        _trip = State(initialValue: trip)
        self.onDelete = onDelete
        self.onSave = onSave
        _budgetText = State(initialValue: trip.budgetKRW.map { LedgerEntryForm.plain($0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
            Group {
                Section {
                    TextField(language.text("이름 (예: 대구 여행)", "Name (e.g. Daegu trip)"), text: $trip.name)
                        .font(.tp(TaptionType.title, TaptionWeight.heading))
                    DatePicker(language.text("시작", "Start"), selection: $trip.start, displayedComponents: .date)
                    DatePicker(language.text("끝", "End"), selection: $trip.end, in: trip.start..., displayedComponents: .date)
                    // 예산 칸(DSN1201A10): 다른 입력 창의 금액 칸처럼 크게·고정폭, 채운 뒤에도 무엇인지 보이게 뒤에 「원」.
                    HStack {
                        TextField(language.text("예산(원, 비우면 없음)", "Budget (KRW, blank = none)"), text: $budgetText).keyboardType(.numberPad)
                            .font(.tp(TaptionType.headline, TaptionWeight.heading).monospacedDigit())
                        if !budgetText.isEmpty { Text(language.text("원 예산", "KRW budget")).foregroundStyle(Color.tpSecondary) }
                    }
                } footer: {
                    Text(language.text("예산은 일상 가계부에서 「여행 경비」로 나가요.", "The budget leaves the daily ledger as a trip expense."))
                }
                TPSection(language.text("함께 간 사람", "Travelling with")) {
                    ForEach(trip.members, id: \.self) { Text($0) }
                        .onDelete { trip.members.remove(atOffsets: $0) }
                    HStack {
                        TextField(language.text("이름 넣기", "Add a name"), text: $newMember)
                        Button(language.text("넣기", "Add")) { addMember(newMember) }
                            .disabled(newMember.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Button(language.text("연락처에서 고르기", "Pick from Contacts")) { isPickingContact = true }
                }
                if onDelete != nil {
                    Section {
                        Button(language.text("여행 장부 지우기", "Delete trip ledger"), role: .destructive) { isConfirmingDelete = true }
                    } footer: {
                        Text(language.text("예산 이체와 정산은 지우고, 여행 중 기록은 일상 가계부로 옮겨요.", "Budget transfers and settlement are removed; trip entries move to the daily ledger."))
                    }
                }
            }
            .tpListRows()
        }
        .tpListStyle()
            .font(.taptionStyle(.subheadline))
            .navigationTitle(language.text("여행 장부", "Trip ledger"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("저장", "Save")) {
                        trip.name = trip.name.trimmingCharacters(in: .whitespaces)
                        trip.budgetKRW = LedgerNumber.parse(budgetText).flatMap { $0 > 0 ? $0 : nil }
                        onSave(trip)
                        dismiss()
                    }
                    .disabled(trip.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $isPickingContact) { LedgerContactPicker { names in names.forEach(addMember) } }
            .confirmationDialog(language.text("여행 장부를 지울까요?", "Delete this trip ledger?"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button(language.text("지우기", "Delete"), role: .destructive) {
                    dismiss()
                    onDelete?()
                }
            }
        }
    }

    private func addMember(_ raw: String) {
        // 자른 뒤의 이름으로 겹치는지 본다(앞 30자가 같은 두 이름).
        let name = String(raw.trimmingCharacters(in: .whitespaces).prefix(30))
        guard !name.isEmpty, name != LedgerTrip.me, !trip.members.contains(name) else { return }
        trip.members.append(name)
        newMember = ""
    }
}

/// 시스템 연락처 고르기. 고른 사람의 이름만 받는다(연락처 권한을 묻지 않는다).
struct LedgerContactPicker: UIViewControllerRepresentable {
    let onPick: ([String]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactGivenNameKey, CNContactFamilyNameKey]
        return picker
    }

    func updateUIViewController(_ controller: CNContactPickerViewController, context: Context) {}

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: ([String]) -> Void
        init(onPick: @escaping ([String]) -> Void) { self.onPick = onPick }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            onPick(contacts.compactMap { contact in
                let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.givenName
                return name.isEmpty ? nil : name
            })
        }
    }
}

#if DEBUG
/// 여행 장부 모양 확인용(DSN1201A07, Debug 전용): `-ledgerTripPreview`. 이 시뮬레이터 시험용 장부의 첫 여행을 보인다(고치지 않는다).
struct LedgerTripPreviewHost: View {
    @State private var tripID: String?

    var body: some View {
        NavigationStack {
            if let tripID {
                LedgerTripView(tripID: tripID, language: .korean)
            } else {
                ProgressView().task {
                    await LedgerBook.shared.load()
                    tripID = LedgerBook.shared.trips.first?.id
                }
            }
        }
    }
}
#endif
