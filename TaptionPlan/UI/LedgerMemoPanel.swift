import Observation
import SwiftUI

/// 할 일 목록 패널의 거르기(LED1111A03, TDP1113A01): 전체 · 확인 · 일정 · 메모 · 지출 · AI.
enum LedgerMemoFilter: String, CaseIterable, Identifiable {
    /// 맨 앞 「지출」: 지출 합계 한 줄만 보이는 접힌 모양(TDW1114A01). 예전 「전체」·「지출」 탭은 없앴다.
    case today, movement, check, schedule, memos, inbox, ai
    var id: String { rawValue }

    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .today: language.text("지출", "Spending")
        case .movement: language.text("이동 요약", "Movement")
        case .check: language.text("확인", "Check")
        case .schedule: language.text("일정", "Events")
        case .memos: language.text("메모", "Memos")
        // 받은 결제 문자·알림(INB1114A01).
        case .inbox: language.text("내역", "Inbox")
        // AI에게 맡긴 일(AIQ1111A01).
        case .ai: "AI"
        }
    }

    /// 고르지 않은 탭은 그림으로 줄여 긴 언어에서도 잘리지 않게 한다(HUX1116A04).
    var systemImage: String {
        switch self {
        case .today: "wonsign.circle"
        case .movement: "figure.walk"
        case .check: "checkmark.circle"
        case .schedule: "calendar"
        case .memos: "note.text"
        case .inbox: "tray"
        case .ai: "sparkles"
        }
    }

    /// 탭에 보일 개수 글. 0이면 없고 99를 넘으면 「99+」.
    static func badgeText(_ count: Int?) -> String? {
        guard let count, count > 0 else { return nil }
        return count > 99 ? "99+" : String(count)
    }
}

/// 할 일 판의 탭 줄(HUX1116A04): 고른 탭만 이름을 쓰고, 나머지는 그림과 개수 점.
struct LedgerMemoTabs: View {
    @Binding var filter: LedgerMemoFilter
    let counts: [LedgerMemoFilter: Int]
    let language: MapHomeLanguage

