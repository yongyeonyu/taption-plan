import LocalAuthentication
import BOKKIBYOA
import SwiftUI
import UIKit

/// 메인 메뉴 → 연결 → 「AI 연결」(AIR1110A03, 예전 「AI 비서」). AI별 연결, 연결 키 관리(승인 PIN은 앱 비밀번호, PIN1110A01),
/// 할 수 있는 일·한 일을 둔다. 기록 공유 수준·보관 기간 고르기는 없앴고(ASM1115A01), 서버 기록 지우기는 데이터 보호 화면에 있다.
struct AssistantSettingsView: View {
    @Environment(\.scenePhase) private var phase
    @State private var restored: BYOAHub?
    @State private var deviceConnectionTask: Task<Void, Never>?
    @State private var deviceConnectionGeneration = UUID()
    @State private var deviceConnectionFailed = false
    @State private var showDeviceConnectionApproval = false
    private var mayRestore: Bool {
        PlanDeviceIdentity.canRestore(access: access, locked: model.isAppLocked, active: phase == .active)
    }
    private var hub: BYOAHub? {
        guard mayRestore, let restored, restored.session.expires > Int(Date.now.timeIntervalSince1970) else { return nil }
        return restored
    }
    @Bindable var model: AppModel
    let language: MapHomeLanguage

    @Environment(\.dismiss) private var dismiss
    @State private var relayKey = TripRelay.key
    @State private var store = AssistantConnectionStore()
    @State private var selected: AssistantAIProvider?
    @AppStorage(AssistantRegistration.reconnectKey) private var needsReconnect = false
    @State private var access = ServerAIConnectionAccess.from(AssistantQuotaStore.shared.load())
    @State private var jobCount = AssistantAIJob.enabled().count

    var body: some View {
        NavigationStack {
            Form {
            Group {
                // HUX1215A01: AI 연결 화면 맨 위 신뢰 한 줄(좌표 비전송 원칙).
                Section {
                    Label(
                        language.text("좌표는 기기 밖으로 나가지 않아요", "Coordinates never leave your device"),
                        systemImage: "lock.shield"
                    )
                    .font(.taptionStyle(.footnote, weight: .medium))
                    .foregroundStyle(Color.tpSecondary)
                    .accessibilityIdentifier("assistantPrivacyTrustLine")
                }
                BYOAAppSettings(product: "plan", hub: model.isAppLocked ? nil : hub) {
                    Text(language.text("연결 수는 등록된 권한을 뜻해요. 온라인 상태나 작업 승인은 별도로 확인해요.",
                                       "Connection counts show registered permissions. Online status and action approval are separate."))
                        .font(.footnote)
                        .foregroundStyle(Color.tpSecondary)
                    NavigationLink { AssistantAIJobsView(model: model, language: language) } label: {
                        LabeledContent(language.text("AI에게 맡긴 일", "Jobs for the AI"), value: "\(jobCount)")
                    }
                    .accessibilityIdentifier("planAIJobs")
                    NavigationLink(language.text("세부 권한", "Detailed permissions")) { AssistantActionTogglesView(model: model, language: language) }
                    NavigationLink(language.text("AI가 한 일", "What the AI did")) { AssistantActionLogView(model: model, language: language) }
                    NavigationLink(language.text("AI 규칙", "AI rules")) { AssistantRuleListView(language: language) }
                }
                if needsReconnect { reconnectSection }
                // QTA1124A01 4-3: 외부 AI 연결은 구매(또는 베타) 뒤에만. 무료는 잠금 한 줄, 플랜을 모르면 그리지 않는다.
                switch access {
                case .open:
                    if hub == nil,
                       let connection = PlanDeviceIdentity.approvedConnection(Bundle.main.infoDictionary ?? [:]) {
                        Section {
                            Button(language.text("이 기기를 BOKKI BYOA에 연결", "Connect this device to BOKKI BYOA")) {
                                showDeviceConnectionApproval = true
                            }
                            .disabled(deviceConnectionTask != nil || !mayRestore)
                            if deviceConnectionTask != nil { ProgressView() }
                            if deviceConnectionFailed {
                                Text(language.text("기기 연결을 확인하지 못했어요. 다시 시도해 주세요.",
                                                   "Couldn't verify this device connection. Try again."))
                                    .foregroundStyle(Color.tpSecondary)
                            }
                        }
                        .confirmationDialog(
                            language.text("이 기기를 연결할까요? 개인 기록과 좌표는 보내지 않아요.",
                                          "Connect this device? Your records and coordinates stay here."),
                            isPresented: $showDeviceConnectionApproval
                        ) {
                            Button(language.text("기기 연결", "Connect device")) { connectDevice(connection) }
                        }
                    }
                    if let hub { PlanHubSettings(hub: hub, model: model, language: language) }
                    Section {
                        NavigationLink(language.text("AI와 한 줄로 공유", "Share a one-line request")) {
                            PlanLocalHandoff(model: model, language: language)
                        }
                        .accessibilityIdentifier("planLocalHandoff")
                    }
                    AssistantProviderListSection(language: language, store: store) { selected = $0 }
                    if let relayKey, let host = TripRelay.host {
                        AssistantConnectionsSection(language: language, host: host, masterKey: relayKey, store: store)
                    }
                case .locked:
                    Section {
                        Label(language.text("외부 AI 연결은 구매 후 사용할 수 있어요", "External AI connections need the purchase"), systemImage: "lock")
                            .foregroundStyle(Color.tpSecondary)
                    }
                case .unknown:
                    Section {
                        Text(language.text("AI 연결 상태를 아직 확인하지 못했어요. 인터넷에 연결된 뒤 다시 열어 주세요.",
                                           "Couldn't check the AI connection status yet. Open this again when you're online."))
                            .foregroundStyle(Color.tpSecondary)
                    }
                }
                ServerSearchSettingSection(language: language)
                DictationEngineSettingSection(language: language)
                SharedRulesContributeSection(language: language)
                ServerAIConsentSection(language: language)
                ServerAIQuotaSection(language: language)
                TPSection(language.text("보안", "Security")) {
                    AssistantServerEraseRow(model: model, language: language)
                }
            }
            .tpListRows()
        }
        .tpListStyle()
        // 대표 지시(AIC1111A01): 메뉴 「AI 연결」 글자를 한 단계 작게.
        .font(.taptionStyle(.subheadline))
            .navigationTitle(language.text("AI 연결", "AI connections"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: selected) { _, next in
                // 목록으로 돌아오면 단계를 잊는다. 다시 만들어진 화면(다른 앱에 다녀옴)은 아래 task에서 되살린다.
                if next == nil { AssistantGuideMemory.shared.end() }
            }
            .navigationDestination(item: $selected) { provider in
                AssistantProviderView(provider: provider, language: language, store: store)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(language.text("완료", "Done")) { dismiss() } }
            }
            .onAppear { jobCount = AssistantAIJob.enabled().count }
            .task(id: mayRestore) {
                guard mayRestore else { restored = nil; return }
                let saved = try? PlanDeviceIdentity.restore(info: Bundle.main.infoDictionary ?? [:])
                guard !Task.isCancelled, mayRestore else { return }
                restored = saved
                guard let saved else { return }
                while !Task.isCancelled {
                    let remaining = Double(saved.session.expires) - Date.now.timeIntervalSince1970
                    guard remaining > 0 else { restored = nil; return }
                    do { try await Task.sleep(for: .seconds(min(remaining, 3600))) }
                    catch { return }
                }
            }
            .onChange(of: mayRestore) { _, allowed in
                if !allowed { cancelDeviceConnection() }
            }
            .onDisappear { cancelDeviceConnection() }
            .task {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-aiConnectPreview"),
                   ProcessInfo.processInfo.arguments.contains("-offlineManagerCheck") { return }
                #endif
                AssistantLiveSync.resetHiddenChoices()
                if selected == nil, let active = AssistantGuideMemory.shared.activeProvider() { selected = active }
                await AssistantRegistration.ensureReady()
                relayKey = TripRelay.key
                _ = await AssistantCommandGateway.fetchQuota(env: .live)
                access = ServerAIConnectionAccess.from(AssistantQuotaStore.shared.load())
                await store.reload()
            }
        }
    }

