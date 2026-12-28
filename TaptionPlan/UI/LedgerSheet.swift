import AppIntents
import os
import PhotosUI
import SwiftUI

/// 가계부 화면(LED1110A01). 왼쪽 위 `₩` 버튼으로 연다. 달마다 지출·수입·예산과 오늘 손익, 날짜별 목록.
struct LedgerSheet: View {
    let language: MapHomeLanguage
    /// 여행 모드에서 열면 그 여행 장부를 바로 연다.
    var tripID: String?
    /// 앱 여행 계획에서 가져온 여행(장부가 아직 없으면 눌러서 만든다).
    var plannedTrips: [LedgerTrip] = []

    @Environment(\.dismiss) private var dismiss
    @State private var month: String

    init(language: MapHomeLanguage, tripID: String? = nil, plannedTrips: [LedgerTrip] = [], initialDay: Date? = nil) {
        self.language = language
        self.tripID = tripID
        self.plannedTrips = plannedTrips
        _month = State(initialValue: LedgerBook.monthKey(initialDay ?? .now))
    }
    @State private var editing: LedgerEntry?
    @State private var isAdding = false
    @State private var isEditingBudget = false
    @State private var isSettling = false
    @State private var isShowingShortcutGuide = false
    @State private var isShowingOwnAccounts = false
    @State private var isRequestingIcon = false
    @State private var draft: LedgerEntry?
    @State private var receiptItem: PhotosPickerItem?
    @State private var captureNote: String?
    @State private var captureBatch: LedgerCaptureBatch?
    @State private var path: [String] = []
    @State private var isAddingTrip = false
    /// 이 달 숫자. 장부·달·여행이 바뀔 때만 다시 센다. 화면을 그릴 때마다 장부 전체를 열 번 넘게 거르면 스크롤이 끊겼다(LGP1113A01).
    @State private var summary = LedgerMonthSummary()
    /// 첫 화면 아래(영수증·문자 넣기, 날짜별 목록)는 시트가 올라오기 시작한 다음 프레임에 붙인다.
    /// 시트를 여는 첫 프레임이 약 140ms였다(PRF1117A02). `-benchBefore=ldefer`면 예전처럼 한 번에 만든다.
    @State private var showsLowerSections = PerfBenchBefore.has("ldefer")
    private var book: LedgerBook { .shared }

