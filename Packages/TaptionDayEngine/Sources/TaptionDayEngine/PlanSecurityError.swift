import Foundation
import TaptionPlanCore
import TaptionPlanStore
import TaptionWatchSync

public enum PlanSecurityError: Error, Equatable, Sendable {
    case invalidPIN
    case invalidCredential
    case pinRequiredForCloudBackup
    case biometricUnavailable
    case biometricRejected
    case tooManyAttempts(retryAfter: TimeInterval)
    case backupInProgress
}

extension PlanSecurityError: LocalizedError {
    public var errorDescription: String? {
        localizedDescription()
    }

    public func localizedDescription(
        preference: AppLanguagePreference = .current
    ) -> String {
        switch self {
        case .invalidPIN:
            AppLanguagePreference.text(
                korean: "6자리 숫자 비밀번호를 다시 확인해 주세요.",
                english: "Check your 6-digit PIN and try again.",
                preference: preference
            )
        case .invalidCredential:
            AppLanguagePreference.text(
                korean: "보안 자격 증명을 확인하지 못했습니다.",
                english: "The security credential could not be verified.",
                preference: preference
            )
        case .pinRequiredForCloudBackup:
            AppLanguagePreference.text(
                korean: "이 기능을 사용하려면 6자리 비밀번호를 먼저 등록해 주세요.",
                english: "Set a 6-digit PIN before using this feature.",
                preference: preference
            )
        case .backupInProgress:
            AppLanguagePreference.text(korean: "백업이 이미 진행 중입니다. 완료된 뒤 다시 시도해 주세요.",
                english: "A backup is already in progress. Try again when it finishes.", preference: preference)
        case .biometricUnavailable:
            AppLanguagePreference.text(
                korean: "Face ID 또는 Touch ID를 사용할 수 없습니다.",
                english: "Face ID or Touch ID is unavailable.",
                preference: preference
            )
        case .biometricRejected:
            AppLanguagePreference.text(
                korean: "생체 인증을 완료하지 못했습니다.",
                english: "Biometric authentication was not completed.",
                preference: preference
            )
        case .tooManyAttempts:
            AppLanguagePreference.text(
                korean: "입력 횟수가 많습니다. 잠시 뒤 다시 시도해 주세요.",
                english: "Too many attempts. Try again shortly.",
                preference: preference
            )
        }
    }
}
