import SwiftUI
import UIKit

/// 키 화면에서 함께 쓰는 문구(SEC1110A01).
enum AssistantKeyText {
    static func rotationFailed(_ language: MapHomeLanguage) -> String {
        language.text(
            "서버에 닿지 않아 키를 바꾸지 못했어요. 잠시 뒤 다시 해 주세요.",
            "Couldn't reach the server, so the key wasn't replaced. Try again in a moment."
        )
    }

    static func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    /// 끊기 확인 문구(CUE1110A01). 서버는 끊은 키가 보내 둔 대기 명령을 함께 지운다.
    static func revokeWarning(_ name: String, language: MapHomeLanguage) -> String {
        language.text(
            "「\(name)」 연결을 끊으면 그 AI가 더는 기록을 읽거나 보낼 수 없어요. 그 AI가 보내 두고 아직 앱에 반영되지 않은 명령도 함께 지워져요. 다시 쓰려면 새로 연결해야 해요.",
            "Disconnecting \"\(name)\" stops that AI from reading or sending anything. Commands it sent that the app hasn't applied yet are deleted too. To use it again, connect anew."
        )
    }
}

/// 이전 방식으로 발급한 키는 해제만 허용한다. BYOA 위임은 전용 화면에서 관리한다.
struct AssistantConnectionsSection: View {
    let language: MapHomeLanguage
    let store: AssistantConnectionStore
    @State private var pendingRevoke: AssistantScopedKey?
    @State private var isWorking = false
    @State private var message: String?

    var body: some View {
        let keys = (store.keys ?? []).filter { !PlanBYOALink.isDelegatedKey($0.id) }
        if !keys.isEmpty {
            DisclosureGroup(language.text("이전 연결 해제", "Disconnect previous connections")) {
                ForEach(keys) { key in
                    HStack {
                        Text(label(key))
                        Spacer()
                        Button(language.text("연결 끊기", "Disconnect"), role: .destructive) {
                            pendingRevoke = key
                        }
                        .buttonStyle(.borderless)
                        .disabled(isWorking)
                    }
                }
                if let message { Text(message).foregroundStyle(Color.tpSecondary) }
            }
            .confirmationDialog(
                language.text("이 연결을 끊을까요?", "Disconnect this AI?"), isPresented: revokeDialog, titleVisibility: .visible, presenting: pendingRevoke
            ) { key in
                Button(language.text("연결 끊기", "Disconnect"), role: .destructive) { revoke(key.id) }
                Button(language.text("취소", "Cancel"), role: .cancel) {}
            } message: { key in
                Text(AssistantKeyText.revokeWarning(label(key), language: language))
            }
        }
    }

    private func label(_ key: AssistantScopedKey) -> String {
        AssistantKeyLabels.label(key.id) ?? key.client ?? language.text("이름 없는 연결", "Unnamed connection")
    }

    private var revokeDialog: Binding<Bool> {
        Binding(get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } })
    }

    private func revoke(_ id: String) {
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            if await TripRelay.revokeScopedKey(id) {
                await store.reload()
            } else {
                message = language.text("연결을 끊지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요.", "Couldn't disconnect. Check your connection and try again.")
            }
        }
    }
}

/// AI가 할 수 있는 일을 하나씩 켜고 끈다(AIR1110A02).
struct AssistantActionTogglesView: View {
    let model: AppModel
    let language: MapHomeLanguage
    @State private var enabled: [AssistantActionKind: Bool] = Dictionary(
        uniqueKeysWithValues: AssistantActionKind.allCases.map { ($0, AssistantActionToggles.isEnabled($0)) }
    )

    /// 지우는 동작은 아래 묶음에 따로 보인다(ACT1114A07). 둘 다 기본은 켬이다.
    static func kinds(deleting: Bool) -> [AssistantActionKind] {
        AssistantActionKind.allCases.filter { kind in
            guard case let .operation(name) = kind else { return !deleting }
            return (AssistantOperations.spec(name)?.deletes ?? false) == deleting
        }
    }

