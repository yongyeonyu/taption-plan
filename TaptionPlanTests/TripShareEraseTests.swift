import XCTest
@testable import TaptionPlan
import TaptionTripShare

/// 「모든 데이터 삭제」의 공유 방 정리(ASR1124A02): 만든 방은 서버에서 지우고, 들어간 방은 나가고, 기기에서는 곧바로 잊는다.
@MainActor
final class TripShareEraseTests: XCTestCase {
    /// 요청을 적고 정해 둔 답을 돌려주는 전송. 소켓은 열지 않는다.
    final class ScriptedTransport: ShareTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var log: [ShareHTTPRequest] = []
        var answer: @Sendable (ShareHTTPRequest) throws -> Int = { _ in 204 }

        var requests: [ShareHTTPRequest] { lock.withLock { log } }

        func send(_ request: ShareHTTPRequest) async throws -> ShareHTTPResponse {
            lock.withLock { log.append(request) }
            let status = try answer(request)
            let body = status < 400 ? Data() : Data(#"{"error":"\#(status == 404 ? "not_found" : "unavailable")"}"#.utf8)
            return ShareHTTPResponse(status: status, body: body)
        }

        func openSocket(path: String, headers: [String: String]) async throws -> any ShareSocket { throw ShareError.offline }
    }

    private let ownedRoom = String(repeating: "A", count: 21) + "1"
    private let joinedRoom = String(repeating: "B", count: 21) + "2"
    private let endedRoom = String(repeating: "C", count: 21) + "3"
    private var folder: URL!
    private var defaults: UserDefaults!
    private var suite: String!
    private var transport: ScriptedTransport!
    private var secrets: TripShareMemorySecrets!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("TripShareEraseTests-\(UUID().uuidString)", isDirectory: true)
        suite = "TripShareEraseTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        transport = ScriptedTransport()
        secrets = TripShareMemorySecrets()
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private var environment: TripShareEnvironment {
        TripShareEnvironment(transport: transport, secrets: secrets, sidecar: TripShareSidecar(directory: folder), appKey: { nil })
    }

    private func secret(owner: Bool, member: Int) -> ShareRoomSecrets {
        ShareRoomSecrets(root: Data(repeating: 1, count: 32), linkSecret: Data(repeating: 2, count: 32),
                         token: "member-token-\(member)", ownerKey: owner ? "owner-key-fake" : nil, member: member, epoch: 1)
    }

    /// 이 기기가 만든 방·들어간 방·이미 끝난 방 하나씩을 곁 파일과 키체인(메모리)에 둔다.
    private func seededStore() throws -> TripShareStore {
        let sidecar = TripShareSidecar(directory: folder)
        let rooms: [(String, TripShareLink.Role, TripShareLink.Phase, ShareRoomSecrets)] = [
            (ownedRoom, .owner, .sharing, secret(owner: true, member: 1)),
            (joinedRoom, .member, .sharing, secret(owner: false, member: 2)),
            (endedRoom, .member, .ended, secret(owner: false, member: 3)),
        ]
        for (index, (roomID, role, phase, value)) in rooms.enumerated() {
            try sidecar.save(TripShareLink(roomID: roomID, tripID: "trip-\(index)", role: role, phase: phase))
            try secrets.save(value, roomID: roomID)
        }
        let store = TripShareStore(environment: environment)
        XCTAssertEqual(store.links.count, 3)
        return store
    }

