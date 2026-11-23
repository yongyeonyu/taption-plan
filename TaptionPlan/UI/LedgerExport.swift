import CoreTransferable
import LinkPresentation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 가계부 표준 양식(LED1111A07, 대표 지시: 흔히 쓰는 가계부 서식으로 일상·여행 모두 통일).
/// 이월잔액 → 일자 | 구분 | 항목 | 적요 | 수입 | 지출 | 잔액 | 비고 → 합계 → 항목별 지출(비율·예산 대비).
/// 엑셀·CSV·이미지·앱 요약이 모두 이 행을 쓴다.
@MainActor
enum LedgerStandard {
    struct Row: Equatable {
        var date: Date
        var isIncome: Bool
        var category: String
        var memo: String
        var amount: Double
        var balance: Double
        var note: String
    }

    static func header(_ language: MapHomeLanguage) -> [String] {
        [language.text("일자", "Date"), language.text("구분", "Type"), language.text("항목", "Category"), language.text("적요", "Description"),
         language.text("수입", "Income"), language.text("지출", "Expense"), language.text("잔액", "Balance"), language.text("비고", "Notes")]
    }

    /// 원화 기준 행. 잔액은 이월잔액에서 시작해 수입은 더하고 지출은 뺀다.
    static func rows(_ entries: [LedgerEntry], carryOver: Double, language: MapHomeLanguage) -> [Row] {
        var balance = carryOver
        return entries.sorted { $0.occurredAt < $1.occurredAt }.map { entry in
            let amount = entry.countedKRW
            balance += entry.kind == .income ? amount : -amount
            return Row(date: entry.occurredAt, isIncome: entry.kind == .income, category: entry.category.title(language), memo: entry.title,
                       amount: amount, balance: balance, note: note(entry, language: language))
        }
    }

    /// 비고: 원래 통화 금액, 여행이면 낸 사람·몫, 여행 이체, 장소·메모, 들어온 길(AI·결제 문자·영수증).
    static func note(_ entry: LedgerEntry, language: MapHomeLanguage) -> String {
        var parts: [String] = []
        if entry.currency != "KRW" { parts.append("\(entry.currency) \(LedgerTable.plain(entry.amount))") }
        if entry.transfer != nil { parts.append(language.text("여행 이체", "Trip transfer")) }
        let split = LedgerSummary.splitText(entry, language: language)
        if !split.isEmpty { parts.append(split) }
        if let place = entry.place, !place.isEmpty { parts.append(place) }
        if let memo = entry.note, !memo.isEmpty, entry.source != .message || memo != entry.title { parts.append(memo) }
        switch entry.source {
        case .manual: break
        case .assistant: parts.append("AI")
        case .message: parts.append(language.text("결제 문자", "Payment text"))
        case .receipt: parts.append(language.text("영수증", "Receipt"))
        }
        return parts.joined(separator: " · ")
    }

    /// 시간대마다 하나만 만들어 쓴다(리뷰: 줄마다 새로 만들던 것).
    private static var formatters: [String: DateFormatter] = [:]

    static func dateText(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let key = calendar.timeZone.identifier
        if let format = formatters[key] { return format.string(from: date) }
        let format = DateFormatter()
        format.calendar = calendar; format.timeZone = calendar.timeZone; format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        formatters[key] = format
        return format.string(from: date)
    }

    /// 항목별 지출(원화). 이체는 빼고 큰 순서.
    static func byCategory(_ entries: [LedgerEntry], language: MapHomeLanguage) -> [(String, Double)] {
        let expenses = entries.filter { $0.kind == .expense && $0.transfer == nil }
        return Dictionary(grouping: expenses) { $0.category.title(language) }
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.countedKRW }) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }
}

