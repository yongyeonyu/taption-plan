import SwiftUI

/// AI 연결 승인(SEC1110A02). PIN은 앱 비밀번호 6자리로 묻는다(대표 결정 2026-11-10, PIN1110A01).
/// 기기에서 앱 비밀번호를 먼저 확인하고, 서버에는 `AssistantPINDerivation`이 만든 다른 6자리만 보낸다.
/// 서버 PIN이 맞지 않으면(앱 비밀번호를 바꿀 때 따라가지 못함) 바꾸기 전 앱 비밀번호를 한 번만 받아 옮긴다.
/// 글자는 이 화면 상태에만 있고 닫으면 지운다.
struct AssistantPINSheet: View {
    enum Mode { case enter, migrate }

    let language: MapHomeLanguage
    /// 무엇을 승인하는지 한 줄.
    var purpose: String?
    /// 서버에 맞춘 PIN(앱 비밀번호에서 만든 값)을 받아 할 일. 실패 문구를 돌려주면 시트에 남고, nil이면 닫는다.
    let onSubmit: @MainActor (String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .enter
    @State private var password = ""
    @State private var oldPIN = ""
    @State private var message: String?
    @State private var isWorking = false
    @State private var isAskingReset = false
    @State private var work: Task<Void, Never>?

    private let embedded: Bool

    init(language: MapHomeLanguage, purpose: String? = nil, embedded: Bool = false, onSubmit: @escaping @MainActor (String) async -> String?) {
        self.embedded = embedded
        self.language = language
        self.purpose = purpose
        self.onSubmit = onSubmit
    }

    var body: some View {
        if embedded {
            passwordForm.navigationBarBackButtonHidden()
        } else {
            NavigationStack { passwordForm }
                .presentationDetents([.medium])
        }
    }

    private var passwordForm: some View {
        Form {
            Group {
                Section {
                    if AssistantAppPassword.isSet() {
                        field(language.text("앱 비밀번호 6자리", "6-digit app password"), $password)
                        if mode == .migrate { field(language.text("바꾸기 전 앱 비밀번호 6자리", "Previous app password (6 digits)"), $oldPIN) }
                    } else {
                        Text(language.text("먼저 메뉴에서 앱 비밀번호(6자리)를 만들어 주세요.", "Create an app password (6 digits) in the menu first."))
                    }
                    if let message { Text(message).font(.taptionStyle(.footnote)).foregroundStyle(Color.tpDanger) }
                } footer: {
                    Text([purpose, footnote].compactMap { $0 }.joined(separator: "\n"))
                }
                if mode == .migrate {
                    Section {
                        Button(language.text("바꾸기 전 비밀번호를 잊었어요", "I forgot the previous password"), role: .destructive) { isAskingReset = true }
                    }
                }
            }
            .tpListRows()
        }
        .tpListStyle()
            .disabled(isWorking)
            .navigationTitle(language.text("앱 비밀번호", "App password"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("취소", "Cancel")) { close() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("확인", "OK")) { submit() }.disabled(!isComplete || isWorking)
                }
            }
        .assistantPINReset(isPresented: $isAskingReset, language: language) { erased in
            if erased { show(.enter) }
            message = erased ? AssistantPINText.resetDone(language) : AssistantPINText.resetFailed(language)
        }
        .onDisappear {
            work?.cancel()
            clear()
        }
    }

    private var footnote: String {
        mode == .migrate
            ? language.text("바꾸기 전 앱 비밀번호를 한 번만 넣으면 지금 앱 비밀번호로 맞춰요.", "Enter your previous app password once, and it switches to your current app password.")
            : language.text("메뉴의 앱 비밀번호와 같아요. AI 서버에는 비밀번호 대신 따로 만든 값만 보내요.", "Same as your app password in the menu. The AI server only gets a separate value, never the password.")
    }

    private var isComplete: Bool {
        PlanPINVerifier.isValid(password) && (mode == .enter || AssistantPIN.isValid(oldPIN))
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .onChange(of: text.wrappedValue) { _, value in
                let digits = String(value.filter(\.isNumber).prefix(6))
                if digits != value { text.wrappedValue = digits }
            }
    }

    private func show(_ next: Mode) {
        guard next != mode else { return }
        mode = next
        oldPIN = ""
    }