    var body: some View {
        let groups = summary.groups
        return NavigationStack(path: $path) {
            List {
                Group {
                summarySection.monospacedDigit()
                if TravelFeature.isEnabled {
                    tripRollupSection
                    tripsSection
                }
                if showsLowerSections { captureSection }
                ForEach(showsLowerSections ? groups : []) { group in
                    TPSection(group.day.formatted(date: .abbreviated, time: .omitted)) {
                        ForEach(group.entries) { entry in
                            // 짝 기록도 여기서 고치고 지운다(LED1111A09). 그 여행 장부는 밀어서 연다.
                            Button { editing = entry } label: { LedgerRow(entry: entry, language: language) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button(language.text("지우기", "Delete"), role: .destructive) { Task { await TripShareLedger.remove(entry, alertingIn: language) } }
                                    if TravelFeature.isEnabled, let tripID = entry.transfer?.tripID, book.trip(tripID) != nil {
                                        Button(language.text("여행 장부", "Trip ledger")) { path = [tripID] }
                                    }
                                }
                        }
                    }
                }
                if showsLowerSections, groups.isEmpty {
                    Text(language.text("이 달에는 기록이 없어요. + 로 더해 보세요.", "No entries this month. Tap + to add one."))
                        .foregroundStyle(Color.tpSecondary)
                }
                }
                .tpListRows()
            }
            .tpListStyle()
            .font(.taptionStyle(.subheadline))
            // 당겨서 AI 비서 명령을 바로 받는다(SYN1111A01).
            .refreshable { await AssistantCommandRefresh.now(language: language, manual: true) }
            .navigationTitle(language.text("가계부", "Ledger"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("닫기", "Close")) { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    LedgerMoreMenuButton(language: language, onSelect: selectMore, export: export)
                    Button { isAdding = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(language.text("기록 더하기", "Add entry"))
                }
            }
            .task(id: LedgerMonthSummary.Key(revision: book.revision, tripIDs: book.trips.map(\.id), month: month)) {
                summary = LedgerMonthSummary(book: book, month: month)
            }
            .task {
                if !showsLowerSections {
                    // 첫 프레임이 화면에 나간 뒤에 붙인다(시트가 아래에서 올라오는 중이라 이 칸들은 아직 화면 밖이다).
                    try? await Task.sleep(for: .milliseconds(20))
                    showsLowerSections = true
                }
                if LedgerPresenter.shared.startsAdding {
                    LedgerPresenter.shared.startsAdding = false
                    isAdding = true
                }
                await book.load()
                await book.refreshRates()
                // 아이콘을 정하지 못한 가맹점 이름 보내기(MER1121A01): 사용자가 켰고 6시간이 지났을 때만.
                _ = await LedgerMerchantCollector.sendIfDue()
                await book.fillMissingKRW()
                await book.syncEndedTrips()
                if let tripID, path.isEmpty { await openTrip(tripID) }
            }
            .navigationDestination(for: String.self) { value in
                if let route = LedgerTripMonthRoute(value: value) {
                    LedgerTripMonthView(route: route, language: language)
                } else {
                    LedgerTripView(tripID: value, language: language)
                }
            }
            .sheet(isPresented: $isAddingTrip) {
                LedgerTripForm(language: language, trip: LedgerTrip(id: "ledger-" + UUID().uuidString, name: "", start: .now, end: .now)) { trip in
                    Task { await book.saveTrip(trip); path = [trip.id] }
                }
            }
            .sheet(isPresented: $isAdding) {
                LedgerEntryForm(language: language, entry: LedgerEntry(occurredAt: .now, amount: 0, title: ""))
            }
            .sheet(item: $editing) { entry in LedgerEntryForm(language: language, entry: entry, isNew: false) }
            .sheet(item: $draft) { entry in LedgerEntryForm(language: language, entry: entry) }
            .sheet(item: $captureBatch) { batch in LedgerCapturePreviewSheet(language: language, batch: batch) }
            .sheet(isPresented: $isRequestingIcon) { LedgerIconRequestSheet(language: language) }
            .onChange(of: receiptItem) { _, item in
                guard let item else { return }
                Task { await readReceipt(item) }
            }
            .sheet(isPresented: $isEditingBudget) { LedgerBudgetForm(language: language, period: month) }
            .sheet(isPresented: $isShowingShortcutGuide) { BokkiShortcutsGuide(language: language) }
            .sheet(isPresented: $isShowingOwnAccounts) { LedgerOwnAccountsSheet(language: language) }
            .sheet(isPresented: $isSettling) {
                LedgerSettleView(language: language, entries: summary.entries.filter { $0.transfer == nil })
            }
        }
    }

    /// 이 달에 여행에서 쓴 돈(LTR1204A01). 여행마다 한 줄이고 누르면 그 달에 쓴 내역만 열린다(줄 금액과 같은 기록).
    @ViewBuilder
    private var tripRollupSection: some View {
        if !summary.rollups.isEmpty {
            Section {
                ForEach(summary.rollups) { rollup in
                    NavigationLink(value: LedgerTripMonthRoute.value(month: month, tripID: rollup.tripID)) {
                        LabeledContent {
                            Text(LedgerMoney.text(rollup.amountKRW, language: language)).foregroundStyle(Color.tpInk)
                        } label: {
                            Label(language.text("\(rollup.labelName) 여행 경비 · \(rollup.entries.count)건", "\(rollup.labelName) trip · \(rollup.entries.count) entries"), systemImage: "airplane")
                        }
                    }
                    .accessibilityIdentifier("ledgerTripRollup-\(rollup.tripID)")
                }
            } header: {
                Text(language.text("이 달 여행 지출", "Trip spending this month")).tpSectionHeader()
            } footer: {
                Text(language.text("여행에서 쓴 돈은 쓴 날의 달에 잡혀요. 미리 끊은 항공권은 결제한 달에 들어가요.", "Trip spending counts in the month it was paid, so a ticket bought early lands in that month."))
            }
        }
    }

    /// 여행 장부 목록. 장부가 있는 여행과, 앱 여행 계획 중 아직 장부가 없는 여행(누르면 만든다).
    @ViewBuilder
    private var tripsSection: some View {
        let missing = plannedTrips.filter { planned in !book.trips.contains { $0.id == planned.id } }
        Section {
                ForEach(book.trips) { trip in
                    NavigationLink(value: trip.id) {
                        LabeledContent(trip.name, value: LedgerMoney.text(summary.tripCosts[trip.id] ?? 0, language: language))
                    }
                }
                ForEach(missing) { trip in
                    Button { Task { await openTrip(trip.id) } } label: {
                        Label(language.text("\(trip.name) 장부 만들기", "Start a ledger for \(trip.name)"), systemImage: "plus.circle")
                    }
                }
                Button { isAddingTrip = true } label: {
                    Label(language.text("새 여행 장부", "New trip ledger"), systemImage: "airplane.circle")
                }
        } header: {
            Text(language.text("여행 장부", "Trip ledgers"))
                .tpSectionHeader()
        } footer: {
            Text(language.text("여행에서 쓴 돈은 쓴 날의 달 지출에 여행별 한 줄로 묶여요. 여행 예산은 여행 장부 안에서 남은 돈을 보는 데 써요.", "Trip spending is grouped into one line per trip in the month it was paid. A trip budget only tracks what is left inside the trip ledger."))
        }
    }

    /// 여행 장부를 연다. 앱 여행 계획에만 있으면 그 이름·기간으로 만든다.
    private func openTrip(_ id: String) async {
        if book.trip(id) == nil, let planned = plannedTrips.first(where: { $0.id == id }) { await book.saveTrip(planned) }
        guard book.trip(id) != nil else { return }
        path = [id]
    }

    /// 결제 문자 붙여넣기와 영수증 사진. 읽은 값으로 입력 화면을 채우고, 저장은 확인한 뒤에만.
    private var captureSection: some View {
        Section {
            HStack {
                PasteButton(payloadType: String.self) { strings in
                    let text = strings.joined(separator: "\n")
                    Task { @MainActor in fill(LedgerMessageParser.parse(text), source: .message, raw: text) }
                }
                .labelStyle(.titleAndIcon)
                Spacer()
                PhotosPicker(selection: $receiptItem, matching: .images) {
                    Label(language.text("영수증·캡처", "Receipt or capture"), systemImage: "doc.text.viewfinder")
                }
            }
            .buttonStyle(.borderless)
            // 단축어 자동화 안내를 메뉴 안에만 두면 찾기 어렵다(대표 질문 2026-11-11).
            Button { isShowingShortcutGuide = true } label: {
                Label(language.text("결제 문자 자동으로 넣기", "Add payment texts automatically"), systemImage: "message.badge")
            }
            LedgerTransitRiderPicker(language: language)
        } footer: {
            Text(captureNote ?? language.text("카드 결제 문자를 복사해 붙여 넣거나 영수증 사진·결제 화면 캡처를 고르면 채워 드려요. 「결제 문자 자동으로 넣기」로 단축어를 걸면 문자가 오자마자 들어가요.", "Paste a card payment text, or pick a receipt photo or a payment screenshot, to fill an entry. Set up \"Add payment texts automatically\" so texts go in as they arrive."))
        }
    }

    /// 켜면 사진 접근을 묻고 하루 전 사진부터 본다. 영수증으로 보이는 사진의 글자만 연결된 AI에게 간다(RPA1114A01).
    private func fill(_ parsed: LedgerMessageParser.Draft?, source: LedgerEntry.Source, raw: String? = nil) {
        guard let parsed else {
            // 읽힌 글이 있으면 연결된 AI에게 맡긴다(AIQ1111A01).
            let kind: AITaskQueue.Kind = source == .receipt ? .receiptText : .paymentText
            if let raw, LedgerMessageParser.looksLikePayment(raw), AITaskQueue.enqueue(kind, text: raw, day: .now) {
                captureNote = language.text("읽지 못해 AI에게 확인을 맡겼어요. 메모 › AI에서 볼 수 있어요.", "Couldn't read it, so it was sent to your AI. See Memo › AI.")
                return
            }
            captureNote = language.text("읽지 못했어요. + 로 직접 넣어 주세요.", "Couldn't read it. Tap + to enter it yourself.")
            return
        }
        captureNote = nil
        var entry = LedgerMessageParser.entry(parsed, source: source)
        entry.tripID = tripID
        draft = entry
    }

    private func readReceipt(_ item: PhotosPickerItem) async {
        defer { receiptItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data)?.cgImage else { return fill(nil, source: .receipt) }
        let lines = await LedgerReceiptReader.recognize(image)
        let drafts = LedgerScreenshotReader.drafts(lines)
        // 결제가 여러 건인 캡처는 골라 넣게 한다(OCR1112A01).
        guard drafts.count >= 2 else { return fill(drafts.first, source: .receipt, raw: lines.joined(separator: "\n")) }
        captureNote = nil
        let entries = drafts.map { parsed in
            var entry = LedgerMessageParser.entry(parsed, source: .receipt)
            entry.tripID = tripID
            return entry
        }
        let unknownClockIDs = Set<LedgerEntry.ID>(zip(entries, drafts).compactMap { entry, parsed in
            parsed.hasKnownClock ? nil : entry.id
        })
        captureBatch = LedgerCaptureBatch(entries: entries, unknownClockIDs: unknownClockIDs, existing: book.entries)
    }

    private var summarySection: some View {
        let spent = summary.spent, earned = summary.earned, monthCarryOver = summary.carryOver
        let budget = book.budget(for: month)
        return Section {
            HStack {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .frame(minWidth: TaptionControl.primary, minHeight: TaptionControl.primary)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(language.text("이전 달", "Previous month"))
                Spacer()
                Text(monthTitle).font(.taptionStyle(.headline, weight: TaptionWeight.heading))
                    .accessibilityIdentifier("ledgerMonthTitle")
                Spacer()
                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .frame(minWidth: TaptionControl.primary, minHeight: TaptionControl.primary)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(language.text("다음 달", "Next month"))
            }
            .buttonStyle(.borderless)
            // 표준 가계부 순서: 이월잔액 · 수입 · 지출 · 잔액(LED1111A07).
            // DSN1201A01: 금액은 회색 보조색 대신 잉크색으로, 잔액은 굵기·강조색으로 한 단계 올린다(docs/DESIGN_NOTES.md 글자색 위계).
            amountRow(language.text("이월잔액", "Carried over"), monthCarryOver)
            amountRow(language.text("수입", "Income"), earned)
            amountRow(language.text("지출", "Spent"), spent)
            Divider()
            amountRow(language.text("잔액", "Balance"), monthCarryOver + earned - spent, emphasized: true)
            if let budget {
                let left = budget.amountKRW - spent
                LabeledContent(language.text("예산 남음", "Budget left"), value: LedgerMoney.text(left, language: language))
                    .foregroundStyle(left < 0 ? Color.tpDanger : Color.tpInk)
                ProgressView(value: min(1, max(0, spent / max(1, budget.amountKRW))))
                    .tint(left < 0 ? Color.tpDanger : Color.tpAccent)
                if summary.tripSpent > 0 {
                    // 월 예산 가운데 여행에 쓴 몫(LTR1204A01).
                    LabeledContent(language.text("그중 여행", "Of which trips"),
                                   value: language.text("\(LedgerMoney.text(summary.tripSpent, language: language)) · 예산의 \(Int((summary.tripSpent / max(1, budget.amountKRW) * 100).rounded()))%",
                                                        "\(LedgerMoney.text(summary.tripSpent, language: language)) · \(Int((summary.tripSpent / max(1, budget.amountKRW) * 100).rounded()))% of budget"))
                        .foregroundStyle(Color.tpSecondary)
                }
            }
            if month == LedgerBook.monthKey(.now), let net = summary.todayNet {
                LabeledContent(language.text("오늘 손익(세후 월급 기준)", "Today's net (after-tax pay)"), value: LedgerMoney.text(net, language: language))
                    .foregroundStyle(net < 0 ? Color.tpDanger : Color.tpPositive)
            }
        }
    }

    private func amountRow(_ title: String, _ value: Double, emphasized: Bool = false) -> some View {
        LabeledContent {
            Text(LedgerMoney.text(value, language: language))
                .font(emphasized ? .title3 : .body)
                .monospacedDigit()
                .foregroundStyle(emphasized ? Color.tpAccent : Color.tpInk)
        } label: {
            Text(title).foregroundStyle(emphasized ? Color.tpInk : Color.tpSecondary)
        }
        .fontWeight(emphasized ? TaptionWeight.heading : TaptionWeight.body)
    }

    private func selectMore(_ action: LedgerMoreMenuItem.Action) {
        switch action {
        case .budget: isEditingBudget = true
        case .settle: isSettling = true
        case .shortcuts: isShowingShortcutGuide = true
        case .ownAccounts: isShowingOwnAccounts = true
        case .iconRequest: isRequestingIcon = true
        case .exportMonth, .exportAll: break
        }
    }

    private func export(_ action: LedgerMoreMenuItem.Action) -> LedgerShareExport? {
        switch action {
        case .exportMonth:
            LedgerShareExport(file: LedgerTableFile(name: "BOKKI-\(month).csv") { [summary, monthTitle, language] in
                // 화면의 지출과 같게 여행 묶음 줄도 넣는다(LTR1204A02).
                let rows = (summary.entries + summary.rollups.filter { $0.amountKRW != 0 }.map { $0.summaryEntry(language) })
                    .sorted { $0.occurredAt < $1.occurredAt }
                return LedgerTable.csv(rows, carryOver: summary.carryOver, title: language.text("BOKKI 가계부 \(monthTitle)", "BOKKI ledger \(monthTitle)"), language: language)
            }, title: language.text("가계부 \(monthTitle) 표", "Ledger \(monthTitle) table"))
        case .exportAll:
            LedgerShareExport(file: LedgerTableFile(name: "BOKKI-ledger.csv") { [language] in
                let book = LedgerBook.shared
                let rows = (book.dailyEntries + book.tripRollups(from: .distantPast, to: .distantFuture)
                    .filter { $0.amountKRW != 0 }.map { $0.summaryEntry(language) }).sorted { $0.occurredAt < $1.occurredAt }
                return LedgerTable.csv(rows, title: language.text("BOKKI 가계부 전체", "BOKKI ledger (all)"), language: language)
            }, title: language.text("가계부 전체 표", "Whole ledger table"))
        default: nil
        }
    }

    private var monthTitle: String {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return month }
        return language.text("\(parts[0])년 \(parts[1])월", "\(parts[1])/\(parts[0])")
    }

