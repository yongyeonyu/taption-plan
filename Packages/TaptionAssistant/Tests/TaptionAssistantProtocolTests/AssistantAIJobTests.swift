import Foundation
import XCTest
@testable import TaptionAssistantProtocol

/// AI에게 맡긴 일(SET1204A01). 저장 값은 앱 상태로 AI에게 그대로 가므로 바뀌면 안 된다.
final class AssistantAIJobTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let name = "AssistantAIJobTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testRawValuesAreUnchanged() {
        XCTAssertEqual(AssistantAIJob.allCases.map(\.rawValue), [
            "bubble", "recordFix", "ledger", "tripShare", "goalCoach", "dayCard", "memoPolish",
            "remindPlan", "remindNote", "remindTodo",
        ])
        XCTAssertEqual(AssistantAIJob.allCases.filter(\.isReminder), [.remindPlan, .remindNote, .remindTodo])
    }

    func testDefaultsAndToggle() {
        let defaults = freshDefaults()
        XCTAssertEqual(AssistantAIJob.enabled(defaults), [.bubble, .recordFix, .ledger, .remindPlan, .remindTodo])
        AssistantAIJob.set(.bubble, on: false, defaults: defaults)
        AssistantAIJob.set(.goalCoach, on: true, defaults: defaults)
        XCTAssertEqual(AssistantAIJob.enabled(defaults), [.recordFix, .ledger, .goalCoach, .remindPlan, .remindTodo])
    }
}
