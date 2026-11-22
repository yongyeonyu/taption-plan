import Foundation
import TaptionAssistantProtocol

/// 복희 AI 단일 관문(AIG1122A01 Step 3). 하단 바 AI 버튼의 미니 채팅이 `POST /ai/command`로 한 말씩 보낸다.
/// 위치는 장소 이름만 보낸다(대표 결정 2026-11-22). 좌표를 담을 칸이 없고, 글 속 좌표·카드·주민번호는 기기에서 먼저 지운다.
/// 결과는 서버가 정한 실행 단계(auto·confirm·none)와 함께 온다. 반영은 앱이 한다.
public enum AssistantCommandGateway {
    public static let path = "/ai/command"
    public static let maxText = 1_000
    public static let maxTurns = 3
    public static let maxTurnText = 500

    public struct Turn: Equatable, Sendable {
        public var role: AssistantConverse.Role
        public var text: String
        public init(role: AssistantConverse.Role, text: String) {
            self.role = role
            self.text = text
        }
    }

    /// 최근 3시간 활동 한 줄. 시각은 HH:mm(현지), 장소는 이름만.
    public struct Recent: Equatable, Sendable {
        public var start: String
        public var end: String?
        public var kind: String
        public var mode: String?
        public var placeName: String?
        public var title: String?
        public init(start: String, end: String? = nil, kind: String, mode: String? = nil, placeName: String? = nil, title: String? = nil) {
            self.start = start
            self.end = end
            self.kind = kind
            self.mode = mode
            self.placeName = placeName
            self.title = title
        }
    }

    public struct Plan: Equatable, Sendable {
        public var start: String
        public var end: String?
        public var title: String
        public init(start: String, end: String? = nil, title: String) {
            self.start = start
            self.end = end
            self.title = title
        }
    }

    public struct Memo: Equatable, Sendable {
        public var time: String?
        public var text: String
        public init(time: String? = nil, text: String) {
            self.time = time
            self.text = text
        }
    }

    public struct Context: Equatable, Sendable {
        public var base: AssistantConverse.Context
        /// IANA 시간대(쿼터 현지 자정 리셋용).
        public var tz: String
        public var placeName: String?
        public var recent: [Recent]
        public var schedule: [Plan]
        public var memos: [Memo]
        /// 비식별 패턴 학습 동의(선택). 서버는 참일 때만 학습 이벤트를 남긴다(Step 5).
        public var learningConsent: Bool
        public init(base: AssistantConverse.Context, tz: String, placeName: String? = nil, recent: [Recent] = [], schedule: [Plan] = [], memos: [Memo] = [],
                    learningConsent: Bool = false) {
            self.learningConsent = learningConsent
            self.base = base
            self.tz = tz
            self.placeName = placeName
            self.recent = recent
            self.schedule = schedule
            self.memos = memos
        }
    }

    public enum Execution: String, Equatable, Sendable { case auto, confirm, none }

    public struct Quota: Equatable, Sendable {
        public var remaining: Int?
        public var resetAt: String?
        public var plan: String
        public init(remaining: Int?, resetAt: String?, plan: String) {
            self.remaining = remaining
            self.resetAt = resetAt
            self.plan = plan
        }
    }

