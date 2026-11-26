import Foundation
import TaptionAssistantProtocol
import TaptionLedgerCore
import TaptionRules

/// 복희 AI 학습 루프의 앱 쪽(AIG1122A01 Step 5).
/// - 오답 노트: 미니 채팅에서 [수정]으로 고쳐 다시 보낸 지출의 분류가 처음 답과 다르면 `POST /ai/feedback`으로 알린다.
///   학습에 동의한 사람만 보내고, 가게 이름과 분류 둘만 싣는다(금액·메모·날짜 없음). 서버도 동의가 없으면 403으로 거절한다.
/// - 가맹점 규칙: 운영자가 승인한 규칙만 `GET /ai/rules`로 받아 1단(서버 AI 없이 바로 분류)에 쓴다. 기기 정보는 보내지 않는다.
public enum AssistantLearningFeed {
    public static let feedbackPath = "/ai/feedback"
    public static let rulesPath = "/ai/rules"
    public static let maxTitle = 60
    public static let maxRules = 500

    /// 지출 하나의 가게 이름·분류.
    public struct Expense: Equatable, Sendable {
        public var title: String
        public var category: String
        public init(title: String, category: String) {
            self.title = title
            self.category = category
        }
    }

    /// 명령 묶음 속 지출들.
    public static func expenses(_ batch: AssistantCommandBatch) -> [Expense] {
        batch.commands.compactMap { command in
            guard case let .addExpense(entry) = command.action else { return nil }
            let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : Expense(title: title, category: entry.category.rawValue)
        }
    }

    /// 처음 답과 고친 답에서 분류가 바뀐 지출 한 쌍. 같은 가게일 때만 짝짓는다:
    /// 지출이 하나씩뿐이면 이름이 같거나 한쪽이 다른 쪽을 품을 때(「스벅」→「스벅 강남점」), 여럿이면 이름이 같을 때.
    /// 가게를 아예 바꾼 수정(「스타벅스」→「편의점」)은 분류 오답이 아니라 다른 지출이라 보내지 않는다.
    public static func correction(from before: [Expense], to after: [Expense]) -> (ai: Expense, corrected: Expense)? {
        let pairs: [(Expense, Expense)]
        if before.count == 1, after.count == 1 {
            pairs = sameShop(before[0].title, after[0].title) ? [(before[0], after[0])] : []
        } else {
            pairs = after.compactMap { fixed in before.first { key($0.title) == key(fixed.title) }.map { ($0, fixed) } }
        }
        return pairs.first { $0.0.category != $0.1.category }
    }

    private static func key(_ title: String) -> String {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { !$0.isWhitespace }
    }