    private func connectDevice(_ connection: AgentConnection) {
        guard mayRestore, deviceConnectionTask == nil else { return }
        let generation = UUID()
        deviceConnectionGeneration = generation
        deviceConnectionFailed = false
        deviceConnectionTask = Task { @MainActor in
            defer {
                if deviceConnectionGeneration == generation { deviceConnectionTask = nil }
            }
            do {
                let connected = try await PlanDeviceIdentity.shared.connect(to: connection) {
                    deviceConnectionGeneration == generation && mayRestore
                }
                guard !Task.isCancelled, deviceConnectionGeneration == generation, mayRestore else { return }
                restored = connected
            } catch {
                if !Task.isCancelled, deviceConnectionGeneration == generation, mayRestore {
                    deviceConnectionFailed = true
                }
            }
        }
    }

    private func cancelDeviceConnection() {
        deviceConnectionGeneration = UUID()
        deviceConnectionTask?.cancel()
        deviceConnectionTask = nil
        showDeviceConnectionApproval = false
    }

    private var reconnectSection: some View {
        Section {
            Text(language.text(
                "보안 업데이트로 예전 AI 연결을 모두 끊었어요. 쓰던 AI를 아래에서 다시 연결해 주세요.",
                "A security update disconnected your previous AI connections. Reconnect the AIs you use below."
            )).font(.taptionStyle(.footnote))
            Button(language.text("알겠어요", "Got it")) { needsReconnect = false }
        }
    }
}

/// 데이터 보호 화면의 「AI 서버 기록 모두 지우기」(ASM1115A01). 예전 「AI 연결 › 새 키로 바꾸기」와 같은 일을 한다:
/// 새 주 키를 등록하고 예전 키로 서버의 AI용 키·기록·명령·계획을 지운 뒤 바꾼다(SEC1110A02).
struct AssistantServerEraseRow: View {
    let model: AppModel
    let language: MapHomeLanguage
    @State private var isRotating = false
    @State private var isConfirming = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(language.text(
                "서버에 올린 기록과 모든 AI 연결, PIN을 지워요. 쓰던 AI는 다시 연결해야 해요. 연결 키가 새어 나간 것 같을 때 쓰세요.",
                "Deletes the records on the server, every AI connection and the PIN. You'll need to reconnect the AIs you use. Use it if a connection key may have leaked."
            ))
            .font(.tp(11, .medium))
            .foregroundStyle(Color.tpSecondary)
            Button(language.text("AI 서버 기록 모두 지우기", "Erase all AI server records"), role: .destructive) { isConfirming = true }
                .font(.tp(13, .semibold))
                .disabled(isRotating || AssistantRelayGate.isRotating || TripRelay.key == nil)
                .confirmationDialog(
                    language.text("새 키로 바꿀까요?", "Replace the link key?"), isPresented: $isConfirming, titleVisibility: .visible
                ) {
                    Button(language.text("바꾸고 모두 지우기", "Replace and delete everything"), role: .destructive) { erase() }
                    Button(language.text("취소", "Cancel"), role: .cancel) {}
                } message: {
                    Text(language.text(
                        "서버에 올린 기록과 모든 AI 연결, PIN이 지워져요. 쓰던 AI는 다시 연결해야 해요.",
                        "The records on the server, every AI connection and the PIN are deleted. You'll need to reconnect the AIs you use."
                    ))
                }
            if let note {
                Text(note).font(.tp(11, .medium)).foregroundStyle(Color.tpSecondary)
            }
        }
    }

    private func erase() {
        guard !isRotating else { return }
        isRotating = true
        let model = model
        Task { @MainActor in
            defer { isRotating = false }
            guard await TripRelay.rotateMasterKey() != nil else {
                note = AssistantKeyText.rotationFailed(language)
                return
            }
            note = language.text("지웠어요.", "Erased.")
            await AssistantActivitySync.run(model: model)
        }
    }
}