    public struct Result: Equatable, Sendable {
        public var reqID: String
        public var reply: String
        public var intent: String
        public var confidence: Double
        public var execution: Execution
        public var confirmText: String?
        /// `{"commands":[...]}` 모양. `AssistantCommandParser.parse`에 그대로 넘긴다.
        public var commandsJSON: Data
        public var commandCount: Int
        /// 가안(is_draft) 여행 bokki-trip JSON. 여행 가져오기 미리보기로 넘긴다.
        public var draftTripJSON: String?
        public var quota: Quota?
        public init(reqID: String, reply: String, intent: String = "other", confidence: Double = 0, execution: Execution = .none, confirmText: String? = nil,
                    commandsJSON: Data = Data(#"{"commands":[]}"#.utf8), commandCount: Int = 0, draftTripJSON: String? = nil, quota: Quota? = nil) {
            self.reqID = reqID
            self.reply = reply
            self.intent = intent
            self.confidence = confidence
            self.execution = execution
            self.confirmText = confirmText
            self.commandsJSON = commandsJSON
            self.commandCount = commandCount
            self.draftTripJSON = draftTripJSON
            self.quota = quota
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case notConnected
        /// 서버 AI 쿼터를 다 썼다. 기기 안 처리(메모로 저장)로 내려간다.
        case quotaExceeded(resetAt: String?)
        /// 서버에 AI 키가 없거나 상류가 막혔다.
        case unavailable
        case limited(retryAfter: Double)
        case duplicate
        case rejected
        case network
        case server

        /// 기기 안 처리로 내려가야 하는지(429·503·연결 없음·네트워크).
        public var fallsBackOnDevice: Bool {
            switch self {
            case .rejected, .duplicate: false
            default: true
            }
        }
    }

    // MARK: 요청 ID

    static let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz")

    /// `req_` + 16자. 서버와 같은 글자 집합(0·O·1·l·I 없음).
    public static func newRequestID<G: RandomNumberGenerator>(using generator: inout G) -> String {
        "req_" + String((0..<16).map { _ in alphabet.randomElement(using: &generator)! })
    }

    public static func newRequestID() -> String {
        var generator = SystemRandomNumberGenerator()
        return newRequestID(using: &generator)
    }

    public static func isRequestID(_ value: String) -> Bool {
        guard value.hasPrefix("req_"), value.count == 20 else { return false }
        return value.dropFirst(4).allSatisfy { alphabet.contains($0) }
    }

    // MARK: 본문

    public static func body(reqID: String, text: String, turns: [Turn], context: Context) -> Data? {
        let trimmed = AssistantConverse.scrubbed(String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxText)))
        guard isRequestID(reqID), !trimmed.isEmpty else { return nil }
        let lines: [[String: String]] = turns.suffix(maxTurns).compactMap { turn in
            let t = AssistantConverse.scrubbed(String(turn.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTurnText)))
            return t.isEmpty ? nil : ["role": turn.role.rawValue, "text": t]
        }
        var ctx = contextObject(context.base)
        ctx["tz"] = context.tz
        if let place = clean(context.placeName, 60) { ctx["placeName"] = place }
        let recent: [[String: String]] = context.recent.suffix(12).compactMap { item in
            guard isTime(item.start) else { return nil }
            var out = ["start": item.start, "kind": item.kind]
            if let end = item.end, isTime(end) { out["end"] = end }
            if let mode = item.mode { out["mode"] = mode }
            if let name = clean(item.placeName, 60) { out["placeName"] = name }
            if let title = clean(item.title, 60) { out["title"] = title }
            return out
        }
        if !recent.isEmpty { ctx["recent"] = recent }
        let schedule: [[String: String]] = context.schedule.prefix(10).compactMap { plan in
            guard let title = clean(plan.title, 60) else { return nil }
            var out = ["start": plan.start, "title": title]
            if let end = plan.end { out["end"] = end }
            return out
        }
        if !schedule.isEmpty { ctx["schedule"] = schedule }
        let memos: [[String: String]] = context.memos.suffix(5).compactMap { memo in
            guard let text = clean(memo.text, 200) else { return nil }
            var out = ["text": text]
            if let time = memo.time, isTime(time) { out["time"] = time }
            return out
        }
        if !memos.isEmpty { ctx["memos"] = memos }
        let body: [String: Any] = ["format": "bokki-ai-command", "version": 1, "reqId": reqID, "text": trimmed, "turns": lines, "context": ctx,
                                   "consent": ["learning": context.learningConsent]]
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    private static func contextObject(_ context: AssistantConverse.Context) -> [String: Any] {
        var out: [String: Any] = ["today": context.today, "timeZone": context.timeZone, "language": context.language]
        if let region = clean(context.region, 40) { out["region"] = region }
        if context.tripID != nil || context.tripTitle != nil {
            var trip: [String: String] = [:]
            trip["id"] = context.tripID
            trip["title"] = clean(context.tripTitle, 60)
            out["trip"] = trip
        }
        if !context.categories.isEmpty {
            out["categories"] = context.categories.prefix(30).map { ["id": $0.id, "name": String($0.name.prefix(20))] }
        }
        return out
    }