    var body: some View {
        HStack(spacing: 2) {
            ForEach(LedgerMemoFilter.allCases) { tab in
                let isSelected = tab == filter
                let badge = LedgerMemoFilter.badgeText(counts[tab])
                Button { withAnimation(.snappy) { filter = tab } } label: {
                    HStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: TaptionType.scaled(TaptionType.snapped(12)), weight: .semibold))
                        if isSelected {
                            Text(tab.title(language)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .font(.tp(12, .semibold))
                    .foregroundStyle(isSelected ? Color.tpInk : Color.tpSecondary)
                    .frame(maxWidth: isSelected ? .infinity : nil, minHeight: 30)
                    .padding(.horizontal, isSelected ? 5 : 4)
                    .background {
                        if isSelected { Capsule().fill(Color.tpBackground) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if let badge {
                            Text(badge)
                                .font(.tp(9, TaptionWeight.heading))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 15, minHeight: 15)
                                .background(Capsule().fill(tab == .check ? Color.tpWarning : Color.tpAccent))
                                .offset(x: 3, y: -3)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .taptionHitOutset(vertical: 7)
                .layoutPriority(isSelected ? 1 : 0)
                .accessibilityLabel(tab.title(language))
                .accessibilityValue(badge.map { language.text("\($0)개", "\($0) items") } ?? "")
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.tpSecondary.opacity(0.14)))
    }
}

/// 가계부 화면을 어디서든 연다(메모 목록 머리, 「+ 메모」 길게 누르기). 화면은 지도 왼쪽 위 단추 뒤에 붙은 호스트가 띄운다.
@MainActor
@Observable
final class LedgerPresenter {
    static let shared = LedgerPresenter()
    /// 열려 있는 동안 아래 깔린 홈 화면은 갱신을 멈춘다(LGS1115A01).
    var isPresented = false { didSet { MapHomeLiveGate.shared.set(.ledger, covering: isPresented) } }
    /// 열자마자 지출 입력 창을 띄운다(HUX1116A05, ₩ 줄의 ＋). 가계부가 한 번 읽고 끈다.
    var startsAdding = false
    var initialDay: Date?

    func presentAdding() {
        startsAdding = true
        isPresented = true
    }
}

struct LedgerSheetHost: View {
    let language: MapHomeLanguage
    var tripID: String?
    /// 여행 계획은 창을 열 때만 읽는다. 클로저로 받으면 홈이 다시 그려질 때마다 이 화면도 다시 돌았다(LGS1115A01).
    let model: AppModel
    @Bindable private var presenter = LedgerPresenter.shared
    /// 열 때 한 번만 만든다. 지도 화면이 다시 그려질 때마다 만들어 넘기면 가계부도 매번 다시 그려졌다(LGP1113A01).
    @State private var trips: [LedgerTrip] = []

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onChange(of: presenter.isPresented) { _, open in if !open { presenter.initialDay = nil } else { trips = LedgerBook.plannedTrips(stops: model.settings.travelPlanStops, items: model.settings.travelTripItems ?? [], trips: model.settings.travelTrips ?? []) } }
            .sheet(isPresented: $presenter.isPresented) { LedgerSheet(language: language, tripID: tripID, plannedTrips: trips, initialDay: presenter.initialDay).planScreen(.ledger) }
    }
}

/// 메모 목록 맨 위: 거르기와 이 달 지출·오늘 지출, 가계부 열기.
struct LedgerMemoHeader: View {
    @Binding var filter: LedgerMemoFilter
    /// 가계부에 이어진 메모 id. 값이 실제로 바뀔 때만 써서 지도 화면을 다시 그리게 한다.
    @Binding var linkedMemoIDs: Set<UUID>
    let language: MapHomeLanguage
    let day: Date
    /// 판이 아는 개수(확인·일정·메모). 「내역」은 여기서 그날 받은 글을 센다.
    var counts: [LedgerMemoFilter: Int] = [:]
    /// 이동 요약 탭에서 하루 요약을 연다.
    var daySummary: String? = nil
    var onDaySummary: () -> Void = {}
    @State private var inboxCount = 0
    @Binding var expanded: Bool
    private var book: LedgerBook { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LedgerMemoTabs(filter: $filter, counts: counts.merging([.inbox: inboxCount]) { _, new in new }, language: language)
            if filter == .today || filter == .movement {
                VStack(alignment: .leading, spacing: 0) {
                    if filter == .today {
                        spendingPanel
                    } else {
                        let daySummary = daySummary ?? language.text("이동 기록 없음", "No movement recorded")
                        Button(action: onDaySummary) {
                            HStack(spacing: 6) {
                                Image(systemName: "sun.max.fill")
                                    .foregroundStyle(Color.tpAccent)
                                    .accessibilityHidden(true)
                                Text(daySummary).lineLimit(1).minimumScaleFactor(0.8).monospacedDigit()
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(11)), weight: .semibold))
                                    .foregroundStyle(Color.tpInk.opacity(0.55))
                                    .frame(width: 40)
                                    .accessibilityHidden(true)
                            }
                            .padding(.leading, 12)
                            .padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(language.text("하루 요약", "Day summary") + ", " + daySummary)
                        .accessibilityHint(language.text("누르면 하루 요약을 엽니다", "Opens the day summary"))
                        .accessibilityIdentifier("mapHomeDaySummaryBand")
                    }
                }
                .font(.tp(12, .medium))
                .foregroundStyle(Color.tpInk)
                .fixedSize(horizontal: false, vertical: true)
                .mapHomeGlass(in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
            }
            // 조용히 넣지 않은 결제는 「확인」 위에 띠로 모아 보인다(LRV1111A01, TDW1114A01).
            if filter == .check { LedgerReviewBand(language: language) }
        }
        .task {
            await book.load()
            publishLinkedIDs()
        }
        // 내역 개수는 날짜가 바뀌거나 탭을 바꿀 때만 다시 센다(지도 화면이 다시 그려질 때마다 읽지 않게).
        .task(id: "\(day.timeIntervalSince1970)|\(filter.rawValue)") {
            recountInbox()
        }
        // 「결제 아닌 알람 삭제」처럼 문자함이 바뀌면 배지를 바로 맞춘다(INB1123A02).
        .onReceive(NotificationCenter.default.publisher(for: PaymentInbox.didChange)) { _ in recountInbox() }
        .onChange(of: filter) { _, _ in if expanded { expanded = false } }
        .onChange(of: Calendar.current.startOfDay(for: day)) { _, _ in if expanded { expanded = false } }
        .onChange(of: book.entries) { _, _ in publishLinkedIDs() }
    }