    private func shiftMonth(_ step: Int) {
        let calendar = Calendar.autoupdatingCurrent
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)),
              let next = calendar.date(byAdding: .month, value: step, to: start) else { return }
        month = LedgerBook.monthKey(next)
    }
}

struct LedgerRow: View {
    let entry: LedgerEntry
    let language: MapHomeLanguage

    var body: some View {
        HStack(spacing: TaptionSpacing.x3) {
            LedgerEntryIcon(entry: entry, size: 24).frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).lineLimit(1)
                    .font(TaptionListText.title())
                    .foregroundStyle(Color.tpInk)
                // 시각을 맨 앞에(LDU1111A01).
                Text([entry.occurredAt.formatted(date: .omitted, time: .shortened), entry.category.title(language), entry.payer, sourceText,
                      entry.canceledAt == nil ? nil : language.text("취소됨", "Canceled")].compactMap { $0 }.joined(separator: " · "))
                    .font(TaptionListText.detail())
                    .foregroundStyle(Color.tpSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text((entry.kind == .expense ? "−" : "+") + LedgerMoney.text(entry.amount, currency: entry.currency, language: language))
                    .font(.tp(TaptionType.bodyStrong, TaptionWeight.emphasis))
                    .monospacedDigit()
                    .strikethrough(entry.canceledAt != nil)
                    .foregroundStyle(entry.canceledAt != nil ? Color.tpSecondary : entry.kind == .expense ? Color.tpInk : Color.tpPositive)
                if entry.currency != "KRW", let krw = entry.amountKRW {
                    Text(LedgerMoney.text(krw, language: language))
                        .font(TaptionListText.detail())
                        .foregroundStyle(Color.tpSecondary)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private var sourceText: String? {
        switch entry.source {
        case .manual: nil
        case .assistant: language.text("AI가 넣음", "Added by AI")
        case .message: language.text("결제 문자", "Payment text")
        case .receipt: language.text("영수증", "Receipt")
        }
    }
}

/// 기록 하나 넣기·고치기.
struct LedgerEntryForm: View {
    let language: MapHomeLanguage
    @State var entry: LedgerEntry
    var isNew = true
    /// 여행 장부에서 쓸 때 동행(나 빼고). 있으면 「낸 사람」·「누구 몫」을 고른다(LED1111A05).
    var members: [String]? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var manualRateText = ""
    @State private var billedText = ""
    @State private var couponText = ""
    @State private var exchangeAmountText = ""
    @State private var shareScope = TripShareExpenseScope.ownHidden
    @State private var shareFailure: TripShareLedger.Failure?
    @State private var isRequestingIcon = false
    private var book: LedgerBook { .shared }
    /// 「누구 몫」을 사용자가 직접 고르면 표지를 남긴다(자동 기록의 「다 같이」와 가르기, TSA1117A01).
    /// 보이는 값은 실제로 쓰는 몫이다: 표지 없는 자동 기록은 「나만」으로 보이고, 「다 같이」를 누르면 표지가 남는다.
    private var chosenShareNames: Binding<[String]?> {
        Binding(get: { entry.effectiveShareNames }, set: { names in
            entry.shareNames = names
            entry.shareChosen = true
        })
    }
    static let currencies = ["KRW", "USD", "JPY", "EUR", "CNY", "TWD", "HKD", "THB", "VND", "SGD", "PHP", "IDR", "GBP", "AUD", "CAD"]

    init(language: MapHomeLanguage, entry: LedgerEntry, isNew: Bool = true, members: [String]? = nil) {
        self.language = language
        _entry = State(initialValue: entry)
        self.isNew = isNew
        self.members = members
        _amountText = State(initialValue: entry.amount > 0 ? Self.plain(entry.amount) : "")
        _billedText = State(initialValue: entry.cardBilledKRW.map { Self.plain($0) } ?? "")
        _couponText = State(initialValue: entry.couponDiscount.map { Self.plain($0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
            Group {
                if let transfer = entry.transfer {
                    transferSection(transfer)
                } else {
                    entrySection
                    exchangeSection
                }
                if let tripID = entry.tripID, entry.kind == .expense, TripShareLedger.handles(entry) {
                    TripShareExpenseScopePicker(language: language, tripID: tripID, entry: entry, isNew: isNew, scope: $shareScope, payer: $entry.payer, shareNames: chosenShareNames, failure: $shareFailure)
                } else if let members, entry.kind == .expense, entry.transfer == nil {
                    LedgerShareSection(
                        language: language,
                        members: members,
                        totalAmount: LedgerNumber.parse(amountText) ?? entry.amount,
                        currency: entry.currency,
                        couponDiscount: LedgerNumber.parse(couponText) ?? 0,
                        allowsWeightedSplit: true,
                        payer: $entry.payer,
                        shareNames: chosenShareNames,
                        splitMode: $entry.splitMode,
                        shareWeights: $entry.shareWeights
                    )
                } else if let members, !members.isEmpty, entry.kind == .income, entry.transfer == nil, entry.refundOf == nil {
                    LedgerIncomeFromSection(language: language, members: members, payer: $entry.payer)
                }
                if entry.tripID != nil, entry.kind == .income, entry.transfer == nil {
                    LedgerRefundOfSection(language: language, candidates: LedgerRefunds.candidates(for: entry, in: book.entries), refundOf: $entry.refundOf)
                }
                Section {
                    if members == nil, entry.transfer == nil {
                        TextField(language.text("낸 사람 (비우면 나)", "Paid by (blank = me)"), text: Binding(get: { entry.payer ?? "" }, set: { entry.payer = $0.isEmpty ? nil : $0 }))
                    }
                    TextField(language.text("장소", "Place"), text: Binding(get: { entry.place ?? "" }, set: { entry.place = $0.isEmpty ? nil : $0 }))
                    TextField(language.text("메모", "Note"), text: Binding(get: { entry.note ?? "" }, set: { entry.note = $0.isEmpty ? nil : $0 }))
                } footer: {
                    Text(language.text("낸 사람을 적으면 「정산하기」에서 나눌 돈을 계산해요.", "Add who paid to split costs in Settle up."))
                }
                if !isNew, entry.transfer == nil, entry.kind == .expense, LedgerIconRequest.isAvailable {
                    Section {
                        Button {
                            isRequestingIcon = true
                        } label: {
                            Label(language.text("아이콘 요청·수정", "Request or fix an icon"), systemImage: "paintbrush")
                        }
                        .accessibilityIdentifier("ledgerEntryIconRequest")
                    }
                }
                if !isNew {
                    Section {
                        Button(language.text("지우기", "Delete"), role: .destructive) {
                            let value = entry
                            Task {
                                shareFailure = await TripShareLedger.remove(value)
                                if shareFailure == nil { dismiss() }
                            }
                        }
                    } footer: {
                        if entry.memoID != nil {
                            Text(language.text("지우면 이 메모는 「메모로만」이 돼 다시 가계부에 들어오지 않아요.", "Deleting makes this memo note-only so it won't come back to the ledger."))
                        }
                    }
                }
            }
            .tpListRows()
        }
        .tpListStyle()
            .font(.taptionStyle(.subheadline))
            .navigationTitle(isNew ? language.text("기록 더하기", "Add entry") : language.text("기록 고치기", "Edit entry"))
            .sheet(isPresented: $isRequestingIcon) { LedgerIconRequestSheet(language: language, entry: entry) }
            .alert(shareFailure?.message(language) ?? "", isPresented: Binding(get: { shareFailure != nil }, set: { if !$0 { shareFailure = nil } })) {
                Button(language.text("확인", "OK")) { shareFailure = nil }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("저장", "Save")) { save() }.disabled(!isValid)
                }
            }
        }
    }

    private var entrySection: some View {
        Section {
            Picker(language.text("종류", "Type"), selection: $entry.kind) {
                Text(language.text("지출", "Expense")).tag(LedgerEntry.Kind.expense)
                Text(language.text("수입", "Income")).tag(LedgerEntry.Kind.income)
            }
            .pickerStyle(.segmented)
            if entry.kind == .expense {
                Picker(language.text("결제 수단", "Payment"), selection: Binding(
                    get: { entry.effectivePaymentMethod },
                    set: { entry.paymentMethod = $0 }
                )) {
                    Text(language.text("현금", "Cash")).tag(LedgerEntry.PaymentMethod.cash)
                    Text(language.text("카드", "Card")).tag(LedgerEntry.PaymentMethod.card)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("ledgerEntryPaymentMethod")
            }
            TextField(language.text("내용 (예: 커피)", "What (e.g. Coffee)"), text: $entry.title)
                .onChange(of: entry.title) { _, title in
                    if isNew, entry.category == .other { entry.category = LedgerCategory.guess(title) }
                }
            HStack {
                TextField(language.text("금액", "Amount"), text: $amountText).keyboardType(.decimalPad)
                    // 입력 창에서 가장 중요한 값(DSN1201A08): 한 단계 크게, semibold, 고정폭 숫자.
                    .font(.tp(TaptionType.headline, TaptionWeight.heading).monospacedDigit())
                Picker("", selection: $entry.currency) { ForEach(Self.currencies, id: \.self) { Text($0).tag($0) } }
                    .labelsHidden()
            }
            if entry.kind == .expense, entry.transfer == nil {
                TextField(language.text("쿠폰 할인 금액 (선택)", "Coupon discount (optional)"), text: $couponText)
                    .keyboardType(.decimalPad).monospacedDigit()
                    .accessibilityIdentifier("ledgerCouponDiscount")
                if let discount = LedgerNumber.parse(couponText), discount > 0,
                   let net = LedgerNumber.parse(amountText), net > 0 {
                    LabeledContent(language.text("할인 전 금액", "Before discount"),
                                   value: LedgerMoney.text(net + discount, currency: entry.currency, language: language))
                }
            }
            if entry.currency != "KRW" {
                let code = entry.currency
                let left = book.exchangeRemaining()
                if entry.kind == .expense, entry.effectivePaymentMethod == .card {
                    let rate = book.dailyRate(code)
                    TextField(language.text("실제 카드 청구액 (원, 선택)", "Actual card charge (KRW, optional)"), text: $billedText)
                        .keyboardType(.decimalPad).monospacedDigit()
                        .accessibilityIdentifier("ledgerCardBilledKRW")
                    Text(rate.map { language.text("카드 결제 · 1 \(code) ≈ \(Int($0.rounded()))원 (환전 현금에서 빼지 않아요)", "Card · 1 \(code) ≈ ₩\(Int($0.rounded())) (doesn't use exchanged cash)") }
                         ?? language.text("카드 결제 · 환율을 몰라요. 아래에 직접 넣어 주세요.", "Card · rate unknown. Enter it below."))
                        .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
                } else if let lot = exchanges.first(where: { (left[$0.id] ?? 0) > 0 }) {
                    let rest = Self.plain(left[lot.id] ?? 0)
                    Text(language.text("환전한 돈으로 셈해요: 1 \(code) = \(Self.plain(lot.krwPerUnit))원 · 남은 돈 \(rest) \(code)", "Using exchanged cash: 1 \(code) = ₩\(Self.plain(lot.krwPerUnit)) · \(rest) \(code) left"))
                        .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
                } else {
                    let rate = book.dailyRate(code)
                    Text(rate.map { language.text("1 \(code) ≈ \(Int($0.rounded()))원", "1 \(code) ≈ ₩\(Int($0.rounded()))") }
                         ?? language.text("환율을 몰라요. 아래에 직접 넣어 주세요.", "Rate unknown. Enter it below."))
                        .font(.taptionStyle(.caption)).foregroundStyle(Color.tpSecondary)
                }
                TextField(language.text("직접 넣는 환율 (1단위 = 원)", "Manual rate (1 unit = KRW)"), text: $manualRateText).keyboardType(.decimalPad).monospacedDigit()
                TextField(language.text("환전한 금액 (\(code), 비우면 환율만)", "Amount exchanged (\(code), blank = rate only)"), text: $exchangeAmountText)
                    .keyboardType(.decimalPad)
                    .monospacedDigit()
                    .accessibilityIdentifier("ledgerEntryExchangeAmount")
            }
            Picker(language.text("분류", "Category"), selection: $entry.category) {
                ForEach(LedgerCategory.allCases) { Label($0.title(language), systemImage: $0.symbol).tag($0) }
            }
            if let local = TravelLedgerClock.current(entry.tripID)?.localTime(at: entry.occurredAt, itemID: entry.tripItemID) {
                DatePicker(language.text("기기 시각", "Device time"), selection: $entry.occurredAt)
                LabeledContent(language.text("현지 시각", "Local time"), value: local)
            } else {
                DatePicker(language.text("때", "When"), selection: $entry.occurredAt)
            }
        }
    }

    /// 이 통화의 환전 기록, 먼저 한 것부터(L8).
    private var exchanges: [LedgerExchange] {
        book.exchanges.filter { $0.currency == entry.currency }.sorted { ($0.occurredAt, $0.createdAt) < ($1.occurredAt, $1.createdAt) }
    }

    @ViewBuilder private var exchangeSection: some View {
        let list = exchanges
        if entry.transfer == nil, entry.currency != "KRW", !list.isEmpty {
            let left = book.exchangeRemaining()
            Section {
                ForEach(list) { lot in
                    let code = lot.currency
                    let rest = Self.plain(left[lot.id] ?? 0)
                    Text(language.text(
                        "\(lot.occurredAt.formatted(date: .abbreviated, time: .omitted)) · \(Self.plain(lot.amount)) \(code) · 1 = \(Self.plain(lot.krwPerUnit))원 · 남은 \(rest)",
                        "\(lot.occurredAt.formatted(date: .abbreviated, time: .omitted)) · \(Self.plain(lot.amount)) \(code) · 1 = ₩\(Self.plain(lot.krwPerUnit)) · \(rest) left"
                    ))
                }
                .onDelete { offsets in
                    let ids = offsets.map { list[$0].id }
                    Task { for id in ids { await book.deleteExchange(id) } }
                }
            } header: {
                Text(language.text("환전 기록", "Exchanges"))
                    .tpSectionHeader()
            } footer: {
                Text(language.text("환전한 돈을 다 쓸 때까지 그 환율로 셈하고, 다 쓰면 그날 환율로 셈해요. 밀어서 지울 수 있어요.", "Spending uses each exchange's rate until that cash runs out, then the daily rate. Swipe to delete."))
            }
        }
    }

    /// 예산 이체·정산 짝 기록(LED1111A09). 금액·날짜를 고치면 일상 쪽과 여행 쪽이 함께 바뀐다.
    @ViewBuilder private func transferSection(_ transfer: LedgerTransfer) -> some View {
        let trip = book.trip(transfer.tripID)
        Section {
            Text(entry.title)
            if transfer.kind == .settlement {
                Picker(language.text("종류", "Type"), selection: $entry.kind) {
                    Text(language.text("지출", "Expense")).tag(LedgerEntry.Kind.expense)
                    Text(language.text("수입", "Income")).tag(LedgerEntry.Kind.income)
                }
                .pickerStyle(.segmented)
            }
            HStack {
                TextField(language.text("금액(원)", "Amount (KRW)"), text: $amountText).keyboardType(.numberPad)
                    .font(.tp(TaptionType.headline, TaptionWeight.heading).monospacedDigit())
                Text("KRW").foregroundStyle(Color.tpSecondary)
            }
            DatePicker(language.text("때", "When"), selection: $entry.occurredAt)
        } footer: {
            Text(transfer.kind == .funding
                 ? language.text("여행 예산이에요. 고치면 일상의 「여행 경비」와 여행의 「경비 받음」이 함께 바뀌어요.", "This is the trip budget. Editing it changes both the daily and trip sides.")
                 : language.text("여행 정산이에요. 고치면 그 금액으로 고정돼요. 일상 쪽 수입이면 반납, 지출이면 추가 경비예요.", "This is the trip settlement. Editing fixes it to this amount. Daily income means returned, expense means extra."))
        }
        if transfer.kind == .settlement, trip?.settlementKRW != nil, !isNew {
            Section {
                Button(language.text("자동 정산으로 되돌리기", "Back to automatic settlement")) {
                    Task {
                        await book.resetSettlement(transfer.tripID)
                        dismiss()
                    }
                }
            }
        }
    }

    private var isValid: Bool {
        guard let amount = LedgerNumber.parse(amountText), amount > 0,
              !entry.title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if entry.supportsCardBilling, !billedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let billed = LedgerNumber.parse(billedText), billed.isFinite, billed >= 0, billed < 1e15 else { return false }
        }
        if entry.kind == .expense, entry.transfer == nil, !couponText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let discount = LedgerNumber.parse(couponText), discount.isFinite, discount >= 0, discount < 1e15 else { return false }
        }
        if let members, entry.kind == .expense, entry.transfer == nil,
           !(entry.tripID.map(TripShareStore.shared.isShared) ?? false),
           let mode = entry.splitMode, mode != .even {
            let sharers = entry.effectiveShareNames ?? ([LedgerTrip.me] + members)
            if sharers.count >= 2 {
                return LedgerSplit.validateWeights(
                    mode: mode, totalAmount: amount, currency: entry.currency,
                    among: sharers, weights: entry.shareWeights
                ) == .valid
            }
        }
        return true
    }

    private func save() {
        let original = entry
        entry.amount = LedgerNumber.parse(amountText) ?? 0
        let rate = LedgerNumber.parse(manualRateText).flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        let exchanged = LedgerNumber.parse(exchangeAmountText).flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        // 환전한 금액과 환율을 함께 넣으면 환전 기록이다(L8): 그 돈을 다 쓸 때까지 이 환율. 환율만 넣으면 예전처럼 직접 넣는 환율.
        let exchange = rate.flatMap { rate in
            exchanged.map { LedgerExchange(occurredAt: entry.occurredAt, currency: entry.currency, amount: $0, krwPerUnit: rate) }
        }
        if let rate, exchange == nil, entry.currency != "KRW" {
            book.setManualRate(rate, currency: entry.currency, date: entry.occurredAt, tripID: entry.tripID)
        }
        entry.applyCardBilling(LedgerNumber.parse(billedText))
        entry.couponDiscount = entry.kind == .expense && entry.transfer == nil
            ? LedgerNumber.parse(couponText).flatMap { $0 > 0 ? $0 : nil } : nil
        // 금액·통화·환율을 바꿨거나 환산이 비었을 때만 다시 계산한다(메모만 고친 옛 외화 기록의 원화 값은 그대로).
        if entry.cardBilledKRW == nil && (isNew || rate != nil || entry.amountKRW == nil || entry.amount != original.amount || entry.currency != original.currency) {
            entry.amountKRW = book.krw(entry.amount, currency: entry.currency)
        }
        // 환불 연결은 여행 수입에만 둔다(TRP1111A01 U5). 지출로 바꾸거나 여행에서 빼면 연결을 지운다.
        if entry.kind != .income || entry.tripID == nil || entry.transfer != nil { entry.refundOf = nil }
        // 금액·퍼센트 나누기 가중치는 여행 지출 2명 이상일 때만 남긴다(TRP1215A05 U4).
        let activeSharers = entry.effectiveShareNames ?? (members.map { [LedgerTrip.me] + $0 } ?? [LedgerTrip.me])
        if entry.kind != .expense || entry.tripID == nil || entry.transfer != nil || activeSharers.count < 2 || entry.splitMode == .even {
            entry.splitMode = nil
            entry.shareWeights = nil
        } else if let mode = entry.splitMode, mode != .even, let weights = entry.shareWeights {
            let keep = Set(activeSharers)
            entry.shareWeights = weights.filter { keep.contains($0.key) }
        }
        let saved = entry
        // PHG1208A01: 금액·가게 이름·메모는 넣지 않는다(동작 이름만).
        PlanAnalytics.feature(.ledger_entry, isNew ? "add" : "edit")
        Task {
            var value = saved
            if let exchange, value.transfer == nil, exchange.currency == value.currency { await book.saveExchange(exchange) }
            // 환전한 돈으로 덮는 지출은 그 환율로(함께 쓰는 여행 방에도 같은 원화가 올라가게 먼저 셈한다).
            if let priced = book.exchangeKRW(for: value) { value.amountKRW = priced }
            if value.transfer != nil {
                await book.saveTransfer(value)
                return dismiss()
            }
            if TripShareLedger.handles(value) {
                // 함께 쓰는 여행: 고른 범위대로 방에 올리거나 내린 뒤에 가계부에 쓴다(TSH1114A26).
                shareFailure = await TripShareLedger.save(value, scope: shareScope)
                if shareFailure == nil { dismiss() }
                return
            }
            await book.save(value)
            // 여행 기록이 바뀌면 끝난 여행의 정산 짝 기록도 다시 맞춘다.
            if let tripID = value.tripID { await book.syncTrip(tripID) }
            dismiss()
        }
    }

    /// 입력 칸에 넣을 글. 저장 때 읽는 방식과 같은 지역 소수점을 쓴다(독일어 12,5).
    static func plain(_ value: Double, locale: Locale = .current) -> String {
        LedgerNumber.plain(value, locale: locale)
    }
}

struct LedgerBudgetForm: View {
    let language: MapHomeLanguage
    let period: String
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    private var book: LedgerBook { .shared }

