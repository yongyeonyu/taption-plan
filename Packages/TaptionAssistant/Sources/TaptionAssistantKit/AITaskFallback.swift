import Foundation

/// 외부 AI 우선, 기다림(서버 레버, 기본 10분)이 지나면 내장 AI가 맡는 폴백의 앱 쪽(AIG1126A01, 대표 결정 2026-11-26).
/// 서버의 `/tasks` 일은 주 키로 봉인되어 있어 서버가 혼자 풀 수 없다. 그래서 앱이 켜질 때·백그라운드 새로 고침 때 `POST /ai/tasks/fallback`을 부른다.
/// 부르는 조건: 서버 AI(제3자 AI 전송)에 동의했고, 마지막으로 받은 플랜이 Pro(베타 포함)일 때만. 둘 중 하나라도 아니면 네트워크를 부르지 않는다.
/// 결과는 외부 AI와 같은 명령 큐로 온다(`keyId: "builtin"`, `source: "built_in_ai"`). 앱은 서버 AI 동의가 있을 때만 그 명령을 받는다.
public enum AITaskFallback {
    public static let path = "/ai/tasks/fallback"
    /// 명령 큐에서 내장 AI 몫을 가리키는 연결 id와 출처. 서버 `ai-fallback.js`와 같은 값.
    public static let keyID = "builtin"
    public static let source = "built_in_ai"
    /// 너무 자주 부르지 않는다(맡을 일이 없으면 서버도 거의 일하지 않지만 요청 예산을 아낀다).
    public static let minimumInterval: TimeInterval = 4 * 60
    static let lastRunKey = "aiTaskFallbackRunAt"

    /// 이 연결 id·출처가 내장 AI가 보낸 명령인지.
    public static func isBuiltIn(keyID: String?, source: String?) -> Bool { keyID == Self.keyID && source == Self.source }

    /// 지금 폴백을 부를 수 있는지: 서버 AI 동의 + Pro(주 단위 한도를 아는 새 서버).
    public static func isEligible(consent: AssistantAIConsent, quota: AssistantQuotaStore.Snapshot?) -> Bool {
        guard consent.cloud, let quota = quota?.quota, quota.isWeekly else { return false }
        return quota.hasProAccess
    }

    /// 요청 본문. 학습 동의는 따로 싣는다(기본 꺼짐).
    public static func body(consent: AssistantAIConsent, timeZone: TimeZone = .current) -> Data? {
        guard consent.cloud else { return nil }
        struct Consent: Encodable { var serverAI = true; var learning: Bool }
        struct Body: Encodable { var format = "bokki-ai-fallback"; var version = 1; var consent: Consent; var tz: String }
        return RelayBody.encode(Body(consent: Consent(learning: consent.learning), tz: timeZone.identifier))
    }

    /// 서버 답 요약: 맡아 끝낸(또는 물은) 일 수와 막힌 사유.
    public struct Result: Equatable, Sendable {
        public var handled: Int
        public var blocked: String?
        public init(handled: Int, blocked: String? = nil) {
            self.handled = handled
            self.blocked = blocked
        }
    }

    public static func decode(_ data: Data) -> Result? {
        struct Reply: Decodable {
            struct Item: Decodable { let id: String }
            let format: String
            let handled: [Item]
            let blocked: String?
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.format == "bokki-ai-fallback-result" else { return nil }
        return Result(handled: reply.handled.count, blocked: reply.blocked)
    }

    /// 마지막 실행에서 `minimumInterval`이 지났으면 지금을 적고 true. 시계가 뒤로 갔으면 다시 허락한다.
    public static func takeTurn(now: Date = .now, defaults: UserDefaults) -> Bool {
        let last = defaults.double(forKey: lastRunKey)
        let elapsed = now.timeIntervalSince1970 - last
        guard last == 0 || elapsed >= minimumInterval || elapsed < 0 else { return false }
        defaults.set(now.timeIntervalSince1970, forKey: lastRunKey)
        return true
    }

    /// 조건이 맞으면 한 번 부른다. 부르지 않았거나 실패하면 nil. 공유 수준 「끔」·잠금 중이면 부르지 않는다.
    @MainActor @discardableResult
    public static func run(env: AssistantRegistration.Environment, quota: AssistantQuotaStore.Snapshot?, now: Date = .now) async -> Result? {
        let consent = AssistantAIConsent.current(env.defaults)
        guard isEligible(consent: consent, quota: quota), AITaskQueue.isSharing(env.client()), env.host != nil,
              AssistantRegistration.isReady(env), takeTurn(now: now, defaults: env.defaults),
              let body = body(consent: consent),
              let request = TripRelay.commandRequest(path, method: "POST", body: body, env: env),
              let reply = await TripRelay.send(request, session: env.session), reply.status == 200 else { return nil }
        return decode(reply.data)
    }
}