    private static func sameShop(_ a: String, _ b: String) -> Bool {
        let x = key(a), y = key(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || (min(x.count, y.count) >= 2 && (x.contains(y) || y.contains(x)))
    }

    /// 오답 노트 본문. 학습 동의가 없으면 만들지 않는다.
    public static func feedbackBody(ai: Expense, corrected: Expense, learning: Bool) -> Data? {
        guard learning else { return nil }
        func item(_ value: Expense) -> [String: String] { ["title": String(value.title.prefix(maxTitle)), "category": value.category] }
        var aiOutput = item(ai)
        aiOutput["action"] = "addExpense"
        let body: [String: Any] = [
            "format": "bokki-ai-feedback", "version": 1, "taskType": "ledger_category", "consent": ["learning": true],
            "aiOutput": aiOutput, "corrected": item(corrected),
        ]
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    /// 오답 노트 보내기. 실패해도 사용자 흐름은 막지 않는다(보냈으면 true).
    @MainActor @discardableResult
    public static func sendFeedback(ai: Expense, corrected: Expense, learning: Bool, env: AssistantRegistration.Environment) async -> Bool {
        guard env.host != nil, AssistantRegistration.isReady(env), let body = feedbackBody(ai: ai, corrected: corrected, learning: learning),
              let request = TripRelay.commandRequest(feedbackPath, method: "POST", body: body, env: env) else { return false }
        guard let reply = await TripRelay.send(request, session: env.session) else { return false }
        return (200..<300).contains(reply.status)
    }

    // MARK: 이동 수단 교정·음성 다시 말하기 (AIG1126A01 [28])

    /// 서버 `/ai/feedback` 칸 이름 규칙(영문 소문자·밑줄 24자)에 맞는지.
    static func isToken(_ value: String) -> Bool { value.range(of: #"^[a-z_]{1,24}$"#, options: .regularExpression) != nil }
    public static let maxVoiceText = 80

    /// 사용자가 지도·타임라인에서 이동 수단을 고쳤을 때: 앱이 추정한 수단 → 고친 수단(노선을 고르면 노선). 시각·장소·거리는 싣지 않는다.
    public static func travelModeBody(inferred: String, corrected: String, line: String? = nil, learning: Bool) -> Data? {
        guard learning, inferred != corrected || line != nil, isToken(inferred), isToken(corrected) else { return nil }
        var fixed: [String: String] = ["mode": corrected]
        if let line = line?.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty, line.count <= 20 { fixed["line"] = line }
        let body: [String: Any] = [
            "format": "bokki-ai-feedback", "version": 1, "taskType": "travel_mode", "consent": ["learning": true],
            "aiOutput": ["mode": inferred], "corrected": fixed,
        ]
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    /// 미니 채팅에서 말로 한 것을 앱·서버가 처리하지 못해 곧바로 다시 말했을 때: 들은 말 → 다시 한 말(숫자는 서버가 가린다, 80자).
    /// `action`은 다시 한 말이 결국 된 동작(예: addExpense). 개인 정보 가림(`AssistantRedaction`)을 먼저 거친다.
    public static func voiceRetryBody(heard: String, retried: String, action: String?, learning: Bool) -> Data? {
        let first = AssistantRedaction.mask(heard).trimmingCharacters(in: .whitespacesAndNewlines)
        let second = AssistantRedaction.mask(retried).trimmingCharacters(in: .whitespacesAndNewlines)
        guard learning, !first.isEmpty, !second.isEmpty, first != second else { return nil }
        var fixed: [String: String] = ["text": String(second.prefix(maxVoiceText))]
        if let action, action.range(of: #"^[a-zA-Z]{1,32}$"#, options: .regularExpression) != nil { fixed["action"] = action }
        let body: [String: Any] = [
            "format": "bokki-ai-feedback", "version": 1, "taskType": "voice_retry", "consent": ["learning": true],
            "aiOutput": ["action": "unknown", "text": String(first.prefix(maxVoiceText))], "corrected": fixed,
        ]
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    /// 말로 한 것이 처리되지 않은(바꿀 것 없음) 직후 다시 말해 처리된 짝을 찾는다. 기기에만 잠시 두고, `window` 안의 다음 말 하나만 본다.
    public struct VoiceRetry: Equatable, Sendable {
        public static let window: TimeInterval = 90
        private var missed: (text: String, at: Date)?

        public init() {}

        /// 다시 한 말이 앞의 말을 고쳐 말한 것처럼 보이는지: 띄어쓰기를 뺀 두 글자 묶음이 짧은 쪽의 3할 넘게 겹친다.
        public static func resembles(_ a: String, _ b: String) -> Bool {
            func pairs(_ text: String) -> Set<String> {
                let letters = Array(text.lowercased().filter { !$0.isWhitespace })
                guard letters.count > 1 else { return [] }
                return Set((1..<letters.count).map { String(letters[($0 - 1)...$0]) })
            }
            let left = pairs(a), right = pairs(b)
            let smaller = min(left.count, right.count)
            return smaller > 0 && left.intersection(right).count * 10 >= smaller * 3
        }

        public static func == (lhs: Self, rhs: Self) -> Bool { lhs.missed?.text == rhs.missed?.text && lhs.missed?.at == rhs.missed?.at }

        /// 말로 한 것이 아무것도 바꾸지 못했다.
        public mutating func noteMiss(_ text: String, at date: Date = .now) { missed = (text, date) }

        /// 다음 말이 끝났다. 앞의 말이 놓친 것이었고 이번 말이 말로 와서 무언가를 바꿨으면 그 앞의 말을 돌려준다. 어떤 경우든 한 번 보고 잊는다.
        public mutating func resolve(fromVoice: Bool, changed: Bool, at date: Date = .now) -> String? {
            defer { missed = nil }
            guard fromVoice, changed, let missed, date.timeIntervalSince(missed.at) <= Self.window, date >= missed.at else { return nil }
            return missed.text
        }
    }

    /// 만든 본문을 보낸다. 실패해도 사용자 흐름은 막지 않는다.
    @MainActor @discardableResult
    public static func send(_ body: Data?, env: AssistantRegistration.Environment) async -> Bool {
        guard let body, env.host != nil, AssistantRegistration.isReady(env),
              let request = TripRelay.commandRequest(feedbackPath, method: "POST", body: body, env: env),
              let reply = await TripRelay.send(request, session: env.session) else { return false }
        return (200..<300).contains(reply.status)
    }

    // MARK: 승인된 가맹점 규칙

    private struct Reply: Decodable {
        struct Item: Decodable { let pattern: String; let title: String?; let category: String; let confidence: Double? }
        let rules: [Item]
    }

    /// 서버 답을 앱 규칙(`merchant_category`, 이름에 들어 있으면)으로 바꾼다. 모르는 분류·이상한 패턴은 버린다.
    public static func decodeRules(_ data: Data) -> [Rule]? {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        var seen = Set<String>()
        return reply.rules.prefix(maxRules).compactMap { item in
            let pattern = item.pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard (2...40).contains(pattern.count), LedgerCategory(rawValue: item.category) != nil, seen.insert(pattern).inserted else { return nil }
            var result: [String: RuleValue] = ["category": .text(item.category)]
            if let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { result["title"] = .text(String(title.prefix(40))) }
            return Rule(id: "ai-merchant:\(pattern)", type: RuleType.merchantCategory.rawValue, match: ["contains": .list([pattern])], result: result,
                        source: .init(by: "ai_shared"))
        }
    }

    /// 승인된 규칙을 받는다. 연결이 없거나 서버가 아직 모르면 nil(지난번 것을 그대로 쓴다).
    @MainActor
    public static func fetchRules(env: AssistantRegistration.Environment) async -> [Rule]? {
        guard env.host != nil, AssistantRegistration.isReady(env),
              let request = TripRelay.commandRequest(rulesPath, method: "GET", env: env) else { return nil }
        guard let reply = await TripRelay.send(request, session: env.session), reply.status == 200 else { return nil }
        return decodeRules(reply.data)
    }
}
