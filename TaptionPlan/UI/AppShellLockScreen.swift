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

struct AppLockPINSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AppModel
    let errorMessage: String?
    let languageRawValue: String
    @State private var pin = ""
    @State private var validationMessage: String?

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
        do {
            try model.unlockApp(withPIN: pin)
            dismiss()
        } catch {
            pin = ""
            validationMessage = error.localizedDescription
        }
    }
}
