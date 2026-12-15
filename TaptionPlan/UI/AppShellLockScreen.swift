import SwiftUI
import UIKit

/// 앱 잠금 화면과 PIN 입력(RFT1128A06, `AppShellView.swift`에서 옮김, 동작 불변).
struct MapHomeAppLockView: View {
    @Bindable var model: AppModel
    let isCheckingInitialState: Bool
    let lockGeneration: Int
    let languageRawValue: String
    @Binding var automaticBiometricAttemptedGeneration: Int?
    @Binding var isBiometricAuthenticationInFlight: Bool
    @State private var errorMessage: String?
    @State private var isAuthenticating = false
    @State private var showsPINInput = false

    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()
            Image("TaptionSplashIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 250, height: 250)
                .accessibilityLabel(
                    AppLanguagePreference.text(
                        korean: "앱 잠금 해제 필요",
                        english: "App unlock required",
                        rawPreference: languageRawValue
                    )
                )
        }
        .sheet(isPresented: $showsPINInput) {
            AppLockPINSheet(
                model: model,
                errorMessage: errorMessage,
                languageRawValue: languageRawValue
            )
                .interactiveDismissDisabled()
                .presentationDetents([.height(220)])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            presentPINIfBiometricsAreUnavailable()
        }
        .task(id: isCheckingInitialState) {
            startAutomaticBiometricAuthenticationIfNeeded()
        }
    }

    private func startAutomaticBiometricAuthenticationIfNeeded() {
        guard !isCheckingInitialState,
              model.securityStatus.settings.biometricUnlockEnabled,
              AppLockBiometricAttemptGate.shouldStart(
                  generation: lockGeneration,
                  attemptedGeneration: automaticBiometricAttemptedGeneration,
                  isInFlight: isBiometricAuthenticationInFlight
              ) else {
            presentPINIfBiometricsAreUnavailable()
            return
        }
        automaticBiometricAttemptedGeneration = lockGeneration
        unlockWithBiometrics()
    }

    private func presentPINIfBiometricsAreUnavailable() {
        guard !isCheckingInitialState,
              !model.securityStatus.settings.biometricUnlockEnabled else { return }
        showsPINInput = true
    }

    private func unlockWithBiometrics() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        isBiometricAuthenticationInFlight = true
        Task { @MainActor in
            defer {
                isAuthenticating = false
                isBiometricAuthenticationInFlight = false
            }
            do {
                try await model.unlockAppWithBiometrics()
                errorMessage = nil
            } catch {
                showsPINInput = true
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// 화면 전체를 가릴 때 무엇을 보일지 정한다(LCK1204A01).
enum AppLockCover: Equatable {
    case none, lock, snapshot

    /// 시작 화면이 떠 있는 동안은 시작 화면이 가린다. 잠금이 정해지면 잠금이 먼저다.
    static func resolve(
        isSecurityStateReady: Bool, isAppLocked: Bool, isLaunchOverlayVisible: Bool,
        grantsAccess: Bool, hidesSnapshot: Bool
    ) -> AppLockCover {
        if isSecurityStateReady ? isAppLocked : !isLaunchOverlayVisible { return .lock }
        return grantsAccess && hidesSnapshot && !isLaunchOverlayVisible ? .snapshot : .none
    }
}

/// 앱을 잠깐 벗어날 때와 잠금 창이 뜨기 전 한 장면을 가리는 바탕.
struct AppSnapshotCoverView: View {
    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()
            Image("TaptionSplashIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 190, height: 190)
                .offset(y: -70)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// 잠금 화면을 별도 창에 띄운다. 앱 안의 시트·안내창은 이 창을 덮을 수 없고,
/// 이미 열려 있어도 비밀번호 칸이 뜨는 것을 막지 못한다. 열려 있던 시트는 그대로 남는다.
struct AppLockWindowPresenter<Content: View>: UIViewRepresentable {
    let cover: AppLockCover
    @ViewBuilder let content: () -> Content

    func makeCoordinator() -> AppLockWindowController { AppLockWindowController() }

    func makeUIView(context: Context) -> AppLockSceneProbe {
        let view = AppLockSceneProbe()
        view.isUserInteractionEnabled = false
        view.onScene = { [controller = context.coordinator] in controller.attach(to: $0) }
        return view
    }

    func updateUIView(_ view: AppLockSceneProbe, context: Context) {
        context.coordinator.update(content: cover == .none ? nil : AnyView(content()))
    }

    static func dismantleUIView(_ view: AppLockSceneProbe, coordinator: AppLockWindowController) {
        coordinator.close()
    }
}

final class AppLockSceneProbe: UIView {
    var onScene: ((UIWindowScene) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let scene = window?.windowScene { onScene?(scene) }
    }
}

@MainActor
final class AppLockWindowController {
    private(set) var window: UIWindow?
    private weak var scene: UIWindowScene?
    private weak var previousKeyWindow: UIWindow?
    private var content: AnyView?

    func attach(to scene: UIWindowScene) {
        self.scene = scene
        present()
    }

    func update(content: AnyView?) {
        self.content = content
        if content != nil { return present() }
        // 앱으로 돌아올 때 가림이 잠깐 꺼졌다 잠금으로 바뀐다. 다음 순서에 다시 보고 닫아 속 화면이 비치지 않게 한다.
        guard window != nil else { return }
        Task { @MainActor [weak self] in
            guard let self, self.content == nil else { return }
            self.close()
        }
    }

    func close() {
        guard let window else { return }
        self.window = nil
        window.isHidden = true
        window.rootViewController = nil
        previousKeyWindow?.makeKey()
    }

    private func present() {
        guard let content, let scene else { return }
        if let host = window?.rootViewController as? UIHostingController<AnyView> {
            host.rootView = content
            return
        }
        previousKeyWindow = scene.keyWindow
        previousKeyWindow?.endEditing(true)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(named: "LaunchBackground")
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.accessibilityViewIsModal = true
        window.rootViewController = host
        self.window = window
        window.makeKeyAndVisible()
    }
}

struct AppLockPINSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AppModel
    let errorMessage: String?
    let languageRawValue: String
    @State private var pin = ""
    @State private var validationMessage: String?
    @State private var isUnlocking = false

    private var displayedError: String? {
        validationMessage ?? errorMessage
    }

    /// 등록된 비밀번호의 자릿수(이전에 4자리로 등록했다면 4).
    private var pinDigits: Int { model.securityStatus.pinDigits }

    var body: some View {
        VStack(spacing: 14) {
            Text(
                AppLanguagePreference.text(
                    korean: "PIN",
                    english: "PIN",
                    rawPreference: languageRawValue
                )
            )
                .font(.taption(size: 20, weight: .bold))
            SecureField(
                AppLanguagePreference.text(
                    korean: "\(pinDigits)자리 비밀번호",
                    english: "\(pinDigits)-digit PIN",
                    rawPreference: languageRawValue
                ),
                text: $pin
            )
                .keyboardType(.numberPad)
                .textContentType(.password)
                .multilineTextAlignment(.center)
                .font(.tp(22, TaptionWeight.heading))
                .foregroundStyle(Color.tpInk)
                .padding(.horizontal, 18)
                .frame(width: 210, height: 48)
                .background(Color.tpSurface, in: RoundedRectangle(cornerRadius: TaptionRadius.card))
                .onChange(of: pin) { _, value in
                    pin = String(value.filter(\.isNumber).prefix(pinDigits))
                    if pin.count == pinDigits {
                        unlock()
                    }
                }
            if let displayedError {
                Text(displayedError)
                    .font(.taption(size: 12))
                    .foregroundStyle(Color.tpReferenceRose)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .padding(24)
    }

    private func unlock() {
        guard !isUnlocking else { return }
        let candidate = pin
        isUnlocking = true
        Task {
            defer { isUnlocking = false }
            do {
                try await model.unlockAppAsync(withPIN: candidate)
                dismiss()
            } catch {
                pin = ""
                validationMessage = error.localizedDescription
            }
        }
    }
}
