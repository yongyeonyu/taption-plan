import Foundation
import TaptionTripShare

/// 「모든 데이터 삭제」 때 이 기기가 아는 여행 공유 방을 정리한다(ASR1124A02, 대표 결정 2026-11-24).
/// 내가 만든 방(주인)은 서버에서 지우고, 들어간 방은 나가기만 한다(방과 동행의 사본은 남는다).
/// 기기에서는 곧바로 잊는다(세션·곁 파일). 키체인의 방 비밀은 서버에 알린 뒤에 지우고, 닿지 못하면 할 일을 적어 두었다가
/// 앱이 다시 전면으로 올 때 마저 한다. 서버는 방을 주인 키와 이어 두지 않으므로 방 비밀로만 할 수 있다.
@MainActor
enum TripShareErase {
    /// 서버에 알릴 방(방 번호 → 역할 `owner`·`member`). 비밀 값은 넣지 않는다(키체인).
    static let pendingKey = "tripShareErasePending"
    private static var isRunning = false

    static func pending(_ defaults: UserDefaults = .standard) -> [String: String] {
        defaults.dictionary(forKey: pendingKey) as? [String: String] ?? [:]
    }

    static func isPending(_ defaults: UserDefaults = .standard) -> Bool { !pending(defaults).isEmpty }

    /// 방들을 기기에서 잊고, 끝나지 않은 방은 서버에 알릴 일로 적는다. 기다리는 것은 기기 쪽뿐이고 서버 일은 뒤에서 한 번 해 본다.
    static func request(store: TripShareStore = .shared, defaults: UserDefaults = .standard, contactServer: Bool = true) async {
        var work = pending(defaults)
        for link in store.links where link.phase != .ended { work[link.roomID] = link.role.rawValue }
        if !work.isEmpty { defaults.set(work, forKey: pendingKey) }
        await store.forgetAll(keepingSecrets: Set(work.keys))
        guard contactServer, !work.isEmpty else { return }
        let environment = store.environment
        Task { @MainActor in await resume(environment: environment, defaults: defaults) }
    }

    /// 적어 둔 방마다 주인이면 방 지우기, 참여자면 나가기를 보낸다. 다 끝났으면(할 일이 없으면) true.
    @discardableResult
    static func resume(environment: TripShareEnvironment = TripShareStore.shared.environment, defaults: UserDefaults = .standard) async -> Bool {
        let work = pending(defaults)
        guard !work.isEmpty else { return true }
        guard let transport = environment.transport, !isRunning else { return false }
        isRunning = true
        defer { isRunning = false }
        var done: [String] = []
        for (roomID, role) in work.sorted(by: { $0.key < $1.key }) {
            guard await settle(roomID: roomID, owner: role == TripShareLink.Role.owner.rawValue, transport: transport, secrets: environment.secrets) else { continue }
            try? environment.secrets.remove(roomID: roomID)
            done.append(roomID)
        }
        // 기다리는 사이에 새로 적힌 방이 있을 수 있어 다시 읽고 끝낸 것만 뺀다.
        var left = pending(defaults)
        for roomID in done { left[roomID] = nil }
        if left.isEmpty { defaults.removeObject(forKey: pendingKey) } else { defaults.set(left, forKey: pendingKey) }
        return left.isEmpty
    }

    /// 서버에 알렸거나 더 할 수 없으면 true(방이 없음·이미 나감·비밀이 없음). 망·서버 사정이면 false(다음에 다시).
    private static func settle(roomID: String, owner: Bool, transport: any ShareTransport, secrets store: any ShareSecretStore) async -> Bool {
        let secrets: ShareRoomSecrets
        do {
            guard let found = try store.secrets(roomID: roomID) else { return true }
            secrets = found
        } catch {
            return false // 키체인을 지금 못 읽는다(잠김 등).
        }
        let client = ShareRoomClient(transport: transport, roomID: roomID, token: secrets.token, ownerKey: secrets.ownerKey)
        do {
            if owner {
                guard secrets.ownerKey != nil else { return true }
                try await client.deleteRoom()
            } else {
                try await client.leave()
            }
            return true
        } catch ShareError.server(let error) {
            // 4xx는 이 비밀로 더 할 것이 없다는 뜻이다(방이 지워졌거나 기한이 지났거나 이미 나갔다). 한도·서버 오류만 다시 한다.
            return error.status < 500 && error.status != 429 && error.status != 408
        } catch {
            return false
        }
    }
}