extension AssistantRetention {
    /// 보관 기간 고르기를 화면에서 없앴다(ASM1115A01). 30일로 두었던 기기는 한 번 7일로 내리고 서버의 날들을 지워 새 기간으로 다시 올리게 한다.
    /// 바꿨으면 true.
    @MainActor @discardableResult
    static func retireMonth(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.integer(forKey: defaultsKey) == month.rawValue else { return false }
        defaults.set(week.rawValue, forKey: defaultsKey)
        AssistantActivityUploadGate.reset()
        AssistantActivitySync.requestClear(defaults: defaults)
        return true
    }
}

/// 앱 상태를 지켜보고 하루 기록을 올린다. 지도 화면 본문이 저장마다 다시 그려지지 않게 따로 둔다.
private struct AssistantActivityObserver: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                await AssistantRegistration.ensureReady()
                AssistantRetention.retireMonth()
                await AssistantActivitySync.run(model: model)
            }
            .onChange(of: scenePhase) { _, phase in
                AssistantBubbleBoard.current.noteScene(background: phase == .background, active: phase == .active)
                AssistantBubbleBoard.current.startPendingReveal(covered: model.isAppLocked)
                switch phase {
                case .active: Task { await AssistantActivitySync.run(model: model) }
                case .background: AssistantActivitySync.runInBackground(model: model)
                default: break
                }
            }
            .onChange(of: model.isAppLocked) { _, locked in
                AssistantBubbleBoard.current.startPendingReveal(covered: locked)
            }
            .task {
                // 말풍선 파일은 한 번만 읽고, 시간 창은 30초마다 메모리에서만 본다. 바뀔 때만 다시 그려진다(BUB1110A01).
                // 앱을 켤 때와 날이 바뀔 때 지난 날의 event 말풍선을 지운다(BUB1110A02).
                var cleanedDay: Date?
                AssistantBubbleBoard.current.noteColdLaunch()
                while !Task.isCancelled {
                    let today = Calendar.autoupdatingCurrent.startOfDay(for: .now)
                    if cleanedDay != today {
                        AssistantBubbleStore.cleanExpired()
                        cleanedDay = today
                    }
                    AssistantBubbleBoard.current.startPendingReveal(covered: model.isAppLocked)
                    AssistantBubbleBoard.current.refresh()
                    try? await Task.sleep(for: .seconds(30))
                }
            }
            .onChange(of: model.snapshotSavedAt) { _, _ in AssistantActivitySync.requestSoon(model: model) }
            .onChange(of: model.rawDayRevisionSignal) { _, _ in AssistantActivitySync.requestSoon(model: model) }
    }
}

/// 알림은 이 작은 뷰만 지켜본다. 지도 화면 본문은 알림 때문에 다시 계산되지 않는다(REV1110A06).
private struct AssistantNoticeHost: View {
    private var inbox: AssistantInbox { .current }

