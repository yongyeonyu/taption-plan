import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
import TaptionDayEngine
import TaptionRules
import TaptionAssistantProtocol
import TaptionWatchSync

/// AI가 보태는 결제 문자 읽기 규칙(PRL1112A01). 앱이 못 읽는 형식을 AI가 정규식으로 알려 주면 저장해 두고,
/// 그 뒤 같은 형식의 문자는 앱이 스스로 읽는다. 규칙은 기기에만 있고, 견본 문자와 맞아야 저장한다.
public enum LedgerMessageRules: Sendable {
    /// 값과 저장 꼴은 `TaptionRules`에 있다(RMN1114A25).
    public typealias Kind = LedgerMessageRule.Kind
    public typealias Rule = LedgerMessageRule

    public enum Failure: Error, Equatable, Sendable { case badPattern, noMatch, noAmount, tooLong }

    public static let key = "ledgerMessageRules"
    public static let limit = 20
    public static let groups = ["amount", "merchant", "month", "day", "hour", "minute", "currency"]

    public static func rules(_ defaults: UserDefaults = .standard) -> [Rule] {
        defaults.data(forKey: key).map { LedgerLossyList<Rule>.decode($0) } ?? []
    }

    /// 견본과 맞고 금액을 읽어 내는 규칙만 받는다. 무시 규칙은 빈 글과 일치하면 다른 결제도 가리므로 거부한다.
    public static func validated(name: String, pattern: String, sample: String, kind: Kind) -> Result<Rule, Failure> {
        guard (1...300).contains(pattern.count), (1...1_000).contains(sample.count), name.count <= 40 else { return .failure(.tooLong) }
        // 지수·다항 시간 정규식은 명령·규칙 동기화·공통 규칙 어느 길로 와도 받지 않는다(S4).
        guard LedgerRegexGuard.isSafe(pattern),
              let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return .failure(.badPattern) }
        guard kind != .ignore || LedgerRegexGuard.firstMatch(regex, in: "") == nil else { return .failure(.badPattern) }
        guard let found = fields(regex, in: sample) else { return .failure(.noMatch) }
        if kind != .ignore, found["amount"].flatMap(amount) == nil { return .failure(.noAmount) }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(Rule(name: title.isEmpty ? "AI" : title, pattern: pattern, sample: sample, kind: kind))
    }

    /// 이 기기에서 직접 분류한 알림을 새 규칙이 다른 종류로 바꾸는지 확인한다.
    @concurrent public static func conflicts(_ rule: Rule, with items: [PaymentInbox.Item]) async -> Bool {
        guard LedgerRegexGuard.isSafe(rule.pattern),
              let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.dotMatchesLineSeparators])
        else { return true }
        for item in items {
            if Task.isCancelled { return true }
            guard let choice = item.choice, choice != rule.kind, item.text.count <= 1_000,
                  let values = fields(regex, in: item.text) else { continue }
            if rule.kind == .ignore || values["amount"].flatMap(amount) != nil { return true }
        }
        return false
    }

    /// 같은 정규식이 있으면 바꾸고, 넘치면 오래된 것부터 버린다.
    public static func add(_ rule: Rule, defaults: UserDefaults = .standard) {
        var list = rules(defaults).filter { $0.pattern != rule.pattern && $0.id != rule.id }
        list.append(rule)
        if list.count > limit { list.removeFirst(list.count - limit) }
        save(list, defaults)
    }

    public static func remove(_ id: UUID, defaults: UserDefaults = .standard) {
        save(rules(defaults).filter { $0.id != id }, defaults)
    }

    public enum Match: Equatable, Sendable { case draft(LedgerMessageParser.Draft, income: Bool), ignore }

    /// 새 규칙이 먼저다(나중에 넣은 것이 앞선 실수를 고친다).
    public static func match(_ text: String, now: Date = .now, calendar: Calendar = .autoupdatingCurrent,
                      defaults: UserDefaults = .standard, shared: [Rule] = []) -> Match? {
        guard text.count <= 1_000 else { return nil }
        // 내 AI 규칙(새것부터) 다음에 공통 규칙(SRL1116A01).
        for rule in rules(defaults).reversed() + shared {
            // 검사 전 빌드에서 저장됐거나 백업으로 돌아온 규칙도 여기서 다시 본다(S4).
            guard LedgerRegexGuard.isSafe(rule.pattern),
                  let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.dotMatchesLineSeparators]),
                  rule.kind != .ignore || LedgerRegexGuard.firstMatch(regex, in: "") == nil,
                  let found = fields(regex, in: text) else { continue }
            if rule.kind == .ignore { return .ignore }
            guard let value = found["amount"].flatMap(amount) else { continue }
            let merchant = found["merchant"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let draft = LedgerMessageParser.Draft(
                amount: value, currency: found["currency"].map { $0.uppercased() }.flatMap { $0.count == 3 ? $0 : nil } ?? "KRW",
                merchant: merchant.flatMap { $0.isEmpty ? nil : String($0.prefix(40)) }, card: rule.name,
                // 지출 규칙이 「승인취소」 문자에 맞으면 취소로 읽는다. 지출로 한 건 더 들어가지 않게(RVW1124A02).
                occurredAt: date(found, now: now, calendar: calendar), isCancel: rule.kind == .expense && text.contains("취소")
            )
            return .draft(draft, income: rule.kind == .income)
        }
        return nil
    }

    private static func fields(_ regex: NSRegularExpression, in text: String) -> [String: String]? {
        // 시간 상한(0.1초)을 넘기면 맞지 않은 것으로 본다. 결제 문자는 1,000자까지라 정상 규칙은 한참 못 미친다.
        guard let match = LedgerRegexGuard.firstMatch(regex, in: text), match.range.length > 0 else { return nil }
        var result: [String: String] = [:]
        for name in groups {
            let range = match.range(withName: name)
            if range.location != NSNotFound, let swift = Range(range, in: text) { result[name] = String(text[swift]) }
        }
        return result
    }

    private static func amount(_ text: String) -> Double? {
        LedgerMessageParser.number(text.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil }
    }

    /// 월·일·시·분이 다 있을 때만 시각으로 본다. 미래가 되면 작년이다.
    private static func date(_ found: [String: String], now: Date, calendar: Calendar) -> Date? {
        guard let month = found["month"].flatMap(Int.init), let day = found["day"].flatMap(Int.init),
              let hour = found["hour"].flatMap(Int.init), let minute = found["minute"].flatMap(Int.init),
              (1...12).contains(month), (1...31).contains(day), (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        var parts = DateComponents(year: calendar.component(.year, from: now), month: month, day: day, hour: hour, minute: minute)
        guard var value = calendar.date(from: parts) else { return nil }
        if value > now.addingTimeInterval(86_400) {
            parts.year = (parts.year ?? 0) - 1
            value = calendar.date(from: parts) ?? value
        }
        return value
    }

    static func save(_ list: [Rule], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: key) }
    }
}

