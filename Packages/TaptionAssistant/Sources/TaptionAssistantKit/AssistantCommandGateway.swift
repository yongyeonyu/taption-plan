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

    /// 앱이 이미 가진 날씨 요약(좌표 없음). 기온은 섭씨, 강수확률은 0~1.
    public struct Weather: Equatable, Sendable {
        public struct Hour: Equatable, Sendable {
            public var time: String
            public var tempC: Double?
            public var condition: String?
            public var precipChance: Double?
            public init(time: String, tempC: Double? = nil, condition: String? = nil, precipChance: Double? = nil) {
                self.time = time
                self.tempC = tempC
                self.condition = condition
                self.precipChance = precipChance
            }
        }
        public var tempC: Double?
        public var feelsLikeC: Double?
        public var condition: String?
        public var minC: Double?
        public var maxC: Double?
        public var precipChance: Double?
        public var observedAt: String?
        public var hourlySummary: [Hour]
        public init(tempC: Double? = nil, feelsLikeC: Double? = nil, condition: String? = nil, minC: Double? = nil, maxC: Double? = nil,
                    precipChance: Double? = nil, observedAt: String? = nil, hourlySummary: [Hour] = []) {
            self.tempC = tempC
            self.feelsLikeC = feelsLikeC
            self.condition = condition
            self.minC = minC
            self.maxC = maxC
            self.precipChance = precipChance
            self.observedAt = observedAt
            self.hourlySummary = hourlySummary
        }
    }

    /// 서버가 준 검색(`search`). records는 앱이 기기 안에서 찾고, places·trip_pack은 서버가 찾은 장소를 싣는다.
    public struct Search: Equatable, Sendable {
        public enum Scope: String, Equatable, Sendable { case records, places, tripPack = "trip_pack" }
        public struct Place: Equatable, Sendable, Identifiable {
            public var id: String { "\(name)|\(address ?? "")" }
            public var name: String
            public var address: String?
            public var category: String?
            public var latitude: Double?
            public var longitude: Double?
            public init(name: String, address: String? = nil, category: String? = nil, latitude: Double? = nil, longitude: Double? = nil) {
                self.name = name
                self.address = address
                self.category = category
                self.latitude = latitude
                self.longitude = longitude
            }
        }
        public var scope: Scope
        public var query: String
        public var city: String?
        public var category: String?
        public var results: [Place]
        /// 예: `algolia_not_configured`(서버에 도시 팩 검색 키가 없음).
        public var notice: String?
        /// records일 때 AI가 만든 조건(RQY1123A01). 없으면 `query` 낱말로만 찾는다.
        public var record: AssistantRecordQuery?
        public init(scope: Scope, query: String, city: String? = nil, category: String? = nil, results: [Place] = [], notice: String? = nil,
                    record: AssistantRecordQuery? = nil) {
            self.record = record
            self.scope = scope
            self.query = query
            self.city = city
            self.category = category
            self.results = results
            self.notice = notice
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
        public var weather: Weather?
        /// 오늘·어제 요약(숫자·대분류 이름만).
        public var todaySummary: AssistantDaySummary?
        public var yesterdaySummary: AssistantDaySummary?
        /// 기기에서 찾은 기록(2차 왕복). 있으면 AI는 이 값만 근거로 답한다.
        public var recordResult: AssistantRecordResult?
        public init(base: AssistantConverse.Context, tz: String, placeName: String? = nil, recent: [Recent] = [], schedule: [Plan] = [], memos: [Memo] = [],
                    learningConsent: Bool = false, weather: Weather? = nil) {
            self.learningConsent = learningConsent
            self.weather = weather
            self.base = base
            self.tz = tz
            self.placeName = placeName
            self.recent = recent
            self.schedule = schedule
            self.memos = memos
        }
    }

    public enum Execution: String, Equatable, Sendable { case auto, confirm, none }

    /// 서버 AI 한도(QTA1124A01 8절). 옛 서버 응답(remaining·resetAt·plan만)도 그대로 읽힌다.
    public struct Quota: Equatable, Sendable, Codable {
        public var remaining: Int?
        public var resetAt: String?
        public var plan: String
        /// 주 한도. 옛 응답에는 없다.
        public var limit: Int?
        public var used: Int?
        /// "week" | "lifetime"
        public var scope: String?
        public var lifetimeUsed: Int?
        public var lifetimeLimit: Int?
        public var trialEndsAt: String?
        public var trialDaysLeft: Int?
        /// 베타 기기(4-4). 앱은 이 값으로 갈리지 않고 `plan`만 따른다(표시 참고용).
        public var beta: Bool
        /// 새 규격(주 창 + 평생/체험 묶음)으로 온 응답인지. 옛 서버 응답이면 거짓이다.
        public var isWeekly: Bool
        /// 서버 AI가 닫힌 사유(`trial_expired`). 열려 있으면 nil.
        public var reason: String?

        public init(remaining: Int?, resetAt: String?, plan: String, limit: Int? = nil, used: Int? = nil, scope: String? = nil,
                    lifetimeUsed: Int? = nil, lifetimeLimit: Int? = nil, trialEndsAt: String? = nil, trialDaysLeft: Int? = nil,
                    beta: Bool = false, isWeekly: Bool = false, reason: String? = nil) {
            self.remaining = remaining
            self.resetAt = resetAt
            self.plan = plan
            self.limit = limit
            self.used = used
            self.scope = scope
            self.lifetimeUsed = lifetimeUsed
            self.lifetimeLimit = lifetimeLimit
            self.trialEndsAt = trialEndsAt
            self.trialDaysLeft = trialDaysLeft
            self.beta = beta
            self.isWeekly = isWeekly
            self.reason = reason
        }

        /// 외부 캘린더·서버 검색을 열어도 되는지. 서버가 베타 기기에도 `plan: "pro"`를 내려 준다(4-4).
        public var hasProAccess: Bool { plan == "pro" }
    }

    /// 서버 세션 실행층(AGT1208A01)이 돌려준 세션 상태. `travel`·`freeform` 요청만 세션을 열어 돌려준다.
    public struct Session: Equatable, Sendable, Codable {
        public var id: String
        public var turns: Int
        public var resumed: Bool
        public var saved: Bool
        public var expiresInSeconds: Int?
        public var error: String?

        public init(id: String, turns: Int = 0, resumed: Bool = false, saved: Bool = true, expiresInSeconds: Int? = nil, error: String? = nil) {
            self.id = id
            self.turns = turns
            self.resumed = resumed
            self.saved = saved
            self.expiresInSeconds = expiresInSeconds
            self.error = error
        }
    }

    /// 대화 동안 서버가 준 `session.id`를 기억해 다음 `/ai/command`에 `sessionId`로 이어 보낸다(AGT1208A01).
    /// 마지막 응답 뒤 만료 시각(기본 30분)이 지나거나 대화를 지우면 비워 새 세션으로 시작한다.
    public struct SessionTracker: Sendable {
        public static let defaultsKey = "assistant.commandSession.v1"
        public static let defaultIdleSeconds: TimeInterval = 30 * 60

        private struct Stored: Codable {
            var id: String
            var expiresAt: Date
        }

        private let suiteName: String?
        public init(suiteName: String? = nil) { self.suiteName = suiteName }
        private var defaults: UserDefaults { suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

        public func activeSessionID(now: Date = .now) -> String? {
            Self.activeSessionID(in: defaults, now: now)
        }

        public func accept(_ session: Session?, now: Date = .now) {
            Self.accept(session, in: defaults, now: now)
        }

        public func clear() {
            Self.clear(in: defaults)
        }

        public static func activeSessionID(in defaults: UserDefaults = .standard, now: Date = .now) -> String? {
            guard let data = defaults.data(forKey: defaultsKey),
                  let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
            guard stored.expiresAt > now, AssistantCommandGateway.isSessionID(stored.id) else {
                defaults.removeObject(forKey: defaultsKey)
                return nil
            }
            return stored.id
        }

        public static func accept(_ session: Session?, in defaults: UserDefaults = .standard, now: Date = .now) {
            // 정형 요청 등 서버가 세션을 쓰지 않은 응답(nil)은 기존 활성 세션을 그대로 둔다.
            guard let session else { return }
            guard AssistantCommandGateway.isSessionID(session.id), session.error != "session_unreadable" else {
                defaults.removeObject(forKey: defaultsKey)
                return
            }
            // 동시 요청 충돌(saved == false, error == "conflict")이어도 세션 자체는 살아 있으므로 만료 창만 연장해 유지한다.
            let ttl = TimeInterval(max(60, session.expiresInSeconds ?? Int(defaultIdleSeconds)))
            let stored = Stored(id: session.id, expiresAt: now.addingTimeInterval(ttl))
            if let data = try? JSONEncoder().encode(stored) {
                defaults.set(data, forKey: defaultsKey)
            }
        }

        public static func clear(in defaults: UserDefaults = .standard) {
            defaults.removeObject(forKey: defaultsKey)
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
        public var search: Search?
        public var session: Session?
        public init(reqID: String, reply: String, intent: String = "other", confidence: Double = 0, execution: Execution = .none, confirmText: String? = nil,
                    commandsJSON: Data = Data(#"{"commands":[]}"#.utf8), commandCount: Int = 0, draftTripJSON: String? = nil, quota: Quota? = nil,
                    search: Search? = nil, session: Session? = nil) {
            self.search = search
            self.session = session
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
        /// 구매에 붙은 평생 서버 AI 횟수를 다 썼다(리셋 날짜 없음, QTA1124A01 8절).
        case lifetimeExceeded
        /// 403 pro_required. 사유 `trial_expired`(무료 체험 끝) 또는 `pro_required`. 오류가 아니라 기기 AI로 내려가는 정상 길이다.
        case proRequired(reason: String?)
        /// 서버 월 예산 정지(503 budget_paused). 사용자에게 서버 사정을 설명하지 않고 조용히 기기로 내려간다.
        case budgetPaused
        /// 서버에 AI 키가 없거나 상류가 막혔다.
        case unavailable
        case limited(retryAfter: Double)
        case duplicate
        case rejected
        case network
        /// 연결은 됐지만 답이 제때 오지 않았다(앱 시간 초과·504). 오프라인 큐에 맡기지 않는다.
        case timeout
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

    /// 서버 `SESSION_ID`(`/^ses-[0-9a-f]{32}$/`)와 같은 검사(AGT1208A01).
    public static func isSessionID(_ value: String) -> Bool {
        guard value.hasPrefix("ses-"), value.utf8.count == 36 else { return false }
        return value.utf8.dropFirst(4).allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    // MARK: 본문

    /// 오늘 문맥에 싣는 주요 활동·이동 수(브리지 20261123-1805: 3시간·12건 → 오늘 하루·30건).
    public static let maxRecent = 30

    public static func body(reqID: String, text: String, turns: [Turn], context: Context, followUp: String? = nil, sessionID: String? = nil) -> Data? {
        let trimmed = AssistantConverse.scrubbed(String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxText)))
        guard isRequestID(reqID), !trimmed.isEmpty else { return nil }
        let lines: [[String: String]] = turns.suffix(maxTurns).compactMap { turn in
            let t = AssistantConverse.scrubbed(String(turn.text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTurnText)))
            return t.isEmpty ? nil : ["role": turn.role.rawValue, "text": t]
        }
        var ctx = contextObject(context.base)
        ctx["tz"] = context.tz
        if let place = clean(context.placeName, 60) { ctx["placeName"] = place }
        let recent: [[String: String]] = context.recent.suffix(maxRecent).compactMap { item in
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
        if let weather = context.weather.flatMap(weatherObject) { ctx["weather"] = weather }
        if let today = context.todaySummary.flatMap(summaryObject) { ctx["todaySummary"] = today }
        if let yesterday = context.yesterdaySummary.flatMap(summaryObject) { ctx["yesterdaySummary"] = yesterday }
        if let result = context.recordResult { ctx["recordResult"] = recordResultObject(result) }
        var body: [String: Any] = ["format": "bokki-ai-command", "version": 1, "reqId": reqID, "text": trimmed, "turns": lines, "context": ctx,
                                   "consent": ["learning": context.learningConsent],
                                   // QTA1124A01 5-3: 서버로 새는 요청을 사유별로 셀 수 있게 종류 코드만 싣는다(문장 없음).
                                   "route": AssistantRequestRoute.serverField(for: trimmed)]
        // 2차 왕복: 1차 요청 ID를 알리면 서버가 쿼터를 한 번 더 깎지 않는다.
        if let followUp, isRequestID(followUp), followUp != reqID {
            body["followUp"] = followUp
        } else if let sessionID, isSessionID(sessionID) {
            // AGT1208A01: 1차 요청에서만 활성 세션 ID를 이어 보낸다(2차 왕복은 세션 길 대상이 아님).
            body["sessionId"] = sessionID
        }
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    /// 날씨 → 본문 칸. 숫자는 소수 한 자리(강수확률은 두 자리), 시간별은 6칸까지, 빈 값은 뺀다.
    static func weatherObject(_ weather: Weather) -> [String: Any]? {
        func temp(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && (-80...70).contains($0) ? ($0 * 10).rounded() / 10 : nil } }
        func chance(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && (0...1).contains($0) ? ($0 * 100).rounded() / 100 : nil } }
        var out: [String: Any] = [:]
        out["tempC"] = temp(weather.tempC)
        out["feelsLikeC"] = temp(weather.feelsLikeC)
        out["condition"] = clean(weather.condition, 30)
        out["minC"] = temp(weather.minC)
        out["maxC"] = temp(weather.maxC)
        out["precipChance"] = chance(weather.precipChance)
        if let observed = weather.observedAt, isTime(observed) { out["observedAt"] = observed }
        let hours: [[String: Any]] = weather.hourlySummary.prefix(6).compactMap { hour in
            guard isTime(hour.time) else { return nil }
            var row: [String: Any] = ["time": hour.time]
            row["tempC"] = temp(hour.tempC)
            row["condition"] = clean(hour.condition, 30)
            row["precipChance"] = chance(hour.precipChance)
            return row.count > 1 ? row : nil
        }
        if !hours.isEmpty { out["hourlySummary"] = hours }
        return out.isEmpty ? nil : out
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

    static func clean(_ value: String?, _ max: Int) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        let out = AssistantConverse.scrubbed(String(value.prefix(max)))
        return out.isEmpty ? nil : out
    }

    static func isTime(_ value: String) -> Bool {
        value.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }

    // MARK: 답 읽기

    static func search(_ object: [String: Any]?) -> Search? {
        guard let object, let scope = (object["scope"] as? String).flatMap(Search.Scope.init(rawValue:)),
              let query = (object["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else { return nil }
        let results: [Search.Place] = (object["results"] as? [[String: Any]] ?? []).prefix(10).compactMap { row in
            guard let name = (row["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
            let lat = (row["lat"] as? NSNumber)?.doubleValue, lng = (row["lng"] as? NSNumber)?.doubleValue
            let valid = lat.map { abs($0) <= 90 } == true && lng.map { abs($0) <= 180 } == true
            return Search.Place(name: String(name.prefix(80)), address: row["address"] as? String, category: row["category"] as? String,
                                latitude: valid ? lat : nil, longitude: valid ? lng : nil)
        }
        let record = scope == .records ? AssistantRecordQuery.parse(object["record"] as? [String: Any], query: query) : nil
        return Search(scope: scope, query: String(query.prefix(60)), city: object["city"] as? String, category: object["category"] as? String,
                      results: results, notice: object["notice"] as? String, record: record)
    }

    static func session(_ object: [String: Any]?) -> Session? {
        guard let object, let id = object["id"] as? String, isSessionID(id) else { return nil }
        return Session(
            id: id,
            turns: (object["turns"] as? NSNumber)?.intValue ?? 0,
            resumed: object["resumed"] as? Bool ?? false,
            saved: object["saved"] as? Bool ?? true,
            expiresInSeconds: (object["expiresInSeconds"] as? NSNumber)?.intValue,
            error: object["error"] as? String
        )
    }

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
                draftTripJSON: draft, quota: quota(object["quota"] as? [String: Any]), search: search(object["search"] as? [String: Any]),
                session: session(object["session"] as? [String: Any])
            ))
        case 429:
            if object?["error"] as? String == "quota_exceeded" {
                if object?["scope"] as? String == "lifetime" { return .failure(.lifetimeExceeded) }
                return .failure(.quotaExceeded(resetAt: object?["resetAt"] as? String))
            }
            return .failure(.limited(retryAfter: (object?["retryAfter"] as? NSNumber)?.doubleValue ?? 60))
        case 409:
            // 이미 끝난 요청만 중복이다. 아직 처리 중이면(선점 만료 전) 잠시 뒤 같은 reqId로 다시 보낼 수 있게 한도로 돌려준다.
            if object?["status"] as? String == "in_progress" { return .failure(.limited(retryAfter: 60)) }
            return .failure(.duplicate)
        case 503: return .failure(object?["error"] as? String == "budget_paused" ? .budgetPaused : .unavailable)
        case 400, 413: return .failure(.rejected)
        case 403 where object?["error"] as? String == "pro_required":
            return .failure(.proRequired(reason: object?["code"] as? String))
        case 401, 403: return .failure(.notConnected)
        case 504: return .failure(.timeout)
        default: return .failure(.server)
        }
    }

    /// 응답의 `quota` 묶음(또는 `GET /ai/quota`처럼 묶음 자체). 없는 필드는 nil(옛 서버·옛 캐시).
    static func quota(_ object: [String: Any]?) -> Quota? {
        guard let object else { return nil }
        func int(_ value: Any?) -> Int? { (value as? NSNumber)?.intValue }
        let lifetime = object["lifetime"] as? [String: Any]
        let trial = object["trial"] as? [String: Any]
        let scope = object["scope"] as? String
        return Quota(remaining: int(object["remaining"]), resetAt: object["resetAt"] as? String, plan: object["plan"] as? String ?? "free",
                     limit: int(object["limit"]), used: int(object["used"]), scope: scope,
                     lifetimeUsed: int(lifetime?["used"]), lifetimeLimit: int(lifetime?["limit"]),
                     trialEndsAt: trial?["endsAt"] as? String, trialDaysLeft: int(trial?["daysLeft"]),
                     beta: object["beta"] as? Bool ?? false,
                     isWeekly: int(object["limit"]) != nil && object.keys.contains("lifetime"),
                     reason: object["reason"] as? String)
    }

    /// 성공·한도 초과 응답 어디에 실려 오든 `quota`를 꺼낸다(위젯 갱신용, 앱이 스스로 세지 않는다).
    public static func quota(in data: Data) -> Quota? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let inner = object["quota"] as? [String: Any] { return quota(inner) }
        return object["plan"] != nil && object["remaining"] != nil ? quota(object) : nil
    }

    public static let quotaPath = "/ai/quota"

    /// `GET /ai/quota`(읽기 전용, 카운터를 올리지 않는다). 받은 값은 `AssistantQuotaStore`에 남긴다.
    @MainActor
    public static func fetchQuota(env: AssistantRegistration.Environment, timeZone: TimeZone = .current,
                                  store: AssistantQuotaStore = .shared) async -> Quota? {
        guard env.host != nil, AssistantRegistration.isReady(env) else { return nil }
        guard let request = TripRelay.commandRequest(quotaPath, method: "GET", query: [URLQueryItem(name: "tz", value: timeZone.identifier)],
                                                     env: env, timeout: 15),
              let reply = await TripRelay.send(request, session: env.session), reply.status == 200,
              let value = quota(in: reply.data) else { return nil }
        store.save(value)
        return value
    }

    /// 서버로 보낸다. 주인 키가 없으면 `.notConnected`.
    @MainActor
    public static func send(
        reqID: String = newRequestID(), text: String, turns: [Turn], context: Context, followUp: String? = nil,
        sessionID: String? = nil, env: AssistantRegistration.Environment
    ) async -> Swift.Result<Result, Failure> {
        guard env.host != nil, AssistantRegistration.isReady(env) else { return .failure(.notConnected) }
        guard let body = body(reqID: reqID, text: text, turns: turns, context: context, followUp: followUp, sessionID: sessionID),
              let request = TripRelay.commandRequest(path, method: "POST", body: body, env: env, timeout: 35) else { return .failure(.rejected) }
        do {
            let reply = try await TripRelay.sendThrowing(request, session: env.session)
            if let value = quota(in: reply.data) { AssistantQuotaStore.shared.save(value) }
            return decode(status: reply.response.statusCode, data: reply.data)
        } catch {
            return .failure(failure(sending: error))
        }
    }

    /// 보내기에서 난 오류 → 실패 종류. 시간 초과만 「늦음」이고 나머지는 연결 문제로 본다.
    static func failure(sending error: any Error) -> Failure {
        (error as? URLError)?.code == .timedOut ? .timeout : .network
    }
}

// MARK: 마지막 한도 값

/// 서버가 마지막으로 알려 준 한도와 그 시각(QTA1124A01 9-2). 앱은 숫자를 스스로 세지 않고 이 값만 보여 준다.
/// 오프라인이면 마지막 값 + 「마지막 확인」 시각만 쓴다.
public final class AssistantQuotaStore: Sendable {
    public struct Snapshot: Equatable, Sendable, Codable {
        public var quota: AssistantCommandGateway.Quota
        public var checkedAt: Date
        public init(quota: AssistantCommandGateway.Quota, checkedAt: Date) {
            self.quota = quota
            self.checkedAt = checkedAt
        }
    }

    public static let shared = AssistantQuotaStore()
    public static let changed = Notification.Name("AssistantQuotaStore.changed")
    static let key = "assistant.serverQuota.v2"

    private let suite: String?
    public init(suiteName: String? = nil) { suite = suiteName }
    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public func load() -> Snapshot? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    }

    public func save(_ quota: AssistantCommandGateway.Quota, at date: Date = .now) {
        guard let data = try? JSONEncoder().encode(Snapshot(quota: quota, checkedAt: date)) else { return }
        defaults.set(data, forKey: Self.key)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    public func clear() { defaults.removeObject(forKey: Self.key) }
}

// MARK: 첫 사용 동의

/// 서버 AI를 처음 쓰기 전에 받는 동의(AIG1122A01 Step 4, 설계서 3절 「심사 가드」).
/// ① 제3자 AI 전송(필수: 없으면 서버 AI를 쓰지 않고 기기 안에서만 처리) ② 비식별 패턴 학습(선택, 기본 꺼짐).
/// 문구가 바뀌면 `version`을 올려 다시 묻는다.
public struct AssistantAIConsent: Equatable, Sendable {
    /// 2(AIG1126A01): 보내는 문맥을 실제에 맞추고(오늘 0시부터·오늘/어제 요약·날씨), Pro의 맡긴 일 폴백과 학습 범위를 더했다.
    public static let version = 2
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

    /// 켜 두었던 학습이 꺼지면 서버에 알릴 표시를 남긴다(`AITaskQueue.withdrawLearning`).
    private static func noteWithdrawal(_ defaults: UserDefaults) {
        if defaults.bool(forKey: learningKey) { defaults.set(true, forKey: AITaskQueue.learningWithdrawnKey) }
    }

    public static func accept(learning: Bool, _ defaults: UserDefaults = .standard) {
        if !learning { noteWithdrawal(defaults) }
        defaults.set(version, forKey: versionKey)
        defaults.set(learning, forKey: learningKey)
        defaults.removeObject(forKey: declinedKey)
    }

    public static func decline(_ defaults: UserDefaults = .standard) {
        noteWithdrawal(defaults)
        defaults.removeObject(forKey: versionKey)
        defaults.set(false, forKey: learningKey)
        defaults.set(true, forKey: declinedKey)
    }

    /// 동의를 거둔다(설정에서). 다음에 다시 묻는다.
    public static func reset(_ defaults: UserDefaults = .standard) {
        noteWithdrawal(defaults)
        [versionKey, learningKey, declinedKey].forEach(defaults.removeObject(forKey:))
    }

    /// 서버 AI 동의는 둔 채 학습만 켜고 끈다(설정에서). 서버 AI에 동의하지 않았으면 켜지 않는다.
    public static func setLearning(_ on: Bool, _ defaults: UserDefaults = .standard) {
        if !on { noteWithdrawal(defaults) }
        defaults.set(on && current(defaults).cloud, forKey: learningKey)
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
