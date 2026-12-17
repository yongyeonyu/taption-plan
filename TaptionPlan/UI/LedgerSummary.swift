import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// 지출 요약(LED1111A05): 하루 카드 화면의 둘째 탭. 하루·주·달(여행 중이면 이 여행 전체)을 가계부 양식 표로 보이고,
/// 같은 표를 진짜 엑셀(.xlsx)과 세로 이미지로 내보낸다.
enum LedgerSummaryPeriod: String, CaseIterable, Identifiable {
    case day, week, month, trip
    var id: String { rawValue }

    func title(_ language: MapHomeLanguage) -> String {
        switch self {
        case .day: language.text("하루", "Day")
        case .week: language.text("주", "Week")
        case .month: language.text("달", "Month")
        case .trip: language.text("여행", "Trip")
        }
    }
}

struct LedgerSummary: Equatable {
    var title: String
    var rangeText: String
    var entries: [LedgerEntry]
    /// 이월잔액(여행은 0에서 시작하고 첫 줄이 「경비 받음」).
    var carryOver: Double
    var income: Double
    var expense: Double
    /// 달 예산(달 요약일 때만).
    var budget: Double?
    /// 여행이면 내 기준 대차대조.
    var trip: LedgerTrip?
    var sheet: LedgerTripSheet?

    var balance: Double { carryOver + income - expense }

    @MainActor
    func rows(_ language: MapHomeLanguage) -> [LedgerStandard.Row] { LedgerStandard.rows(entries, carryOver: carryOver, language: language) }

    @MainActor
    func byCategory(_ language: MapHomeLanguage) -> [(String, Double)] { LedgerStandard.byCategory(entries, language: language) }

    @MainActor
    static func make(_ period: LedgerSummaryPeriod, day: Date, book: LedgerBook = .shared, language: MapHomeLanguage,
                     calendar: Calendar = .autoupdatingCurrent) -> LedgerSummary {
        let format = Date.FormatStyle(date: .abbreviated, time: .omitted)
        if period == .trip, let trip = book.trips.first(where: { $0.start <= day.addingTimeInterval(86_399) && calendar.startOfDay(for: $0.end).addingTimeInterval(86_400) > day }) {
            let entries = book.tripEntries(trip.id).sorted { $0.occurredAt < $1.occurredAt }
            return summary(title: language.text("\(trip.name) 여행 가계부", "\(trip.name) trip ledger"),
                           range: "\(trip.start.formatted(format)) – \(trip.end.formatted(format))", entries: entries, carryOver: 0,
                           budget: nil, trip: trip, sheet: LedgerTripMath.sheet(trip, entries: book.entries))
        }
        let start: Date, end: Date
        switch period {
        case .day, .trip:
            start = calendar.startOfDay(for: day); end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        case .week:
            let interval = calendar.dateInterval(of: .weekOfYear, for: day)
            start = interval?.start ?? calendar.startOfDay(for: day); end = interval?.end ?? start
        case .month:
            let interval = calendar.dateInterval(of: .month, for: day)
            start = interval?.start ?? calendar.startOfDay(for: day); end = interval?.end ?? start
        }
        // 여행에서 쓴 돈은 그 기간의 여행별 한 줄로 넣는다(LTR1204A01).
        // 상단 지출·수입 합계는 홈 지출 띠(`LedgerBook.mySpend`)·가계부 달 화면(`LedgerMonthSummary`)·카운터(`LedgerDaySpending`)와 같이
        // 일상 지출 + 여행 내 몫 순합(환불 차감, 0원 하한)으로 맞춘다.
        let daily = book.dailyEntries.filter { $0.occurredAt >= start && $0.occurredAt < end }
        let rollups = book.tripRollups(from: start, to: end).filter { $0.amountKRW != 0 }
        let entries = (daily + rollups.map { $0.summaryEntry(language) })
            .sorted { $0.occurredAt < $1.occurredAt }
        let dailyIncome = LedgerBook.total(daily, .income)
        let netExpense = max(0, LedgerBook.total(daily, .expense) + rollups.reduce(0) { $0 + $1.amountKRW })
        let last = end.addingTimeInterval(-1)
        let range = period == .day ? start.formatted(format) : "\(start.formatted(format)) – \(last.formatted(format))"
        let budget = period == .month ? book.budget(for: LedgerBook.monthKey(start, calendar: calendar))?.amountKRW : nil
        return summary(title: language.text("가계부", "Household ledger"), range: range, entries: entries,
                       carryOver: book.carryOver(before: start), budget: budget, trip: nil, sheet: nil,
                       overrideIncome: dailyIncome, overrideExpense: netExpense)
    }