/// CSV 내보내기도 표준 양식(엑셀·넘버스·구글 시트에서 한글이 깨지지 않게 BOM).
@MainActor
enum LedgerTable {
    static func csv(_ entries: [LedgerEntry], carryOver: Double = 0, title: String? = nil, language: MapHomeLanguage,
                    calendar: Calendar = .autoupdatingCurrent) -> String {
        var lines: [String] = []
        if let title { lines.append(cell(title)) }
        lines.append(LedgerStandard.header(language).map(cell).joined(separator: ","))
        lines.append([language.text("이월잔액", "Carried over"), "", "", "", "", "", plain(carryOver), ""].map(cell).joined(separator: ","))
        let rows = LedgerStandard.rows(entries, carryOver: carryOver, language: language)
        for row in rows {
            lines.append([
                LedgerStandard.dateText(row.date, calendar: calendar),
                row.isIncome ? language.text("수입", "Income") : language.text("지출", "Expense"),
                row.category, row.memo,
                row.isIncome ? plain(row.amount) : "", row.isIncome ? "" : plain(row.amount),
                plain(row.balance), row.note,
            ].map(cell).joined(separator: ","))
        }
        let income = rows.filter(\.isIncome).reduce(0) { $0 + $1.amount }, expense = rows.filter { !$0.isIncome }.reduce(0) { $0 + $1.amount }
        lines.append([language.text("합계", "Total"), "", "", "", plain(income), plain(expense), plain(carryOver + income - expense), ""].map(cell).joined(separator: ","))
        lines.append("")
        lines.append([language.text("항목별 지출", "Spending by category"), language.text("지출", "Expense"), language.text("비율", "Share")].map(cell).joined(separator: ","))
        let byCategory = LedgerStandard.byCategory(entries, language: language)
        let total = max(1, byCategory.reduce(0) { $0 + $1.1 })
        for (name, amount) in byCategory {
            lines.append([name, plain(amount), String(format: "%.1f%%", amount / total * 100)].map(cell).joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    /// 쉼표·따옴표·줄바꿈이 든 칸은 따옴표로 감싼다. =·+·-·@로 시작하면 계산식으로 열리지 않게 앞에 '를 붙인다.
    static func cell(_ value: String) -> String {
        var text = value
        if let first = text.first, "=+-@".contains(first), Double(text) == nil { text = "'" + text }
        guard text.contains(where: { ",\"\n\r".contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func plain(_ value: Double) -> String {
        value.rounded() == value && abs(value) < 1e15 ? String(Int(value)) : String(format: "%.2f", value)
    }
}

/// 공유 시트에 넘기는 표 파일. 누를 때 만든다.
struct LedgerTableFile: Transferable {
    let name: String
    /// 공유를 누를 때만 표를 만든다(리뷰: 화면이 다시 그려질 때마다 전체 표를 만들던 것).
    let make: @MainActor @Sendable () -> String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            SentTransferredFile(try await file.write())
        }
    }

    /// 임시 폴더에 표를 쓰고 그 주소를 준다.
    @MainActor
    func write() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try Data(make().utf8).write(to: url, options: .atomic)
        return url
    }
}

/// 가계부 도구 막대 「…」 메뉴 항목(PRF1117A02 고침 9). 순서·문구·그림은 예전 SwiftUI 메뉴와 같다.
struct LedgerMoreMenuItem: Equatable {
    enum Action: Equatable { case budget, settle, shortcuts, ownAccounts, exportMonth, exportAll, iconRequest }

    let action: Action
    let title: String
    let systemImage: String?

    @MainActor
    static func all(language: MapHomeLanguage, canRequestIcon: Bool = LedgerIconRequest.isAvailable) -> [LedgerMoreMenuItem] {
        let items: [LedgerMoreMenuItem] = [
            .init(action: .budget, title: language.text("이 달 예산", "Monthly budget"), systemImage: nil),
            .init(action: .settle, title: language.text("정산하기", "Settle up"), systemImage: nil),
            .init(action: .shortcuts, title: language.text("결제 문자 자동으로 넣기", "Add payment texts automatically"), systemImage: "message.badge"),
            .init(action: .ownAccounts, title: language.text("내 계좌 이름", "My account names"), systemImage: "building.columns"),
            .init(action: .exportMonth, title: language.text("이 달 표로 내보내기", "Export this month as a table"), systemImage: "tablecells"),
            .init(action: .exportAll, title: language.text("전체 표로 내보내기", "Export everything as a table"), systemImage: "square.and.arrow.up"),
            // 아이콘이 없거나 틀린 가게를 개발자에게 알린다(ICN1124A02).
            .init(action: .iconRequest, title: language.text("아이콘 요청·수정", "Request or fix an icon"), systemImage: "paintbrush"),
        ]
        // 보낼 곳(PostHog 키)이 없는 빌드에서는 항목을 숨긴다(REV1124A03).
        return canRequestIcon ? items : items.filter { $0.action != .iconRequest }
    }
}

/// 내보낼 표 파일과 공유 창 미리보기 제목.
struct LedgerShareExport {
    let file: LedgerTableFile
    let title: String
}

/// 가계부 「…」 단추. SwiftUI `Menu`는 시트를 열 때 내용(내보내기 `ShareLink` 포함)을 미리 만들어 첫 프레임에 약 11ms를 더했다(PRF1117A02).
/// UIKit 메뉴는 눌렀을 때만 항목을 만들고, 내보내기는 고른 뒤에 표를 써서 공유 창을 띄운다.
struct LedgerMoreMenuButton: UIViewRepresentable {
    let language: MapHomeLanguage
    let onSelect: (LedgerMoreMenuItem.Action) -> Void
    /// 내보내기 항목이면 표 파일을 준다. 아니면 `onSelect`로 넘긴다.
    let export: (LedgerMoreMenuItem.Action) -> LedgerShareExport?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        // 예전 SwiftUI 도구 막대 그림과 같은 크기(사진 비교로 맞춤).
        button.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 20, weight: .regular, scale: .large), forImageIn: .normal)
        button.showsMenuAsPrimaryAction = true
        let coordinator = context.coordinator
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak coordinator, weak button] done in
            MainActor.assumeIsolated { done(coordinator?.menuActions(from: button) ?? []) }
        }])
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        // SwiftUI 단추와 같은 색. 어두운 화면의 유리는 UIKit 틴트를 밝게 바꾸므로 그림에 색을 박는다.
        // 메뉴 그림도 SwiftUI처럼 어두운 화면에서만 이 색을 쓴다.
        let tint = UIColor(Color(Color.tpPrimaryFill.resolve(in: context.environment)))
        coordinator.menuImageTint = context.environment.colorScheme == .dark ? tint : nil
        guard coordinator.buttonTint != tint else { return }
        coordinator.buttonTint = tint
        button.setImage(UIImage(systemName: "ellipsis.circle")?.withTintColor(tint, renderingMode: .alwaysOriginal), for: .normal)
    }

    /// 예전 SwiftUI 단추와 같은 칸(사진 비교로 맞춤). 제안 크기를 다 받으면 도구 막대 묶음이 넓어진다.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView button: UIButton, context: Context) -> CGSize? {
        CGSize(width: 44, height: 36)
    }

    @MainActor
    final class Coordinator {
        var parent: LedgerMoreMenuButton
        /// 메뉴 항목을 만든 횟수(시험용: 단추를 만들 때는 0이어야 한다).
        private(set) var builtMenus = 0
        var buttonTint: UIColor?
        var menuImageTint: UIColor?

        init(_ parent: LedgerMoreMenuButton) { self.parent = parent }

        func menuActions(from button: UIButton?) -> [UIMenuElement] {
            builtMenus += 1
            return LedgerMoreMenuItem.all(language: parent.language).map { item in
                let image = item.systemImage.flatMap { UIImage(systemName: $0) }
                let tinted = menuImageTint.flatMap { image?.withTintColor($0, renderingMode: .alwaysOriginal) } ?? image
                return UIAction(title: item.title, image: tinted) { [weak self, weak button] _ in
                    self?.select(item.action, from: button)
                }
            }
        }

        func select(_ action: LedgerMoreMenuItem.Action, from button: UIButton?) {
            guard let export = parent.export(action) else { return parent.onSelect(action) }
            guard let button, let presenter = Self.presenter(of: button), let url = try? export.file.write() else { return }
            let share = UIActivityViewController(activityItems: [LedgerShareItem(url: url, title: export.title)], applicationActivities: nil)
            share.popoverPresentationController?.sourceView = button
            presenter.present(share, animated: true)
        }

        private static func presenter(of view: UIView) -> UIViewController? {
            var responder: UIResponder? = view
            while let next = responder, !(next is UIViewController) { responder = next.next }
            var controller = responder as? UIViewController
            while let presented = controller?.presentedViewController, !presented.isBeingDismissed { controller = presented }
            return controller
        }
    }
}