    private func toggles(_ kinds: [AssistantActionKind]) -> some View {
        ForEach(kinds.filter(TravelFeature.allowsKind)) { kind in
            Toggle(kind.title(language), isOn: Binding(
                get: { enabled[kind] ?? true },
                set: { value in
                    enabled[kind] = value
                    AssistantActionToggles.set(kind, enabled: value)
                    AssistantActivitySync.settingsChanged(model: model)
                }
            ))
        }
    }

    var body: some View {
        Form {
            Group {
            Section {
                toggles(Self.kinds(deleting: false))
            } footer: {
            }
            if !Self.kinds(deleting: true).isEmpty {
                TPSection(language.text("지우는 일", "Deleting things")) { toggles(Self.kinds(deleting: true)) }
            }
        }
            .tpListRows()
        }
        .tpListStyle()
        // 다른 설정 목록과 같은 글자(UIF1115A01).
        .font(TaptionListText.title())
        .navigationTitle(language.text("AI가 할 수 있는 일", "What the AI can do"))
    }
}

/// 「AI가 한 일」 최근 한 달 기록. 항목마다 되돌리기(AIR1110A02).
struct AssistantActionLogView: View {
    let model: AppModel
    let language: MapHomeLanguage
    @State private var entries: [AssistantLogEntry] = []
    @State private var workingID: UUID?
    @State private var failedID: UUID?
    @State private var confirmsClear = false

    var body: some View {
        List {
            Group {
            if entries.isEmpty {
                Text(language.text("아직 AI가 한 일이 없어요", "The AI hasn't done anything yet")).foregroundStyle(Color.tpSecondary)
            } else {
                clearButton
            }
            ForEach(entries) { row($0) }
        }
            .tpListRows()
        }
        .tpListStyle()
        .font(TaptionListText.title())
        .navigationTitle(language.text("AI가 한 일", "What the AI did"))
        .onAppear { entries = AssistantActionLog.load() }
        // 기록 지우기(ICN1119A04): 되돌리기를 쓸 수 없게 되므로 한 번 더 묻는다. 이미 반영된 변경은 그대로 둔다.
        .confirmationDialog(language.text("AI가 한 일 기록을 모두 지울까요?", "Clear the whole AI activity log?"), isPresented: $confirmsClear, titleVisibility: .visible) {
            Button(language.text("기록 지우기", "Clear log"), role: .destructive) {
                AssistantActionLog.clear()
                entries = []
            }
            Button(language.text("취소", "Cancel"), role: .cancel) {}
        } message: {
            Text(language.text("지운 기록은 되돌리기를 쓸 수 없어요. 이미 반영된 변경은 그대로 남아요.",
                               "Cleared entries can't be undone from here. Changes already applied stay as they are."))
        }
    }

