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
