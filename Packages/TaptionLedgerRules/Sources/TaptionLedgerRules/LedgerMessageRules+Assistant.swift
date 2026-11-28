import Foundation
import TaptionLedgerCore
import TaptionPlanCore
import TaptionPlanStore
import TaptionDayEngine
import TaptionRules

extension LedgerBudget {
    /// AI가 정할 수 있는 한 달 예산의 위쪽 끝(서버와 같다).
    public static let assistantLimitKRW: Double = 1e12
}

extension LedgerOwnAccounts {
    public static let limit = 20

    /// 명령으로 받은 이름: 다듬어 2~30자이고, 번호처럼 보이는 숫자 덩어리(9자 넘게 이어진 숫자·띄어쓰기·붙임표)가 없어야 한다.
    public static func commandName(_ raw: String?) -> String? {
        guard let raw, raw.count <= 30 else { return nil }
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2, name.range(of: #"\d[\d -]{7,}\d"#, options: .regularExpression) == nil else { return nil }
        return name
    }
}

extension LedgerMessageRules {
    /// 되돌리기: 지운 규칙을 만든 순서 자리에 다시 둔다(새 규칙이 먼저라는 차례를 지킨다).
    public static func restore(_ rule: Rule, defaults: UserDefaults = .standard) {
        var list = rules(defaults).filter { $0.id != rule.id && $0.pattern != rule.pattern }
        list.append(rule)
        list.sort { $0.createdAt < $1.createdAt }
        if list.count > limit { list.removeFirst(list.count - limit) }
        save(list, defaults)
    }
}

extension PaymentInbox {
    /// 되돌리기: 지운 글을 받은 순서 자리에 다시 둔다. 7일이 지난 글은 `items`가 걸러 낸다.
    public static func restore(_ item: Item, defaults: UserDefaults = .standard) {
        var list = items(defaults).filter { $0.id != item.id }
        list.append(item)
        list.sort { $0.receivedAt < $1.receivedAt }
        if list.count > limit { list.removeFirst(list.count - limit) }
        save(list, defaults)
    }
}