    /// 「끝난 일 지우기」(AI 탭)와 같은 모양: 쓰레기통 + 작고 굵은 보조색 글자, 목록 맨 위 오른쪽(ICN1119A08).
    private var clearButton: some View {
        HStack {
            Spacer()
            Button { confirmsClear = true } label: {
                Label(language.text("기록 지우기", "Clear log"), systemImage: "trash")
                    .font(.taptionStyle(.caption, weight: .semibold))
                    .foregroundStyle(Color.tpSecondary)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("assistant-log-clear")
        }
    }

    private func row(_ entry: AssistantLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(entry.kind.title(language)).font(TaptionListText.title())
                    .foregroundStyle(entry.isRejected ? Color.tpSecondary : Color.tpInk)
                Spacer()
                Text(entry.appliedAt.formatted(date: .abbreviated, time: .shortened)).font(TaptionListText.detail()).foregroundStyle(Color.tpSecondary)
            }
            // 반영하지 못한 명령은 흐리게, 사유와 함께 보인다. 되돌릴 것이 없다(AIP1114A05).
            Text(AITaskPanel.change(entry, language: language))
                .font(TaptionListText.detail())
                .foregroundStyle(entry.isRejected ? Color.tpSecondary : Color.tpInk)
            if let connection = AssistantConnectionName.shown(entry) {
                Text(language.text("보낸 연결: \(connection)", "From: \(connection)")).font(TaptionListText.detail()).foregroundStyle(Color.tpSecondary)
            }
            if entry.undoneAt != nil {
                Text(language.text("되돌렸어요", "Undone")).font(TaptionListText.detail()).foregroundStyle(Color.tpSecondary)
            } else if entry.irreversible == true {
                Text(language.text("되돌릴 수 없는 일이에요", "This can't be undone")).font(TaptionListText.detail()).foregroundStyle(Color.tpSecondary)
            } else if !entry.isRejected {
                Button(language.text("되돌리기", "Undo")) { undo(entry) }
                    .font(.taptionStyle(.footnote, weight: .semibold))
                    .buttonStyle(.borderless)
                    .disabled(workingID != nil)
            }
            if failedID == entry.id {
                Text(language.text("그 뒤에 바뀐 내용이 있어 되돌리지 못했어요.", "It changed afterwards, so it couldn't be undone."))
                    .font(.taptionStyle(.caption)).foregroundStyle(Color.tpDanger)
            }
        }
    }

    private func undo(_ entry: AssistantLogEntry) {
        workingID = entry.id
        Task { @MainActor in
            defer { workingID = nil }
            if await AssistantActionLog.undo(entry, model: model) {
                failedID = nil
                entries = AssistantActionLog.load()
            } else {
                failedID = entry.id
            }
        }
    }
}

/// 기존 항목을 20개 넘게 바꾸는 묶음을 반영하기 전에 묻는다(AIR1110A02).
struct AssistantConfirmHost: View {
    let model: AppModel
    let language: MapHomeLanguage
    let onNotice: (String?) -> Void
    private var inbox: AssistantInbox { .current }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .sheet(isPresented: Binding(get: { inbox.pending != nil }, set: { if !$0 { inbox.pending = nil } })) {
                if let batch = inbox.pending { confirmSheet(batch) }
            }
    }

    private func confirmSheet(_ batch: AssistantCommandBatch) -> some View {
        AssistantReviewSheet(
            batch: batch, language: language, total: AssistantBatchPolicy.changeCount(batch, plans: model.snapshot.plans),
            editReview: AssistantCommandRunner.needsEditReview(batch),
            byoaSensitiveReview: AssistantBYOAWritePolicy.containsApprovalRequired(batch)
        ) { finish(batch, apply: $0) }
    }

    private func finish(_ batch: AssistantCommandBatch, apply: Bool) {
        inbox.pending = nil
        Task { @MainActor in
            if apply {
                onNotice(await AssistantCommandRunner.apply(batch, model: model, confirmed: true)?.notice(language))
            } else {
                await AssistantCommandRunner.decline(batch)
            }
        }
    }
}

/// 「AI 규칙」(AIX1114A01 P3): AI가 배워 서버에 둔 규칙과 내가 정한 규칙. 앱이 이것으로 먼저 판단한다. 끄거나 지울 수 있다.
struct AssistantRuleListView: View {
    let language: MapHomeLanguage
    @State private var rules: [Rule] = []
    @State private var skipped: Set<String> = []