    var body: some View {
        Group {
            if let notice = inbox.notice {
                AssistantNoticeBanner(text: notice) { inbox.show(nil) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // 알림이 툭 나타났다 사라지지 않게(동작 줄이기면 끈다).
        .animation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.2), value: inbox.notice)
    }
}

/// 명령을 반영한 뒤 잠깐 보이는 알림. 누르면 바로 닫힌다.
private struct AssistantNoticeBanner: View {
    let text: String
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            Label(text, systemImage: "sparkles")
                .font(.tp(13, .semibold))
                .foregroundStyle(Color.tpInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .mapHomeGlass(in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.bottom, 96)
        .task(id: text) {
            // 자동으로 닫히는 알림이라 VoiceOver 사용자에게 한 번 읽어 준다.
            AccessibilityNotification.Announcement(text).post()
            try? await Task.sleep(for: .seconds(4))
            onClose()
        }
    }
}

extension MapHomeView {
    /// AI 비서 시트·알림·기록 올리기를 지도 화면에 붙인다.
    func assistantLayers<Content: View>(_ content: Content) -> some View {
        content
            .overlay(alignment: .top) { RecordDayPanel(focus: recordFocus, model: model, language: language) }
            .sheet(isPresented: $isAssistantPresented) {
                AssistantSettingsView(model: model, language: language)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .overlay(alignment: .bottom) {
                LedgerTollRepeatObserver(model: model)
                if TripRelay.isAvailable {
                    AssistantActivityObserver(model: model)
                    AssistantConfirmHost(model: model, language: language) { AssistantInbox.current.show($0) }
                    AssistantScreenHost(language: language, locked: model.isAppLocked) { screen, target in
                        if let target, let day = AssistantCommandParser.day(target.day, calendar: .current) {
                            openRecordDay(day, target.mode)
                        } else { openAssistantScreen(screen) }
                    }
                    AssistantQuestionHost(language: language)
                }
                AssistantBubbleLinkBar(language: language)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 16)
                    .padding(.bottom, 150)
                AssistantNoticeHost()
            }
    }
}

extension MapHomeView {
    /// AI가 열어 달라고 한 화면(ACX1112A01). 메뉴 단추가 하는 일과 같다.
    func openAssistantScreen(_ screen: AssistantScreen) {
        switch screen {
        case .paymentAutomation, .shortcuts: isShortcutsGuidePresented = true
        case .aiConnection: isAssistantPresented = true
        case .ledger: LedgerPresenter.shared.isPresented = true
        case .dataProtection: isDataProtectionPresented = true
        case .settings:
            openMenu()
            isSettingsMenuExpanded = true
        case .salary: isSalarySettingsPresented = true
        case .carAudio: isCarAudioSheetPresented = true
        case .alarm: isAlarmSettingsPresented = true
        case .placeBook: isPlaceBookPresented = true
        case .passport: isPassportPresented = true
        case .unconfirmedReview: isUnconfirmedReviewPresented = true
        case .travel: isTravelHomePresented = true
        // ACT1114A07
        case .dayCard: isDailyCardPresented = true
        case .calendarConnect: isCalendarConnectPresented = true
        case .categoryAdd: isCategoryAddPresented = true
        // 이 둘은 `AssistantScreenHost`가 직접 띄운다.
        case .paymentAlerts, .aiRules: break
        }
    }
}

/// 열어 달라는 화면 요청을 지켜보다 앱이 앞에 있을 때 띄운다(ACX1112A01). 지도 화면 본문은 이 때문에 다시 계산되지 않는다.
/// 「BOKKI 결제」 자동화 안내는 링크가 있으면 여기서 바로 띄운다. 스위치는 사용자가 단축어 앱에서 켠다.
private struct AssistantScreenHost: View {
    let language: MapHomeLanguage
    let locked: Bool
    let open: (AssistantScreen, AssistantRecordTarget?) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var isTutorialPresented = false
    /// 지도 화면에 단추가 없는 목록 화면(결제 알림 받기·AI 규칙, ACT1114A07).
    @State private var list: AssistantScreen?

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: "\(AssistantScreenRequest.shared.revision)|\(locked)|\(scenePhase == .active)") { show() }
            .sheet(isPresented: $isTutorialPresented) {
                if let link = BokkiPaymentShortcut.automationLink { BokkiPaymentAddPopup(link: link, language: language) }
            }
            .sheet(isPresented: Binding(get: { list != nil }, set: { if !$0 { list = nil } })) {
                NavigationStack {
                    Group {
                        if list == .aiRules { AssistantRuleListView(language: language) } else { PaymentAlertSourcesView(language: language) }
                    }
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(language.text("완료", "Done")) { list = nil } } }
                }
            }
    }

    private func show() {
        let target = AssistantScreenRequest.shared.record
        guard !locked, scenePhase == .active, let screen = AssistantScreenRequest.shared.take() else { return }
        if screen == .paymentAutomation, BokkiPaymentShortcut.hasAutomationLink { isTutorialPresented = true }
        else if screen == .paymentAlerts || screen == .aiRules { list = screen }
        else { open(screen, target) }
    }
}

extension View {
    func mapHomeAssistant(_ host: MapHomeView) -> some View { host.assistantLayers(self) }
}

/// 「AI 연결 › AI에게 맡긴 일」(대표 결정 2026-12-06, SET1204A01). AI가 주기적으로 할 일과 리마인드를 고른다.
/// 고른 목록은 앱 상태(`settings.aiJobs`)로 AI에게 간다. 동작 하나하나의 허용은 「세부 권한」에 있다.
struct AssistantAIJobsView: View {
    let model: AppModel
    let language: MapHomeLanguage
    @State private var on: [AssistantAIJob: Bool] = Dictionary(
        uniqueKeysWithValues: AssistantAIJob.allCases.map { ($0, AssistantAIJob.isOn($0)) }
    )

    static func title(_ job: AssistantAIJob, _ language: MapHomeLanguage) -> String {
        switch job {
        case .bubble: language.text("말풍선 자동화", "Speech bubbles")
        case .recordFix: language.text("자동 기록 조정", "Fix day records")
        case .ledger: language.text("가계부 정리", "Tidy the ledger")
        case .tripShare: language.text("여행 계획 공유", "Share trip plans")
        case .goalCoach: language.text("목표 달성 코치", "Goal coach")
        case .dayCard: language.text("하루 요약 카드", "Day summary card")
        case .memoPolish: language.text("메모 다듬기", "Polish memos")
        case .remindPlan: language.text("일정", "Schedules")
        case .remindNote: language.text("노트", "Notes")
        case .remindTodo: language.text("할 일", "To-dos")
        }
    }

    static func icon(_ job: AssistantAIJob) -> String {
        switch job {
        case .bubble: "bubble.left"
        case .recordFix: "wand.and.stars"
        case .ledger: "wonsign.circle"
        case .tripShare: "airplane"
        case .goalCoach: "target"
        case .dayCard: "rectangle.on.rectangle"
        case .memoPolish: "pencil.line"
        case .remindPlan: "calendar"
        case .remindNote: "note.text"
        case .remindTodo: "checklist"
        }
    }

    private func toggles(_ jobs: [AssistantAIJob]) -> some View {
        ForEach(jobs) { job in
            Toggle(isOn: Binding(
                get: { on[job] ?? job.startsOn },
                set: { value in
                    on[job] = value
                    AssistantAIJob.set(job, on: value)
                    // 바꾼 목록을 바로 앱 상태로 올린다(바뀐 것만 올라감).
                    AssistantActivitySync.settingsChanged(model: model)
                }
            )) {
                Label(Self.title(job, language), systemImage: Self.icon(job))
            }
        }
    }

