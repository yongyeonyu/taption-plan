import Foundation
// MARK: 화면 (PRL1112A01) — 새 파일을 늘리지 않으려고 여기 둔다.

import SwiftUI

/// 「AI」 탭 위쪽: 자동화가 넘긴 문자·알림과 앱이 한 일. 눌러서 원문을 보고 AI·개발자에게 부탁한다.
struct PaymentInboxList: View {
    let language: MapHomeLanguage
    let items: [PaymentInbox.Item]
    let open: (PaymentInbox.Item) -> Void

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(language.text("받은 결제 문자·알림", "Payment texts received"))
                    .font(.taptionStyle(.caption, weight: .semibold))
                    .foregroundStyle(Color.tpSecondary)
                ForEach(items.prefix(40)) { item in
                    Button { open(item) } label: {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: PaymentInboxDetail.symbol(item.outcome))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PaymentInboxDetail.needsHelp(item.outcome) ? Color.tpHoliday : Color.tpReferenceMint)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.text.replacingOccurrences(of: "\n", with: " "))
                                    .font(.taptionStyle(.caption))
                                    .foregroundStyle(Color.tpInk)
                                    .lineLimit(1)
                                Text(item.message)
                                    .font(.taptionStyle(.caption2))
                                    .foregroundStyle(Color.tpSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.tpSecondary)
                        }
                        .padding(8)
                        .background(Color.tpCard.opacity(0.9), in: RoundedRectangle(cornerRadius: TaptionCorner.small, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// 받은 글 하나: 원문·결과, 못 읽었으면 AI에게 규칙 요청·개발자에게 메일.
struct PaymentInboxDetail: View {
    let language: MapHomeLanguage
    @State var item: PaymentInbox.Item
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var notice: String?
    @State private var billingEntry: LedgerEntry?
    @State private var billingSaving = false

    static func needsHelp(_ outcome: PaymentInbox.Outcome) -> Bool { outcome == .unread || outcome == .askedAI || outcome == .skipped }

    static func symbol(_ outcome: PaymentInbox.Outcome) -> String {
        switch outcome {
        case .added: "checkmark.circle.fill"
        case .review: "exclamationmark.circle"
        case .duplicate: "equal.circle"
        case .skipped: "minus.circle"
        case .unread, .askedAI: "questionmark.circle.fill"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(item.text).textSelection(.enabled)
                } header: {
                    Text(item.receivedAt.formatted(date: .abbreviated, time: .shortened))
                } footer: {
                    Text(language.text("번호는 가려서 이 기기에만 7일 동안 둬요.", "Numbers are masked. Kept on this device only, for 7 days."))
                }
                Section { Label(item.message, systemImage: Self.symbol(item.outcome)) }
                if let billing = item.cardBilling {
                    billingSection(billing)
                } else if !LedgerMessageParser.isCardBillingNotice(item.text) {
                    PaymentInboxChoiceSection(language: language, item: $item, notice: $notice)
                }
                // 학습·삭제는 고르기 줄 바로 아래에 둔다(PIX1114A01, 대표 지시: 아래 메뉴를 위로).
                Section {
                    HStack(spacing: 8) {
                        actionButton(language.text("학습", "Teach"), "text.badge.plus", tint: Color.tpAccent) { Task { await askAI() } }
                            .disabled(item.ruleRequested || item.cardBilling != nil || LedgerMessageParser.isCardBillingNotice(item.text))
                            .opacity(item.ruleRequested || item.cardBilling != nil ? 0.45 : 1)
                            .accessibilityHint(language.text("AI에게 이 형식을 읽는 규칙을 부탁해요", "Asks your AI for a rule that reads this format"))
                        actionButton(language.text("삭제", "Delete"), "trash", tint: Color.tpDanger) {
                            PaymentInbox.remove(item.id)
                            dismiss()
                        }
                    }
                    .buttonStyle(.plain)
                } footer: {
                    Text(notice ?? language.text("「학습」을 누르면 AI가 이 형식을 읽는 규칙을 보내고, 그 뒤 같은 글은 앱이 스스로 넣어요.", "Teach asks your AI for a rule for this format; after that the app reads the same kind of text by itself."))
                }
                Section {
                    Button { mailDeveloper() } label: {
                        Label(language.text("개발자에게 반영 요청", "Ask the developer to add it"), systemImage: "envelope")
                    }
                } footer: {
                    Text(language.text("개발자에게 보내면 다음 버전에 모두에게 반영돼요.", "Mail the developer to get it built in for everyone."))
                }
            }
            .tpListStyle()
            // 다른 설정 목록과 같은 글자(UIF1115A01).
            .font(.taptionStyle(.subheadline))
            .navigationTitle(language.text("받은 문자", "Received text"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(language.text("완료", "Done")) { dismiss() } } }
        }
    }

    @ViewBuilder private func billingSection(_ billing: LedgerMessageParser.CardBillingNotice) -> some View {
        let candidates = billing.candidates(in: LedgerBook.shared.entries, receivedAt: item.receivedAt)
        Section(language.text("실제 청구액 연결", "Link card charge")) {
            LabeledContent(language.text("원거래 금액", "Original amount"),
                           value: LedgerMoney.text(billing.originalAmount, currency: billing.currency, language: language))
            LabeledContent(language.text("청구액", "Card charge"),
                           value: LedgerMoney.text(billing.billedKRW, language: language))
            if item.outcome == .added || item.outcome == .duplicate {
                Text(language.text("이미 반영된 청구액이에요.", "This card charge was applied."))
            } else if candidates.isEmpty {
                Text(language.text("같은 통화와 금액의 기존 카드 결제가 없어요.", "No matching card payment was found."))
            } else {
                ForEach(candidates) { entry in
                    Button { billingEntry = entry } label: {
                        VStack(alignment: .leading) {
                            Text(entry.title)
                            Text(entry.occurredAt.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                            if let old = entry.cardBilledKRW {
                                Text(language.text("기존 청구액", "Previous charge") + " " + LedgerMoney.text(old, language: language))
                                    .font(.caption)
                            }
                        }
                    }.disabled(billingSaving)
                }
            }
        }
        .task { await LedgerBook.shared.load() }
        .confirmationDialog(language.text("이 결제의 청구액을 바꿀까요?", "Update this payment’s card charge?"),
                            isPresented: Binding(get: { billingEntry != nil }, set: { if !$0 { billingEntry = nil } }),
                            titleVisibility: .visible) {
            if let entry = billingEntry {
                Button(language.text("반영", "Apply")) {
                    guard !billingSaving else { return }
                    billingSaving = true
                    Task {
                        let done = await PaymentCardBilling.apply(billing, to: entry, receivedAt: item.receivedAt)
                        billingSaving = false
                        if done {
                            item.outcome = .added
                            item.message = language.text("기존 결제에 청구액을 반영했어요.", "Applied to the existing payment.")
                            PaymentInbox.update(item)
                        } else { notice = language.text("기록이 바뀌었거나 연결할 수 없어요.", "The payment changed or could not be linked.") }
                    }
                }
            }
        }
    }

    private func actionButton(_ title: String, _ symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.taptionStyle(.subheadline, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(tint)
                .background(Color.tpCard, in: RoundedRectangle(cornerRadius: TaptionCorner.small, style: .continuous))
        }
    }

    @MainActor
    private func askAI() async {
        guard AITaskQueue.enqueue(.paymentRule, text: item.text, day: item.receivedAt) else {
            notice = language.text("연결된 AI가 없어요. 메뉴 › AI 연결에서 먼저 연결해 주세요.", "No AI is connected. Connect one in Menu › AI connection first.")
            return
        }
        item.ruleRequested = true
        PaymentInbox.update(item)
        await AITaskQueue.upload()
        notice = language.text("AI에게 맡겼어요. 규칙이 오면 이 문자도 다시 읽어 넣어요.", "Sent to your AI. When the rule arrives this text is read again.")
    }

    /// 메일 화면만 연다. 보내기는 사용자가 누른다. 본문은 번호를 가린 원문이다.
    private func mailDeveloper() {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = MapHomeDeveloperMail.recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: "BOKKI Plan payment text format"),
            URLQueryItem(name: "body", value: item.text + "\n\n— " + item.message),
        ]
        if let url = components.url { openURL(url) }
    }
}