    var body: some View {
        List {
            Section {
                if rules.isEmpty { Text(language.text("아직 규칙이 없어요.", "No rules yet.")).foregroundStyle(Color.tpSecondary) }
                ForEach(rules) { rule in row(rule) }
                    .onDelete { offsets in
                        for index in offsets { AssistantRuleStore.delete(rules[index].id) }
                        reload()
                        Task { await AssistantRuleStore.sync(); reload() }
                    }
            } footer: {
            }
            .tpListRows()
            Section {
                NavigationLink(language.text("공통 규칙", "Shared rules")) { SharedRulesView(language: language) }
            }
            .tpListRows()
        }
        .tpListStyle()
        .font(TaptionListText.title())
        .navigationTitle(language.text("AI 규칙", "AI rules"))
        .task {
            reload()
            await AssistantRuleStore.sync()
            reload()
        }
    }

    private func reload() {
        let set = AssistantRuleStore.effective()
        rules = set.rules
        skipped = Set(AssistantRuleStore.split(set).skipped)
    }

    private func row(_ rule: Rule) -> some View {
        Toggle(isOn: Binding(get: { rule.enabled }, set: { on in
            AssistantRuleStore.setEnabled(rule.id, on)
            reload()
            Task { await AssistantRuleStore.sync(); reload() }
        })) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Self.title(rule.type, language)).font(.taptionStyle(.subheadline, weight: .semibold))
                Text(verbatim: Self.summary(rule)).font(.taptionStyle(.footnote)).foregroundStyle(Color.tpSecondary).lineLimit(3)
                Text(rule.isUserMade ? language.text("내가 정함", "Set by me") : language.text("AI가 만듦", "Made by AI"))
                    .font(.taptionStyle(.caption2)).foregroundStyle(Color.tpSecondary)
                if rule.enabled, skipped.contains(rule.id) {
                    Text(language.text("이 버전의 앱은 아직 쓰지 못해요.", "This app version can't use it yet."))
                        .font(.taptionStyle(.caption2)).foregroundStyle(Color.tpWarning)
                }
            }
        }
    }

    nonisolated static func title(_ type: String, _ language: MapHomeLanguage) -> String {
        switch RuleType(rawValue: type) {
        case .paymentText: language.text("결제 문자 읽기", "Reading payment texts")
        case .skipWord: language.text("넣지 않을 낱말", "Words to skip")
        case .textIgnore: language.text("결제가 아닌 글", "Not a payment")
        case .internalTransfer: language.text("내 계좌 사이 이체", "Transfers between my accounts")
        case .ownAccount: language.text("내 계좌 이름", "My account names")
        case .sourceSwitch: language.text("알림 앱별 받기", "Alerts by app")
        case .merchantCategory: language.text("가게 분류", "Shop category")
        case .receiptHint: language.text("영수증 판정", "Receipt check")
        case .calendarTitle: language.text("일정 제목 분류", "Calendar title category")
        case .placePairMode: language.text("구간 이동 수단", "Travel mode for a route")
        case .rideLine: language.text("버스·지하철 노선", "Bus and subway lines")
        case nil: type
        }
    }

    /// 「빵집, 베이커리 → cafe」처럼 조건과 결과를 그대로 보인다. 규칙의 값은 번역하지 않는다.
    nonisolated static func summary(_ rule: Rule) -> String {
        func text(_ value: RuleValue) -> String {
            switch value {
            case .text(let text): text
            case .flag(let flag): flag ? "✓" : "✕"
            case .number(let number): String(number)
            case .list(let items): items.joined(separator: ", ")
            }
        }
        let order = ["equals", "contains", "word", "name", "app", "title", "from", "to", "board", "alight", "mode", "sample"]
        let left = order.compactMap { rule.match[$0].map(text) }.joined(separator: " · ")
        let right = ["kind", "category", "title", "detailId", "mode", "line", "isReceipt", "expense", "income", "reason"].compactMap { rule.result[$0].map(text) }.joined(separator: " · ")
        return right.isEmpty ? left : "\(left) → \(right)"
    }
}



private struct AssistantReviewSheet: View {
    let batch: AssistantCommandBatch
    let language: MapHomeLanguage
    let total: Int
    let editReview: Bool
    var byoaSensitiveReview = false
    let decide: (Bool) -> Void