    private static func summary(title: String, range: String, entries: [LedgerEntry], carryOver: Double, budget: Double?,
                                trip: LedgerTrip?, sheet: LedgerTripSheet?,
                                overrideIncome: Double? = nil, overrideExpense: Double? = nil) -> LedgerSummary {
        LedgerSummary(
            title: title, rangeText: range, entries: entries, carryOver: carryOver,
            income: overrideIncome ?? entries.filter { $0.kind == .income }.reduce(0) { $0 + $1.countedKRW },
            expense: overrideExpense ?? entries.filter { $0.kind == .expense }.reduce(0) { $0 + $1.countedKRW },
            budget: budget, trip: trip, sheet: sheet
        )
    }

    /// 표준 가계부 엑셀(LED1111A07): 제목·기간, 요약(이월·수입·지출·잔액·예산), 내역(일자|구분|항목|적요|수입|지출|잔액|비고)
    /// 이월잔액 줄에서 잔액 수식이 이어지고, 합계(SUM)·항목별 지출(SUMIF·비율), 여행이면 대차대조·정산.
    @MainActor
    func xlsx(language: MapHomeLanguage, calendar: Calendar = .autoupdatingCurrent) -> Data {
        typealias C = LedgerXLSX.Cell
        var sheet = LedgerXLSX(sheetName: title, widths: [17, 7, 12, 24, 13, 13, 14, 30])
        sheet.add([C(value: .text("BOKKI \(title)"), style: .title)])
        sheet.add([C(value: .text(rangeText), style: .note)])
        sheet.add([])
        let summaryLine: [(String, Double)] = [
            (language.text("이월잔액", "Carried over"), carryOver), (language.text("수입", "Income"), income),
            (language.text("지출", "Expense"), expense), (language.text("잔액", "Balance"), balance),
        ] + (budget.map { [(language.text("예산", "Budget"), $0), (language.text("예산 남음", "Budget left"), $0 - expense)] } ?? [])
        sheet.add(summaryLine.map { C(value: .text($0.0), style: .header) })
        sheet.add(summaryLine.map { C(value: .number($0.1), style: .moneyBold) })
        sheet.add([])
        sheet.add(LedgerStandard.header(language).map { C(value: .text($0), style: .header) })
        let carryRow = sheet.rows.count + 1
        sheet.add([C(value: .text(language.text("이월잔액", "Carried over")), style: .bold), C(value: .empty), C(value: .empty), C(value: .empty),
                   C(value: .empty), C(value: .empty), C(value: .number(carryOver), style: .moneyBold)])
        let first = carryRow + 1
        for row in rows(language) {
            let r = sheet.rows.count + 1
            sheet.add([
                C(value: .text(LedgerStandard.dateText(row.date, calendar: calendar))),
                C(value: .text(row.isIncome ? language.text("수입", "Income") : language.text("지출", "Expense"))),
                C(value: .text(row.category)), C(value: .text(row.memo)),
                row.isIncome ? C(value: .number(row.amount), style: .money) : C(value: .empty),
                row.isIncome ? C(value: .empty) : C(value: .number(row.amount), style: .money),
                C(value: .formula("G\(r - 1)+E\(r)-F\(r)", cached: row.balance), style: .money),
                C(value: .text(row.note)),
            ])
        }
        let last = max(first, sheet.rows.count)
        if sheet.rows.count < first {
            // 줄이 없으면 합계 줄이 `first`행에 놓여 SUM이 자기 칸을 가리킨다(순환 참조). 0과 이월 잔액을 그대로 쓴다(RVW1124A02).
            sheet.add([C(value: .text(language.text("합계", "Total")), style: .bold), C(value: .empty), C(value: .empty), C(value: .empty),
                       C(value: .number(0), style: .moneyBold), C(value: .number(0), style: .moneyBold),
                       C(value: .formula("G\(carryRow)", cached: balance), style: .moneyBold)])
        } else {
            let rowIncome = entries.filter { $0.kind == .income }.reduce(0) { $0 + $1.countedKRW }
            let rowExpense = entries.filter { $0.kind == .expense }.reduce(0) { $0 + $1.countedKRW }
            sheet.add([C(value: .text(language.text("합계", "Total")), style: .bold), C(value: .empty), C(value: .empty), C(value: .empty),
                       C(value: .formula("SUM(E\(first):E\(last))", cached: rowIncome), style: .moneyBold),
                       C(value: .formula("SUM(F\(first):F\(last))", cached: rowExpense), style: .moneyBold),
                       C(value: .formula("G\(carryRow)+SUM(E\(first):E\(last))-SUM(F\(first):F\(last))", cached: carryOver + rowIncome - rowExpense), style: .moneyBold)])
        }
        sheet.add([])
        sheet.add([C(value: .text(language.text("항목별 지출", "Spending by category")), style: .header),
                   C(value: .text(language.text("지출", "Expense")), style: .header), C(value: .text(language.text("비율", "Share")), style: .header)])
        let categories = byCategory(language)
        let spent = max(1, categories.reduce(0) { $0 + $1.1 })
        for (name, total) in categories {
            sheet.add([C(value: .text(name)),
                       C(value: .formula("SUMIFS(F\(first):F\(last),C\(first):C\(last),\"\(name.replacingOccurrences(of: "\"", with: ""))\",H\(first):H\(last),\"<>*\(language.text("여행 이체", "Trip transfer"))*\")", cached: total), style: .money),
                       C(value: .text(String(format: "%.1f%%", total / spent * 100)))])
        }
        if let trip, let tripSheet = self.sheet {
            sheet.add([])
            sheet.add([C(value: .text(language.text("대차대조(내 기준)", "Balance (for me)")), style: .header), C(value: .text(language.text("금액", "Amount")), style: .header)])
            for (title, value) in Self.balanceLines(tripSheet, language: language) {
                sheet.add([C(value: .text(title)), C(value: .number(value), style: .money)])
            }
            sheet.add([])
            sheet.add([C(value: .text(language.text("정산", "Settle up")), style: .header), C(value: .text(language.text("금액", "Amount")), style: .header)])
            for transfer in tripSheet.transfers {
                let from = LedgerName.display(transfer.from, language), to = LedgerName.display(transfer.to, language)
                sheet.add([C(value: .text("\(from) → \(to)")), C(value: .number(transfer.amountKRW), style: .money)])
            }
            if !trip.members.isEmpty {
                sheet.add([C(value: .text(language.text("함께 간 사람: ", "With: ") + trip.members.joined(separator: ", ")), style: .note)])
            }
        }
        return sheet.data()
    }

    @MainActor
    static func splitText(_ entry: LedgerEntry, language: MapHomeLanguage) -> String {
        guard entry.tripID != nil, entry.transfer == nil else { return entry.payer ?? "" }
        guard entry.kind == .expense else {
            return entry.payer.map { language.text("\($0)에게 받음", "from \($0)") } ?? ""
        }
        let payer = LedgerName.display(entry.payer ?? LedgerTrip.me, language)
        if let mode = entry.splitMode, mode != .even, let weights = entry.shareWeights, !weights.isEmpty {
            let names = entry.effectiveShareNames ?? weights.keys.sorted()
            let parts: [String] = names.compactMap { name in
                guard let value = weights[name] else { return nil }
                let label = LedgerName.display(name, language)
                switch mode {
                case .even: return nil
                case .percent: return "\(label) \(LedgerEntryForm.plain(value))%"
                case .exact: return "\(label) \(LedgerMoney.text(value, currency: entry.currency, language: language))"
                }
            }
            if !parts.isEmpty { return "\(payer) · " + parts.joined(separator: "·") }
        }
        guard let names = entry.effectiveShareNames else { return language.text("\(payer) · 다 같이", "\(payer) · everyone") }
        return "\(payer) · " + names.map { LedgerName.display($0, language) }.joined(separator: "·")
    }

    static func balanceLines(_ sheet: LedgerTripSheet, language: MapHomeLanguage) -> [(String, Double)] {
        var lines: [(String, Double)] = [
            (language.text("일상에서 받은 예산", "Budget from daily"), sheet.budget),
            (language.text("내가 낸 돈", "I paid"), -sheet.myPaid),
            (language.text("지금 남은 돈", "Cash left now"), sheet.cashLeft),
            (language.text("다 같이 쓴 돈", "Spent together"), sheet.sharedTotal),
            (language.text("내 몫", "My share"), sheet.myCost),
        ]
        if sheet.settled > 0 { lines.insert((language.text("추가 경비 받음", "Extra budget received"), sheet.settled), at: 1) }
        if sheet.settled < 0 { lines.insert((language.text("정산 반납", "Returned to daily"), sheet.settled), at: 1) }
        if sheet.otherIncome > 0 { lines.insert((language.text("그 밖의 수입", "Other income"), sheet.otherIncome), at: 1) }
        if sheet.receivedFromOthers > 0 { lines.insert((language.text("친구에게 미리 받은 돈", "Collected from friends"), sheet.receivedFromOthers), at: 1) }
        for transfer in sheet.mine {
            if transfer.to == LedgerTrip.me {
                lines.append((language.text("\(transfer.from)에게 받을 돈", "From \(transfer.from)"), transfer.amountKRW))
            } else {
                lines.append((language.text("\(transfer.to)에게 줄 돈", "To \(transfer.to)"), -transfer.amountKRW))
            }
        }
        lines.append((sheet.leftover >= 0 ? language.text("정산 뒤 일상으로 돌아갈 돈", "Back to daily after settling") : language.text("일상에서 더 보낼 돈", "More from daily"), sheet.leftover))
        return lines
    }
}