// MARK: AI가 하는 가계부 설정·정리 (ACX1112A01) — 새 파일을 늘리지 않으려고 여기 둔다.

extension LedgerBook {
    /// 그 달 전체 예산을 정한다. nil이면 없앤다(가계부 화면과 같은 칸).
    func setMonthBudget(_ amountKRW: Double?, month: String) async {
        let budget = amountKRW.map { LedgerBudget(period: month, category: nil, amountKRW: $0) }
        await setBudget(budget, for: "\(month)|all", period: month, category: nil)
    }
}

/// AI 명령이 바꾼 가계부 설정·정리의 전·후(ACX1112A01). 「AI가 한 일」에서 되돌릴 때 쓴다. 한 명령은 한 칸만 채운다.
struct AssistantAppChange: Codable, Equatable, Sendable {
    struct Budget: Codable, Equatable, Sendable {
        var month: String
        var before: Double?
        var after: Double?
    }

    struct Names: Codable, Equatable, Sendable {
        var before: [String]
        var after: [String]
    }

    var budget: Budget?
    var ownAccounts: Names?
    var removedRule: LedgerMessageRules.Rule?
    var removedInbox: PaymentInbox.Item?
    /// 넣거나 버린 「확인 필요」. 넣은 가계부 기록은 `ledgerEntry`로 따로 되돌린다.
    var review: LedgerReviewStore.Item?
    /// 열어 달라고 한 화면. 아직 띄우지 않았을 때만 거둔다.
    var screen: AssistantScreen?
    /// 보낸 질문(ASK1112A01). 아직 답하지 않았을 때만 거둔다.
    var questionID: String?
    /// 여행 장부 전·후(TBG1112A01). `before`가 nil이면 이 명령이 장부를 만들었다.
    var ledgerTrip: TripChange?

