import CryptoKit
import Foundation
import LocalAuthentication
import Security

enum BiometricDataProtectionStatus: Equatable, Sendable {
    case unavailable
    case notProtected
    case protected(createdAt: Date)

    var isProtected: Bool {
        if case .protected = self { return true }
        return false
    }
}

enum BiometricDataProtectionError: LocalizedError {
    case biometricUnavailable
    case authenticationCancelled
    case authenticationFailed
    case keychain(OSStatus)
    case invalidKey
    case invalidArchive
    case archiveMissing
    /// DBG1212A02: 확인 중 보호 키가 없음(생체 정보가 바뀌어 키가 무효가 된 경우 등). 확인은 키를 새로 만들지 않는다.
    case keyMissing

    var errorDescription: String? {
        message()
    }

    func message(preference: AppLanguagePreference = .current) -> String {
        switch self {
        case .biometricUnavailable:
            AppLanguagePreference.text(
                korean: "Face ID 또는 Touch ID를 사용할 수 없습니다. 기기 잠금과 생체 인증을 확인해 주세요.",
                english: "Face ID or Touch ID is unavailable. Check your device passcode and biometric settings.",
                preference: preference
            )
        case .authenticationCancelled:
            AppLanguagePreference.text(
                korean: "생체 인증이 취소되었습니다.",
                english: "Biometric authentication was cancelled.",
                preference: preference
            )
        case .authenticationFailed:
            AppLanguagePreference.text(
                korean: "생체 인증을 완료하지 못했습니다.",
                english: "Biometric authentication could not be completed.",
                preference: preference
            )
        case .keychain:
            AppLanguagePreference.text(
                korean: "보호 키를 키체인에 저장하거나 열지 못했습니다.",
                english: "The protection key could not be saved to or opened from the Keychain.",
                preference: preference
            )
        case .invalidKey, .invalidArchive:
            AppLanguagePreference.text(
                korean: "보호된 데이터의 무결성을 확인하지 못했습니다.",
                english: "The integrity of the protected data could not be verified.",
                preference: preference
            )
        case .archiveMissing:
            AppLanguagePreference.text(
                korean: "보호된 데이터가 아직 없습니다.",
                english: "There is no protected data yet.",
                preference: preference
            )
        case .keyMissing:
            AppLanguagePreference.text(
                korean: "보호 키를 찾지 못했습니다. Face ID·Touch ID가 바뀌었다면 다시 보호해 주세요.",
                english: "The protection key was not found. If Face ID or Touch ID changed, protect your data again.",
                preference: preference
            )
        }
    }
}

struct BiometricProtectedSnapshotArchive: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let createdAt: Date
    let encryptedPayload: Data
    let compressedByteCount: Int
    let jsonByteCount: Int
}

enum BiometricProtectedSnapshotCodec {
    static func archive(
        snapshot: TaptionDataSnapshot,
        keyData: Data,
        now: Date = .now
    ) throws -> BiometricProtectedSnapshotArchive {
        let json = try encoder.encode(snapshot)
        let compressed = TaptionSnapshotCompression.encode(json)
        let key = try symmetricKey(from: keyData)
        let sealed = try AES.GCM.seal(compressed, using: key)
        guard let encryptedPayload = sealed.combined else {
            throw BiometricDataProtectionError.invalidArchive
        }
        return BiometricProtectedSnapshotArchive(
            version: BiometricProtectedSnapshotArchive.currentVersion,
            createdAt: now,
            encryptedPayload: encryptedPayload,
            compressedByteCount: compressed.count,
            jsonByteCount: json.count
        )
    }

