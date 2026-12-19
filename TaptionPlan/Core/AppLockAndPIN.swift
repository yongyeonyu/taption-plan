import CommonCrypto
import CryptoKit
import Foundation
import LocalAuthentication
import Security
import TaptionPlanCore

/// The local gate is deliberately separate from normal app use.  A PIN is a
/// cloud-backup credential; it is not an app-login credential unless the user
/// explicitly enables an app lock.
struct PlanPINVerifier: Codable, Equatable, Sendable {
    static let currentVersion = 2
    static let legacyIterations = 120_000
    static let pbkdf2Iterations = 600_000
    /// 새로 등록하는 비밀번호 자릿수. 값이 없는 이전 저장본은 4자리로 본다.
    static let currentDigits = 6
    static let legacyDigits = 4

    let version: Int
    let salt: Data
    let digest: Data
    let digits: Int?

    /// 이 검증 정보로 풀리는 비밀번호의 자릿수.
    var pinLength: Int { digits ?? Self.legacyDigits }

    init(pin: String, random: (Int) throws -> Data = { count in
        var data = Data(repeating: 0, count: count)
        let status = data.withUnsafeMutableBytes { buffer -> Int32 in
            guard let baseAddress = buffer.baseAddress else {
                return errSecParam
            }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw PlanSecurityError.invalidCredential
        }
        return data
    }) throws {
        guard Self.isValid(pin, digits: Self.currentDigits) else { throw PlanSecurityError.invalidPIN }
        let salt = try random(16)
        guard salt.count == 16 else { throw PlanSecurityError.invalidCredential }
        guard let digest = Self.derive(
            pin: pin,
            salt: salt,
            version: Self.currentVersion
        ) else {
            throw PlanSecurityError.invalidCredential
        }
        self.version = Self.currentVersion
        self.salt = salt
        self.digest = digest
        self.digits = Self.currentDigits
    }

    func matches(_ pin: String) -> Bool {
        guard Self.isValid(pin, digits: pinLength),
              let candidate = Self.derive(
                pin: pin,
                salt: salt,
                version: version
              ) else { return false }
        return Self.constantTimeEqual(digest, candidate)
    }

    static func isValid(_ pin: String, digits: Int = currentDigits) -> Bool {
        pin.utf8.count == digits && pin.utf8.allSatisfy { $0 >= 48 && $0 <= 57 }
    }

    private static func derive(
        pin: String,
        salt: Data,
        version: Int
    ) -> Data? {
        switch version {
        case 1:
            legacyDigest(pin: pin, salt: salt)
        case currentVersion:
            pbkdf2Digest(pin: pin, salt: salt)
        default:
            nil
        }
    }

    private static func legacyDigest(pin: String, salt: Data) -> Data {
        var value = Data(pin.utf8) + salt
        for _ in 0..<legacyIterations {
            value = Data(SHA256.hash(data: value))
        }
        return value
    }

    private static func pbkdf2Digest(pin: String, salt: Data) -> Data? {
        let outputCount = 32
        var output = Data(repeating: 0, count: outputCount)
        let passwordLength = pin.lengthOfBytes(using: .utf8)
        let status = output.withUnsafeMutableBytes { outputBytes in
            salt.withUnsafeBytes { saltBytes in
                pin.withCString { password in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        password,
                        passwordLength,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(pbkdf2Iterations),
                        outputBytes.bindMemory(to: UInt8.self).baseAddress,
                        outputCount
                    )
                }
            }
        }
        return status == kCCSuccess ? output : nil
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(lhs, rhs) { difference |= a ^ b }
        return difference == 0
    }
}

protocol PlanCredentialStore: AnyObject {
    func read() throws -> Data?
    func write(_ data: Data) throws
}

final class KeychainPlanCredentialStore: PlanCredentialStore {
    private let service: String
    private let account: String
    private let onlyWhenUnlocked: Bool

    init(service: String = "com.taption.plan.security", account: String = "pin-verifier-v1", onlyWhenUnlocked: Bool = false) {
        self.onlyWhenUnlocked = onlyWhenUnlocked
        self.service = service
        self.account = account
    }

    func read() throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw PlanSecurityError.invalidCredential }
        return result as? Data
    }

    func write(_ data: Data) throws {
        let accessibility = onlyWhenUnlocked ? kSecAttrAccessibleWhenUnlockedThisDeviceOnly : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String:
                accessibility,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] =
                accessibility
            guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else {
                throw PlanSecurityError.invalidCredential
            }
        } else if status != errSecSuccess {
            throw PlanSecurityError.invalidCredential
        }
    }
}