    private func submit() {
        switch AssistantAppPassword.verify(password) {
        case .matched: break
        case .wrong:
            password = ""
            message = language.text("앱 비밀번호가 맞지 않아요.", "Wrong app password.")
            return
        case let .blocked(retryAfter):
            message = language.text("여러 번 틀려 \(max(1, Int(retryAfter.rounded(.up))))초 동안 막혔어요.", "Too many tries. Wait \(max(1, Int(retryAfter.rounded(.up)))) s.")
            return
        case .notSet:
            message = language.text("먼저 메뉴에서 앱 비밀번호를 만들어 주세요.", "Create an app password in the menu first.")
            return
        }
        guard let derived = AssistantPINDerivation.pin(appPassword: password) else {
            message = language.text("기기에 값을 저장하지 못했어요. 잠시 뒤 다시 해 주세요.", "Couldn't save on this device. Try again in a moment.")
            return
        }
        isWorking = true
        let old = mode == .migrate ? oldPIN : nil
        work = Task { @MainActor in
            defer { isWorking = false }
            if let failure = await Self.align(derived, old: old, language: language) {
                if case .needsOldPIN = failure { show(.migrate) }
                message = failure.text(language)
                return
            }
            guard !Task.isCancelled else { return }
            if let failure = await onSubmit(derived) {
                message = failure
                return
            }
            close()
        }
    }

    enum AlignFailure: Equatable {
        case needsOldPIN
        case serverUnavailable
        case refused(AssistantServerRefusal)
        case failed

        func text(_ language: MapHomeLanguage) -> String {
            switch self {
            case .serverUnavailable:
                language.text("AI 서버 오류로 인증을 마치지 못했어요. 앱 비밀번호를 바꾸지 말고 나중에 다시 시도해 주세요.",
                              "An AI server error prevented verification. Keep your app password and try again later.")
            case .needsOldPIN:
                language.text("AI 서버에 예전 값이 남아 있어요. 바꾸기 전 앱 비밀번호를 한 번만 넣어 주세요.", "The AI server still has an old value. Enter your previous app password once.")
            case let .refused(refusal): refusal.text(language)
            case .failed: language.text("AI 서버에 연결하지 못했어요. 잠시 뒤 다시 해 주세요.", "Couldn't reach the AI server. Try again in a moment.")
            }
        }
    }

    /// 서버 PIN을 앱 비밀번호에서 만든 값으로 맞춘다. 없으면 만들고, 있으면 같은 값을 다시 넣어 맞는지 본다.
    /// 다르면(앱 비밀번호를 바꿀 때 따라가지 못함, HOF1118A01) 바꾸기 전 앱 비밀번호에서 만든 값을 한 번만 보내 바꾼다.
    /// 입력한 숫자를 그대로 다시 보내지 않아 틀려도 잠금 횟수가 1번만 오른다(대표 결정 2026-11-18).
    static func align(
        _ derived: String, old: String?, language: MapHomeLanguage, env: AssistantRegistration.Environment = .live,
        derive: (String) -> String? = { AssistantPINDerivation.pin(appPassword: $0) }
    ) async -> AlignFailure? {
        // 실제 저장소면 다른 곳과 같은 준비 작업을 기다린다(겹쳐 돌면 바꾸기가 두 번 시작돼 실패하던 것, AIF1118A01).
        let ready = env.defaults.isAppSettings ? await AssistantRegistration.ensureReady() : await AssistantRegistration.prepare(env)
        guard ready else { return .failed }
        let status: AssistantPINStore.Status
        switch await AssistantPINStore.checkStatus(env: env) {
        case .available(let value): status = value
        case .serverUnavailable: return .serverUnavailable
        case .failed: return .failed
        }
        guard status.isSet else { return outcome(await AssistantPINStore.set(pin: derived, current: nil, env: env), old: old) }
        guard let old else { return outcome(await AssistantPINStore.set(pin: derived, current: derived, env: env), old: nil) }
        guard let previous = derive(old) else { return .failed }
        return outcome(await AssistantPINStore.set(pin: derived, current: previous, env: env), old: old)
    }

    private static func outcome(_ change: AssistantPINStore.Change, old: String?) -> AlignFailure? {
        switch change {
        case .saved: return nil
        case let .refused(refusal):
            if refusal.kind == .unavailable { return .serverUnavailable }
            if refusal.kind == .wrongPIN, old == nil { return .needsOldPIN }
            return .refused(refusal)
        case .invalid, .failed: return .failed
        }
    }

    private func close() {
        work?.cancel()
        clear()
        dismiss()
    }

    private func clear() {
        password = ""
        oldPIN = ""
    }
}

extension AssistantPINSheet {
    @MainActor
    static func gate(language: MapHomeLanguage, purpose: String? = nil, onSubmit: @escaping @MainActor (String) async -> String?) -> Self {
        Self(language: language, purpose: purpose, onSubmit: onSubmit)
    }
}