    private static func clean(_ value: String?, _ max: Int) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        let out = AssistantConverse.scrubbed(String(value.prefix(max)))
        return out.isEmpty ? nil : out
    }

    private static func isTime(_ value: String) -> Bool {
        value.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }

    // MARK: 답 읽기

    public static func decode(status: Int, data: Data) -> Swift.Result<Result, Failure> {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        switch status {
        case 200:
            guard let object, object["format"] as? String == "bokki-ai-command-result", let reply = object["reply"] as? String,
                  let reqID = object["reqId"] as? String else { return .failure(.server) }
            let commands = object["commands"] as? [Any] ?? []
            let envelope = (try? JSONSerialization.data(withJSONObject: ["commands": commands])) ?? Data(#"{"commands":[]}"#.utf8)
            let draft = ((object["draft"] as? [String: Any])?["trip"] as? [String: Any])
                .flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]) }
                .flatMap { String(data: $0, encoding: .utf8) }
            var execution = Execution(rawValue: object["execution"] as? String ?? "") ?? .none
            if execution == .none, !commands.isEmpty || draft != nil { execution = .confirm }
            return .success(Result(
                reqID: reqID, reply: reply, intent: object["intent"] as? String ?? "other",
                confidence: (object["confidence"] as? NSNumber)?.doubleValue ?? 0, execution: execution,
                confirmText: object["confirmText"] as? String, commandsJSON: envelope, commandCount: commands.count,
                draftTripJSON: draft, quota: quota(object["quota"] as? [String: Any])
            ))
        case 429:
            if object?["error"] as? String == "quota_exceeded" { return .failure(.quotaExceeded(resetAt: object?["resetAt"] as? String)) }
            return .failure(.limited(retryAfter: (object?["retryAfter"] as? NSNumber)?.doubleValue ?? 60))
        case 409:
            // 이미 끝난 요청만 중복이다. 아직 처리 중이면(선점 만료 전) 잠시 뒤 같은 reqId로 다시 보낼 수 있게 한도로 돌려준다.
            if object?["status"] as? String == "in_progress" { return .failure(.limited(retryAfter: 60)) }
            return .failure(.duplicate)
        case 503: return .failure(.unavailable)
        case 400, 413: return .failure(.rejected)
        case 401, 403: return .failure(.notConnected)
        default: return .failure(.server)
        }
    }

    static func quota(_ object: [String: Any]?) -> Quota? {
        guard let object else { return nil }
        return Quota(remaining: (object["remaining"] as? NSNumber)?.intValue, resetAt: object["resetAt"] as? String, plan: object["plan"] as? String ?? "free")
    }

    /// 서버로 보낸다. 주인 키가 없으면 `.notConnected`.
    @MainActor
    public static func send(
        reqID: String = newRequestID(), text: String, turns: [Turn], context: Context, env: AssistantRegistration.Environment
    ) async -> Swift.Result<Result, Failure> {
        guard env.host != nil, AssistantRegistration.isReady(env) else { return .failure(.notConnected) }
        guard let body = body(reqID: reqID, text: text, turns: turns, context: context),
              let request = TripRelay.commandRequest(path, method: "POST", body: body, env: env, timeout: 35) else { return .failure(.rejected) }
        guard let reply = await TripRelay.send(request, session: env.session) else { return .failure(.network) }
        return decode(status: reply.status, data: reply.data)
    }
}

// MARK: 첫 사용 동의

/// 서버 AI를 처음 쓰기 전에 받는 동의(AIG1122A01 Step 4, 설계서 3절 「심사 가드」).
/// ① 제3자 AI 전송(필수: 없으면 서버 AI를 쓰지 않고 기기 안에서만 처리) ② 비식별 패턴 학습(선택, 기본 꺼짐).
/// 문구가 바뀌면 `version`을 올려 다시 묻는다.
public struct AssistantAIConsent: Equatable, Sendable {
    public static let version = 1
    static let versionKey = "aiCloudConsentVersion"
    static let learningKey = "aiLearningConsent"
    static let declinedKey = "aiCloudConsentDeclined"