extension LedgerMessageRules {
    /// `addPaymentRule` 명령을 규칙으로. kind가 없으면 지출이고, 칸이 없거나 검사에 걸리면 틀린 명령이다.
    public static func rule(name: String?, pattern: String?, sample: String?, kind: String?) -> Rule? {
        guard let pattern, let sample, let kind = Kind(rawValue: kind ?? Kind.expense.rawValue) else { return nil }
        return try? validated(name: name ?? "", pattern: pattern, sample: sample, kind: kind).get()
    }

    /// 「AI가 한 일」에 적는 글.
    public static func summary(_ rule: Rule, added: Int, language: MapHomeLanguage) -> String {
        added > 0 ? language.text("\(rule.name) · 받은 문자 \(added)건 넣음", "\(rule.name) · added \(added) received text(s)") : rule.name
    }
}

/// 자동화가 넘긴 글과 그 결과(PRL1112A01). 「AI」 탭에서 보고, 못 읽은 것은 AI에게 규칙을 부탁한다.
/// 기기에만 두고 번호는 가린다. 최근 30건, 7일까지.
public enum PaymentInbox: Sendable {
    public enum Outcome: String, Codable, Sendable { case added, review, duplicate, skipped, unread, askedAI }

    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID()
        public var text: String
        public var receivedAt: Date
        public var outcome: Outcome
        public var message: String
        public var ruleRequested = false
        /// 알림을 보낸 앱(PAS1113A01). 문자나 예전 단축어로 온 글은 없다.
        public var source: String?
        /// 사용자가 이 글에 정해 준 종류(PAS1113A01).
        public var choice: LedgerMessageRules.Kind?
        /// 「내부」로 정한 글(INT1114A01): 내 계좌 사이 이체·지역카드·교통카드 충전. 지출·수입이 아니다.
        public var isInternal: Bool?
        /// 결제 문자가 아니라 넣지 않은 글(INB1123A02). 기록할 때 가리기 전 원문으로 정한다. 예전 글은 없다.
        public var isNonPayment: Bool?
        public var cardBilling: LedgerMessageParser.CardBillingNotice?