    static func snapshot(
        from archive: BiometricProtectedSnapshotArchive,
        keyData: Data
    ) throws -> TaptionDataSnapshot {
        guard archive.version == BiometricProtectedSnapshotArchive.currentVersion else {
            throw BiometricDataProtectionError.invalidArchive
        }
        let key = try symmetricKey(from: keyData)
        let sealed = try AES.GCM.SealedBox(combined: archive.encryptedPayload)
        let compressed = try AES.GCM.open(sealed, using: key)
        let json = try TaptionSnapshotCompression.decode(compressed)
        guard compressed.count == archive.compressedByteCount,
              json.count == archive.jsonByteCount else {
            throw BiometricDataProtectionError.invalidArchive
        }
        let snapshot = try decoder.decode(TaptionDataSnapshot.self, from: json)
        guard snapshot.schemaVersion <= TaptionDataSnapshot.empty.schemaVersion else {
            throw BiometricDataProtectionError.invalidArchive
        }
        return snapshot
    }

    private static let encoder: JSONEncoder = {
        let value = JSONEncoder()
        value.outputFormatting = [.sortedKeys]
        value.dateEncodingStrategy = .secondsSince1970
        return value
    }()

    private static let decoder: JSONDecoder = {
        let value = JSONDecoder()
        value.dateDecodingStrategy = .secondsSince1970
        return value
    }()

    private static func symmetricKey(from keyData: Data) throws -> SymmetricKey {
        guard keyData.count == 32 else {
            throw BiometricDataProtectionError.invalidKey
        }
        return SymmetricKey(data: keyData)
    }
}

@MainActor
final class BiometricProtectedSnapshotStore {
    private let archiveURL: URL
    private let keychain: BiometricDataProtectionKeychain
    private let fileManager: FileManager

    init(
        archiveURL: URL,
        keychain: BiometricDataProtectionKeychain? = nil,
        fileManager: FileManager = .default
    ) {
        self.archiveURL = archiveURL
        self.keychain = keychain ?? BiometricDataProtectionKeychain()
        self.fileManager = fileManager
    }

    static func applicationSupport(
        fileManager: FileManager = .default
    ) throws -> BiometricProtectedSnapshotStore {
        let root = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = root.appendingPathComponent("TaptionPlan", isDirectory: true)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return BiometricProtectedSnapshotStore(
            archiveURL: directory.appendingPathComponent(
                "biometric-protected-snapshot-v1.json"
            ),
            fileManager: fileManager
        )
    }

    var status: BiometricDataProtectionStatus {
        guard let archive = try? loadArchive() else {
            return fileManager.fileExists(atPath: archiveURL.path)
                ? .unavailable
                : .notProtected
        }
        return .protected(createdAt: archive.createdAt)
    }