final class InMemoryPlanCredentialStore: PlanCredentialStore {
    private var value: Data?
    init(value: Data? = nil) { self.value = value }
    func read() throws -> Data? { value }
    func write(_ data: Data) throws { value = data }
}

struct PlanCredentialRecord: Codable {
    let verifier: PlanPINVerifier
    var failedAttempts: Int
    var blockedUntil: Date?
}

protocol PlanLocalBiometricAuthenticator: AnyObject, Sendable {
    func authenticate(reason: String) async -> Bool
}

final class SystemPlanLocalBiometricAuthenticator: PlanLocalBiometricAuthenticator {
    func authenticate(reason: String) async -> Bool {
        guard !Task.isCancelled else { return false }
        let request = await BiometricRequest()
        return await withTaskCancellationHandler {
            let accepted = await request.evaluate(reason: reason)
            return !Task.isCancelled && accepted
        } onCancel: {
            Task { @MainActor in request.invalidate() }
        }
    }

    @MainActor
    private final class BiometricRequest {
        private let context = LAContext()

        func evaluate(reason: String) async -> Bool {
            guard !Task.isCancelled,
                  context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return false }
            return await withCheckedContinuation { continuation in
                context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, _ in
                    continuation.resume(returning: success)
                }
            }
        }

        func invalidate() { context.invalidate() }
    }
}

final class MockPlanLocalBiometricAuthenticator: PlanLocalBiometricAuthenticator {
    let result: Bool
    init(result: Bool = true) { self.result = result }
    func authenticate(reason: String) async -> Bool { result }
}

/// 앱 잠금 설정. 이전 버전이 저장한 `cloudBackupEnabled`·`midnightBackupEnabled` 키는 무시한다(자동 백업은 없다).
struct PlanAppLockSettings: Codable, Equatable, Sendable {
    var lockOnLaunch: Bool
    var lockOnForeground: Bool
    var biometricUnlockEnabled: Bool

    init(
        lockOnLaunch: Bool = false,
        lockOnForeground: Bool = false,
        biometricUnlockEnabled: Bool = false
    ) {
        self.lockOnLaunch = lockOnLaunch
        self.lockOnForeground = lockOnForeground
        self.biometricUnlockEnabled = biometricUnlockEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case lockOnLaunch
        case lockOnForeground
        case biometricUnlockEnabled
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            lockOnLaunch: try values.decodeIfPresent(Bool.self, forKey: .lockOnLaunch) ?? false,
            lockOnForeground: try values.decodeIfPresent(Bool.self, forKey: .lockOnForeground) ?? false,
            biometricUnlockEnabled: try values.decodeIfPresent(Bool.self, forKey: .biometricUnlockEnabled) ?? false
        )
    }
}

enum PlanAppLockState: Equatable, Sendable {
    case unlocked
    case locked(reason: PlanAppLockReason)
}

enum PlanAppLockReason: String, Codable, Sendable {
    case launch
    case foreground
}

struct PlanSecurityStatus: Equatable, Sendable {
    let settings: PlanAppLockSettings
    let state: PlanAppLockState
    let hasPIN: Bool
    /// 등록된 비밀번호의 자릿수(없으면 새로 등록할 자릿수).
    let pinDigits: Int
    let failedAttempts: Int
    let retryAfter: Date?
    let latestSuccessfulBackupDate: Date?
    /// 백업 뒤 로컬에 남길 최근 달 수(이번 달 포함).
    let localMonthsToKeep: Int

    init(
        settings: PlanAppLockSettings,
        state: PlanAppLockState,
        hasPIN: Bool,
        pinDigits: Int = PlanPINVerifier.currentDigits,
        failedAttempts: Int,
        retryAfter: Date?,
        latestSuccessfulBackupDate: Date? = nil,
        localMonthsToKeep: Int = 2
    ) {
        self.settings = settings
        self.state = state
        self.hasPIN = hasPIN
        self.pinDigits = pinDigits
        self.failedAttempts = failedAttempts
        self.retryAfter = retryAfter
        self.latestSuccessfulBackupDate = latestSuccessfulBackupDate
        self.localMonthsToKeep = localMonthsToKeep
    }
}