    struct TripChange: Codable, Equatable, Sendable {
        var before: LedgerTrip?
        var after: LedgerTrip
    }

    /// 내 차 등록·빼기 전·후(HND1112A01). 그 뒤 목록이 바뀌었으면 되돌리지 않는다.
    var carAudio: CarAudio?
    /// 일정 제목 분류 전·후(HND1112A01). `had`가 false면 정하기 전이었다.
    var calendarTitle: CalendarTitle?

    struct CarAudio: Codable, Equatable, Sendable {
        struct Lists: Codable, Equatable, Sendable {
            var registered: [String]
            var recent: [String]
            var dismissed: [String]
        }

        var before: Lists
        var after: Lists
    }

    struct CalendarTitle: Codable, Equatable, Sendable {
        var title: String
        var hadBefore: Bool
        var before: String?
        var after: String?
    }

    /// ACT1114A07: UserDefaults에 둔 값의 전·후(환율·알림 앱 스위치·넣지 않을 낱말). 속성 목록으로 담는다.
    var stored: [Stored]?
    /// 지운 여행 장부. 되돌리면 다시 만든다.
    var deletedLedgerTrip: LedgerTrip?
    /// 서버에서 새로 받은 AI 규칙(ACT1114A09). 되돌리면 그 규칙을 끈다.
    var ruleID: String?

    /// 지도 활동 색 전·후(RMN1114A22). `before`가 nil이면 기본 색이었다(사용자 분류는 늘 값이 있다).
    var mapColor: MapColor?

    struct MapColor: Codable, Equatable, Sendable {
        var categoryID: String
        var before: String?
        var after: String
    }