/// 공유 창에 표 파일과 미리보기 제목(예전 `SharePreview`)을 준다.
final class LedgerShareItem: NSObject, UIActivityItemSource {
    let url: URL
    let title: String

    init(url: URL, title: String) {
        self.url = url
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { url }
    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { url }

    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        metadata.originalURL = url
        metadata.url = url
        return metadata
    }
}

/// 하루 요약의 지출 칸(LED1111A04). 그날 지출이 없으면 아무것도 그리지 않는다.
struct LedgerDaySummarySection: View {
    let day: Date
    let language: MapHomeLanguage
    private var book: LedgerBook { .shared }

    var body: some View {
        let entries = book.entries(on: day).filter { $0.kind == .expense && $0.transfer == nil }.sorted { $0.occurredAt < $1.occurredAt }
        VStack(alignment: .leading, spacing: 10) {
            if !entries.isEmpty {
                HStack {
                    Label(language.text("지출", "Spending"), systemImage: "wonsign.circle.fill")
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(13)), weight: .semibold))
                        .foregroundStyle(Color.tpSecondary)
                    Spacer()
                    Text(LedgerMoney.text(LedgerBook.total(entries, .expense), language: language))
                        .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(15)), weight: .bold))
                        .foregroundStyle(Color.tpInk)
                }
                ForEach(entries) { entry in
                    HStack(spacing: 10) {
                        Image(systemName: entry.category.symbol)
                            .foregroundStyle(Color.tpAccent)
                            .frame(width: 24)
                        Text(entry.title).lineLimit(1).foregroundStyle(Color.tpInk)
                        Text(entry.occurredAt.formatted(date: .omitted, time: .shortened)).foregroundStyle(Color.tpSecondary)
                        Spacer()
                        Text(LedgerMoney.text(entry.amount, currency: entry.currency, language: language))
                            .monospacedDigit()
                            .foregroundStyle(Color.tpInk)
                    }
                    .font(.taptionFixed(size: TaptionType.scaled(TaptionType.snapped(14)), weight: .medium))
                }
            }
        }
        .task { await book.load() }
    }
}
