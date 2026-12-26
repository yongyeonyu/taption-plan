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

/// AI 연결마다 키 하나(SEC1110A01·AIR1110A02). 추가·목록·폐기·연장·권한 바꾸기·연결 안내 복사.
/// 연결 안내에는 그 연결의 키만 넣고 주 키는 넣지 않는다.
/// 권한·기간은 같은 키를 다시 올려 바로 바꾼다. 화면을 닫아도 예전 권한의 키가 남지 않는다(REV1110A06).
struct AssistantConnectionsSection: View {
    let language: MapHomeLanguage
    let host: String
    /// 주 키가 바뀌면 목록을 다시 읽는다.
    let masterKey: String
    let store: AssistantConnectionStore

    /// PIN을 물은 뒤 할 일: 새 연결 또는 연장·권한 바꾸기(SEC1110A02).
    private enum PINTask: Identifiable {
        case create(label: String, scope: AssistantKeyScope, period: AssistantKeyPeriod)
        case replace(AssistantScopedKey, scope: AssistantKeyScope)

        var id: String {
            switch self {
            case let .create(label, scope, period): "c.\(label).\(scope.rawValue).\(period.rawValue)"
            case let .replace(key, scope): "r.\(key.id).\(scope.rawValue)"
            }
        }
    }

    private var keys: [AssistantScopedKey]? { store.keys }
    @State private var isWorking = false
    @State private var isAdding = false
    @State private var copiedID: String?
    @State private var message: String?
    @State private var pinTask: PINTask?
    /// 추가 시트가 닫힌 뒤에 PIN 시트를 띄운다. 같은 순간에 닫고 띄우면 PIN 시트가 빠질 수 있다.
    @State private var queuedTask: PINTask?
    /// 키체인에 글자가 남아 있는 연결. 목록을 읽을 때만 키체인을 본다.
    @State private var copyableIDs: Set<String> = []
    /// 끊기 전 확인(CUE1110A01). 끊으면 그 AI가 보내 두고 아직 반영되지 않은 명령도 서버에서 지워진다.
    @State private var pendingRevoke: AssistantScopedKey?