    struct Stored: Codable, Equatable, Sendable {
        var key: String
        var before: Data?
        var after: Data?
    }

    /// 그 뒤 사용자가 같은 값을 바꿨으면 되돌리지 않는다.
    @MainActor
    func isCurrent(_ preferences: AssistantPreferenceStore) async -> Bool {
        if let budget {
            await preferences.ledger.load()
            if preferences.ledger.budget(for: budget.month)?.amountKRW != budget.after { return false }
        }
        if let ownAccounts, LedgerOwnAccounts.names(preferences.defaults) != ownAccounts.after { return false }
        if let ledgerTrip {
            await preferences.ledger.load()
            if preferences.ledger.trip(ledgerTrip.after.id) != ledgerTrip.after { return false }
        }
        if let stored, !stored.allSatisfy({ $0.isCurrent(preferences.defaults) }) { return false }
        if let deletedLedgerTrip {
            await preferences.ledger.load()
            if preferences.ledger.trip(deletedLedgerTrip.id) != nil { return false }
        }
        if let ruleID, AssistantRuleStore.effective(preferences.defaults).rules.first(where: { $0.id == ruleID })?.enabled != true { return false }
        return true
    }

    @MainActor
    func undo(_ preferences: AssistantPreferenceStore) async {
        if let budget { await preferences.ledger.setMonthBudget(budget.before, month: budget.month) }
        if let ownAccounts { LedgerOwnAccounts.set(ownAccounts.before, defaults: preferences.defaults) }
        if let removedRule { LedgerMessageRules.restore(removedRule, defaults: preferences.defaults) }
        if let removedInbox { PaymentInbox.restore(removedInbox, defaults: preferences.defaults) }
        if let review { preferences.review.restore(review) }
        if let screen { preferences.screens.cancel(screen) }
        if let questionID { preferences.questions.withdraw(questionID) }
        if let ledgerTrip {
            if let before = ledgerTrip.before { await preferences.ledger.saveTrip(before) } else { await preferences.ledger.deleteTrip(ledgerTrip.after.id) }
        }
        for value in stored ?? [] { value.undo(preferences.defaults) }
        // 알림 종류·하루 카드 시각이 돌아갔으면 예약도 맞춘다(화면이 바꿀 때와 같다).
        if preferences.isLive, (stored ?? []).contains(where: { AssistantOperations.alarmKeys.contains($0.key) }) {
            await MapHomeAlarmCenter.shared.syncDailyCardSchedule()
        }
        // 공유 수준·보관 기간이 돌아갔으면 서버의 날들을 지우고 돌아간 설정으로 다시 올리게 한다(APV1114A16).
        if (stored ?? []).contains(where: { AssistantOperations.sharingKeys.contains($0.key) }) {
            AssistantActivitySync.requestClear(defaults: preferences.defaults)
        }
        if let deletedLedgerTrip { await preferences.ledger.saveTrip(deletedLedgerTrip) }
        if let ruleID {
            AssistantRuleStore.setEnabled(ruleID, false, defaults: preferences.defaults)
            if preferences.isLive { Task { await AssistantRuleStore.sync() } }
        }
    }
}