    private func recountInbox() {
        let count = PaymentInbox.items().filter { Calendar.autoupdatingCurrent.isDate($0.receivedAt, inSameDayAs: day) }.count
        if count != inboxCount { inboxCount = count }
    }

    private func publishLinkedIDs() {
        let ids = Set(book.entries.compactMap(\.memoID))
        if ids != linkedMemoIDs { linkedMemoIDs = ids }
    }

    private func openLedger() {
        LedgerPresenter.shared.initialDay = day
        LedgerPresenter.shared.isPresented = true
    }

    private var spendingPanel: some View {
        let totals = book.mySpend(day: day)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    if expanded { openLedger() } else { withAnimation(.snappy) { expanded = true } }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "wonsign.circle.fill")
                            .foregroundStyle(Color.tpAccent)
                            .accessibilityHidden(true)
                        ViewThatFits(in: .horizontal) {
                            Text(summary(totals, compactDay: false, compactMonth: false))
                            Text(summary(totals, compactDay: false, compactMonth: true))
                            Text(summary(totals, compactDay: true, compactMonth: true)).minimumScaleFactor(0.7)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 10).frame(minHeight: TaptionMenuMetrics.minimumHitSize).contentShape(Rectangle())
                }
                .accessibilityIdentifier("memo-ledger-summary")
                Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.tp(13, .bold)).foregroundStyle(Color.tpAccent)
                        .frame(width: TaptionMenuMetrics.minimumHitSize, height: TaptionMenuMetrics.minimumHitSize)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(expanded ? language.text("입출금 접기", "Collapse transactions") : language.text("입출금 펼치기", "Expand transactions"))
                .accessibilityIdentifier("memo-ledger-expand")
            }
            if expanded {
                Divider()
                Button(action: openLedger) {
                    dailyBreakdown
                }
                .accessibilityIdentifier("memo-ledger-open")
            }
        }
        .buttonStyle(.plain)
    }

    static func dailyTransactions(_ entries: [LedgerEntry], day: Date, calendar: Calendar = .autoupdatingCurrent) -> [LedgerEntry] {
        guard let span = calendar.dateInterval(of: .day, for: day) else { return [] }
        return entries.filter {
            $0.canceledAt == nil && $0.transfer == nil && $0.occurredAt >= span.start && $0.occurredAt < span.end
        }.sorted { $0.occurredAt > $1.occurredAt }
    }

    struct DayBreakdown {
        struct Row {
            let entry: LedgerEntry
            let signedKRW: Double
            let isTrip: Bool
        }
        let income: Double
        let spent: Double
        let rows: [Row]
    }

    static func dayBreakdown(book: LedgerBook, day: Date, calendar: Calendar = .autoupdatingCurrent) -> DayBreakdown {
        var income = 0.0
        var spent = 0.0
        let rows = dailyTransactions(book.entries, day: day, calendar: calendar).compactMap { entry -> DayBreakdown.Row? in
            let isTrip = !book.isDaily(entry)
            let signed = isTrip
                ? LedgerDaySpending.myShareKRW(entry, book: book)
                : (entry.kind == .income ? -entry.countedKRW : entry.countedKRW)
            if isTrip && signed == 0 { return nil }
            if signed < 0 { income -= signed } else { spent += signed }
            return DayBreakdown.Row(entry: entry, signedKRW: signed, isTrip: isTrip)
        }
        return DayBreakdown(income: income, spent: spent, rows: rows)
    }

    private var dailyBreakdown: some View {
        let breakdown = Self.dayBreakdown(book: book, day: day)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                moneyColumn(language.text("입금", "In"), breakdown.income, Color.tpReferenceBlue)
                moneyColumn(language.text("출금", "Out"), breakdown.spent, Color.tpAccent)
            }
            Divider()
            if breakdown.rows.isEmpty {
                Text(language.text("입출금 내역 없음", "No transactions")).foregroundStyle(Color.tpSecondary)
            }
            ForEach(breakdown.rows.prefix(4), id: \.entry.id) { row in
                transactionRow(
                    row.entry.title,
                    amount: row.isTrip
                        ? LedgerMoney.text(abs(row.signedKRW), language: language)
                        : LedgerMoney.text(row.entry.amount, currency: row.entry.currency, language: language),
                    income: row.signedKRW < 0 || (row.signedKRW == 0 && row.entry.kind == .income)
                )
            }
            HStack {
                Text(language.text("가계부 전체 보기", "Open ledger"))
                Spacer()
                Image(systemName: "chevron.right")
            }.foregroundStyle(Color.tpSecondary).font(.tp(11, .semibold))
        }
        .monospacedDigit().padding(10).contentShape(Rectangle())
    }

    private func moneyColumn(_ title: String, _ value: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.tp(11, .medium)).foregroundStyle(Color.tpSecondary)
            Text(LedgerMoney.text(value, language: language)).font(.tp(13, .bold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func transactionRow(_ title: String, amount: String, income: Bool) -> some View {
        HStack {
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            Text((income ? "+" : "−") + amount).foregroundStyle(income ? Color.tpReferenceBlue : Color.tpAccent)
                .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
        }
    }

    private func summary(_ totals: (day: Double, month: Double), compactDay: Bool, compactMonth: Bool) -> String {
        let (today, month) = totals
        let dayLabel = Self.periodLabels(day: day, now: .now, language: language)
        let money: (Double, Bool) -> String = { $1 ? Self.compactWon($0, language: language) : LedgerMoney.text($0, language: language) }
        return "\(dayLabel.day) \(money(today, compactDay)) · \(dayLabel.month) \(money(month, compactMonth))"
    }

    /// 띠가 좁을 때 쓰는 짧은 금액: 1만 원 이상은 「90.5만원」·「1.55만원」·「₩15.5K」, 그 아래는 그대로(DEV1206S01).
    /// 소수 둘째 자리까지 보여 100원 단위 금액은 반올림 없이 그대로 읽힌다(대표 지시 2026-12-06).
    static func compactWon(_ amount: Double, language: MapHomeLanguage) -> String {
        let value = amount.rounded()
        guard abs(value) >= 10_000 else { return LedgerMoney.text(value, language: language) }
        func short(_ number: Double) -> String {
            let text = String(format: "%.2f", (number * 100).rounded() / 100)
            return text.replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        }
        // 숫자와 기호뿐이라 번역 표가 필요 없다: 한국어는 만 단위, 그 밖은 K·M.
        if language == .korean { return "\(short(value / 10_000))만원" }
        return abs(value) >= 1_000_000 ? "₩\(short(value / 1_000_000))M" : "₩\(short(value / 1_000))K"
    }

    /// 그날과 그 달에 실제로 쓴 돈. 이체(여행 경비·정산 반납)는 세지 않는다 — 세면 여행 지출이 두 번 들어간다(RVW1124A02).
    /// 기록을 한 번만 훑는다.
    static func expenseTotals(_ entries: [LedgerEntry], day: Date, calendar: Calendar = .autoupdatingCurrent) -> (day: Double, month: Double) {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        guard let month = calendar.dateInterval(of: .month, for: day) else { return (0, 0) }
        var today = 0.0, total = 0.0
        for entry in entries where entry.kind == .expense && entry.transfer == nil && entry.occurredAt >= month.start && entry.occurredAt < month.end {
            total += entry.countedKRW
            if entry.occurredAt >= dayStart, entry.occurredAt < dayEnd { today += entry.countedKRW }
        }
        return (today, total)
    }

    /// 오늘이면 「오늘 · 이번 달」, 다른 날이면 그 날짜와 그 달(대표 지시 2026-11-11, LDT1111A01).
    static func periodLabels(day: Date, now: Date, language: MapHomeLanguage, calendar: Calendar = .autoupdatingCurrent) -> (day: String, month: String) {
        let sameMonth = calendar.isDate(day, equalTo: now, toGranularity: .month)
        let dayText = calendar.isDate(day, inSameDayAs: now)
            ? language.text("오늘", "Today")
            : day.formatted(.dateTime.month(.abbreviated).day().locale(language.locale))
        let monthText = sameMonth
            ? language.text("이번 달", "This month")
            : day.formatted(.dateTime.month(.wide).locale(language.locale))
        return (dayText, monthText)
    }
}

/// 메모 카드와 같은 모양의 가계부 기록 한 줄: 동그란 아이콘과 공통 목록 글자.
struct LedgerMemoCard: View {
    let entry: LedgerEntry
    let language: MapHomeLanguage

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let toll = LedgerToll.kind(for: entry) {
                LedgerTollIcon(toll: toll, size: 24).frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: entry.category.symbol)
                    .font(.system(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                    .foregroundStyle(Color.tpAccent)
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.9), in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title)
                    .font(TaptionListText.title())
                    .foregroundStyle(Color.tpInk)
                    .lineLimit(2)
                // 취소된 결제는 줄을 긋고 합계에서 뺀다(LCN1111A01).
                Text((entry.kind == .expense ? "−" : "+") + LedgerMoney.text(entry.amount, currency: entry.currency, language: language)
                     + (entry.canceledAt == nil ? "" : " · " + language.text("취소됨", "Canceled")))
                    .font(TaptionListText.detail())
                    .strikethrough(entry.canceledAt != nil)
                    .foregroundStyle(entry.canceledAt != nil ? Color.tpSecondary : entry.kind == .expense ? Color.tpAccent : Color.green)
                Text("\(entry.occurredAt.formatted(date: .omitted, time: .shortened)) · \(entry.category.title(language))")
                    .font(TaptionListText.detail())
                    .foregroundStyle(Color.tpSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .mapHomeGlass(in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        .contentShape(Rectangle())
    }
}

extension MapHomeView {
    /// 「메모」로 거르면 가계부에 이어진 메모는 뺀다. 이어진 메모 id는 머리 줄이 바뀔 때만 넘겨 준다
    /// (지도 화면이 장부를 직접 지켜보면 장부가 바뀔 때마다 지도 전체가 다시 그려진다, 리뷰).
    var panelMemos: [ActionMemo] {
        memoLedgerFilter == .memos ? queuedMemos.filter { !memoLedgerLinkedIDs.contains($0.id) } : queuedMemos
    }
}

/// 가계부에 이어진 메모 카드의 금액. 장부를 이 작은 뷰만 지켜본다.
struct LedgerMemoBadge: View {
    let memoID: UUID
    let language: MapHomeLanguage

    var body: some View {
        if let entry = LedgerBook.shared.entry(forMemo: memoID) {
            Text((entry.kind == .expense ? "−" : "+") + LedgerMoney.text(entry.amount, currency: entry.currency, language: language))
                .font(.tp(11, .semibold))
                .foregroundStyle(Color.tpAccent)
        }
    }
}

/// 하루 지출 카운터(SPD1111A01, 대표 지시 2026-11-11). 그날 가계부 지출을 재생·핸들 시각까지 더한다.
/// 금액은 위쪽 지출 띠(`LedgerBook.mySpend`)와 같은 「내 몫」 기준: 일상 지출은 그대로, 여행 기록은 내 몫만(DEV1206S01).
@MainActor
enum LedgerDaySpending {
    private static weak var cachedBook: LedgerBook?
    private static var cachedRevision = -1
    private static var shares: [UUID: Double] = [:]

    /// 기록 하나가 그날 지출에 더하는 내 몫(원). 일상 지출은 금액 그대로, 여행 기록은 나눈 내 몫(환불은 −), 나머지는 0.
    static func myShareKRW(_ entry: LedgerEntry, book: LedgerBook = .shared) -> Double {
        guard entry.transfer == nil else { return 0 }
        if book.isDaily(entry) { return entry.kind == .expense ? entry.countedKRW : 0 }
        if cachedBook !== book || cachedRevision != book.revision {
            shares = LedgerTripRollups.shares(trips: book.trips, entries: book.entries)
            cachedBook = book
            cachedRevision = book.revision
        }
        if let share = shares[entry.id] { return share }
        guard let tripID = entry.tripID, let trip = book.trip(tripID) else { return 0 }
        return LedgerTripRollups.myShareKRW(entry, trip: trip, entries: book.entries)
    }

    /// 상세 목록에 보일 그날 순지출 기록. 내 몫이 있는 여행 환불도 포함한다.
    static func entries(day: Date, cutoff: Date, calendar: Calendar = MapHomeGrowthPolicy.localCalendar, book: LedgerBook = .shared) -> [LedgerEntry] {
        if !book.isLoaded { Task { await book.load() } }
        // 실제로 쓴 돈만: 일상↔여행 짝 기록(예산 이체·정산)은 뺀다(LED1111A05).
        return book.entries(on: day, calendar: calendar).filter {
            $0.transfer == nil && $0.occurredAt <= cutoff && myShareKRW($0, book: book) != 0
        }
    }
    /// 그날 수입: 일상 수입만(여행 이체·친구에게 받은 여행 경비는 뺀다).
    static func income(day: Date, calendar: Calendar = MapHomeGrowthPolicy.localCalendar, book: LedgerBook = .shared) -> Double {
        LedgerBook.total(book.entries(on: day, calendar: calendar).filter { $0.kind == .income && $0.transfer == nil && book.isDaily($0) }, .income)
    }

    /// 달력용 한 달 날짜별 수입·지출(원). 지출은 실제로 쓴 내 몫(이체 제외, 여행 기록은 내 몫만, DEV1206S01).
    static func monthTotals(month: Date, calendar: Calendar = MapHomeGrowthPolicy.localCalendar, book: LedgerBook = .shared) -> [Date: (income: Double, expense: Double)] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [:] }
        var result: [Date: (income: Double, expense: Double)] = [:]
        for entry in book.entries where entry.transfer == nil && entry.occurredAt >= interval.start && entry.occurredAt < interval.end {
            let day = calendar.startOfDay(for: entry.occurredAt)
            var value = result[day] ?? (0, 0)
            // 일상 기록은 그대로, 여행 기록은 내 몫(환불은 −)을 지출에 더해 위 띠·하루 카운터와 같은 값이 되게 한다.
            if book.isDaily(entry) {
                if entry.kind == .expense { value.expense += entry.countedKRW } else { value.income += entry.countedKRW }
            } else {
                value.expense += myShareKRW(entry, book: book)
            }
            result[day] = value
        }
        return result.mapValues { (income: $0.income, expense: max(0, $0.expense)) }
    }

    /// 그 시각까지 쓴 내 몫. 여행 환불(−)도 더해, 하루 끝에서는 `LedgerBook.mySpend`의 그날 값과 같다.
    static func total(day: Date, cutoff: Date, calendar: Calendar = MapHomeGrowthPolicy.localCalendar, book: LedgerBook = .shared) -> Double {
        if !book.isLoaded { Task { await book.load() } }
        let sum = book.entries(on: day, calendar: calendar)
            .filter { $0.occurredAt <= cutoff }
            .reduce(0) { $0 + myShareKRW($1, book: book) }
        return max(0, sum)
    }

    /// 카운터를 누르면 뜨는 상세: 그날 지출을 시각순으로, 분류별 합계와 함께.
    static func detail(day: Date, cutoff: Date, total: String, language: MapHomeLanguage,
                       calendar: Calendar = MapHomeGrowthPolicy.localCalendar, book: LedgerBook = .shared) -> MapHomeCounterDetailContent {
        let list = entries(day: day, cutoff: cutoff, calendar: calendar, book: book).sorted { $0.occurredAt < $1.occurredAt }
        let shares = list.map { myShareKRW($0, book: book) }
        let rows = zip(list, shares).enumerated().map { index, pair in
            let (entry, share) = pair
            // 여행에서 나눠 낸 기록은 합계와 맞게 내 몫을 보인다(원래 금액은 가계부 여행 장부에 있다).
            let isSplit = !book.isDaily(entry) && abs(share - entry.countedKRW) >= 1
            return MapHomeCounterDetailContent.Row(
                id: index, title: entry.title,
                subtitle: "\(MapHomeCounterDetailBuilder.timeText(entry.occurredAt)) · \(entry.category.title(language))",
                value: isSplit ? LedgerMoney.text(share, language: language) : LedgerMoney.text(entry.amount, currency: entry.currency, language: language)
            )
        }
        let byCategory = Dictionary(grouping: zip(list, shares), by: { $0.0.category })
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.1 }) }.sorted { $0.1 > $1.1 }
        let positiveTotal = byCategory.reduce(0.0) { $0 + max(0, $1.1) }
        let categoryRows = byCategory.enumerated().map { index, item in
            MapHomeCounterDetailContent.Row(
                id: index, title: item.0.title(language), subtitle: nil,
                value: LedgerMoney.text(item.1, language: language),
                share: item.1 > 0 && positiveTotal > 0 ? item.1 / positiveTotal : nil
            )
        }
        var hourly = Array(repeating: 0.0, count: 24)
        for (entry, share) in zip(list, shares) { hourly[min(23, max(0, calendar.component(.hour, from: entry.occurredAt)))] += share }
        let peak = hourly.max() ?? 0
        return MapHomeCounterDetailContent(
            systemImage: MapHomeCounterKind.spending.systemImage,
            title: language.text("하루 지출", "Daily spending"),
            value: total,
            sections: list.isEmpty ? [] : [
                .init(id: 0, title: language.text("분류별", "By category"), rows: categoryRows),
                .init(id: 1, title: language.text("시간순", "By time"), rows: rows),
            ],
            note: list.isEmpty ? language.text("그날 지출이 없어요. 메모에 「커피 4500」처럼 쓰면 들어가요.", "No spending that day. Write a memo like \"Coffee 4500\" to add one.") : nil,
            caption: language.text("\(list.count)건", "\(list.count) entries"),
            hourly: peak > 0 ? hourly.map { max(0, $0) / peak } : []
        )
    }
}