/// 엑셀 파일. 공유를 누를 때 만든다.
struct LedgerXLSXFile: Transferable {
    let name: String
    /// 공유를 누를 때만 엑셀을 만든다(리뷰).
    let make: @MainActor @Sendable () -> Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType("org.openxmlformats.spreadsheetml.sheet") ?? .data) { file in
            let data = await file.make()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.name)
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// 표준 가계부 표(화면·이미지 공용, LED1111A07). 엑셀과 같은 순서: 요약 → 이월 → 내역 → 합계 → 항목별 → (여행) 대차대조.
struct LedgerSummaryTable: View {
    let summary: LedgerSummary
    let language: MapHomeLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("BOKKI \(summary.title)").font(.taptionFixed(size: 20, weight: .bold))
                Text(summary.rangeText).font(.taptionFixed(size: 12)).foregroundStyle(Color.tpSecondary)
            }
            HStack {
                total(language.text("이월잔액", "Carried over"), summary.carryOver, Color.tpInk)
                total(language.text("수입", "Income"), summary.income, .green)
                total(language.text("지출", "Expense"), summary.expense, Color.tpDanger)
                total(language.text("잔액", "Balance"), summary.balance, summary.balance < 0 ? Color.tpDanger : Color.tpInk)
            }
            if let budget = summary.budget {
                Text(language.text("예산 \(LedgerMoney.text(budget, language: language)) · 남음 \(LedgerMoney.text(budget - summary.expense, language: language))",
                                   "Budget \(LedgerMoney.text(budget, language: language)) · left \(LedgerMoney.text(budget - summary.expense, language: language))"))
                    .font(.taptionFixed(size: 12)).foregroundStyle(budget - summary.expense < 0 ? Color.tpDanger : Color.tpSecondary)
            }
            Divider()
            HStack(spacing: 6) {
                Text(language.text("일자", "Date")).frame(width: 58, alignment: .leading)
                Text(language.text("항목·적요", "Category · description"))
                Spacer()
                Text(language.text("수입/지출", "In/Out")).frame(width: 82, alignment: .trailing)
                Text(language.text("잔액", "Balance")).frame(width: 82, alignment: .trailing)
            }
            .font(.taptionFixed(size: 11, weight: .semibold)).foregroundStyle(Color.tpSecondary)
            HStack(spacing: 6) {
                Text(language.text("이월잔액", "Carried over")).font(.taptionFixed(size: 12, weight: .medium))
                Spacer()
                Text(LedgerMoney.text(summary.carryOver, language: language)).monospacedDigit().frame(width: 82, alignment: .trailing)
            }
            .font(.taptionFixed(size: 12))
            ForEach(Array(summary.rows(language).enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 6) {
                    Text(row.date.formatted(.dateTime.month(.defaultDigits).day().hour().minute())).foregroundStyle(Color.tpSecondary).frame(width: 58, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(row.category) · \(row.memo)").lineLimit(1)
                        if !row.note.isEmpty { Text(row.note).font(.taptionFixed(size: 10)).foregroundStyle(Color.tpSecondary).lineLimit(1) }
                    }
                    Spacer(minLength: 4)
                    Text((row.isIncome ? "+" : "−") + LedgerMoney.text(row.amount, language: language))
                        .monospacedDigit().foregroundStyle(row.isIncome ? .green : Color.tpInk).frame(width: 82, alignment: .trailing)
                    Text(LedgerMoney.text(row.balance, language: language)).monospacedDigit().foregroundStyle(Color.tpSecondary).frame(width: 82, alignment: .trailing)
                }
                .font(.taptionFixed(size: 12))
            }
            if summary.entries.isEmpty {
                Text(language.text("이 기간에는 기록이 없어요.", "No entries in this period.")).font(.taptionFixed(size: 12)).foregroundStyle(Color.tpSecondary)
            }
            let categories = summary.byCategory(language)
            if !categories.isEmpty {
                Divider()
                Text(language.text("항목별 지출", "Spending by category")).font(.taptionFixed(size: 13, weight: .semibold))
                let spent = max(1, categories.reduce(0) { $0 + $1.1 })
                ForEach(Array(categories.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 8) {
                        Text(item.0).frame(width: 78, alignment: .leading)
                        GeometryReader { proxy in
                            Capsule().fill(Color.tpAccent.opacity(0.35)).frame(width: max(4, proxy.size.width * item.1 / spent))
                        }
                        .frame(height: 8)
                        Text(String(format: "%.0f%%", item.1 / spent * 100)).frame(width: 36, alignment: .trailing).foregroundStyle(Color.tpSecondary)
                        Text(LedgerMoney.text(item.1, language: language)).monospacedDigit().frame(width: 86, alignment: .trailing)
                    }
                    .font(.taptionFixed(size: 12))
                }
            }
            if let sheet = summary.sheet {
                Divider()
                Text(language.text("대차대조(내 기준)", "Balance (for me)")).font(.taptionFixed(size: 13, weight: .semibold))
                ForEach(Array(LedgerSummary.balanceLines(sheet, language: language).enumerated()), id: \.offset) { _, line in
                    HStack {
                        Text(line.0)
                        Spacer()
                        Text((line.1 > 0 ? "+" : "") + LedgerMoney.text(line.1, language: language)).monospacedDigit()
                            .foregroundStyle(line.1 < 0 ? Color.tpDanger : Color.tpInk)
                    }
                    .font(.taptionFixed(size: 12))
                }
            }
        }
        .padding(18)
        .background(Color.tpCard, in: RoundedRectangle(cornerRadius: TaptionCorner.large, style: .continuous))
    }

    private func total(_ title: String, _ value: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.taptionFixed(size: 11)).foregroundStyle(Color.tpSecondary)
            Text(LedgerMoney.text(value, language: language)).font(.taptionFixed(size: 14, weight: .semibold)).foregroundStyle(color)
                .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 하루 카드 화면의 「지출 요약」 탭 내용.
