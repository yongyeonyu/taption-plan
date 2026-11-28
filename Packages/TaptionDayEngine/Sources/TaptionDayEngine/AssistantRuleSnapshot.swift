import Foundation
import os
import TaptionRules

/// 지금 적용 중인 AI 규칙의 사본. 분류 엔진이 읽고 `AssistantRuleStore`(앱)가 바꾼다.
public enum AssistantRuleSnapshot: Sendable {
    private static let box = OSAllocatedUnfairLock<[Rule]>(initialState: [])

    public static var rules: [Rule] { box.withLock { $0 } }
    public static func set(_ rules: [Rule]) { box.withLock { $0 = rules } }
}