    var body: some View {
        Form {
            Group {
                TPSection(language.text("AI에게 맡길 일", "Jobs for the AI")) {
                    toggles(AssistantAIJob.allCases.filter { !$0.isReminder })
                }
                TPSection(language.text("리마인드", "Reminders")) {
                    toggles(AssistantAIJob.allCases.filter(\.isReminder))
                }
                Section {
                    NavigationLink(language.text("세부 권한", "Detailed permissions")) { AssistantActionTogglesView(model: model, language: language) }
                }
            }
            .tpListRows()
        }
        .tpListStyle()
        .font(.taptionStyle(.subheadline))
        .navigationTitle(language.text("AI에게 맡긴 일", "Jobs for the AI"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 계정과 호스트는 인증된 제품 서버 연결부에서만 제공한다. 기존 중계 키를 재사용하지 않는다.
@MainActor
final class PlanDeviceIdentity {
    static let shared = PlanDeviceIdentity()
    struct Binding: Codable, Equatable {
        let account: UUID
        let host: String
        let keyID: String
    }

    static func approvedConnection(_ info: [String: Any]) -> AgentConnection? {
        guard info["PlanBYOADeviceEnabled"] as? Bool == true,
              let host = info["PlanBYOADeviceHost"] as? String else { return nil }
        return AgentConnection(host: host.lowercased())
    }

    static func canRestore(access: ServerAIConnectionAccess, locked: Bool, active: Bool) -> Bool {
        access == .open && !locked && active
    }

    // 설정 진입은 읽기만 한다. 연결이나 만료 갱신을 대신 승인하지 않는다.
    static func restore(info: [String: Any], now: Date = .now,
                        read: (String) throws -> Data? = { host in
                            try KeychainPlanCredentialStore(account: "byoa-device-v1." + host, onlyWhenUnlocked: true).read()
                        },
                        load: (AgentConnection, UUID) throws -> BYOAHub? = { try HubKeychain.load($0, account: $1) }) throws -> BYOAHub? {
        guard let connection = approvedConnection(info),
              let data = try read(connection.host),
              let binding = try? JSONDecoder().decode(Binding.self, from: data),
              binding.host == connection.host, !binding.keyID.isEmpty,
              let saved = try load(connection, binding.account),
              saved.connection.host == connection.host,
              saved.session.expires > Int(now.timeIntervalSince1970) else { return nil }
        return saved
    }

    private var issuing = Set<String>()

    func binding(for connection: AgentConnection, store: PlanCredentialStore,
                 allowed: () -> Bool, generate: () async throws -> String) async throws -> Binding {
        let host = connection.host
        guard !Task.isCancelled, allowed(), issuing.insert(host).inserted else { throw BYOAHub.Failure.declined }
        defer { issuing.remove(host) }
        if let data = try store.read() {
            let saved = try JSONDecoder().decode(Binding.self, from: data)
            guard saved.host == host, !saved.keyID.isEmpty else { throw BYOAHub.Failure.invalidResponse }
            return saved
        }
        let key = try await generate()
        guard !Task.isCancelled, allowed(), !key.isEmpty else { throw BYOAHub.Failure.declined }
        let result = Binding(account: UUID(), host: host, keyID: key)
        try store.write(JSONEncoder().encode(result))
        return result
    }

    func connect(to connection: AgentConnection,
                 allowed: @escaping @MainActor @Sendable () -> Bool) async throws -> BYOAHub {
        guard Self.approvedConnection(Bundle.main.infoDictionary ?? [:])?.host == connection.host else {
            throw BYOAHub.Failure.blocked
        }
        let store = KeychainPlanCredentialStore(account: "byoa-device-v1." + connection.host, onlyWhenUnlocked: true)
        let saved = try await binding(for: connection, store: store, allowed: allowed) {
            try await BYOAHub.makeDeviceKey()
        }
        guard !Task.isCancelled, allowed() else { throw BYOAHub.Failure.declined }
        if let hub = try HubKeychain.load(connection, account: saved.account),
           hub.session.expires > Int(Date.now.timeIntervalSince1970) { return hub }
        let ticket = try await BYOAHub.deviceTicket(to: connection, product: "plan", keyID: saved.keyID) {
            try Task.checkCancellation()
            return await allowed()
        }
        guard !Task.isCancelled, allowed() else { throw BYOAHub.Failure.declined }
        let hub = try await BYOAHub.connect(to: connection, ticket: ticket)
        guard !Task.isCancelled, allowed() else { throw BYOAHub.Failure.declined }
        try HubKeychain.save(hub, account: saved.account)
        return hub
    }
}

struct PlanHubIdentity: Sendable {
    let connection: AgentConnection
    let account: UUID

    func session(ticket: @Sendable () async throws -> String) async throws -> BYOAHub {
        if let saved = try HubKeychain.load(connection, account: account),
           saved.session.expires > Int(Date.now.timeIntervalSince1970) { return saved }
        let hub = try await BYOAHub.connect(to: connection, ticket: ticket())
        try HubKeychain.save(hub, account: account)
        return hub
    }
}

struct PlanHubRulesOffer {
    let proposal = AgentProposal(conversation: UUID(), command: UUID(), target: UUID(),
                                 options: UUID(), revision: 1, tool: "plan.open_rules")

    func permits(_ candidate: AgentProposal, approved: Bool, unlocked: Bool) -> Bool {
        approved && unlocked && candidate == proposal
    }
}

/// 인증 서버가 등록되기 전에는 상위 화면이 세션을 제공하지 않는다.
/// 승인한 화면을 연 뒤에는 같은 명령의 완료 보고만 재시도한다.
struct PlanHubCompletion: Sendable {
    let proposal: AgentProposal
    let receipt = UUID()

    func needsReport(_ job: AgentStatus) throws -> Bool {
        guard job.proposal == proposal else { throw BYOAHub.Failure.invalidResponse }
        switch job.phase {
        case .running where job.progress == 0 && job.result == nil:
            return true
        case .completed where job.progress == 100 && job.result == receipt:
            return false
        default:
            throw BYOAHub.Failure.invalidResponse
        }
    }
}

private struct PlanHubSettings: View {
    let hub: BYOAHub
    let model: AppModel
    let language: MapHomeLanguage
    @Environment(\.scenePhase) private var scenePhase
    @State private var offer = PlanHubRulesOffer()
    @State private var pending: AgentStatus?
    @State private var visible = false
    @State private var busy = false
    @State private var failed = false
    @State private var published = false
    @State private var showingRules = false
    @State private var receipt: UUID?
    @State private var completion: PlanHubCompletion?

    var body: some View {
        Section("BOKKI BYOA") {
            if receipt != nil {
                Text(language.text("AI 규칙을 열었어요", "AI rules opened"))
            } else if let completion {
                Button(language.text("완료 상태 다시 확인", "Check completion again")) {
                    run { try await finish(completion) }
                }
            } else if let pending {
                Text(language.text("AI 규칙 화면을 열까요? 규칙 내용은 전송하지 않아요.", "Open AI rules? Their contents stay here."))
                Button(language.text("허용", "Allow")) { respond(pending, approved: true) }
                Button(language.text("거절", "Decline"), role: .cancel) { respond(pending, approved: false) }
            } else {
                Button(language.text("AI 규칙 열기 요청 확인", "Check requests to open AI rules")) {
                    run {
                        if !published {
                            try await hub.publish([offer.proposal])
                            published = true
                        }
                        try await checkOffer()
                    }
                }
                if published { Text(language.text("요청 대기 중", "Waiting for a request")) }
            }
            if failed { Text(language.text("연결 상태를 다시 확인해 주세요.", "Check your connection.")) }
        }
        .disabled(busy || model.isAppLocked)
        .onChange(of: AssistantLiveSync.shared.refreshSequence) { _, _ in
            guard published, visible, !failed, !showingRules, pending == nil, receipt == nil, completion == nil,
                  !model.isAppLocked, scenePhase == .active else { return }
            run { try await checkOffer() }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .sheet(isPresented: $showingRules) {
            NavigationStack { AssistantRuleListView(language: language) }
                .onAppear {
                    guard showingRules, completion == nil, receipt == nil, !model.isAppLocked,
                          scenePhase == .active else { return }
                    let saved = PlanHubCompletion(proposal: offer.proposal)
                    completion = saved
                    run { try await finish(saved) }
                }
        }
    }

    private func finish(_ saved: PlanHubCompletion) async throws {
        guard !model.isAppLocked, scenePhase == .active, saved.proposal == offer.proposal,
              completion?.receipt == saved.receipt else { throw BYOAHub.Failure.declined }
        let current = try await hub.recover(saved.proposal)
        guard !model.isAppLocked, scenePhase == .active, completion?.receipt == saved.receipt else {
            throw BYOAHub.Failure.declined
        }
        if try saved.needsReport(current) {
            let result = try await hub.report(current, .complete(saved.receipt))
            guard try !saved.needsReport(result) else { throw BYOAHub.Failure.invalidResponse }
        }
        receipt = saved.receipt
        completion = nil
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        failed = false
        Task { @MainActor in
            defer { busy = false }
            do { try await action() } catch { failed = true }
        }
    }

    private func checkOffer() async throws {
        let expected = offer.proposal
        guard visible, !model.isAppLocked, scenePhase == .active,
              let job = try await hub.inbox().first(where: { $0.proposal == expected }),
              visible, !model.isAppLocked, scenePhase == .active, expected == offer.proposal else { return }
        let preview = job.phase == .accepted ? try await hub.report(job, .previewReady) : job
        guard preview.proposal == expected, expected == offer.proposal else { throw BYOAHub.Failure.invalidResponse }
        switch preview.phase {
        case .pending: pending = preview
        case .completed, .running:
            // 화면이 실제로 열린 뒤의 결과 확인은 finish에서만 처리한다.
            throw BYOAHub.Failure.invalidResponse
        case .failed, .cancelled, .rejected:
            pending = nil
            published = false
            offer = PlanHubRulesOffer()
        case .accepted: break
        }
    }

    private func respond(_ job: AgentStatus, approved: Bool) {
        run {
            guard job.proposal == offer.proposal, visible, !model.isAppLocked, scenePhase == .active else { return }
            let latest = try await hub.recover(job.proposal)
            guard latest.phase == .pending, latest == job, visible, !model.isAppLocked,
                  scenePhase == .active, job.proposal == offer.proposal else {
                pending = nil
                throw BYOAHub.Failure.declined
            }
            if !approved {
                _ = try await hub.report(job, .reject)
                pending = nil
                offer = PlanHubRulesOffer()
                published = false
                return
            }
            let allowed = offer.permits(job.proposal, approved: approved,
                                        unlocked: visible && !model.isAppLocked && scenePhase == .active)
            let expected = job.proposal
            let running = try await hub.begin(job) { @Sendable candidate in allowed && candidate == expected }
            pending = nil
            guard running.phase == .running,
                  offer.permits(running.proposal, approved: approved,
                                unlocked: visible && !model.isAppLocked && scenePhase == .active) else {
                throw BYOAHub.Failure.declined
            }
            showingRules = true
        }
    }
}

/// 인증된 중앙 세션과 무관하게 사용자가 직접 전달하는 단회 참조. 개인 기록은 포함하지 않는다.
struct PlanLocalChoice {
    let offer = PlanHubRulesOffer()
    private let created: TimeInterval
    private(set) var preview: AgentProposal?

    init(now: TimeInterval = ProcessInfo.processInfo.systemUptime) { created = now }

    var reference: AgentHandoff? { try? AgentHandoff(app: "plan", proposal: offer.proposal) }

    mutating func receive(_ text: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        preview = nil
        guard now >= created, now - created < 300 else { return false }
        preview = try? AgentHandoff.resolve(text, app: "plan", candidates: [offer.proposal])
        return preview == offer.proposal
    }

    mutating func consume(approved: Bool, unlocked: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        defer { self = PlanLocalChoice(now: now) }
        guard let preview, now >= created, now - created < 300 else { return false }
        return offer.permits(preview, approved: approved, unlocked: unlocked)
    }
}

private struct PlanLocalHandoff: View {
    let model: AppModel
    let language: MapHomeLanguage
    @Environment(\.scenePhase) private var phase
    @State private var choice = PlanLocalChoice()
    @State private var invalid = false
    @State private var opened = false

    var body: some View {
        Form {
            Section {
                Text(language.text("이 기기에서 AI 규칙 화면 열기", "Open AI rules on this device"))
                if let reference = choice.reference {
                    BYOAHandoffView(offer: reference) { text in
                        guard phase == .active, !model.isAppLocked else { return }
                        invalid = !choice.receive(text)
                    }
                }
                Button(language.text("새 요청 만들기", "New request")) {
                    choice = PlanLocalChoice()
                    invalid = false
                }
            } footer: {
                Text(language.text("AI에 한 줄을 공유하고 5분 안에 같은 한 줄이나 JSON 응답을 붙여넣으세요. 개인 기록과 규칙 내용은 공유되지 않아요.", "Share the line with your AI and paste the same line or JSON reply within 5 minutes. Records and rule contents stay private."))
            }
            if choice.preview != nil {
                Section(language.text("요청 미리보기", "Preview")) {
                    Text(language.text("AI 규칙 화면을 열까요? 설정은 바뀌지 않아요.", "Open AI rules? No settings will change."))
                    Button(language.text("허용하고 열기", "Allow and open")) {
                        opened = choice.consume(approved: true, unlocked: phase == .active && !model.isAppLocked)
                        invalid = !opened
                    }
                    Button(language.text("거절", "Decline"), role: .cancel) {
                        _ = choice.consume(approved: false, unlocked: false)
                    }
                }
            }
            if invalid {
                Text(language.text("이 요청이 만료되었거나 일치하지 않아요. 새 요청을 만들어 주세요.", "This request expired or does not match. Create a new request."))
            }
        }
        .buttonStyle(.borderless)
        .navigationTitle("BOKKI BYOA")
        .disabled(model.isAppLocked)
        .onChange(of: model.isAppLocked) { _, locked in
            if locked { choice = PlanLocalChoice(); opened = false; invalid = false }
        }
        .navigationDestination(isPresented: $opened) { AssistantRuleListView(language: language) }
    }
}

actor PlanBYOALock {
    static let shared = PlanBYOALock(store: KeychainPlanCredentialStore(account: "byoa-local-v1", onlyWhenUnlocked: true))
    private struct Record: Codable {
        var credential: PlanCredentialRecord
        let biometric: Bool
    }
    private let store: PlanCredentialStore
    init(store: sending PlanCredentialStore) { self.store = store }

    private func read() throws -> Record? {
        guard let bytes = try store.read() else { return nil }
        return try JSONDecoder().decode(Record.self, from: bytes)
    }

    func configuredBiometric() throws -> Bool? { try read()?.biometric }

    func enroll(_ pin: String, confirmation: String, biometric: Bool) throws {
        try Task.checkCancellation()
        guard try read() == nil, pin == confirmation, PlanPINVerifier.isValid(pin) else {
            throw PlanSecurityError.invalidPIN
        }
        let credential = PlanCredentialRecord(verifier: try PlanPINVerifier(pin: pin), failedAttempts: 0, blockedUntil: nil)
        try Task.checkCancellation()
        try store.write(JSONEncoder().encode(Record(credential: credential, biometric: biometric)))
    }

    func verifyBiometric(using authenticator: PlanLocalBiometricAuthenticator, reason: String) async throws -> Bool {
        guard let saved = try read(), saved.biometric, !Task.isCancelled else { return false }
        guard await authenticator.authenticate(reason: reason), !Task.isCancelled,
              let current = try read(), current.biometric else { return false }
        return current.credential.verifier == saved.credential.verifier
    }

    func verify(_ pin: String, now: Date = .now) throws -> Bool {
        try Task.checkCancellation()
        guard var record = try read(), (record.credential.blockedUntil ?? .distantPast) <= now else { return false }
        let valid = record.credential.verifier.matches(pin)
        if valid { try Task.checkCancellation() }
        record.credential.failedAttempts = valid ? 0 : record.credential.failedAttempts + 1
        record.credential.blockedUntil = record.credential.failedAttempts >= 5 ? now.addingTimeInterval(30) : nil
        try store.write(JSONEncoder().encode(record))
        return valid
    }
}

private struct PlanBYOAGate: View {
    let model: AppModel
    let language: MapHomeLanguage
    let hub: BYOAHub?
    @Environment(\.scenePhase) private var phase
    @State private var pin = ""
    @State private var authenticationTask: Task<Void, Never>?
    @State private var deviceHub: BYOAHub?
    @State private var connectionTask: Task<Void, Never>?
    @State private var connectionFailed = false
    @State private var sharing = false
    @State private var repeatPIN = ""
    @State private var useFace = false
    @State private var configured: Bool?
    @State private var ready = false
    @State private var unlocked = false
    @State private var failed = false
    @State private var busy = false
    @State private var generation = UUID()

    private var faceAvailable: Bool {
        let context = LAContext()
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) && context.biometryType == .faceID
    }

    var body: some View {
        Form {
            if unlocked && !model.isAppLocked {
                if let activeHub = hub ?? deviceHub {
                    PlanHubSettings(hub: activeHub, model: model, language: language)
                } else if let connection = PlanDeviceIdentity.approvedConnection(Bundle.main.infoDictionary ?? [:]) {
                    Button(language.text("이 기기로 연결", "Connect this device")) { connect(connection) }
                        .disabled(connectionTask != nil)
                    if connectionFailed {
                        Text(language.text("기기를 연결하지 못했어요.", "Could not connect this device."))
                    }
                }
                Button(language.text("AI와 한 줄로 공유", "Share a one-line request")) {
                    if phase == .active && !model.isAppLocked { sharing = true }
                }
                Button(language.text("다시 잠그기", "Lock again")) { lock() }
            } else if ready {
                Section(language.text("BYOA 전용 PIN", "BYOA PIN")) {
                    SecureField(language.text("숫자 6자리", "Six digits"), text: $pin).keyboardType(.numberPad)
                    if configured == nil {
                        SecureField(language.text("PIN 다시 입력", "Repeat PIN"), text: $repeatPIN).keyboardType(.numberPad)
                        if faceAvailable { Toggle("Face ID", isOn: $useFace) }
                    }
                    Button(configured == nil ? language.text("PIN 설정", "Set PIN") : language.text("잠금 해제", "Unlock")) {
                        check(face: false)
                    }.disabled(!PlanPINVerifier.isValid(pin) || (configured == nil && !PlanPINVerifier.isValid(repeatPIN)))
                    if configured == true && faceAvailable {
                        Button("Face ID") { check(face: true) }
                    }
                }
            } else if !failed { ProgressView() }
            if failed {
                Text(language.text("확인하지 못했어요. PIN을 확인해 주세요. 5회 실패하면 30초 후 다시 시도할 수 있어요.", "Check your PIN. After five failed attempts, wait 30 seconds."))
            }
        }
        .navigationTitle("BOKKI BYOA")
        .disabled(busy || model.isAppLocked)
        .privacySensitive()
        .sheet(isPresented: $sharing) {
            if unlocked && !model.isAppLocked {
                NavigationStack {
                    PlanLocalHandoff(model: model, language: language)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(language.text("닫기", "Close")) { sharing = false }
                            }
                        }
                }
            }
        }
        .task(id: generation) {
            do {
                let state = try await PlanBYOALock.shared.configuredBiometric()
                guard !Task.isCancelled else { return }
                configured = state
                ready = true
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .onDisappear {
            if authenticationTask != nil || connectionTask != nil || !unlocked { lock() }
        }
        .onChange(of: phase) { _, value in if value == .background { lock() } }
        .onChange(of: model.isAppLocked) { _, value in if value { lock() } }
    }

    private func connect(_ connection: AgentConnection) {
        guard unlocked, !model.isAppLocked, phase == .active, connectionTask == nil else { return }
        let expected = generation
        connectionFailed = false
        connectionTask = Task { @MainActor in
            defer { if generation == expected { connectionTask = nil } }
            do {
                let result = try await PlanDeviceIdentity.shared.connect(to: connection) {
                    generation == expected && unlocked && phase == .active && !model.isAppLocked
                }
                guard !Task.isCancelled, generation == expected, unlocked, phase == .active, !model.isAppLocked else { return }
                deviceHub = result
            } catch {
                if generation == expected { connectionFailed = true }
            }
        }
    }

    private func lock() {
        generation = UUID()
        authenticationTask?.cancel()
        authenticationTask = nil
        connectionTask?.cancel()
        connectionTask = nil
        deviceHub = nil
        connectionFailed = false
        sharing = false
        unlocked = false
        busy = false
        ready = false
        pin = ""
        repeatPIN = ""
        useFace = false
        failed = false
    }

    private func check(face: Bool) {
        guard !busy, phase == .active, !model.isAppLocked else { return }
        let expected = generation
        let first = pin, second = repeatPIN, enable = useFace, state = configured
        pin = ""
        repeatPIN = ""
        busy = true
        authenticationTask = Task { @MainActor in
            let accepted: Bool
            do {
                if face {
                    guard state == true, faceAvailable else { throw PlanSecurityError.invalidCredential }
                    accepted = try await PlanBYOALock.shared.verifyBiometric(
                        using: SystemPlanLocalBiometricAuthenticator(), reason: language.text("BYOA 잠금 해제", "Unlock BYOA"))
                } else if state == nil {
                    try await PlanBYOALock.shared.enroll(first, confirmation: second, biometric: enable)
                    accepted = true
                } else {
                    accepted = try await PlanBYOALock.shared.verify(first)
                }
            } catch { accepted = false }
            guard !Task.isCancelled, generation == expected else { return }
            authenticationTask = nil
            if accepted && state == nil { configured = enable }
            busy = false
            unlocked = accepted && phase == .active && !model.isAppLocked
            failed = !unlocked
        }
    }
}