extension AppModel {
    /// 가계부 설정·정리와 화면 열기(ACX1112A01). 숫자·이름은 읽을 때 이미 검사했다.
    func applyAssistantAppAction(_ action: AssistantCommand.Action, preferences: AssistantPreferenceStore) async -> AssistantEditResult {
        let language = MapHomeLanguage.current
        let defaults = preferences.defaults
        func money(_ amount: Double?) -> String {
            amount.map { LedgerMoney.text($0, language: language) } ?? language.text("예산 없음", "No budget")
        }
        switch action {
        case let .setBudget(month, amountKRW):
            await preferences.ledger.load()
            let before = preferences.ledger.budget(for: month)?.amountKRW
            let after: Double? = amountKRW > 0 ? amountKRW : nil
            guard before != after else { return .rejected("no_change") }
            await preferences.ledger.setMonthBudget(after, month: month)
            var result = AssistantEditResult(before: "\(month) \(money(before))", after: "\(month) \(money(after))")
            result.appChange = AssistantAppChange(budget: .init(month: month, before: before, after: after))
            return result
        case let .addOwnAccount(name):
            let before = LedgerOwnAccounts.names(defaults)
            guard !before.contains(name) else { return .rejected("no_change") }
            guard before.count < LedgerOwnAccounts.limit else { return .rejected("account_limit") }
            LedgerOwnAccounts.set(before + [name], defaults: defaults)
            var result = AssistantEditResult(after: name)
            result.appChange = AssistantAppChange(ownAccounts: .init(before: before, after: LedgerOwnAccounts.names(defaults)))
            return result
        case let .removeOwnAccount(name):
            let before = LedgerOwnAccounts.names(defaults)
            guard before.contains(name) else { return .rejected("no_account") }
            LedgerOwnAccounts.set(before.filter { $0 != name }, defaults: defaults)
            var result = AssistantEditResult(before: name, after: language.text("지움", "Deleted"))
            result.appChange = AssistantAppChange(ownAccounts: .init(before: before, after: LedgerOwnAccounts.names(defaults)))
            return result
        case let .deletePaymentRule(id):
            guard let rule = LedgerMessageRules.rules(defaults).first(where: { $0.id == id }) else { return .rejected("no_rule") }
            LedgerMessageRules.remove(id, defaults: defaults)
            var result = AssistantEditResult(before: rule.name, after: language.text("지움", "Deleted"))
            result.appChange = AssistantAppChange(removedRule: rule)
            return result
        case let .resolveReview(id, add):
            guard let item = preferences.review.items.first(where: { $0.id == id }) else { return .rejected("no_review") }
            let entry = item.entry
            var result = AssistantEditResult(before: "\(entry.title) \(LedgerMoney.text(entry.amount, currency: entry.currency, language: language))")
            result.appChange = AssistantAppChange(review: item)
            guard add else {
                preferences.review.remove(id)
                result.after = language.text("버림", "Discarded")
                return result
            }
            await preferences.review.accept(id, into: preferences.ledger)
            let saved = preferences.ledger.entries.first { $0.id == entry.id } ?? entry
            result.ledgerEntryID = saved.id
            result.ledgerEntry = saved
            result.after = language.text("가계부에 넣음", "Added to the ledger")
            return result
        case let .deleteInboxItem(id):
            guard let item = PaymentInbox.items(defaults).first(where: { $0.id == id }) else { return .rejected("no_inbox_item") }
            PaymentInbox.remove(id, defaults: defaults)
            var result = AssistantEditResult(before: String(item.text.replacingOccurrences(of: "\n", with: " ").prefix(40)), after: language.text("지움", "Deleted"))
            result.appChange = AssistantAppChange(removedInbox: item)
            return result
        case let .openScreen(screen, record):
            preferences.screens.request(screen, record: record)
            var result = AssistantEditResult(after: screen.title(language))
            result.appChange = AssistantAppChange(screen: screen)
            return result
        case let .askUser(question), let .requestApproval(question):
            guard preferences.questions.add(question) else { return .rejected("duplicate") }
            // 앱이 앞에 있지 않으면 iOS 알림으로 알린다(ASN1112A01). 시험 저장소는 알리지 않는다.
            if preferences.isLive, !isSceneActive {
                AssistantQuestionNotice.post(question, language: language, enabled: settings.notificationsEnabled)
            }
            var result = AssistantEditResult(after: String((question.approval?.title(language) ?? question.question).prefix(80)))
            result.appChange = AssistantAppChange(questionID: question.id)
            return result
        case let .setTripBudget(tripID, budgetKRW):
            await preferences.ledger.load()
            let existing = preferences.ledger.trip(tripID)
            // 장부가 없으면 앱 여행(같은 번호)의 이름과 기간으로 만든다.
            let planned = LedgerBook.plannedTrips(
                stops: settings.travelPlanStops, items: settings.travelTripItems ?? [], trips: settings.travelTrips ?? []
            ).first { $0.id == tripID }
            guard var trip = existing ?? planned else { return .rejected("no_trip") }
            let budget: Double? = budgetKRW > 0 ? budgetKRW : nil
            guard existing == nil || existing?.budgetKRW != budget else { return .rejected("no_change") }
            trip.budgetKRW = budget
            await preferences.ledger.saveTrip(trip)
            var result = AssistantEditResult(before: "\(trip.name) \(money(existing?.budgetKRW))", after: "\(trip.name) \(money(budget))")
            result.appChange = AssistantAppChange(ledgerTrip: .init(before: existing, after: trip))
            return result
        case let .setSetting(setting, value):
            if setting.isSalary, !MapHomeSalaryPolicy.isAILinked(defaults) { return .rejected("salary_link_off") }
            let change = AssistantPreferenceChange(key: setting.key, before: preferences.value(setting.key, model: self), after: value)
            guard change.before != change.after else { return .rejected("no_change") }
            if setting.isModelBacked {
                await setting.apply(value, to: self)
                guard setting.read(model: self) == value else { return .rejected("edit_failed") }
            } else {
                preferences.set(setting.key, value: value, model: self)
            }
            let name = setting.title(language)
            return AssistantEditResult(
                before: "\(name): \(change.before ?? language.text("정하지 않음", "Not set"))", after: "\(name): \(value)", preferences: [change]
            )
        default:
            return await applyAssistantCatalogAction(action)
        }
    }
}