        public init(
            id: UUID = UUID(), text: String, receivedAt: Date, outcome: Outcome, message: String,
            ruleRequested: Bool = false, source: String? = nil, choice: LedgerMessageRules.Kind? = nil,
            isInternal: Bool? = nil, isNonPayment: Bool? = nil
        ) {
            self.id = id; self.text = text; self.receivedAt = receivedAt; self.outcome = outcome; self.message = message
            self.ruleRequested = ruleRequested; self.source = source; self.choice = choice
            self.isInternal = isInternal; self.isNonPayment = isNonPayment
        }
    }

    /// 문자함이 바뀌었을 때(INB1123A02). 「내역」 탭 개수를 다시 센다.
    public static let didChange = Notification.Name("PaymentInbox.didChange")

    public static let key = "paymentInbox"
    public static let limit = 30
    public static let lifetime: TimeInterval = 7 * 86_400

    public static func items(_ defaults: UserDefaults = .standard, now: Date = .now) -> [Item] {
        let all = defaults.data(forKey: key).map { LedgerLossyList<Item>.decode($0) } ?? []
        // 「넣지 않음」으로 정한 글은 보이지 않는다. 지우기 전 빌드에서 정해 남아 있는 것도 여기서 걸러진다(INY1114A01).
        return all.filter { now.timeIntervalSince($0.receivedAt) < lifetime && !isSkippedByChoice($0) }
    }

    public static func isSkippedByChoice(_ item: Item) -> Bool { item.choice == .ignore && item.isInternal != true }

    /// 문자함에 남는 모양: 번호를 가리고 1,000자까지.
    @MainActor
    public static func stored(_ text: String) -> String { String(AssistantRedaction.mask(text).prefix(1_000)) }

    @MainActor
    public static func record(_ text: String, outcome: Outcome, message: String, source: String? = nil, now: Date = .now, defaults: UserDefaults = .standard) {
        var list = items(defaults, now: now)
        // 결제 후보가 아니어서 건너뛴 글만 「결제 아님」. 내 계좌 이체처럼 결제지만 넣지 않은 글은 아니다.
        let nonPayment = outcome == .skipped && !LedgerMessageParser.isPaymentCandidate(text)
        var item = Item(text: stored(text), receivedAt: now, outcome: outcome, message: message, source: source,
                        isNonPayment: nonPayment ? true : nil)
        if outcome != .skipped, var billing = LedgerMessageParser.cardBilling(text, now: now) {
            billing.merchant = billing.merchant.map { stored($0) }
            item.cardBilling = billing
        }
        list.append(item)
        if list.count > limit { list.removeFirst(list.count - limit) }
        save(list, defaults)
    }

    public static func update(_ item: Item, defaults: UserDefaults = .standard) {
        var list = items(defaults)
        guard let index = list.firstIndex(where: { $0.id == item.id }) else { return }
        list[index] = item
        save(list, defaults)
    }

    public static func remove(_ id: UUID, defaults: UserDefaults = .standard) {
        save(items(defaults).filter { $0.id != id }, defaults)
    }

    /// 「가계부에 넣을 결제 문자가 아니에요.」로 남은 글(INB1123A02).
    /// 새 글은 기록 때 정한 표시로, 표시가 없는 예전 글은 결과·원문·안내 문구가 모두 맞을 때만 그렇게 본다(결제 글을 잘못 지우지 않게).
    public static func isNonPayment(_ item: Item) -> Bool {
        guard item.outcome == .skipped, item.isInternal != true else { return false }
        if let flag = item.isNonPayment { return flag }
        return !LedgerMessageParser.isPaymentCandidate(item.text) && nonPaymentMessages.contains(item.message)
    }

    public static let nonPaymentKorean = "가계부에 넣을 결제 문자가 아니에요."
    public static let nonPaymentEnglish = "Not a payment message, so nothing was added."
    /// 안내는 기록 때 고른 언어로 남는다. 한국어·영어와 지금 언어 문구를 함께 본다.
    public static var nonPaymentMessages: Set<String> {
        [nonPaymentKorean, nonPaymentEnglish, AppLanguagePreference.runtimeText(nonPaymentKorean, nonPaymentEnglish)]
    }

    /// 그날 받은 글 가운데 결제 아닌 것만 지운다. 지운 개수를 돌려주고, 지웠으면 바뀜을 알린다.
    @discardableResult
    public static func removeNonPayment(on day: Date, calendar: Calendar = .autoupdatingCurrent,
                                 defaults: UserDefaults = .standard, now: Date = .now) -> Int {
        let list = items(defaults, now: now)
        let kept = list.filter { !(calendar.isDate($0.receivedAt, inSameDayAs: day) && isNonPayment($0)) }
        let removed = list.count - kept.count
        guard removed > 0 else { return 0 }
        save(kept, defaults)
        NotificationCenter.default.post(name: didChange, object: nil)
        return removed
    }

    /// 규칙이 생기면 읽을 수 있게 된 글. 못 읽었거나 AI에게 맡긴 것만 다시 본다.
    public static func readable(defaults: UserDefaults = .standard, now: Date = .now) -> [Item] {
        items(defaults, now: now).filter { item in
            (item.outcome == .unread || item.outcome == .askedAI || item.outcome == .skipped)
                && LedgerMessageRules.match(item.text, now: item.receivedAt, defaults: defaults) != nil
        }
    }

    static func save(_ list: [Item], _ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: key) }
    }
}

/// 저장된 배열을 원소별로 읽는다. 못 읽는 원소 하나 때문에 목록 전체가 비어 다음 저장에 지워지지 않게 그 원소만 건너뛴다.
/// 저장 꼴(JSON 배열)은 그대로다(DBG1212A01).
enum LedgerLossyList<Element: Decodable> {
    private struct Slot: Decodable {
        let value: Element?
        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(Element.self)
        }
    }

    static func decode(_ data: Data) -> [Element] {
        ((try? JSONDecoder().decode([Slot].self, from: data)) ?? []).compactMap(\.value)
    }
}