    var body: some View {
        Section {
            if let keys {
                if keys.isEmpty {
                    Text(language.text("AI 연결이 없어요", "No AI connections")).foregroundStyle(Color.tpSecondary)
                }
                ForEach(keys) { row($0) }
            } else {
                ProgressView()
            }
            if let message { Text(message).font(.taptionStyle(.footnote)).foregroundStyle(Color.tpSecondary) }
        } header: {
            Text(language.text("기존 연결 키 관리", "Existing connection keys"))
                .tpSectionHeader()
        } footer: {
            Text(language.text(
                "이미 연결한 키를 확인하거나 끊을 수 있어요. 새 외부 AI 연결은 BOKKI BYOA에서 진행해요.",
                "Review or disconnect existing keys here. Connect new external AIs in BOKKI BYOA."
            ))
        }
        .task(id: masterKey) { await reload() }
        .sheet(isPresented: $isAdding, onDismiss: {
            pinTask = queuedTask
            queuedTask = nil
        }) {
            AssistantConnectionForm(language: language) { label, scope, period in
                queuedTask = .create(label: label, scope: scope, period: period)
                isAdding = false
            }
        }
        .sheet(item: $pinTask) { task in
            AssistantPINSheet.gate(language: language) { pin in await run(task, pin: pin) }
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

    private func label(_ key: AssistantScopedKey) -> String {
        AssistantKeyLabels.label(key.id) ?? key.client ?? language.text("이름 없는 연결", "Unnamed connection")
    }

    private func expiryText(_ key: AssistantScopedKey) -> String {
        guard let expiresAt = key.expiresAt else { return language.text("만료 없음", "No expiry") }
        return expiresAt <= .now
            ? language.text("끝남", "Expired")
            : language.text("\(AssistantKeyText.date(expiresAt))까지", "Until \(AssistantKeyText.date(expiresAt))")
    }

    private func row(_ key: AssistantScopedKey) -> some View {
        let expired = key.expiresAt.map { $0 <= .now } ?? false
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(label(key), systemImage: key.scope == .write ? "pencil.circle" : "eye")
                    .font(TaptionListText.title())
                Spacer()
                Text(key.scope.title(language)).font(TaptionListText.detail()).foregroundStyle(Color.tpSecondary)
            }
            if let host = key.host, !host.isEmpty { Text(host).font(TaptionListText.detail().monospaced()).foregroundStyle(Color.tpSecondary) }
            if let last = key.searchedAt {
                Text(language.text("기록 검색 \(key.searchCount)회 · 마지막 ", "Record searches: \(key.searchCount) · Last ") + last.formatted(date: .abbreviated, time: .shortened))
                    .font(TaptionListText.detail()).foregroundStyle(Color.tpSecondary)
            }
            Text(expiryText(key)).font(TaptionListText.detail()).foregroundStyle(expired || key.expiresSoon() ? Color.tpDanger : Color.tpSecondary)
            // OAuth 연결의 권한은 승인 화면에서 정해져 여기서 바꾸지 않는다.
            if key.source != "oauth" {
                Toggle(language.text("기록 수정 허용", "Allow record edits"), isOn: Binding(
                    get: { key.scope == .write },
                    set: { ask(key, scope: $0 ? .write : .read) }
                ))
                // 스위치가 줄보다 커서 아래 「연결 끊기」를 덮지 않게 자리를 준다.
                .frame(minHeight: 40)
                .padding(.bottom, 6)
            }
            HStack {
                if copyableIDs.contains(key.id), !expired {
                    Button(copiedID == key.id ? language.text("복사했어요", "Copied") : language.text("연결 안내 복사", "Copy setup")) {
                        if let token = AssistantKeyStore.token(for: key.id) { Task { await copy(token: token, key: key) } }
                    }
                }
                if key.expiresSoon(), key.source != "oauth" {
                    Button(language.text("연장", "Extend")) { ask(key, scope: key.scope) }
                }
                Spacer()
                Button(language.text("연결 끊기", "Disconnect"), role: .destructive) { pendingRevoke = key }
            }
            .buttonStyle(.borderless)
        }
        .disabled(isWorking)
    }

    private func reload() async {
        await store.reload()
        let next = Set((store.keys ?? []).map(\.id).filter { AssistantKeyStore.token(for: $0) != nil })
        if next != copyableIDs { copyableIDs = next }
        if store.loadFailed { message = language.text("연결 목록을 읽지 못했어요.", "Couldn't load the connections.") }
    }

    private func ask(_ key: AssistantScopedKey, scope: AssistantKeyScope) {
        guard !isWorking else { return }
        pinTask = .replace(key, scope: scope)
    }

    /// PIN과 함께 키를 올린다. 연장·권한 바꾸기는 같은 키·이름·기간으로 다시 올려 서버의 권한을 바로 바꾼다.
    /// 기기에 키 글자가 없는 연결은 새 키를 만들고 예전 키를 곧바로 폐기한다.
    private func run(_ task: PINTask, pin: String) async -> String? {
        isWorking = true
        defer { isWorking = false }
        let label: String, scope: AssistantKeyScope, period: AssistantKeyPeriod, old: AssistantScopedKey?
        switch task {
        case let .create(name, chosen, length):
            (label, scope, period, old) = (name, chosen, length, nil)
        case let .replace(key, chosen):
            label = AssistantKeyLabels.label(key.id) ?? language.text("이름 없는 연결", "Unnamed connection")
            (scope, period, old) = (chosen, AssistantKeyLabels.period(key.id), key)
        }
        let kept = old.flatMap { AssistantKeyStore.token(for: $0.id) }
        let provider = old.flatMap { AssistantKeyProviders.provider($0.id) }
        switch await TripRelay.registerScopedKey(label: label, scope: scope, period: period, pin: pin, provider: provider, existing: kept) {
        case let .created(key, token):
            message = await finish(key, token: token, replacing: kept == nil ? old : nil, updated: kept != nil)
            await reload()
            return nil
        case let .refused(refusal):
            return refusal.text(language)
        case .failed:
            return old == nil ? language.text("연결을 만들지 못했어요.", "Couldn't create the connection.")
                : language.text("연결을 바꾸지 못했어요.", "Couldn't update the connection.")
        }
    }