    var body: some View {
        NavigationStack {
            Form {
            Group {
                TextField(language.text("이 달 지출 예산(원)", "Spending budget this month (KRW)"), text: $amountText).keyboardType(.numberPad)
                    .font(.tp(TaptionType.headline, TaptionWeight.heading).monospacedDigit())
            }
            .tpListRows()
        }
        .tpListStyle()
            .font(.taptionStyle(.subheadline))
            .navigationTitle(language.text("예산", "Budget"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { amountText = book.budget(for: period).map { LedgerSplit.won($0.amountKRW).description } ?? "" }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("저장", "Save")) {
                        let amount = LedgerNumber.parse(amountText) ?? 0
                        let budget = amount > 0 ? LedgerBudget(period: period, category: nil, amountKRW: amount) : nil
                        Task {
                            await book.setBudget(budget, for: "\(period)|all", period: period, category: nil)
                            dismiss()
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// 단체 정산: 함께한 사람 이름을 넣으면 똑같이 나눠 누가 누구에게 얼마 보내면 되는지 보인다.
struct LedgerSettleView: View {
    let language: MapHomeLanguage
    let entries: [LedgerEntry]
    @Environment(\.dismiss) private var dismiss
    @State private var namesText: String

    /// `names`는 처음 채워 둘 이름(쉼표로). 화면에서는 비워 열고, 모양 확인용 미리보기만 채운다(DSN1201A09).
    init(language: MapHomeLanguage, entries: [LedgerEntry], names: String = "") {
        self.language = language
        self.entries = entries
        _namesText = State(initialValue: names)
    }

    var body: some View {
        NavigationStack {
            Form {
            Group {
                Section {
                    TextField(language.text("함께한 사람 (쉼표로, 예: 민수, 지영)", "People (comma separated)"), text: $namesText)
                } footer: {
                    Text(language.text("나도 포함해 똑같이 나눠요. 기록의 「낸 사람」이 비었으면 내가 낸 것이에요.", "Split equally including you. A blank payer means you paid."))
                }
                let me = language.text("나", "Me")
                let people = namesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let transfers = LedgerSettlement.transfers(entries, people: people, me: me)
                TPSection(language.text("보낼 돈", "Transfers")) {
                    if transfers.isEmpty {
                        Text(language.text("이름을 넣으면 계산해요.", "Enter names to calculate.")).foregroundStyle(Color.tpSecondary)
                    }
                    ForEach(Array(transfers.enumerated()), id: \.offset) { _, transfer in
                        LabeledContent("\(transfer.from) → \(transfer.to)") { Self.amount(transfer.amountKRW, language: language, weight: TaptionWeight.heading) }
                    }
                }
                Section {
                    LabeledContent(language.text("함께 쓴 돈", "Total spent")) { Self.amount(LedgerBook.total(entries, .expense), language: language, weight: TaptionWeight.body) }
                }
            }
            .tpListRows()
        }
        .tpListStyle()
            .font(.taptionStyle(.subheadline))
            .navigationTitle(language.text("정산하기", "Settle up"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(language.text("완료", "Done")) { dismiss() } } }
        }
    }

    /// 정산 금액: 잉크색 고정폭 숫자(DSN1201A09). 보낼 돈은 semibold로 합계보다 먼저 보인다.
    private static func amount(_ krw: Double, language: MapHomeLanguage, weight: Font.Weight) -> some View {
        Text(LedgerMoney.text(krw, language: language)).fontWeight(weight).monospacedDigit().foregroundStyle(Color.tpInk)
    }
}

/// 입력 칸 숫자. 기기 지역의 소수점·자리 구분을 따른다(독일어 12,50 = 12.5).
enum LedgerNumber {
    /// 입력마다 새 포매터를 만들지 않는다. 지역이 바뀌면 교체하고, 동시에 접근해도 설정이 섞이지 않도록 잠근다.
    private struct Formatters {
        let locale: Locale
        let parser: NumberFormatter
        let plain: NumberFormatter

        init(locale: Locale) {
            self.locale = locale
            parser = NumberFormatter()
            parser.locale = locale
            parser.numberStyle = .decimal
            plain = NumberFormatter()
            plain.locale = locale
            plain.numberStyle = .decimal
            plain.usesGroupingSeparator = false
            plain.maximumFractionDigits = 2
        }
    }

    private static let cache = OSAllocatedUnfairLock<Formatters?>(uncheckedState: nil)

    static func plain(_ value: Double, locale: Locale) -> String {
        cache.withLockUnchecked { cached in
            if cached?.locale != locale { cached = Formatters(locale: locale) }
            return cached?.plain.string(from: NSNumber(value: value)) ?? String(value)
        }
    }

    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        // 「inf」·「nan」처럼 유한하지 않은 값은 숫자로 받지 않는다(HOF1118A01).
        // 1천조 이상도 받지 않는다(REL1130A04, 문자·메모 금액과 같은 상한).
        func accepted(_ value: Double) -> Double? { value.isFinite && abs(value) < LedgerMessageParser.maximumAmount ? value : nil }
        let value = cache.withLockUnchecked { cached in
            if cached?.locale != locale { cached = Formatters(locale: locale) }
            return cached?.parser.number(from: trimmed)?.doubleValue
        }
        if let value { return accepted(value) }
        let grouping = locale.groupingSeparator ?? ","
        let decimal = locale.decimalSeparator ?? "."
        return Double(trimmed.replacingOccurrences(of: grouping, with: "").replacingOccurrences(of: decimal, with: ".")).flatMap(accepted)
    }
}

/// 결제 문자 자동 넣기 안내(LED1111A10, 대표 질문 2026-11-11: 단축어 추가 메뉴가 어디 있나).
/// 단축어 자동화는 앱이 대신 만들 수 없어 순서를 보여 주고 단축어 앱을 연다.
/// 가계부 한 달을 날짜별로 묶는다. 날짜도, 같은 날 안도 최신이 위(LDN1114A20, 대표 지시 2026-11-14. 앞선 LDU1111A01의 오래된 것부터를 뒤집음).
struct LedgerDayGroup: Identifiable, Equatable {
    let day: Date
    let entries: [LedgerEntry]
    var id: Date { day }

    static func groups(_ entries: [LedgerEntry], calendar: Calendar = .autoupdatingCurrent) -> [LedgerDayGroup] {
        let sorted = entries.sorted { $0.occurredAt == $1.occurredAt ? $0.createdAt > $1.createdAt : $0.occurredAt > $1.occurredAt }
        var result: [LedgerDayGroup] = []
        var day: Date?, current: [LedgerEntry] = []
        for entry in sorted {
            let entryDay = calendar.startOfDay(for: entry.occurredAt)
            if entryDay != day, let day {
                result.append(LedgerDayGroup(day: day, entries: current))
                current = []
            }
            day = entryDay
            current.append(entry)
        }
        if let day { result.append(LedgerDayGroup(day: day, entries: current)) }
        return result
    }
}

/// 가계부 화면 한 달의 숫자(LGP1113A01). 장부·달·여행이 바뀔 때 한 번만 센다.
struct LedgerMonthSummary {
    struct Key: Equatable {
        let revision: Int
        let tripIDs: [String]
        let month: String
    }

    var entries: [LedgerEntry] = []
    var groups: [LedgerDayGroup] = []
    var spent = 0.0
    var earned = 0.0
    var carryOver = 0.0
    var tripCosts: [String: Double] = [:]
    /// 이 달의 여행 묶음 줄(LTR1204A01). `spent`에 들어 있다.
    var rollups: [LedgerTripRollup] = []
    var tripSpent: Double { rollups.reduce(0) { $0 + $1.amountKRW } }
    /// 이번 달이고 세후 월급이 있을 때의 오늘 손익.
    var todayNet: Double?

    init() {}

    @MainActor
    init(book: LedgerBook, month: String, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) {
        let daily = book.dailyEntries
        let parts = month.split(separator: "-").compactMap { Int($0) }
        if parts.count == 2, let start = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)),
           let interval = calendar.dateInterval(of: .month, for: start) {
            entries = daily.filter { interval.contains($0.occurredAt) && $0.occurredAt != interval.end }
            carryOver = daily.reduce(0) { $1.occurredAt < start ? $0 + $1.signedKRW : $0 }
                - LedgerTripRollups.spentKRW(trips: book.trips, entries: book.entries, before: start)
            rollups = book.tripRollups(from: interval.start, to: interval.end)
        }
        groups = LedgerDayGroup.groups(entries, calendar: calendar)
        spent = max(0, LedgerBook.total(entries, .expense) + tripSpent)
        earned = LedgerBook.total(entries, .income)
        let byTrip = Dictionary(grouping: book.entries.filter { $0.tripID != nil }) { $0.tripID ?? "" }
        for trip in book.trips {
            tripCosts[trip.id] = LedgerTripMath.sheet(trip, entries: byTrip[trip.id] ?? []).myCost
        }
        if month == LedgerBook.monthKey(now) {
            let monthlyNet = MapHomeSalaryPolicy.monthlyNet(MapHomeSalaryPolicy.loadSettings())
            if monthlyNet > 0 { todayNet = book.todayNet(now: now, calendar: calendar, monthlyNet: monthlyNet) }
        }
    }
}