    public var cloud: Bool
    public var learning: Bool
    public var declined: Bool

    public init(cloud: Bool, learning: Bool, declined: Bool = false) {
        self.cloud = cloud
        self.learning = learning
        self.declined = declined
    }

    public static func current(_ defaults: UserDefaults = .standard) -> Self {
        let cloud = defaults.integer(forKey: versionKey) >= version
        return Self(cloud: cloud, learning: cloud && defaults.bool(forKey: learningKey), declined: !cloud && defaults.bool(forKey: declinedKey))
    }

    /// 아직 묻지 않았으면 참(거절한 사람에게는 스스로 다시 묻지 않는다).
    public static func needsAsking(_ defaults: UserDefaults = .standard) -> Bool {
        let now = current(defaults)
        return !now.cloud && !now.declined
    }

    public static func accept(learning: Bool, _ defaults: UserDefaults = .standard) {
        defaults.set(version, forKey: versionKey)
        defaults.set(learning, forKey: learningKey)
        defaults.removeObject(forKey: declinedKey)
    }

    public static func decline(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: versionKey)
        defaults.set(false, forKey: learningKey)
        defaults.set(true, forKey: declinedKey)
    }

    /// 동의를 거둔다(설정에서). 다음에 다시 묻는다.
    public static func reset(_ defaults: UserDefaults = .standard) {
        [versionKey, learningKey, declinedKey].forEach(defaults.removeObject(forKey:))
    }
}

// MARK: 오프라인 복귀 배치

/// 연결이 없을 때 미니 채팅에 한 말을 기기에 잠시 모아 두었다가, 연결되면 1단(기기 안 규칙)부터 처리한다(AIG1122A01 Step 4, 설계서 3절).
/// 1단에서 끝나는 것(「메모: …」)은 서버를 부르지 않고 쿼터도 쓰지 않는다. 남은 것만 차례로 서버에 보낸다.
/// 기기 안에만 두고(UserDefaults), 3일이 지나면 버린다. 요청 ID는 넣을 때 정해 두어 다시 보내도 서버가 한 번만 처리한다.
public struct AssistantCommandOfflineQueue {
    public struct Item: Codable, Equatable, Sendable {
        public var reqID: String
        public var text: String
        public var createdAt: Date
        public init(reqID: String, text: String, createdAt: Date) {
            self.reqID = reqID
            self.text = text
            self.createdAt = createdAt
        }
    }

    /// 1단에서 처리할 것과 서버로 넘길 것.
    public enum Tier: Equatable, Sendable {
        case onDeviceMemo(String)
        case server
    }

    public static let key = "aiCommandOfflineQueue"
    public static let limit = 20
    public static let keep: TimeInterval = 3 * 86_400

    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func items(now: Date = .now) -> [Item] {
        guard let data = defaults.data(forKey: Self.key), let list = try? JSONDecoder().decode([Item].self, from: data) else { return [] }
        return list.filter { now.timeIntervalSince($0.createdAt) < Self.keep }
    }

    public func add(_ text: String, reqID: String = AssistantCommandGateway.newRequestID(), now: Date = .now) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = items(now: now).filter { $0.text != trimmed }
        list.append(Item(reqID: reqID, text: String(trimmed.prefix(AssistantCommandGateway.maxText)), createdAt: now))
        save(Array(list.suffix(Self.limit)))
    }

    public func remove(_ reqID: String) { save(items().filter { $0.reqID != reqID }) }
    public func remove(text: String) { save(items().filter { $0.text != text.trimmingCharacters(in: .whitespacesAndNewlines) }) }

    private func save(_ list: [Item]) {
        if list.isEmpty { defaults.removeObject(forKey: Self.key) } else { defaults.set(try? JSONEncoder().encode(list), forKey: Self.key) }
    }

    /// 1단 우선: 모델 없이 끝나는 말은 기기에서.
    public static func tier(_ text: String) -> Tier {
        if case .quickMemo(let body) = AssistantConverseRouter.intent(text, isFirstTurn: true) { return .onDeviceMemo(body) }
        return .server
    }
}