// MARK: 등록부 동작 1묶음 — 가계부 (ACT1114A07). 새 파일을 늘리지 않으려고 여기 둔다.

extension AssistantAppChange.Stored {
    static func pack(_ value: Any?) -> Data? {
        value.flatMap { try? PropertyListSerialization.data(fromPropertyList: $0, format: .binary, options: 0) }
    }

    static func unpack(_ data: Data?) -> Any? {
        data.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
    }

    /// JSON으로 담은 값(알림 앱 목록)은 풀어서 견준다. 같은 값도 담을 때마다 바이트가 다를 수 있다.
    private static func plain(_ value: Any?) -> Any? {
        (value as? Data).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? value
    }

    static func same(_ left: Any?, _ right: Any?) -> Bool {
        switch (plain(left), plain(right)) {
        case (nil, nil): true
        case let (left?, right?): (left as? NSObject)?.isEqual(right) ?? false
        default: false
        }
    }

    func isCurrent(_ defaults: UserDefaults) -> Bool { Self.same(defaults.object(forKey: key), Self.unpack(after)) }

    func undo(_ defaults: UserDefaults) {
        if let value = Self.unpack(before) { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

extension AssistantOperations.ClassifyInboxItem: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        guard let item = PaymentInbox.items(host.defaults).first(where: { $0.id == inboxID }) else { return .rejected("no_inbox_item") }
        await host.book.load()
        let entries = host.book.entries
        // 시험 저장소로는 AI에게 규칙을 부탁하지 않는다(실제 일 목록을 건드리지 않게).
        let asksAI = host.preferences.isLive
        let updated: PaymentInbox.Item, notice: String
        if let kind = LedgerMessageRules.Kind(rawValue: choice) {
            (updated, notice) = await PaymentInboxChoice.apply(kind, to: item, language: host.language, book: host.book, defaults: host.defaults, asksAI: asksAI)
        } else {
            (updated, notice) = await PaymentInboxChoice.applyInternal(to: item, language: host.language, book: host.book, defaults: host.defaults, asksAI: asksAI)
        }
        guard updated != item else { return .rejected("no_change") }
        var result = AssistantEditResult(before: String(item.text.replacingOccurrences(of: "\n", with: " ").prefix(40)), after: notice)
        result.appChange = AssistantAppChange(removedInbox: item)
        // 넣은 기록은 되돌리면 지우고, 「내부」로 지운 기록은 되돌리면 다시 넣는다.
        if let added = host.book.entries.first(where: { entry in !entries.contains { $0.id == entry.id } }) {
            result.ledgerEntryID = added.id
            result.ledgerEntry = added
        } else if let removed = entries.first(where: { entry in !host.book.entries.contains { $0.id == entry.id } }) {
            result.ledgerBefore = removed
        }
        return result
    }
}

extension AssistantOperations.SetFxRate: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        // `LedgerBook.manualRates`와 같은 키다. 시험은 따로 만든 저장소에 쓴다. 지금 여행(없으면 다음 여행)이 끝날 때까지만 쓴다(FXW1124A01).
        let key = LedgerBook.manualRatesKey
        let rates = (host.defaults.dictionary(forKey: key) as? [String: Double]) ?? [:]
        await host.book.load()
        let until = LedgerManualRateWindow.until(for: .now, tripID: nil, trips: host.book.trips, calendar: .current)
        var window: AssistantAppChange.Stored?
        guard let change = host.changing(key, {
            window = host.changing(LedgerBook.manualRateUntilKey) {
                host.defaults.set(LedgerBook.manualRateUntilStored(host.defaults).merging([currency: until.timeIntervalSince1970]) { $1 }, forKey: LedgerBook.manualRateUntilKey)
            }
            host.defaults.set(rates.merging([currency: rate]) { $1 }, forKey: key)
        }) else { return .rejected("no_change") }
        func describe(_ value: Double) -> String { "1 \(currency) = \(LedgerMoney.text(value, language: host.language))" }
        var result = AssistantEditResult(before: rates[currency].map(describe) ?? "", after: describe(rate))
        result.appChange = AssistantAppChange(stored: [change] + [window].compactMap { $0 })
        return result
    }
}