    func protect(_ snapshot: TaptionDataSnapshot) async throws -> BiometricDataProtectionStatus {
        let keyData = try await keychain.key(
            localizedReason: AppLanguagePreference.text(
                korean: "BOKKI Plan의 보호된 기록을 잠금 해제합니다.",
                english: "Unlock protected BOKKI Plan records."
            )
        )
        let (archive, data) = try await Task.detached(priority: .userInitiated) {
            let archive = try BiometricProtectedSnapshotCodec.archive(
                snapshot: snapshot,
                keyData: keyData
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.dateEncodingStrategy = .secondsSince1970
            return (archive, try encoder.encode(archive))
        }.value
        try fileManager.createDirectory(
            at: archiveURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(
            to: archiveURL,
            options: [.atomic, .completeFileProtection]
        )
        return .protected(createdAt: archive.createdAt)
    }

    func validate() async throws -> BiometricDataProtectionStatus {
        let archive = try loadArchive()
        let keyData = try await keychain.key(
            localizedReason: AppLanguagePreference.text(
                korean: "BOKKI Plan의 보호된 기록을 확인합니다.",
                english: "Verify protected BOKKI Plan records."
            ),
            createIfMissing: false
        )
        try await Task.detached(priority: .userInitiated) {
            _ = try BiometricProtectedSnapshotCodec.snapshot(
                from: archive,
                keyData: keyData
            )
        }.value
        return .protected(createdAt: archive.createdAt)
    }

    func deleteStoredSnapshot() throws {
        guard fileManager.fileExists(atPath: archiveURL.path) else { return }
        try fileManager.removeItem(at: archiveURL)
    }

    private func loadArchive() throws -> BiometricProtectedSnapshotArchive {
        guard fileManager.fileExists(atPath: archiveURL.path) else {
            throw BiometricDataProtectionError.archiveMissing
        }
        let data = try Data(contentsOf: archiveURL)
        do {
            return try archiveDecoder.decode(
                BiometricProtectedSnapshotArchive.self,
                from: data
            )
        } catch {
            throw BiometricDataProtectionError.invalidArchive
        }
    }

    private let archiveDecoder: JSONDecoder = {
        let value = JSONDecoder()
        value.dateDecodingStrategy = .secondsSince1970
        return value
    }()
}

@MainActor
final class BiometricDataProtectionKeychain {
    private let service = "com.taption.plan.biometric-data-protection"
    private let account = "snapshot-encryption-key-v1"

    /// DBG1212A02: `createIfMissing == false`(확인)이면 키를 새로 만들지 않고 `.keyMissing`을 던진다.
    func key(localizedReason: String, createIfMissing: Bool = true) async throws -> Data {
        let context = try await authenticatedContext(localizedReason: localizedReason)
        return try Self.resolveKey(
            createIfMissing: createIfMissing,
            existing: { try existingKey(using: context) },
            generate: { try randomKey() },
            add: { add($0, using: context) },
            deleteStale: { deleteStaleKey() }
        )
    }

    /// DBG1212A02: 키 찾기·만들기 순서. 생체 정보가 바뀌면 `.biometryCurrentSet` 항목은 읽히지 않지만 남아 있어
    /// 추가가 `errSecDuplicateItem`으로 계속 실패한다. 그때는 낡은 항목을 지우고 한 번만 다시 추가한다.
    nonisolated static func resolveKey(
        createIfMissing: Bool,
        existing: () throws -> Data?,
        generate: () throws -> Data,
        add: (Data) -> OSStatus,
        deleteStale: () -> OSStatus
    ) throws -> Data {
        if let found = try existing() { return found }
        guard createIfMissing else { throw BiometricDataProtectionError.keyMissing }
        let generated = try generate()
        var status = add(generated)
        if status == errSecDuplicateItem {
            let deleted = deleteStale()
            guard deleted == errSecSuccess || deleted == errSecItemNotFound else {
                throw BiometricDataProtectionError.keychain(deleted)
            }
            status = add(generated)
        }
        guard status == errSecSuccess else { throw BiometricDataProtectionError.keychain(status) }
        return generated
    }

    private func authenticatedContext(localizedReason: String) async throws -> LAContext {
        let context = LAContext()
        context.localizedReason = localizedReason
        var availabilityError: NSError?
        guard context.canEvaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            error: &availabilityError
        ) else {
            throw BiometricDataProtectionError.biometricUnavailable
        }
        do {
            try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: localizedReason
            )
            return context
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .appCancel, .systemCancel:
                throw BiometricDataProtectionError.authenticationCancelled
            default:
                throw BiometricDataProtectionError.authenticationFailed
            }
        } catch {
            throw BiometricDataProtectionError.authenticationFailed
        }
    }

    private func existingKey(using context: LAContext) throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecUseAuthenticationContext: context,
        ] as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else {
                throw BiometricDataProtectionError.invalidKey
            }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw BiometricDataProtectionError.keychain(status)
        }
    }

    private func add(_ key: Data, using context: LAContext) -> OSStatus {
        var accessError: Unmanaged<CFError>?
        guard let accessControl = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            .biometryCurrentSet,
            &accessError
        ) else {
            return errSecAuthFailed
        }
        return SecItemAdd([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecValueData: key,
            kSecAttrAccessControl: accessControl,
            kSecUseAuthenticationContext: context,
        ] as CFDictionary, nil)
    }

    private func deleteStaleKey() -> OSStatus {
        SecItemDelete([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ] as CFDictionary)
    }

    private func randomKey() throws -> Data {
        var value = Data(repeating: 0, count: 32)
        let count = value.count
        let status = value.withUnsafeMutableBytes { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return errSecParam
            }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw BiometricDataProtectionError.keychain(status)
        }
        return value
    }
}