    var body: some View {
        let counts = Dictionary(grouping: batch.commands.filter { AssistantActionToggles.isEnabled($0.action.kind) }, by: \.action.kind)
        return NavigationStack {
            List {
            Group {
                Section {
                    if byoaSensitiveReview {
                        Text(language.text("AI 비서가 삭제 또는 민감한 변경을 요청했어요. 확인 후 반영할까요?", "The AI assistant requested a deletion or sensitive change. Review and apply?"))
                    } else if editReview {
                        Text(language.text("직접 수정한 뒤 5분 안에 AI 변경 요청이 온 여행 일정이 있어요. 함께 반영할까요?", "An AI change was requested within five minutes of your trip edit. Apply these changes?"))
                    } else {
                        Text(language.text(
                        "AI 비서가 기존 항목 \(total)개를 한꺼번에 바꾸려고 해요. 반영할까요?",
                        "The AI assistant wants to change \(total) existing items at once. Apply?"
                        ))
                    }
                    ForEach(AssistantActionKind.allCases.filter { counts[$0] != nil }) { kind in
                        LabeledContent(kind.title(language), value: "\(counts[kind]?.count ?? 0)")
                    }
                }
                Section {
                    Button(language.text("모두 반영", "Apply all")) { decide(true) }
                    Button(language.text("반영하지 않기", "Don't apply"), role: .destructive) { decide(false) }
                } footer: {
                    Text(language.text("반영한 뒤에도 「AI가 한 일」에서 하나씩 되돌릴 수 있어요. 닫으면 다음에 다시 물어요.",
                                       "You can still undo each one in What the AI did. If you close this, you'll be asked again next time."))
                }
            }
            .tpListRows()
        }
        .tpListStyle()
            .navigationTitle(language.text("AI 비서 요청 확인", "Review AI assistant requests"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

#if DEBUG && targetEnvironment(simulator)
import TaptionPlanStore

struct TripReviewRestartPreview: View {
    @State private var status = "준비 중"
    @State private var reviewing = false
    private let batch = AssistantCommandBatch(commands: [
        .init(id: "test-change", action: .deleteTrip(tripID: "sample"))
    ], invalidIDs: [])
    private let store = UserDefaults(suiteName: "test.trip.review.restart")!

    var body: some View {
        Text(status)
            .onAppear {
                let journal = AssistantCommandJournal(defaults: store)
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-seedTripReview") {
                    store.removePersistentDomain(forName: "test.trip.review.restart")
                    let now = Date()
                    let item = TravelTripItem(tripID: "sample", itemID: "one", kind: "meal", title: "시험", start: now,
                                              end: now.addingTimeInterval(60), startOffsetSeconds: 0, endOffsetSeconds: 0, planID: nil)
                    AssistantLiveSync(editStore: store).noteItemChange(item, now: now)
                    status = "수정 저장"
                    return
                }
                let date = Date().addingTimeInterval(args.contains("-afterDeadline") ? 360 : 0)
                let sync = AssistantLiveSync(editStore: store, now: date)
                if sync.protection(for: batch.commands[0].action, plans: [], now: date) == .confirm {
                    journal.requireReview([batch.commands[0].id])
                }
                reviewing = AssistantCommandRunner.needsEditReview(batch, defaults: store)
                if !reviewing, journal.pending.first?.reason == "declined",
                   AssistantCommandLedger.unseen(batch, defaults: store).commands.isEmpty {
                    status = "거절 유지"
                }
            }
            .sheet(isPresented: $reviewing) {
                AssistantReviewSheet(batch: batch, language: .korean, total: 1,
                                     editReview: AssistantCommandRunner.needsEditReview(batch, defaults: store)) { apply in
                    guard !apply else { return }
                    AssistantCommandJournal(defaults: store).recordDecline(batch)
                    reviewing = false
                    status = "거절 저장"
                }
            }
    }
}
#endif