extension AssistantOperations.AddExchange: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let when = date?.addingTimeInterval(12 * 3_600) ?? Date.now
        let lot = LedgerExchange(occurredAt: when, currency: currency, amount: amount, krwPerUnit: rate)
        guard lot.isUsable else { return .rejected("invalid_exchange") }
        await host.book.saveExchange(lot)
        let amountText = LedgerMoney.text(amount, currency: currency, language: host.language)
        let rateText = LedgerMoney.text(rate, language: host.language)
        return AssistantEditResult(after: "\(amountText) · 1 \(currency) = \(rateText)")
    }
}

extension AssistantOperations.SetPaymentSource: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let language = host.language
        let isTexts = name == PaymentAlertSources.smsName
        let current = PaymentAlertSources.all(host.defaults).first { $0.name == name }
        func describe(_ source: PaymentAlertSources.Source?) -> String {
            guard let source else { return "" }
            func state(_ isOn: Bool) -> String { isOn ? language.text("켬", "On") : language.text("끔", "Off") }
            return "\(source.name) · \(language.text("지출", "Spending")) \(state(source.expense)) · \(language.text("수입", "Income")) \(state(source.income))"
        }
        var result = AssistantEditResult(before: describe(current))
        let change: AssistantAppChange.Stored?
        if removes {
            // 문자 줄은 화면에서도 지울 수 없다.
            guard current != nil, !isTexts else { return .rejected(isTexts ? "not_editable" : "no_source") }
            change = host.changing(PaymentAlertSources.key) { PaymentAlertSources.remove(name, defaults: host.defaults) }
            result.after = host.deleted
        } else {
            guard current != nil || PaymentAlertSources.all(host.defaults).count < PaymentAlertSources.limit else { return .rejected("source_limit") }
            var source = current ?? .init(name: name, lastSeen: isTexts ? .distantPast : .now)
            if let expense { source.expense = expense }
            if let income { source.income = income }
            change = host.changing(PaymentAlertSources.key) { PaymentAlertSources.set(source, defaults: host.defaults) }
            result.after = describe(source)
        }
        guard let change else { return .rejected("no_change") }
        result.appChange = AssistantAppChange(stored: [change])
        return result
    }
}

