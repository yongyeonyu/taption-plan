import Foundation
import TaptionAssistantKit

/// 「모든 데이터 삭제」가 중계 서버의 자료도 지우게 한다(ASR1124A01, App Store 지침 5.1.1(v)).
/// 기기 삭제를 기다리게 하지 않는다: 지울 것을 적어 두고 바로 한 번 해 본 뒤, 못 하면 다음 하루 기록 올리기(`AssistantActivitySync.run`)가 먼저 마친다.
/// 서버의 `DELETE /account/data`가 한 번에 지운다. 그 길을 모르는 서버(404)면 예전 경로를 하나씩 지운다.
@MainActor
enum AssistantServerErase {
    static let pendingKey = "assistantServerErasePending"
    static let path = "/account/data"
    /// 예전 서버용. 규칙은 id가 있어야 지울 수 있어 빠지고, 의미 검색 저장소는 아직 묶이지 않아 지울 것이 없다.
    static let fallbackPaths: [(path: String, query: [URLQueryItem])] = [
        ("/keys", []), ("/activity", []), ("/command", []), ("/plan", []), ("/app", []), ("/polish", []), ("/answers", []),
        ("/tasks", [URLQueryItem(name: "all", value: "1")]), ("/push/token", []), ("/merchants/unknown", []), ("/classifier-samples", []),
    ]
    private static var isRunning = false

    static func isPending(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: pendingKey) }

    /// 서버에 올린 적이 있을 수 있으면(주 키가 있으면) 지울 것을 적고 곧바로 한 번 해 본다.
    static func request(env: AssistantRegistration.Environment = .live) {
        guard env.secrets.read(.master).map(TripRelay.isValidKey) == true else { return }
        env.defaults.set(true, forKey: pendingKey)
        Task { @MainActor in
            guard AssistantRelayGate.begin() else { return }
            defer { AssistantRelayGate.end() }
            await resume(env: env)
        }
    }

    /// 적어 둔 지우기를 한다. 지울 것이 없거나 다 지웠으면 true.
    @discardableResult
    static func resume(env: AssistantRegistration.Environment = .live) async -> Bool {
        guard isPending(env.defaults) else { return true }
        guard let master = env.secrets.read(.master), TripRelay.isValidKey(master) else {
            env.defaults.removeObject(forKey: pendingKey)
            return true
        }
        guard env.host != nil, !isRunning else { return false }
        isRunning = true
        defer { isRunning = false }
        // 서버가 여러 저장소를 차례로 지우므로 보통 요청보다 오래 기다린다.
        let request = TripRelay.relayRequest(path, method: "DELETE", token: master, host: env.host, client: env.client(), timeout: 30)
        guard let reply = await TripRelay.send(request, session: env.session) else { return false }
        if reply.status == 404, await !eraseOneByOne(master, env: env) { return false }
        if reply.status != 404, !(200..<300).contains(reply.status) { return false }
        finish(env.defaults, env: env)
        return true
    }

    private static func eraseOneByOne(_ master: String, env: AssistantRegistration.Environment) async -> Bool {
        for (path, query) in fallbackPaths {
            let request = TripRelay.relayRequest(path, method: "DELETE", query: query, token: master, host: env.host, client: env.client())
            guard let reply = await TripRelay.send(request, session: env.session),
                  (200..<300).contains(reply.status) || reply.status == 404 else { return false }
        }
        return true
    }

    /// 서버가 지웠으니 「올렸음」 표시와 폐기된 연결 키의 기기 사본도 지운다. 다음 올리기는 처음부터 한다.
    private static func finish(_ defaults: UserDefaults, env: AssistantRegistration.Environment) {
        env.clearConnections()
        AssistantKeyLabels.removeAll(defaults: defaults)
        AssistantActivityUploadGate.reset(defaults: defaults)
        for key in [
            pendingKey, AssistantActivityFlags.sharedKey, AssistantActivityFlags.pendingClearKey, AssistantRegistration.pushUploadedKey,
            AssistantAppStateSync.hashKey, AssistantAppStateSync.sentAtKey, AssistantRuleStore.outboxKey,
        ] { defaults.removeObject(forKey: key) }
    }

    /// 기기 설정에 남은 AI 사본(다듬을 메모 글·AI 일 본문·AI 수정 표시)을 지운다. 서버와 상관없이 「모든 데이터 삭제」 때 지운다.
    static func clearLocalCopies(_ defaults: UserDefaults = .standard) {
        for key in [
            MemoPolishQueue.defaultsKey, MemoPolishQueue.needsUploadKey, MemoAIEditMarks.defaultsKey,
            AITaskQueue.uploadsKey, AITaskQueue.cacheKey,
        ] { defaults.removeObject(forKey: key) }
    }
}
