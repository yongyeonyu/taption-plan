import Foundation
import Security
import UIKit
import Observation

/// 주소는 요청을 구별할 뿐이다. 성공 여부와 권한은 복귀 후 관리 서버에서 다시 확인한다.
@MainActor @Observable
final class PlanManagerTransfer {
    static let shared = PlanManagerTransfer()
    enum Outcome: String, CaseIterable { case success, cancel, failure }
    enum Failure: Error { case unavailable, storage, expired }
    private struct Payload: Encodable {
        let r: String
        let product = "plan"
        let expires: Int
        let code: String
    }

    private static let service = "com.bokki.byoa.plan.handoff.v1"
    private static let pendingKey = "plan.manager.pending.v1"
    private static let expiryKey = "plan.manager.expiry.v1"
    private(set) var outcome: Outcome?
    private(set) var revision = 0
    var settingsVisible = false

    static func requestURL(_ id: UUID) -> URL {
        URL(string: "bokkibyoa://register/plan/" + id.uuidString.lowercased())!
    }

    static func result(_ url: URL, for id: UUID) -> Outcome? {
        let prefix = "bokki-byoa-plan://registration/" + id.uuidString.lowercased() + "/"
        return Outcome.allCases.first { url.absoluteString == prefix + $0.rawValue }
    }

    private static func key(_ id: UUID) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "PlanManagerAccessGroup") as? String,
              group.hasSuffix(".com.bokki.byoa.plan.handoff"), !group.contains("$") else { throw Failure.storage }
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccessGroup as String: group,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "request." + id.uuidString.lowercased(),
                kSecAttrSynchronizable as String: false]
    }

    private var pending: UUID? {
        defaults.string(forKey: Self.pendingKey).flatMap(UUID.init(uuidString:))
    }

    private let defaults: UserDefaults

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let id = pending { scheduleCleanup(id, expires: defaults.integer(forKey: Self.expiryKey)) }
    }

    private func scheduleCleanup(_ id: UUID, expires: Int) {
        let now = Int(Date().timeIntervalSince1970)
        guard expires > now, expires <= now + 120 else { clear(id); return }
        Task { @MainActor in
            do { try await Task.sleep(for: .seconds(expires - now)) }
            catch { return }
            self.clear(id)
        }
    }

    private func clear(_ id: UUID) {
        guard pending == id else { return }
        let key: [String: Any]
        do { key = try Self.key(id) }
        catch { return }
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { return }
        defaults.removeObject(forKey: Self.pendingKey)
        defaults.removeObject(forKey: Self.expiryKey)
    }

    static func deadline(now: Int, expires: Int) throws -> Int {
        guard expires > now else { throw Failure.expired }
        return min(expires, now + 120)
    }

    func start(code: String, expires: Int) async throws {
        let id = UUID()
        let url = Self.requestURL(id)
        guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
              UIApplication.shared.canOpenURL(url) else { throw Failure.unavailable }
        let now = Int(Date().timeIntervalSince1970)
        let end = try Self.deadline(now: now, expires: expires)
        if let old = pending { clear(old) }
        guard pending == nil else { throw Failure.storage }
        var item = try Self.key(id)
        let payload = Payload(r: id.uuidString.lowercased(), expires: end, code: code)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        item[kSecValueData as String] = try JSONEncoder().encode(payload)
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw Failure.storage }
        defaults.set(end, forKey: Self.expiryKey)
        defaults.set(id.uuidString, forKey: Self.pendingKey)
        outcome = nil
        scheduleCleanup(id, expires: end)
        guard await UIApplication.shared.open(url) else {
            clear(id)
            throw Failure.unavailable
        }
    }

    @discardableResult
    func receive(_ url: URL) -> Bool {
        guard let id = pending, let result = Self.result(url, for: id) else { return false }
        let expires = defaults.integer(forKey: Self.expiryKey)
        let now = Int(Date().timeIntervalSince1970)
        clear(id)
        guard pending == nil, now < expires, expires <= now + 120 else { return false }
        outcome = result
        revision += 1
        return true
    }
}