extension AssistantOperations.SetSkipWords: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        let before = PaymentAlertSources.skipWords(host.defaults)
        guard let change = host.changing(PaymentAlertSources.skipWordsKey, {
            for word in removes { PaymentAlertSources.removeSkipWord(word, defaults: host.defaults) }
            for word in adds { PaymentAlertSources.addSkipWord(word, defaults: host.defaults) }
        }) else { return .rejected("no_change") }
        var result = AssistantEditResult(before: before.joined(separator: ", "), after: PaymentAlertSources.skipWords(host.defaults).joined(separator: ", "))
        result.appChange = AssistantAppChange(stored: [change])
        return result
    }
}

extension AssistantOperations.AddLedgerTrip: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        await host.book.load()
        guard host.book.trips.count < AssistantCatalogLimits.places else { return .rejected("trip_limit") }
        let trip = LedgerTrip(id: "ledger-" + UUID().uuidString, name: name, start: start, end: end, members: members)
        await host.book.saveTrip(trip)
        guard let saved = host.book.trip(trip.id) else { return .rejected("edit_failed") }
        var result = AssistantEditResult(after: AssistantOperations.describe(saved))
        result.appChange = AssistantAppChange(ledgerTrip: .init(before: nil, after: saved))
        return result
    }
}

extension AssistantOperations {
    static func describe(_ trip: LedgerTrip) -> String {
        let days = "\(AssistantDataText.day(trip.start))–\(AssistantDataText.day(trip.end))"
        return trip.members.isEmpty ? "\(trip.name) · \(days)" : "\(trip.name) · \(days) · \(trip.members.count + 1)"
    }
}

extension AssistantOperations.UpdateLedgerTrip: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        await host.book.load()
        guard let old = host.book.trip(tripID) else { return .rejected("no_trip") }
        var trip = old
        if let name { trip.name = name }
        if let start { trip.start = start }
        if let end { trip.end = end }
        guard trip.end >= trip.start else { return .rejected("end_before_start") }
        if let members { trip.members = members }
        if let fundingDate { trip.fundingDate = fundingDate }
        if let settlementKRW { trip.settlementKRW = settlementKRW }
        if let settlementDate { trip.settlementDate = settlementDate }
        if autoSettlement {
            trip.settlementKRW = nil
            trip.settlementDate = nil
        }
        guard trip != old else { return .rejected("no_change") }
        // 정산만 자동으로 돌릴 때는 화면의 「자동 정산으로 되돌리기」와 같은 함수를 쓴다.
        var automatic = old
        automatic.settlementKRW = nil
        automatic.settlementDate = nil
        if autoSettlement, trip == automatic { await host.book.resetSettlement(tripID) } else { await host.book.saveTrip(trip) }
        guard let saved = host.book.trip(tripID) else { return .rejected("edit_failed") }
        func describe(_ value: LedgerTrip) -> String {
            AssistantOperations.describe(value) + (value.settlementKRW.map { " · " + LedgerMoney.text($0, language: host.language) } ?? "")
        }
        var result = AssistantEditResult(before: describe(old), after: describe(saved))
        result.appChange = AssistantAppChange(ledgerTrip: .init(before: old, after: saved))
        return result
    }
}

extension AssistantOperations.DeleteLedgerTrip: AssistantOperation {
    func apply(host: AssistantOperationHost) async -> AssistantEditResult {
        await host.book.load()
        guard let old = host.book.trip(tripID) else { return .rejected("no_trip") }
        await host.book.deleteTrip(tripID)
        guard host.book.trip(tripID) == nil else { return .rejected("edit_failed") }
        var result = AssistantEditResult(before: AssistantOperations.describe(old), after: host.deleted)
        result.appChange = AssistantAppChange(deletedLedgerTrip: old)
        return result
    }
}