    func testOwnedRoomIsDeletedJoinedRoomIsLeftAndEverythingIsForgottenLocally() async throws {
        let store = try seededStore()
        await TripShareErase.request(store: store, defaults: defaults, contactServer: false)

        XCTAssertTrue(store.links.isEmpty, "기기에서는 곧바로 잊는다")
        XCTAssertTrue(TripShareSidecar(directory: folder).links().isEmpty, "곁 파일도 지운다")
        XCTAssertEqual(TripShareErase.pending(defaults), [ownedRoom: "owner", joinedRoom: "member"], "끝난 방은 서버에 알릴 것이 없다")
        XCTAssertNil(try secrets.secrets(roomID: endedRoom))
        XCTAssertNotNil(try secrets.secrets(roomID: ownedRoom), "서버에 알릴 때까지 방 비밀은 남긴다")
        XCTAssertTrue(transport.requests.isEmpty)

        let done = await TripShareErase.resume(environment: environment, defaults: defaults)
        XCTAssertTrue(done)
        let calls = transport.requests
        XCTAssertEqual(calls.map { "\($0.method) \($0.path)" }, ["DELETE /share/rooms/\(ownedRoom)", "POST /share/rooms/\(joinedRoom)/leave"])
        XCTAssertEqual(calls[0].headers["x-share-owner"], "owner-key-fake", "방 지우기는 주인 열쇠로")
        XCTAssertEqual(calls[0].headers["authorization"], "Bearer member-token-1")
        XCTAssertNil(calls[1].headers["x-share-owner"], "들어간 방은 나가기만 한다")
        XCTAssertEqual(calls[1].headers["authorization"], "Bearer member-token-2")
        XCTAssertNil(try secrets.secrets(roomID: ownedRoom))
        XCTAssertNil(try secrets.secrets(roomID: joinedRoom))
        XCTAssertFalse(TripShareErase.isPending(defaults))
    }

    func testOfflineKeepsTheWorkAndSecretsUntilTheNextTry() async throws {
        let store = try seededStore()
        await TripShareErase.request(store: store, defaults: defaults, contactServer: false)
        transport.answer = { _ in throw ShareError.offline }
        let failed = await TripShareErase.resume(environment: environment, defaults: defaults)
        XCTAssertFalse(failed)
        XCTAssertEqual(TripShareErase.pending(defaults).count, 2)
        XCTAssertNotNil(try secrets.secrets(roomID: ownedRoom))
        XCTAssertNotNil(try secrets.secrets(roomID: joinedRoom))

        // 방은 지운 것만 빠진다: 서버 오류(503)는 다시, 이미 없는 방(404)은 끝.
        let owned = ownedRoom
        transport.answer = { request in request.path.contains(owned) ? 503 : 404 }
        let partial = await TripShareErase.resume(environment: environment, defaults: defaults)
        XCTAssertFalse(partial)
        XCTAssertEqual(TripShareErase.pending(defaults), [ownedRoom: "owner"])
        XCTAssertNil(try secrets.secrets(roomID: joinedRoom))

        transport.answer = { _ in 204 }
        let done = await TripShareErase.resume(environment: environment, defaults: defaults)
        XCTAssertTrue(done)
        XCTAssertFalse(TripShareErase.isPending(defaults))
        XCTAssertNil(try secrets.secrets(roomID: ownedRoom))
    }

    func testOwnerWithoutOwnerKeyOrMissingSecretsIsDroppedWithoutCalls() async throws {
        defaults.set([ownedRoom: "owner", joinedRoom: "member"], forKey: TripShareErase.pendingKey)
        try secrets.save(secret(owner: false, member: 1), roomID: ownedRoom) // 주인 열쇠가 없는 주인 기록
        let done = await TripShareErase.resume(environment: environment, defaults: defaults)
        XCTAssertTrue(done)
        XCTAssertTrue(transport.requests.isEmpty, "알릴 수단이 없으면 부르지 않는다")
        XCTAssertNil(try secrets.secrets(roomID: ownedRoom))
        XCTAssertFalse(TripShareErase.isPending(defaults))
    }

    func testNoServerAddressWaitsAndNothingToDoSucceeds() async throws {
        let none = await TripShareErase.resume(environment: environment, defaults: defaults)
        XCTAssertTrue(none, "할 일이 없으면 끝")
        defaults.set([joinedRoom: "member"], forKey: TripShareErase.pendingKey)
        var offline = environment
        offline.transport = nil
        let waiting = await TripShareErase.resume(environment: offline, defaults: defaults)
        XCTAssertFalse(waiting)
        XCTAssertTrue(TripShareErase.isPending(defaults))
    }
}
