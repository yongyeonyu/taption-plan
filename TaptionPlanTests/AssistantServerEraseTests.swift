import XCTest
@testable import TaptionPlan

/// ASR1124A01: 「모든 데이터 삭제」가 중계 서버 자료도 지우게 한다. 한 번에 지우는 길, 예전 서버(404)의 하나씩 지우기, 실패 뒤 다시 하기.
@MainActor
final class AssistantServerEraseTests: XCTestCase {
    private let host = "relay.example.com"
    private let master = String(repeating: "M", count: 21) + String(repeating: "m", count: 22)

    private func defaults() -> UserDefaults {
        let name = "AssistantServerEraseTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    private final class Flag { var value = false }

    private func environment(_ store: UserDefaults, master: String?, cleared: Flag = Flag(), status: @escaping (URLRequest) -> Int) -> AssistantRegistration.Environment {
        Phase3RelayStub.reset(status: status)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Phase3RelayStub.self]
        return AssistantRegistration.Environment(
            secrets: AssistantMemorySecrets(master.map { [.master: $0] } ?? [:]), defaults: store, session: URLSession(configuration: configuration),
            host: host, clearConnections: { cleared.value = true }, client: { .live }
        )
    }

    private func markUploaded(_ store: UserDefaults) {
        store.set(true, forKey: AssistantActivityFlags.sharedKey)
        store.set(["2026-11-10": "hash"], forKey: AssistantActivityUploadGate.defaultsKey)
        store.set("tag", forKey: AssistantAppStateSync.hashKey)
        store.set(true, forKey: AssistantRegistration.pushUploadedKey)
        store.set(["k1": "가짜 연결"], forKey: AssistantKeyLabels.labelsKey)
    }

    private func assertUploadMarksCleared(_ store: UserDefaults, file: StaticString = #filePath, line: UInt = #line) {
        for key in [AssistantActivityFlags.sharedKey, AssistantActivityUploadGate.defaultsKey, AssistantAppStateSync.hashKey,
                    AssistantRegistration.pushUploadedKey, AssistantKeyLabels.labelsKey, AssistantServerErase.pendingKey] {
            XCTAssertNil(store.object(forKey: key), key, file: file, line: line)
        }
    }

    func testWithoutMasterKeyNothingIsSentOrRemembered() async {
        let store = defaults()
        let env = environment(store, master: nil) { _ in 200 }
        AssistantServerErase.request(env: env)
        XCTAssertFalse(AssistantServerErase.isPending(store))
        let done = await AssistantServerErase.resume(env: env)
        XCTAssertTrue(done)
        XCTAssertTrue(Phase3RelayStub.requests.isEmpty)
    }

    func testOneRequestErasesEverythingAndClearsUploadMarks() async {
        let store = defaults()
        markUploaded(store)
        let cleared = Flag()
        let env = environment(store, master: master, cleared: cleared) { _ in 200 }
        store.set(true, forKey: AssistantServerErase.pendingKey)
        let done = await AssistantServerErase.resume(env: env)
        XCTAssertTrue(done)
        XCTAssertEqual(Phase3RelayStub.requests.map(\.summary), ["DELETE /account/data"])
        XCTAssertEqual(Phase3RelayStub.requests.first?.token, master)
        XCTAssertTrue(cleared.value, "폐기된 연결 키의 기기 사본도 지운다")
        assertUploadMarksCleared(store)
    }

    func testOlderServerWithoutTheRouteIsErasedPathByPath() async {
        let store = defaults()
        let env = environment(store, master: master) { $0.url?.path == AssistantServerErase.path ? 404 : 204 }
        store.set(true, forKey: AssistantServerErase.pendingKey)
        let done = await AssistantServerErase.resume(env: env)
        XCTAssertTrue(done)
        XCTAssertEqual(Phase3RelayStub.requests.map(\.summary), ["DELETE /account/data"] + AssistantServerErase.fallbackPaths.map { "DELETE \($0.path)" })
        XCTAssertEqual(Phase3RelayStub.requests.first { $0.path == "/tasks" }?.query, "all=1")
        XCTAssertFalse(AssistantServerErase.isPending(store))
    }

    func testFailureKeepsThePendingEraseAndMarksForTheNextRun() async {
        let store = defaults()
        markUploaded(store)
        let cleared = Flag()
        let env = environment(store, master: master, cleared: cleared) { _ in 503 }
        store.set(true, forKey: AssistantServerErase.pendingKey)
        let failed = await AssistantServerErase.resume(env: env)
        XCTAssertFalse(failed)
        XCTAssertTrue(AssistantServerErase.isPending(store))
        XCTAssertFalse(cleared.value)
        XCTAssertEqual(store.string(forKey: AssistantAppStateSync.hashKey), "tag")

        // 예전 서버에서 한 경로라도 실패하면 다음에 처음부터 다시 한다.
        Phase3RelayStub.reset { $0.url?.path == AssistantServerErase.path ? 404 : ($0.url?.path == "/plan" ? 500 : 204) }
        let partial = await AssistantServerErase.resume(env: env)
        XCTAssertFalse(partial)
        XCTAssertTrue(AssistantServerErase.isPending(store))

        Phase3RelayStub.reset { _ in 200 }
        let done = await AssistantServerErase.resume(env: env)
        XCTAssertTrue(done)
        assertUploadMarksCleared(store)
    }

    func testLocalAICopiesAreRemoved() {
        let store = defaults()
        for key in [MemoPolishQueue.defaultsKey, MemoAIEditMarks.defaultsKey, AITaskQueue.uploadsKey, AITaskQueue.cacheKey] {
            store.set(Data("가짜".utf8), forKey: key)
        }
        store.set(true, forKey: MemoPolishQueue.needsUploadKey)
        AssistantServerErase.clearLocalCopies(store)
        for key in [MemoPolishQueue.defaultsKey, MemoPolishQueue.needsUploadKey, MemoAIEditMarks.defaultsKey, AITaskQueue.uploadsKey, AITaskQueue.cacheKey] {
            XCTAssertNil(store.object(forKey: key), key)
        }
    }
}