struct LedgerSummaryPanel: View {
    let day: Date
    let language: MapHomeLanguage
    @State private var period: LedgerSummaryPeriod = .day
    @State private var imageURL: URL?
    @State private var message: String?
    private var book: LedgerBook { .shared }

    private var periods: [LedgerSummaryPeriod] {
        let inTrip = book.trips.contains { $0.start <= day.addingTimeInterval(86_399) && Calendar.autoupdatingCurrent.startOfDay(for: $0.end).addingTimeInterval(86_400) > day }
        return LedgerSummaryPeriod.allCases.filter { $0 != .trip || inTrip }
    }

    var body: some View {
        let summary = LedgerSummary.make(period, day: day, language: language)
        VStack(spacing: 14) {
            Picker("", selection: $period) {
                ForEach(periods) { Text($0.title(language)).tag($0) }
            }
            .pickerStyle(.segmented)
            LedgerSummaryTable(summary: summary, language: language)
            HStack(spacing: 12) {
                ShareLink(item: LedgerXLSXFile(name: "BOKKI-\(fileStem(summary)).xlsx") { [summary, language] in summary.xlsx(language: language) },
                          preview: SharePreview(language.text("가계부 엑셀", "Ledger spreadsheet"))) {
                    Label(language.text("엑셀", "Excel"), systemImage: "tablecells").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Button { shareImage(summary) } label: {
                    Label(language.text("이미지", "Image"), systemImage: "photo").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.tpAccent)
            }
            if let message { Text(message).font(.taptionStyle(.footnote)).foregroundStyle(Color.tpAccent) }
        }
        .task { await book.load(); await book.syncEndedTrips() }
        .sheet(item: $imageURL) { url in MapHomeShareSheet(url: url) }
    }

    private func fileStem(_ summary: LedgerSummary) -> String {
        let format = DateFormatter()
        format.dateFormat = "yyyyMMdd"
        return "\(period.rawValue)-\(format.string(from: day))"
    }

    /// 표를 그대로 세로 이미지로(앱 글꼴, 3배 해상도).
    private func shareImage(_ summary: LedgerSummary) {
        let renderer = ImageRenderer(content: LedgerSummaryTable(summary: summary, language: language).frame(width: 390).background(Color.tpBackground))
        renderer.scale = 3
        guard let image = renderer.uiImage, let data = image.pngData() else {
            message = language.text("이미지를 만들지 못했어요.", "Couldn't make the image.")
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BOKKI-\(fileStem(summary)).png")
        do {
            try data.write(to: url, options: .atomic)
            imageURL = url
        } catch {
            message = language.text("이미지를 만들지 못했어요.", "Couldn't make the image.")
        }
    }
}

/// 여행 정산 공유 글·PNG 카드 생성(U7, TRP1215A06).
@MainActor
enum LedgerTripSettlementShare {
    static func dateRange(_ trip: LedgerTrip) -> String {
        let format = Date.FormatStyle(date: .abbreviated, time: .omitted)
        return "\(trip.start.formatted(format)) – \(trip.end.formatted(format))"
    }

    static func text(
        trip: LedgerTrip,
        sheet: LedgerTripSheet,
        missingRateCount: Int,
        language: MapHomeLanguage
    ) -> String {
        let missingNote: String? = missingRateCount > 0
            ? language.text("환율을 몰라 빠진 지출 \(missingRateCount)건", "\(missingRateCount) expenses missing exchange rate")
            : nil
        let labels = LedgerSettlementShareText.Labels(
            titleSuffix: language.text("정산", "Settle up"),
            sharedTotalLabel: language.text("다 같이 쓴 돈", "Spent together"),
            myShareLabel: language.text("내 몫", "My share"),
            nothingToSettle: language.text("주고받을 돈이 없어요.", "Nothing to settle."),
            checkedTag: language.text("송금 완료", "Paid"),
            amountChangedTag: language.text("금액 바뀜", "Amount changed"),
            missingRateNote: missingNote,
            footer: language.text("BOKKI Plan에서 계산했어요.", "Calculated with BOKKI Plan."),
            useKoreanParticles: language == .korean
        )
        return LedgerSettlementShareText.build(
            trip: trip,
            sheet: sheet,
            dateRange: dateRange(trip),
            displayName: { LedgerName.display($0, language) },
            formatKRW: { LedgerMoney.text($0, language: language) },
            labels: labels
        )
    }

    /// 정산표 PNG 카드(앱 글꼴, 3배 해상도)를 임시 파일로 만든다.
    static func renderCardPNG(
        trip: LedgerTrip,
        sheet: LedgerTripSheet,
        missingRateCount: Int,
        language: MapHomeLanguage
    ) -> URL? {
        let card = LedgerTripSettlementCard(
            trip: trip, sheet: sheet, missingRateCount: missingRateCount, language: language
        )
        .frame(width: 390)
        .padding(16)
        .background(Color.tpBackground)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        guard let image = renderer.uiImage, let data = image.pngData() else { return nil }
        let safeID = trip.id.replacingOccurrences(of: "/", with: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BOKKI-settle-\(safeID).png")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

/// 카톡·메신저 공유용 정산표 카드(U7, TRP1215A06).
struct LedgerTripSettlementCard: View {
    let trip: LedgerTrip
    let sheet: LedgerTripSheet
    let missingRateCount: Int
    let language: MapHomeLanguage

    var body: some View {
        let checked = LedgerSettlementCheck.checkedCount(transfers: sheet.transfers, checks: trip.checks)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(language.text("\(trip.name) 정산표", "\(trip.name) settlement"))
                    .font(.taptionFixed(size: 20, weight: .bold))
                    .foregroundStyle(Color.tpInk)
                Text(LedgerTripSettlementShare.dateRange(trip))
                    .font(.taptionFixed(size: 12))
                    .foregroundStyle(Color.tpSecondary)
            }
            HStack(spacing: 12) {
                metric(language.text("다 같이 쓴 돈", "Spent together"), LedgerMoney.text(sheet.sharedTotal, language: language))
                metric(language.text("내 몫", "My share"), LedgerMoney.text(sheet.myCost, language: language))
                if !sheet.transfers.isEmpty {
                    metric(language.text("송금 완료", "Paid"), "\(checked)/\(sheet.transfers.count)")
                }
            }
            if missingRateCount > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.tpDanger)
                    Text(language.text("환율을 몰라 빠진 지출 \(missingRateCount)건", "\(missingRateCount) expenses missing exchange rate"))
                        .font(.taptionFixed(size: 12))
                        .foregroundStyle(Color.tpDanger)
                }
            }
            Divider()
            if sheet.transfers.isEmpty {
                Text(language.text("주고받을 돈이 없어요.", "Nothing to settle."))
                    .font(.taptionFixed(size: 13))
                    .foregroundStyle(Color.tpSecondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(sheet.transfers.enumerated()), id: \.offset) { _, transfer in
                        let status = LedgerSettlementCheck.status(for: transfer, checks: trip.checks)
                        HStack(spacing: 8) {
                            Image(systemName: statusIcon(status))
                                .foregroundStyle(statusColor(status))
                                .font(.taptionFixed(size: 14))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(LedgerName.display(transfer.from, language)) → \(LedgerName.display(transfer.to, language))")
                                    .font(.taptionFixed(size: 14, weight: .semibold))
                                    .foregroundStyle(Color.tpInk)
                                if case .amountChanged(let previous) = status {
                                    Text(language.text("금액 바뀜 (이전 \(LedgerMoney.text(previous, language: language)))", "Amount changed (was \(LedgerMoney.text(previous, language: language)))"))
                                        .font(.taptionFixed(size: 11))
                                        .foregroundStyle(Color.tpDanger)
                                }
                            }
                            Spacer()
                            Text(LedgerMoney.text(transfer.amountKRW, language: language))
                                .font(.taptionFixed(size: 14, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(status == .checked ? Color.tpSecondary : Color.tpInk)
                        }
                    }
                }
            }
            Divider()
            Text(language.text("BOKKI Plan에서 계산했어요.", "Calculated with BOKKI Plan."))
                .font(.taptionFixed(size: 11))
                .foregroundStyle(Color.tpSecondary)
        }
        .padding(18)
        .background(Color.tpCard, in: RoundedRectangle(cornerRadius: TaptionCorner.large, style: .continuous))
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.taptionFixed(size: 11)).foregroundStyle(Color.tpSecondary)
            Text(value).font(.taptionFixed(size: 14, weight: .semibold)).foregroundStyle(Color.tpInk)
                .monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusIcon(_ status: LedgerSettlementCheck.Status) -> String {
        switch status {
        case .unchecked: "circle"
        case .checked: "checkmark.circle.fill"
        case .amountChanged: "exclamationmark.circle.fill"
        }
    }

    private func statusColor(_ status: LedgerSettlementCheck.Status) -> Color {
        switch status {
        case .unchecked: Color.tpSecondary
        case .checked: Color.tpPositive
        case .amountChanged: Color.tpDanger
        }
    }
}