/// 할 일 목록 패널의 한 줄(TDP1113A01). 「전체」는 메모·일정·앱 계획·지출을 한 줄로 섞는다.
enum MapHomeTodoPanelRow: Identifiable, Equatable {
    case memo(ActionMemo)
    case event(CalendarRecord)
    case plan(PlanRecord)
    case expense(LedgerEntry)

    var id: String {
        switch self {
        case .memo(let memo): "memo-\(memo.id.uuidString)"
        case .event(let event): "event-\(event.id)"
        case .plan(let plan): "plan-\(plan.id.uuidString)"
        case .expense(let entry): "expense-\(entry.id.uuidString)"
        }
    }

    /// 시각이 없는 것(시각 없는 메모·종일 일정)은 맨 위에 둔다.
    var isUntimed: Bool {
        switch self {
        case .memo(let memo): memo.isTimeless == true
        case .event(let event): event.isAllDay
        case .plan, .expense: false
        }
    }

    var date: Date {
        switch self {
        case .memo(let memo): memo.isTimeless == true ? memo.createdAt : memo.occurredAt
        case .event(let event): event.span.start
        case .plan(let plan): plan.span.start
        case .expense(let entry): entry.occurredAt
        }
    }

    /// 시각 없는 것이 위, 그다음 시각 순. 같은 시각은 들어온 순서를 지킨다.
    static func ordered(_ rows: [MapHomeTodoPanelRow]) -> [MapHomeTodoPanelRow] {
        rows.enumerated().sorted { lhs, rhs in
            if lhs.element.isUntimed != rhs.element.isUntimed { return lhs.element.isUntimed }
            if lhs.element.date != rhs.element.date { return lhs.element.date < rhs.element.date }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// 「일정」에 보일 앱 계획. 달력에서 가져온 계획은 달력 일정과 겹치므로 뺀다.
    static func plans(_ plans: [PlanRecord], on day: Date, calendar: Calendar = .autoupdatingCurrent) -> [PlanRecord] {
        plans
            .filter { $0.externalEventID == nil && calendar.isDate($0.span.start, inSameDayAs: day) }
            .sorted { $0.span.start < $1.span.start }
    }
}

/// 앱 계획·달력 일정 한 줄. 메모 카드와 같은 모양이다.
struct MapHomeTodoScheduleCard: View {
    let systemImage: String
    let title: String
    let time: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                .foregroundStyle(Color.tpReferenceBlue)
                .frame(width: 26, height: 26)
                .background(Color.white.opacity(0.9), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.tp(13, .medium))
                    .foregroundStyle(Color.tpInk)
                    .lineLimit(2)
                Text(time)
                    .font(.tp(11, .regular))
                    .foregroundStyle(Color.tpSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .mapHomeGlass(in: RoundedRectangle(cornerRadius: TaptionCorner.medium, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    static func time(_ span: TimeSpan, allDay: Bool, language: MapHomeLanguage) -> String {
        if allDay { return language.text("종일", "All day") }
        return "\(span.start.formatted(date: .omitted, time: .shortened)) – \(span.end.formatted(date: .omitted, time: .shortened))"
    }
}