    /// 만든 뒤 할 일과 보여 줄 문구. 새 키로 갈았으면 예전 키를 기다리지 않고 폐기한다.
    private func finish(_ key: AssistantScopedKey, token: String, replacing old: AssistantScopedKey?, updated: Bool) async -> String {
        if updated { return language.text("연결을 바꿨어요. AI에 다시 붙여 넣지 않아도 돼요.", "Connection updated. No need to paste it again.") }
        guard await copy(token: token, key: key) else { return inviteFailure }
        if let old, await !TripRelay.revokeScopedKey(old.id) {
            return language.text("새 연결 안내를 복사했어요. 예전 키는 폐기하지 못했으니 목록에서 폐기해 주세요.",
                                 "New setup copied. The old key couldn't be revoked; revoke it in the list.")
        }
        return language.text("연결 안내를 복사했어요. AI에 붙여 넣어 주세요.", "Setup copied. Paste it into the AI.")
    }

    private var inviteFailure: String {
        language.text("초대 링크를 만들지 못했어요. 다시 시도해 주세요.", "Could not create an invite. Try again.")
    }

    @discardableResult
    private func copy(token: String, key: AssistantScopedKey) async -> Bool {
        // 이 기기에만 10분 동안 둔다(SEC1110A02). 키 대신 1회용 주소를 먼저 쓴다(SET1110A01).
        // Cue·Muse는 MCP 주소와 키를 따로 넣으므로 키만 복사한다(CUE1110A01, MUS1120A01).
        if AssistantKeyProviders.provider(key.id)?.usesKeyConnector == true {
            AssistantClipboard.copy(token)
        } else {
            guard let link = await TripRelay.agentInvite(token) else {
                message = inviteFailure
                return false
            }
            AssistantClipboard.copy(link)
        }
        copiedID = key.id
        return true
    }

    private var revokeDialog: Binding<Bool> {
        Binding(get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } })
    }

    private func revoke(_ id: String) {
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            if await TripRelay.revokeScopedKey(id) {
                await reload()
            } else {
                message = language.text("연결을 끊지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요.", "Couldn't disconnect. Check your connection and try again.")
            }
        }
    }
}

/// 「AI 연결 추가」: 이름(필수, 20자까지), 기록 수정 허용(기본 켬), 기간(기본 90일).
struct AssistantConnectionForm: View {
    let language: MapHomeLanguage
    let onCreate: (String, AssistantKeyScope, AssistantKeyPeriod) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var allowsEdits = true
    @State private var period = AssistantKeyPeriod.quarter

    var body: some View {
        NavigationStack {
            Form {
            Group {
                Section {
                    TextField(language.text("이름 (예: 피클, ChatGPT)", "Name (e.g. Pickle, ChatGPT)"), text: $name)
                    if name.count > AssistantKeyLabels.maxLength {
                        Text(language.text("이름은 20자까지예요.", "Names can be up to 20 characters."))
                            .font(.taptionStyle(.footnote)).foregroundStyle(Color.tpDanger)
                    }
                    Toggle(language.text("기록 수정 허용", "Allow record edits"), isOn: $allowsEdits)
                    // 대표 결정(2026-12-06, SET1204A01): 사용 기간은 기본(90일) 고정, 고르기 줄은 숨긴다.
                } footer: {
                    Text(language.text("이름은 이 기기에만 저장돼요.", "The name is stored only on this device."))
                }
            }
            .tpListRows()
        }
        .tpListStyle()
            .navigationTitle(language.text("AI 연결 추가", "Add AI connection"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("만들기", "Create")) {
                        if let label = AssistantKeyLabels.clean(name) { onCreate(label, allowsEdits ? .write : .read, period) }
                    }
                    .disabled(AssistantKeyLabels.clean(name) == nil)
                }
            }
        }
        .presentationDetents([.medium])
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
